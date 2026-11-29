import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Combine
import UniformTypeIdentifiers
import ImageIO

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { switch self { case .system: return "跟随系统"; case .light: return "浅色"; case .dark: return "深色" } }
    #if os(macOS)
    var nsAppearance: NSAppearance? { switch self { case .system: return nil; case .light: return NSAppearance(named:.aqua); case .dark: return NSAppearance(named:.darkAqua) } }
    #endif
}

/// What the page model needs from the system it runs on. The model itself holds
/// no AppKit or UIKit calls, so the Mac app and the iPad app share it.
@MainActor protocol PlatformServices: AnyObject {
    var isActive: Bool { get }
    var becameActive: Notification.Name { get }
    func applyAppearance(_ appearance: AppAppearance)
    func closeFrontWindow()
    func confirm(title: String, detail: String, action: String, cancel: String, _ answer: @escaping (Bool) -> Void)
    func open(_ url: URL)
    func reveal(_ url: URL)
    func pickFiles(message: String, imagesOnly: Bool, _ picked: @escaping ([URL]) -> Void)
}

#if os(macOS)
@MainActor final class MacPlatformServices: PlatformServices {
    var isActive: Bool { NSApp?.isActive ?? true }
    var becameActive: Notification.Name { NSApplication.didBecomeActiveNotification }
    func applyAppearance(_ appearance: AppAppearance) { NSApp?.appearance = appearance.nsAppearance }
    func closeFrontWindow() { NSApp?.mainWindow?.performClose(nil) }
    func confirm(title: String, detail: String, action: String, cancel: String, _ answer: @escaping (Bool) -> Void) {
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = detail
        alert.addButton(withTitle:action); alert.addButton(withTitle:cancel)
        answer(alert.runModal() == .alertFirstButtonReturn)
    }
    func open(_ url: URL) { NSWorkspace.shared.open(url) }
    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    func pickFiles(message: String, imagesOnly: Bool, _ picked: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = true; panel.message = message
        if imagesOnly { panel.allowedContentTypes = [.image] }
        guard panel.runModal() == .OK else { return }
        picked(panel.urls)
    }
}
@MainActor func makePlatformServices() -> PlatformServices { MacPlatformServices() }
#endif
/// The two ACdian icon colourings. Pink with a black mark is the bundle's own icon.
enum AppIconStyle: String, CaseIterable, Identifiable {
    case pink, black
    var id: String { rawValue }
    var title: String { switch self { case .pink: return "粉底黑字"; case .black: return "黑底粉字" } }
    static func stored() -> AppIconStyle { AppIconStyle(rawValue:UserDefaults.standard.string(forKey:"appIconStyle") ?? "") ?? .pink }
    /// Swaps the Dock icon of the running app, and gives the installed bundle a
    /// matching Finder icon so the Dock and Finder keep it while the app is closed.
    func apply(toBundle: Bool = true) {
        #if os(macOS)
        guard NSApp != nil else { return }
        if let url = Bundle.main.url(forResource:self == .pink ? "AppIcon-Pink" : "AppIcon-Black",withExtension:"png"), let image = NSImage(contentsOf:url) { NSApp.applicationIconImage = image }
        guard toBundle else { return }
        let bundle = Bundle.main.bundleURL
        let customIcon = FileManager.default.fileExists(atPath:bundle.appendingPathComponent("Icon\r").path)
        if self == .black, !customIcon, let url = Bundle.main.url(forResource:"AppIcon-Black",withExtension:"icns"), let image = NSImage(contentsOf:url) {
            NSWorkspace.shared.setIcon(image,forFile:bundle.path,options:[])
        } else if self == .pink, customIcon {
            NSWorkspace.shared.setIcon(nil,forFile:bundle.path,options:[])
        }
        #endif
    }
}
/// Where a sidebar drag would land, shown while hovering a row.
enum SidebarDrop: Equatable { case before, after, into }
struct SidebarDropHighlight: Equatable { let path: String; let place: SidebarDrop }
/// One row's part of the drop highlight; only that row's indicator observes it.
@MainActor final class SidebarRowDrop: ObservableObject { @Published var place: SidebarDrop? }
/// The sidebar's drop highlight. A change touches only the row it leaves and
/// the row it enters, so a drag never redraws the rest of the list.
@MainActor final class SidebarDragState {
    private(set) var highlight: SidebarDropHighlight?
    private var rows: [String: SidebarRowDrop] = [:]
    func row(_ path: String) -> SidebarRowDrop {
        if let row = rows[path] { return row }
        let row = SidebarRowDrop(); rows[path] = row; return row
    }
    func set(_ new: SidebarDropHighlight?) {
        guard new != highlight else { return }
        if let old = highlight, old.path != new?.path { rows[old.path]?.place = nil }
        highlight = new
        if let new { row(new.path).place = new.place }
    }
}
/// Text waiting to go in at the editor's caret. A block insertion, such as an
/// image embed, is given lines of its own.
struct EditorInsertion: Equatable { let id = UUID(); let text: String; var block = false }
struct EditorSnapshot {
    let text: String
    let currentPath: String
    var selectionAnchor: Int? = nil
    var selectionHead: Int? = nil
    var scrollPosition: Int? = nil
    var scrollOffset: Double? = nil
}
/// Where the reader was in a page: the selection, and the scroll place as the
/// document position of the top line with that line's offset from the view top.
struct EditorViewState: Equatable {
    var anchor: Int
    var head: Int
    var scrollPosition: Int
    var scrollOffset: Double
}
extension String {
    /// Byte-for-byte equality. `==` compares canonical equivalence, which for a
    /// long page with non-ASCII text costs milliseconds on every keystroke.
    func sameBytes(_ other: String) -> Bool {
        let fast = utf8.withContiguousStorageIfAvailable { a in
            other.utf8.withContiguousStorageIfAvailable { b in a.count == b.count && (a.isEmpty || memcmp(a.baseAddress!,b.baseAddress!,a.count) == 0) }
        }
        if case let same?? = fast { return same }
        return utf8.elementsEqual(other.utf8)
    }
}
/// One open page in the tab bar. A new page has no path until its first save.
struct PageTab: Identifiable { let id = UUID(); var path: String? }

@MainActor final class AppModel: ObservableObject {
    let services: PlatformServices = makePlatformServices()
    @Published var index: VaultIndex? { didSet { indexGeneration &+= 1; followSplitEntry(); findLeftComments() } }
    private(set) var indexGeneration = 0
    @Published var loading = false {
        didSet { if oldValue && !loading { scheduleAutosave() } }
    }
    private var loadID = UUID()
    private var searchID = UUID()
    private var openID = UUID()
    private var accessURLs: [URL] = []
    private var trashTimer: Timer?
    private var autosaveTask: Task<Void,Never>?
    private let autosaveDelay: TimeInterval
    private var lastAutosaveError: String?
    private let trashNow: () -> Date
    private let pagesRootOverride: URL?
    private var pageStorageRoot: URL?
    @Published var selected: VaultEntry? {
        didSet {
            if oldValue?.relativePath != selected?.relativePath { cancelAutosave() }
            if let path = selected?.relativePath { recordVisit(path) }
        }
    }
    // Pages shown before and after this one, like a browser's history: ⌘[ goes
    // back and ⌘] forward, across tabs, so a followed link can be undone.
    @Published private(set) var backHistory: [String] = []
    @Published private(set) var forwardHistory: [String] = []
    private var lastVisited: String?
    private var historyStep: (path: String, back: Bool)?
    @Published var editorDocumentID = UUID() {
        didSet { if oldValue != editorDocumentID { cancelAutosave() } }
    }
    @Published var text = "" {
        didSet { if !oldValue.sameBytes(text) { textFacts = nil; scheduleAutosave() } }
    }
    @Published var originalText = ""
    // A new name typed in the page's title block and not yet applied.
    private var typedTitle: String?
    @Published private(set) var isDraft = false
    @Published var draftTitle = "" {
        didSet { if oldValue != draftTitle && isDraft { scheduleAutosave() } }
    }
    // Keep the live draft's identity and body stable across its first save so
    // WebKit focus, composition and CodeMirror history are never reset.
    private var draftFile: VaultEntry?
    private var savedDraftContent: String?
    var persistedPage: VaultEntry? { isDraft ? draftFile : selected }
    var currentPagePath: String? { persistedPage?.relativePath }
    // Open pages, like browser tabs. The active tab holds the page in the editor,
    // and stays active behind the trash view so a relaunch returns to it.
    @Published private(set) var tabs: [PageTab] = [] {
        didSet { tabMemory = tabMemory.filter { id,_ in tabs.contains { $0.id == id } }; saveTabs() }
    }
    @Published private(set) var activeTabID: UUID? = nil {
        didSet { for id in [oldValue,activeTabID].compactMap({ $0 }) { tabUsedAt[id] = Date() }; saveTabs() }
    }
    /// Tabs left in the background this long close on their own.
    static let idleTabLimit: TimeInterval = 30 * 60
    private var tabUsedAt: [UUID:Date] = [:]
    private var idleTabTimer: Timer?
    // What a tab keeps while another one is in front: the page text as last
    // read from or written to disk, with the file stamp seen before reading it,
    // so the tab comes back without waiting for the disk; and where the reader was.
    private struct TabMemory { var text: String?; var stamp: FileStamp?; var view: EditorViewState?; var pdfPage: Int?; var facts: TextFacts?; var cardGroup: String? }
    private var tabMemory: [UUID:TabMemory] = [:]
    /// Where the reader was in the front tab, for an editor starting that page afresh.
    var frontTabView: EditorViewState? { activeTabID.flatMap { tabMemory[$0]?.view } }
    /// The view picked in a Card Index in the front tab (★, All or a letter), kept
    /// while the tab stays open so switching tabs and back does not reset it.
    var frontTabCardGroup: String? {
        get { activeTabID.flatMap { tabMemory[$0]?.cardGroup } }
        set { if let tab = activeTabID { tabMemory[tab,default:TabMemory()].cardGroup = newValue } }
    }
    @Published var query = ""
    // Modules: top-level folders shown as tiles in the launcher. The active
    // module scopes the sidebar, search and new pages to its folder.
    @Published private(set) var modules: [PageModule] = []
    @Published var activeModuleID: String? {
        didSet { if oldValue != activeModuleID, index != nil { preferences.set(activeModuleID,forKey:activeModuleKey) } }
    }
    @Published private(set) var folderStateRevision = 0
    // Attachments dropped from a page wait a little before going to the trash,
    // so an undo or a paste into another page keeps them.
    private var pendingCleanup: [String:Date] = [:]
    private var cleanupTimer: Timer?
    private let attachmentCleanupDelay: TimeInterval
    private var draftFolder = ""
    @Published var showOutline = true
    @Published var imageViewerOpen = false
    @Published var showSidebar = true
    /// The sidebar's width, dragged at its edge and kept between launches.
    static let sidebarWidths: ClosedRange<Double> = 200...420
    static let defaultSidebarWidth: Double = 256
    @Published var sidebarWidth: Double = { let stored = UserDefaults.standard.double(forKey:"sidebarWidth"); return stored == 0 ? AppModel.defaultSidebarWidth : min(max(stored,AppModel.sidebarWidths.lowerBound),AppModel.sidebarWidths.upperBound) }()
    func storeSidebarWidth() { UserDefaults.standard.set(sidebarWidth,forKey:"sidebarWidth") }
    /// In full screen the window controls are gone, so nothing has to keep clear of them.
    @Published var fullScreen = false
    @Published var showingTrash = false { didSet { if showingTrash { showingMarket = false } } }
    /// The component market fills the main area, like the trash.
    @Published var showingMarket = false { didSet { if showingMarket { showingTrash = false } } }
    @Published private(set) var trashEntries: [PageTrash.Entry] = []
    @Published var error: String?
    private let preferences: UserDefaults
    @Published var appearance: AppAppearance = AppAppearance(rawValue:UserDefaults.standard.string(forKey:"appAppearance") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(appearance.rawValue,forKey:"appAppearance"); services.applyAppearance(appearance) }
    }
    @Published var iconStyle: AppIconStyle = AppIconStyle.stored() {
        didSet { UserDefaults.standard.set(iconStyle.rawValue,forKey:"appIconStyle"); iconStyle.apply() }
    }
    @Published var language: AppLanguage = .english {
        didSet { preferences.set(language.rawValue,forKey:"appLanguage") }
    }
    @Published private var statusValue: AppStatus = .ready
    var status: String {
        get { statusValue.localized(language) }
        set { statusValue = .path(newValue) }
    }
    @Published var insertion: EditorInsertion?
    // Every request counts, so asking for the same heading again still scrolls.
    @Published var anchor = "" { didSet { anchorRequest &+= 1 } }
    @Published private(set) var anchorRequest = 0
    /// The outline entry for the part of the page being read: -1 is the page title.
    @Published var activeHeading = -1
    @Published var commentTextLeft: CGFloat?
    @Published var pdfPage = 1 {
        didSet { if selected?.ext == "pdf", let tab = activeTabID { tabMemory[tab,default:TabMemory()].pdfPage = pdfPage } }
    }
    @Published var pdfZoomAction = 0
    @Published var pdfPageCount = 0
    @Published var fontSize: Double = UserDefaults.standard.double(forKey: "readingFontSize") == 0 ? 16 : UserDefaults.standard.double(forKey: "readingFontSize")
    private var searchCache: [String:String] = [:] { didSet { searchRevision &+= 1 } }
    // The same texts case- and accent-folded once, so each search is a plain
    // byte search; and the last result, which a longer query only narrows.
    private var searchFolded: [String:NSString] = [:]
    private var searchRevision = 0
    private var matchMemo: (scope: String, query: String, result: [VaultEntry])?
    private var foldedPaths: (generation: Int, paths: [String:String]) = (-1,[:])
    // The stamp each cached text was read at, so a rebuild reads only files that
    // changed, and the pages saved while a rebuild is still reading.
    private var searchStamps: [String:FileStamp] = [:]
    private var searchSaves: [String:String] = [:]
    // The live WebKit editor supplies an immediate document snapshot before a
    // native action, even when its normal change message is still in flight.
    var editorSnapshot: ((@escaping (Result<EditorSnapshot, Error>) -> Void) -> Void)?
    var editorFocus: (() -> Void)?
    // CodeMirror positions use UTF-16 in the newline-normalized document.
    var editorSelection: (anchor: Int, head: Int)?
    var pendingEditorSelection: (anchor: Int, head: Int)?
    var dirty: Bool {
        guard selected?.ext == "md" else { return false }
        if isDraft {
            if let savedDraftContent { return !draftContent.sameBytes(savedDraftContent) }
            return !draftTitle.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !text.isEmpty
        }
        return !text.sameBytes(originalText)
    }
    var markdownCount: Int { index?.files.filter { $0.ext == "md" }.count ?? 0 }
    var imageCount: Int { index?.files.filter { Self.images.contains($0.ext) }.count ?? 0 }
    var pdfCount: Int { index?.files.filter { $0.ext == "pdf" }.count ?? 0 }
    static let images = MediaKinds.images
    static let videos = MediaKinds.videos
    // The outline and character count are worked out once per text, not on every view update.
    // Each tab keeps them for its text, so returning to a long page skips the work.
    private struct TextFacts { let text: String; let headings: [(level: Int,title: String)]; let count: Int }
    private var textFacts: TextFacts?
    private var facts: TextFacts {
        if let textFacts { return textFacts }
        let tab = activeTabID
        if let tab, let kept = tabMemory[tab]?.facts, kept.text.sameBytes(text) { textFacts = kept; return kept }
        let facts = TextFacts(text:text,headings:Self.headings(in:text),count:text.count); textFacts = facts
        if let tab, tabMemory[tab] != nil { tabMemory[tab]?.facts = facts }
        return facts
    }
    var wordCount: Int { facts.count }
    func localized(_ source: String, _ arguments: CVarArg...) -> String { language.localized(source,arguments:arguments) }
    func localizedError(_ error: Error) -> String {
        if let error = error as? PagesStorage.MoveError { return localized(error.errorDescription ?? "") }
        if let error = error as? VaultCoreError {
            switch error {
            case .notDirectory(let url): return localized("无法打开页面文件夹：%@",url.lastPathComponent)
            case .invalidUTF8(let url): return localized("“%@”不是 UTF-8 文本，无法安全编辑。",url.lastPathComponent)
            case .conflict(let url): return localized("“%@”已被其他应用修改。请重新载入后再保存，避免覆盖外部修改。",url.lastPathComponent)
            case .unsafeLocation(let url): return localized("“%@”指向页面存储位置以外，已停止读取或保存。",url.lastPathComponent)
            case .invalidMove(let url): return localized("无法把“%@”移动到它自己里面。",url.lastPathComponent)
            case .nameTaken(let url): return localized("已经有名为“%@”的项目，请换一个名称。",url.lastPathComponent)
            }
        }
        return localized(error.localizedDescription)
    }
    nonisolated static func searchFold(_ text: String) -> String { text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:nil) }
    var matches: [VaultEntry] {
        guard let index, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let folded = Self.searchFold(query)
        let scope = activeModule.map { $0.folder + "/" }, hidden = hiddenFolders
        let scopeKey = "\(scope ?? "")|\(hidden.joined(separator:"\n"))|\(indexGeneration)|\(searchRevision)"
        var candidates: [VaultEntry]
        if let memo = matchMemo, memo.scope == scopeKey, folded.hasPrefix(memo.query) {
            if memo.query == folded { return memo.result }
            candidates = memo.result
        } else {
            let homes = moduleHomes
            candidates = index.files.filter { file in
                if homes.contains(file.relativePath) { return false }
                if let scope { return file.relativePath.hasPrefix(scope) }
                return !hidden.contains(where: { file.relativePath.hasPrefix($0 + "/") })
            }
        }
        if foldedPaths.generation != indexGeneration {
            foldedPaths = (indexGeneration,Dictionary(index.files.map { ($0.id,Self.searchFold($0.relativePath)) },uniquingKeysWith: { first,_ in first }))
        }
        let paths = foldedPaths.paths
        let result = candidates.filter { file in
            (paths[file.id] ?? Self.searchFold(file.relativePath)).contains(folded) || (searchFolded[file.id].map { $0.range(of:folded,options:.literal).location != NSNotFound } ?? false)
        }
        matchMemo = (scopeKey,folded,result)
        return result
    }
    var headings: [(level: Int,title: String)] { facts.headings }
    private static func headings(in text: String) -> [(level: Int,title: String)] {
        var inFence = false
        return text.components(separatedBy: .newlines).compactMap { line in
            if line.hasPrefix("```") || line.hasPrefix("~~~") { inFence.toggle(); return nil }
            guard !inFence else { return nil }
            let n = line.prefix(while: { $0 == "#" }).count
            guard (1...6).contains(n), line.count > n, line[line.index(line.startIndex,offsetBy:n)] == " " else { return nil }
            return (n, String(line.dropFirst(n+1)).trimmingCharacters(in: .whitespaces))
        }
    }
    init(loadInitialVault: Bool = true, preferences: UserDefaults = .standard, pagesRoot: URL? = nil, trashNow: @escaping () -> Date = Date.init, autosaveDelay: TimeInterval = 0.5, attachmentCleanupDelay: TimeInterval = 10) {
        self.preferences = preferences
        self.attachmentCleanupDelay = max(0,attachmentCleanupDelay)
        self.trashNow = trashNow
        self.autosaveDelay = max(0.01,autosaveDelay)
        let args = CommandLine.arguments
        let argumentRoot: URL?
        if let i = args.firstIndex(of:"--pages-root"), args.count > i+1 { argumentRoot = URL(fileURLWithPath:args[i+1]) }
        else { argumentRoot = nil }
        self.pagesRootOverride = pagesRoot ?? argumentRoot
        self.language = AppLanguage.stored(in:preferences)
        self.pagesBackupPath = preferences.string(forKey:"pagesBackupPath")
        if pagesRootOverride == nil { PageComments.baseStore = .standard; PageComments.history = .standard }
        guard loadInitialVault else { return }
        watchOpenPage()
        idleTabTimer = Timer.scheduledTimer(withTimeInterval:60,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeIdleTabs() }
        }
        do { loadPages(try resolvePageStorage()) }
        catch { self.error = localizedError(error) }
    }
    private func resolvePageStorage() throws -> URL {
        if let pageStorageRoot { return pageStorageRoot }
        let location = try PagesStorage.resolve(preferences:preferences,override:pagesRootOverride)
        pageStorageRoot = location.root
        if let scope = location.securityScopedURL { accessURLs.append(scope) }
        return location.root
    }
    @discardableResult func ensurePageStorage() -> Bool {
        // A synchronous Cmd+N must supersede an unfinished startup scan without
        // allowing its later completion to clear the newly installed draft.
        loadID = UUID(); loading = false
        if index != nil { return true }
        do {
            let newIndex = try VaultIndex(root:resolvePageStorage())
            index = newIndex; loadModules(); rebuildSearch(); statusValue = .openedPages(newIndex.files.count)
            refreshTrash(); restoreTabs(openActive:false)
            return true
        } catch { self.error = localizedError(error); return false }
    }
    func loadPages(_ url: URL) {
        pageStorageRoot = url
        let request = UUID(); loadID = request; openID = UUID(); loading = true; statusValue = .readingPages
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                Self.foldMetadataConflicts(url)
                let newIndex = try VaultIndex(root:url)
                DispatchQueue.main.async {
                    guard self.loadID == request else { return }
                    self.index = newIndex; self.selected = nil; self.text = ""; self.originalText = ""; self.clearDraftState(); self.query = ""; self.insertion = nil; self.loading = false; self.editorDocumentID = UUID()
                    self.showingTrash = false; self.showingMarket = false; self.loadModules(); self.rebuildSearch(); self.statusValue = .openedPages(newIndex.files.count)
                    self.refreshTrash(); self.restoreTabs(openActive:true)
                }
            } catch { DispatchQueue.main.async { guard self.loadID == request else { return }; self.loading = false; self.error = self.localizedError(error) } }
        }
    }
    // MARK: Moving the pages to iCloud
    @Published var movingToICloud = false
    /// Where the original folder was left, once the pages have moved.
    @Published var pagesBackupPath: String?
    /// Offered once the iCloud folder exists, and until the pages live in it.
    var canMoveToICloud: Bool {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath:iCloudTarget.path,isDirectory:&directory), directory.boolValue, let root = index?.root ?? pageStorageRoot else { return false }
        return !VaultIndex.contains(root,in:iCloudTarget) && root.standardizedFileURL.path != iCloudTarget.standardizedFileURL.path
    }
    /// Separate from the real location so tests can use a temporary one.
    var iCloudTarget = PagesStorage.iCloudDocuments
    /// Saves the open page, copies everything to iCloud, checks it, and only
    /// then switches. The original folder is only read and stays as a backup.
    func movePagesToICloud(completion: ((Bool) -> Void)? = nil) {
        guard ensurePageStorage(), let source = index?.root, canMoveToICloud, !movingToICloud else { completion?(false); return }
        let target = iCloudTarget
        withEditorSnapshot {
            guard self.leavePage() else { completion?(false); return }
            self.movingToICloud = true
            DispatchQueue.global(qos:.userInitiated).async {
                let result = Result { try PagesStorage.copyPages(from:source,to:target) }
                DispatchQueue.main.async {
                    self.movingToICloud = false
                    switch result {
                    case .success:
                        PagesStorage.adopt(target,preferences:self.preferences)
                        self.preferences.set(source.path,forKey:"pagesBackupPath")
                        self.pagesBackupPath = source.path
                        self.loadPages(target)
                        completion?(true)
                    case .failure(let failure):
                        self.error = self.localizedError(failure)
                        completion?(false)
                    }
                }
            }
        }
    }
    /// Folds iCloud conflict versions of the order and module files into them.
    nonisolated private static func foldMetadataConflicts(_ root: URL) {
        guard CloudFiles.isSynced(root) else { return }
        try? MetadataMerge.resolveConflicts(at:root.appendingPathComponent(PageOrganizer.orderFileName)) { current,other in
            let decoder = JSONDecoder(), encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
            return try encoder.encode(MetadataMerge.order(try decoder.decode([String:[String]].self,from:current),try decoder.decode([String:[String]].self,from:other)))
        }
        try? MetadataMerge.resolveConflicts(at:root.appendingPathComponent(ModuleStore.fileName)) { current,other in ModuleStore.mergedData(current,other) ?? current }
    }
    deinit { trashTimer?.invalidate(); cleanupTimer?.invalidate(); diskTimer?.invalidate(); idleTabTimer?.invalidate(); autosaveTask?.cancel() }

    // MARK: Changes made to the open page by other apps
    /// Set when the open page was re-read because its file changed on disk. The
    /// editor then replaces only the changed text and keeps its caret and scroll.
    var refreshPending = false
    private var diskTimer: Timer?
    private var diskCheckRunning = false
    private var activationObserver: NSObjectProtocol?
    /// Checks the open page's file every second and a half while ACdian is in
    /// front, and as soon as it comes back to the front.
    private func watchOpenPage() {
        diskTimer = Timer.scheduledTimer(withTimeInterval:1.5,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.services.isActive == true { self?.checkOpenPageOnDisk() } }
        }
        activationObserver = NotificationCenter.default.addObserver(forName:services.becameActive,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkOpenPageOnDisk() }
        }
    }
    /// Shows the file's new text when it changed on disk and the page has no
    /// edits of its own. A page with unsaved edits keeps them; saving them
    /// then reports the conflict, as before.
    func checkOpenPageOnDisk() {
        guard !diskCheckRunning, !isDraft, !loading, let entry = selected, entry.ext == "md", let tab = activeTabID,
              tabs.contains(where: { $0.id == tab && $0.path == entry.relativePath }) else { return }
        let known = tabMemory[tab]?.stamp, root = index?.root, documentID = editorDocumentID
        diskCheckRunning = true
        DispatchQueue.global(qos:.utility).async {
            if let root, entry.ext == "md" { try? PageMerge.resolveConflicts(at:entry.url,base:PageBases.standard.read(root:root,path:entry.relativePath),allowedRoot:root) }
            let current = FileStamp(of:entry.url)
            var disk: String?
            // Coordinated, so a page iCloud is replacing is never read halfway.
            if current != nil, current != known { disk = try? VaultFileIO.readMarkdownSynced(at:entry.url,allowedRoot:root,timeout:30) }
            DispatchQueue.main.async {
                self.diskCheckRunning = false
                guard let disk, self.editorDocumentID == documentID, self.activeTabID == tab, self.selected?.relativePath == entry.relativePath, !self.loading else { return }
                if disk.sameBytes(self.originalText) { self.tabMemory[tab]?.stamp = current; return }
                // The editor may hold a keystroke the model has not heard of yet.
                self.withEditorSnapshot {
                    guard self.editorDocumentID == documentID, self.activeTabID == tab, !self.dirty, !disk.sameBytes(self.originalText) else { return }
                    self.originalText = disk; self.text = Self.body(disk,entry); self.refreshPending = true
                    self.tabMemory[tab,default:TabMemory()].text = disk; self.tabMemory[tab]?.stamp = current
                    self.searchSaved(entry.id,disk)
                }
            }
        }
    }

    private func cancelAutosave() {
        autosaveTask?.cancel(); autosaveTask = nil
    }
    private func scheduleAutosave() {
        cancelAutosave()
        guard selected?.ext == "md", !loading else { return }
        guard dirty else {
            statusValue = isDraft && draftFile == nil ? .ready : .saved(Date())
            return
        }
        statusValue = .saving
        let documentID = editorDocumentID, path = selected?.relativePath, root = index?.root
        let delay = UInt64(autosaveDelay * 1_000_000_000)
        autosaveTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds:delay) } catch { return }
            guard let self, !Task.isCancelled, !self.loading,
                  self.editorDocumentID == documentID, self.selected?.relativePath == path, self.index?.root == root else { return }
            self.autosaveTask = nil
            // Bridge changes already contain committed editor state. Reading a
            // second asynchronous snapshot here could race with newer typing.
            self.save(automatically:true)
        }
    }
    private func reportSaveFailure(_ failure: Error, automatically: Bool) {
        let message = localizedError(failure)
        statusValue = .saveFailed
        if !automatically || lastAutosaveError != message { error = message }
        lastAutosaveError = message
    }

    @discardableResult func refreshTrash() -> Bool {
        guard let root = index?.root ?? pageStorageRoot else { return true }
        do {
            let trash = try PageTrash(root:root,nowDate:trashNow)
            try trash.purgeExpired()
            trashEntries = try trash.entries()
            scheduleTrashCleanup()
            return true
        } catch {
            self.error = localizedError(error)
            scheduleTrashCleanup(retrying:true)
            return false
        }
    }
    private func scheduleTrashCleanup(retrying: Bool = false) {
        trashTimer?.invalidate(); trashTimer = nil
        guard retrying || !trashEntries.isEmpty else { return }
        // Shorter checks also refresh remaining-day labels and recover after
        // clock changes; the earliest expiry still gets its own exact deadline.
        let next = trashEntries.map(\.expiresAt).min() ?? trashNow()
        let interval = retrying ? 60 : min(3600,max(0.1,next.timeIntervalSince(trashNow())))
        trashTimer = Timer.scheduledTimer(withTimeInterval:interval,repeats:false) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshTrash() }
        }
    }
    func showTrash() {
        guard ensurePageStorage() else { return }
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage() else { return }
            self.clearOpenDocument(); self.showingTrash = true
            self.refreshTrash(); self.statusValue = .ready
        }
    }
    private func clearOpenDocument() {
        openID = UUID(); selected = nil; text = ""; originalText = ""; clearDraftState()
        insertion = nil; anchor = ""; loading = false; pdfPage = 1; pdfPageCount = 0; editorDocumentID = UUID()
    }
    func delete(_ entry: VaultEntry, completion: ((Bool) -> Void)? = nil) {
        guard let root = index?.root, !isReadOnly(entry.relativePath) else { completion?(false); return }
        let affectsSelection = deletionAffectsSelection(entry)
        let action = {
            guard self.index?.root == root, self.saveSplit() else { completion?(false); return }
            if affectsSelection, !self.saveBeforeLeaving() { completion?(false); return }
            do {
                let trash = try PageTrash(root:root,nowDate:self.trashNow)
                try trash.moveToTrash(relativePath:entry.relativePath)
                // Cancel directory scans and pending opens of the moved path.
                self.loadID = UUID(); self.openID = UUID(); self.loading = false
                let activeIndex = self.tabs.firstIndex(where: { $0.id == self.activeTabID })
                self.tabs.removeAll { tab in (affectsSelection && tab.id == self.activeTabID) || tab.path.map { $0 == entry.relativePath || $0.hasPrefix(entry.relativePath + "/") } == true }
                if !self.tabs.contains(where: { $0.id == self.activeTabID }) { self.activeTabID = nil }
                if affectsSelection { self.clearOpenDocument() }
                // The sidebar drops the item at once; a rescan off the main
                // thread then catches aliases that pointed into it.
                self.index = self.index?.removing(entry.relativePath)
                self.rescanInBackground(root)
                if affectsSelection, let activeIndex { self.selectTab(near:activeIndex) }
                self.refreshTrash(); self.statusValue = .trashed
                completion?(true)
            } catch { self.error = self.localizedError(error); completion?(false) }
        }
        if affectsSelection { withEditorSnapshot(action,onFailure:{ completion?(false) }) }
        else { action() }
    }
    @discardableResult func restoreFromTrash(_ entry: PageTrash.Entry) -> Bool {
        guard let root = index?.root ?? pageStorageRoot else { return false }
        do {
            let trash = try PageTrash(root:root,nowDate:trashNow)
            try trash.restore(entry.id)
            loadID = UUID(); openID = UUID(); loading = false
            reindexAfterTrashMutation(root)
            refreshTrash(); statusValue = .restored
            return true
        } catch { self.error = localizedError(error); refreshTrash(); return false }
    }
    func confirmEmptyTrash() {
        guard !trashEntries.isEmpty else { return }
        services.confirm(title:localized("要彻底删除垃圾桶里的所有项目吗？"),detail:localized("此操作无法撤销。"),action:localized("彻底删除"),cancel:localized("取消")) { [weak self] yes in
            if yes { self?.emptyTrash() }
        }
    }
    /// Permanently removes everything in the trash. Items iCloud is still
    /// syncing are kept and picked up by the next refresh, like expiry.
    @discardableResult func emptyTrash() -> Bool {
        guard let root = index?.root ?? pageStorageRoot else { return false }
        do {
            let trash = try PageTrash(root:root,nowDate:trashNow)
            try trash.emptyTrash()
            trashEntries = try trash.entries()
            scheduleTrashCleanup()
            statusValue = trashEntries.isEmpty ? .trashEmptied : .trashPartlyEmptied
            return trashEntries.isEmpty
        } catch { self.error = localizedError(error); refreshTrash(); return false }
    }
    private func reindexAfterTrashMutation(_ root: URL) {
        do { index = try VaultIndex(root:root); rebuildSearch() }
        catch { self.error = localizedError(error) }
    }
    /// Rescans the pages folder off the main thread. An index set meanwhile is newer and wins.
    private func rescanInBackground(_ root: URL) {
        let generation = indexGeneration
        DispatchQueue.global(qos:.utility).async {
            guard let rescanned = try? VaultIndex(root:root) else { return }
            DispatchQueue.main.async {
                guard self.indexGeneration == generation, self.index?.root == root else { return }
                self.index = rescanned; self.rebuildSearch()
            }
        }
    }
    private func deletionAffectsSelection(_ entry: VaultEntry) -> Bool {
        guard let selected = persistedPage else { return false }
        if selected.relativePath == entry.relativePath || (entry.isDirectory && selected.relativePath.hasPrefix(entry.relativePath + "/")) { return true }
        // A separately listed file alias can still be displaying a document
        // inside the folder being removed. Deleting an alias itself only moves
        // that alias, so it does not affect another open path to the same file.
        guard (try? entry.url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true else { return false }
        let target = entry.url.standardizedFileURL.resolvingSymlinksInPath().pathComponents.map { $0.precomposedStringWithCanonicalMapping }
        let current = selected.url.standardizedFileURL.resolvingSymlinksInPath().pathComponents.map { $0.precomposedStringWithCanonicalMapping }
        return current == target || (entry.isDirectory && current.count > target.count && Array(current.prefix(target.count)) == target)
    }
    /// The sidebar item whose name is being edited in place.
    @Published var renamingPath: String? { didSet { if renamingPath != nil { renamingSession = UUID() } } }
    /// A fresh name field for every edit, even one reusing a path.
    private(set) var renamingSession = UUID()
    /// Creates a folder inside `entry` when it is a folder, or next to it when
    /// it is a file, right below it, and starts editing its name.
    @discardableResult func newFolder(near entry: VaultEntry) -> String? {
        guard let root = index?.root, !isReadOnly(entry.relativePath) else { return nil }
        let parent = entry.isDirectory ? entry.relativePath : (entry.relativePath as NSString).deletingLastPathComponent
        do {
            let path = try PageOrganizer(root:root).createFolder(localized("新建文件夹"),in:parent,after:entry.isDirectory ? nil : entry.name)
            if !parent.isEmpty { setFolderExpanded(parent,true) }
            if index?.root == root { index = index?.addingFolder(path) }
            query = ""; renamingPath = path
            return path
        } catch { self.error = localizedError(error); return nil }
    }
    func startRenaming(_ entry: VaultEntry) { renamingPath = entry.relativePath }
    /// The part of a name the sidebar edits: pages without their .md ending.
    static func editableName(_ entry: VaultEntry) -> String {
        !entry.isDirectory && ["md",ComponentStore.fileExtension].contains(entry.ext) ? (entry.name as NSString).deletingPathExtension : entry.name
    }
    /// Ends editing a name. `nil` keeps the current name. The open page is
    /// saved first when it moves, and stays open at its new path.
    func finishRenaming(_ path: String, to typed: String?) {
        guard renamingPath == path else { return }
        renamingPath = nil
        guard let typed, let root = index?.root, let entry = index.flatMap({ Self.entry(path,in:$0.entries) }) else { return }
        var name = typed.trimmingCharacters(in:.whitespacesAndNewlines)
        guard name != Self.editableName(entry) else { return }
        // Pages and components keep their ending; only the name before it is edited.
        let ending = !entry.isDirectory && ["md",ComponentStore.fileExtension].contains(entry.ext) ? "." + entry.ext : ""
        let page = !ending.isEmpty
        if page, name.lowercased().hasSuffix(ending) { name = String(name.dropLast(ending.count)).trimmingCharacters(in:.whitespaces) }
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), !name.hasPrefix("."), name.utf8.count <= 250 else {
            error = localized("请输入有效的名称，不包含 / 或 :。"); return
        }
        if page { name += ending }
        let affectsSelection = deletionAffectsSelection(entry)
        let openPath = persistedPage?.relativePath
        let action = {
            guard self.index?.root == root, self.saveSplit() else { return }
            if affectsSelection, !self.saveBeforeLeaving() { return }
            do {
                let newPath = try PageOrganizer(root:root).rename(path,to:name)
                if entry.isDirectory { self.moveFolderStates(from:path,to:newPath); self.moduleFolderMoved(from:path,to:newPath); self.componentSourcesMoved(from:path,to:newPath) }
                self.roadmapPagesMoved(from:path,to:newPath)
                self.remapTabs(from:path,to:newPath)
                // The renamed paths are updated in memory; a rescan off the
                // main thread then catches anything else that changed.
                guard let newIndex = self.index?.renaming(path,to:newPath) else { return }
                self.index = newIndex; self.rebuildSearch(); self.rescanInBackground(root)
                if affectsSelection, let openPath, openPath == path || openPath.hasPrefix(path + "/"),
                   let file = newIndex.files.first(where: { $0.relativePath == newPath + openPath.dropFirst(path.count) }) {
                    self.open(file,skipConfirmation:true)
                }
            } catch { self.error = self.localizedError(error) }
        }
        if affectsSelection { withEditorSnapshot(action) } else { action() }
    }
    /// Moves a sidebar item, or reorders it within its folder. Unsaved edits are
    /// saved first when the open page moves, and it stays open at its new path.
    // One drop highlight for the whole sidebar, so a finished or cancelled drag
    // can never leave a stale insertion line on some other row.
    // The highlight lives in its own small object: a drag updates it on every
    // mouse move, and only the rows' indicators should redraw, not the window.
    let drag = SidebarDragState()
    var sidebarDrop: SidebarDropHighlight? { drag.highlight }
    var draggingPath: String?
    func setSidebarDrop(_ highlight: SidebarDropHighlight?) { if highlight == nil || !dropSettling { drag.set(highlight) } }
    // AppKit can report the pointer once more after a drop, and the mouse-up is
    // swallowed by the drag, so the line is cleared again once the drop settles.
    private(set) var dropSettling = false
    func endSidebarDrop() {
        setSidebarDrop(nil); dropSettling = true
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.25) { self.dropSettling = false; self.setSidebarDrop(nil) }
    }
    static func parentPath(_ path: String) -> String { path.split(separator:"/").dropLast().joined(separator:"/") }
    func movePage(_ relativePath: String, to target: PageDropTarget) {
        setSidebarDrop(nil); draggingPath = nil
        guard let root = index?.root, let entry = index.flatMap({ Self.entry(relativePath, in: $0.entries) }),
              Self.parentPath(relativePath) == target.folder && target.anchor != nil || !isReadOnly(relativePath) && !isReadOnly(target.folder) else { return }
        let affectsSelection = deletionAffectsSelection(entry)
        let openPath = persistedPage?.relativePath
        let action = {
            guard self.index?.root == root, self.saveSplit() else { return }
            if affectsSelection, !self.saveBeforeLeaving() { return }
            let request = UUID(); self.loadID = request
            // The move, and the index after it, are worked out off the main
            // thread. The sidebar and search then follow it in memory:
            // rescanning the pages folder and redrawing the window once more
            // would stall the end of the drop.
            guard let before = self.index else { return }
            let generation = self.indexGeneration
            DispatchQueue.global(qos:.userInteractive).async {
                let result = Result { () -> (String,VaultIndex) in
                    let newPath = try PageOrganizer(root:root).move(relativePath,to:target)
                    return (newPath,before.moving(relativePath,to:newPath))
                }
                DispatchQueue.main.async {
                    guard self.index?.root == root, let current = self.index else { return }
                    switch result {
                    case .success(let (newPath,moved)):
                        // The index changed meanwhile: the move is applied to the newer one.
                        let newIndex = self.indexGeneration == generation ? moved : current.moving(relativePath,to:newPath)
                        if self.loadID == request { self.loading = false }
                        guard newPath != relativePath else { self.index = newIndex; return }
                        if entry.isDirectory { self.moveFolderStates(from:relativePath,to:newPath); self.moduleFolderMoved(from:relativePath,to:newPath); self.componentSourcesMoved(from:relativePath,to:newPath) }
                        self.roadmapPagesMoved(from:relativePath,to:newPath)
                        self.remapTabs(from:relativePath,to:newPath); self.searchMoved(from:relativePath,to:newPath)
                        self.index = newIndex; self.rebuildSearch()
                        if affectsSelection, let openPath, newPath != relativePath {
                            let moved = openPath == relativePath ? newPath : newPath + openPath.dropFirst(relativePath.count)
                            if let file = newIndex.files.first(where: { $0.relativePath == moved }) { self.open(file,skipConfirmation:true) }
                        }
                    case .failure(let error): self.error = self.localizedError(error)
                    }
                }
            }
        }
        if affectsSelection { withEditorSnapshot(action) } else { action() }
    }
    // Sidebar folders remember being opened or closed, per pages folder.
    private var folderStateKey: String { "expandedFolders:" + (index?.root.path ?? "") }
    func folderExpanded(_ path: String) -> Bool? { (preferences.dictionary(forKey:folderStateKey) as? [String:Bool])?[path] }
    func setFolderExpanded(_ path: String, _ expanded: Bool) {
        var states = preferences.dictionary(forKey:folderStateKey) as? [String:Bool] ?? [:]
        states[path] = expanded; preferences.set(states,forKey:folderStateKey)
        folderStateRevision &+= 1
    }
    private func moveFolderStates(from old: String, to new: String) {
        guard old != new, var states = preferences.dictionary(forKey:folderStateKey) as? [String:Bool] else { return }
        for key in states.keys where key == old || key.hasPrefix(old + "/") { states[new + key.dropFirst(old.count)] = states.removeValue(forKey:key) }
        preferences.set(states,forKey:folderStateKey)
    }
    static func entry(_ path: String, in entries: [VaultEntry]) -> VaultEntry? {
        for entry in entries {
            if entry.relativePath == path { return entry }
            if entry.isDirectory, path.hasPrefix(entry.relativePath + "/"), let found = Self.entry(path, in: entry.children ?? []) { return found }
        }
        return nil
    }
    func trashDaysRemaining(_ entry: PageTrash.Entry) -> Int {
        max(0,Int(ceil(entry.expiresAt.timeIntervalSince(trashNow()) / 86400)))
    }
    /// Reads page text for search. Files whose stamp in the new index matches the
    /// one their cached text was read at are not read again, and results reach
    /// the sidebar in batches rather than one update per file.
    func rebuildSearch() {
        let request = UUID(); searchID = request; searchSaves = [:]
        guard let index else { searchCache = [:]; searchFolded = [:]; searchStamps = [:]; return }
        let previous = searchCache, previousStamps = searchStamps
        // Read-only here; NSString is immutable, so sharing it with the reader is safe.
        nonisolated(unsafe) let previousFolded = searchFolded
        DispatchQueue.global(qos:.utility).async {
            var cache: [String:String] = [:], folded: [String:NSString] = [:], stamps: [String:FileStamp] = [:]
            var batch: [String:String] = [:], foldedBatch: [String:NSString] = [:]
            func publish(_ texts: [String:String], _ foldedTexts: [String:NSString]) {
                DispatchQueue.main.async {
                    guard self.searchID == request else { return }
                    self.searchFolded.merge(foldedTexts) { _,new in new }
                    self.searchCache.merge(texts) { _,new in new }; self.objectWillChange.send()
                }
            }
            for file in index.files where file.ext == "md" && file.size < 2_000_000 {
                let stamp = FileStamp(file)
                if let text = previous[file.id], previousStamps[file.id] == stamp {
                    cache[file.id] = text; folded[file.id] = previousFolded[file.id] ?? Self.searchFold(text) as NSString; stamps[file.id] = stamp; continue
                }
                // Reading would download it; the page stays searchable by name.
                guard !CloudFiles.isNotDownloaded(file.url), let value = try? VaultFileIO.readMarkdown(at:file.url,allowedRoot:index.root) else { continue }
                let foldedValue = Self.searchFold(value) as NSString
                cache[file.id] = value; folded[file.id] = foldedValue; stamps[file.id] = stamp; batch[file.id] = value; foldedBatch[file.id] = foldedValue
                // Large batches: each one redraws the sidebar.
                if batch.count >= 1000 { publish(batch,foldedBatch); batch = [:]; foldedBatch = [:] }
            }
            DispatchQueue.main.async {
                guard self.searchID == request else { return }
                // Pages saved meanwhile keep their newer text, to be read again next time.
                for (id,text) in self.searchSaves { cache[id] = text; folded[id] = Self.searchFold(text) as NSString; stamps[id] = nil }
                self.searchFolded = folded
                self.searchCache = cache; self.searchStamps = stamps; self.searchSaves = [:]; self.objectWillChange.send()
            }
        }
    }
    /// Search text read for pages that moved follows them, so they are not read
    /// again. Past a few hundred pages, rekeying the cache on the main thread
    /// costs more than reading them again in the background, so those are left
    /// to `rebuildSearch`.
    private func searchMoved(from old: String, to new: String) {
        let inside = old + "/"
        let keys = searchCache.keys.compactMap { key -> (String,String)? in
            if key.utf8.elementsEqual(old.utf8) { return (key,new) }
            return key.utf8.starts(with:inside.utf8) ? (key,new + key.dropFirst(old.count)) : nil
        }
        guard !keys.isEmpty, keys.count <= 300 else { return }
        var cache = searchCache, folded = searchFolded, stamps = searchStamps
        for (key,path) in keys {
            cache[path] = cache.removeValue(forKey:key); folded[path] = folded.removeValue(forKey:key); stamps[path] = stamps.removeValue(forKey:key)
        }
        searchFolded = folded; searchStamps = stamps; searchCache = cache
    }
    private func searchSaved(_ id: String, _ text: String) {
        searchFolded[id] = Self.searchFold(text) as NSString
        searchCache[id] = text; searchStamps[id] = nil; searchSaves[id] = text
    }
    func refresh() {
        guard ensurePageStorage(), let root = index?.root else { return }
        let request = UUID(); loadID = request; loading = true
        DispatchQueue.global(qos:.userInitiated).async {
            do { let refreshed = try VaultIndex(root:root); DispatchQueue.main.async { guard self.loadID == request else { return }; self.index = refreshed; self.rebuildSearch(); self.loading = false; self.statusValue = .refreshed; self.refreshTrash() } }
            catch { DispatchQueue.main.async { guard self.loadID == request else { return }; self.loading = false; self.error = self.localizedError(error) } }
        }
    }
    @discardableResult func saveBeforeLeaving() -> Bool {
        cancelAutosave()
        return !dirty || save()
    }
    func withEditorSnapshot(_ action: @escaping () -> Void, onFailure: (() -> Void)? = nil) {
        guard selected?.ext == "md", let requestSnapshot = editorSnapshot else { action(); return }
        let expectedPath = selected?.relativePath
        let expectedRoot = index?.root
        let expectedDocumentID = editorDocumentID
        let expectedOpenID = openID
        let expectedLoadID = loadID
        var finished = false
        func finish(_ result: Result<EditorSnapshot, Error>) {
            guard !finished else { return }; finished = true
            guard self.selected?.relativePath == expectedPath, self.index?.root == expectedRoot,
                  self.editorDocumentID == expectedDocumentID,
                  self.openID == expectedOpenID, self.loadID == expectedLoadID else { onFailure?(); return }
            switch result {
            case .success(let snapshot):
                guard snapshot.currentPath == expectedPath else {
                    self.error = self.localized("编辑器仍在切换笔记，请稍后重试。"); onFailure?(); return
                }
                if !self.text.sameBytes(snapshot.text) { self.text = snapshot.text }
                if let anchor = snapshot.selectionAnchor, let head = snapshot.selectionHead {
                    let length = Self.editorUTF16Count(snapshot.text)
                    self.editorSelection = (max(0,min(anchor,length)),max(0,min(head,length)))
                    if let position = snapshot.scrollPosition, let offset = snapshot.scrollOffset, let selection = self.editorSelection {
                        self.rememberView(EditorViewState(anchor:selection.anchor,head:selection.head,scrollPosition:max(0,min(position,length)),scrollOffset:offset))
                    }
                } else { self.editorSelection = nil }
                action()
            case .failure(let error):
                let nativeError = error as NSError
                if nativeError.domain == NSURLErrorDomain && nativeError.code == URLError.cancelled.rawValue {
                    onFailure?(); return
                }
                self.error = self.localized("无法读取编辑器中的最新内容，已取消操作。\n%@",self.localizedError(error))
                onFailure?()
            }
        }
        requestSnapshot { result in
            if Thread.isMainThread { MainActor.assumeIsolated { finish(result) } }
            else { DispatchQueue.main.async { finish(result) } }
        }
        DispatchQueue.main.asyncAfter(deadline:.now() + 8) {
            guard !finished else { return }
            finish(.failure(NSError(domain:"acdian.editor",code:1,userInfo:[NSLocalizedDescriptionKey:"编辑器响应超时，请稍后重试。"])))
        }
    }
    func saveFromEditor() { withEditorSnapshot { self.save() } }
    /// Opens a page in its tab. A page whose tab still holds its text shows at
    /// once, and the file is checked in the background; `fromDisk` always reads it.
    func open(_ entry: VaultEntry, fragment: String = "", skipConfirmation: Bool = false, fromDisk: Bool = false, inPlace: Bool = false) {
        if let module = modules.first(where: { $0.home == entry.relativePath && moduleHomes.contains(entry.relativePath) }) {
            if fragment.hasPrefix("node:") { RoadmapFocus.pending[entry.relativePath] = String(fragment.dropFirst(5)); roadmapRevision &+= 1 }
            showModuleHome(module.id); return
        }
        guard !entry.isDirectory, entry.relativePath != currentPagePath || skipConfirmation else { return }
        openID = UUID()
        if skipConfirmation { openAfterSnapshot(entry,fragment:fragment,skipConfirmation:true,fromDisk:fromDisk,inPlace:inPlace) }
        else { withEditorSnapshot { self.openAfterSnapshot(entry,fragment:fragment,skipConfirmation:false,fromDisk:fromDisk,inPlace:inPlace) } }
    }
    private func openAfterSnapshot(_ entry: VaultEntry, fragment: String, skipConfirmation: Bool, fromDisk: Bool, inPlace: Bool = false) {
        guard skipConfirmation || leavePage() else { return }
        // A page shown beside the open one moves into the main editor.
        if entry.relativePath == splitPath { guard closeSplit() else { return } }
        showingTrash = false; showingMarket = false
        // A page already in a tab is shown there, and a blank new page hands
        // its tab to the page opened from it; anything else gets a new tab.
        let tab = tabs.first(where: { $0.path == entry.relativePath })?.id ?? (isDraft && draftFile == nil || inPlace ? activeTabID : nil)
        let needsText = entry.ext == "md" || Self.textExtensions.contains(entry.ext)
        let request = UUID(); openID = request
        let root = index?.root
        if CloudFiles.isNotDownloaded(entry.url) { fetchThenOpen(entry,fragment:fragment,inPlace:inPlace,request:request); return }
        if !needsText { install(entry,content:"",fragment:fragment,tab:tab); return }
        guard entry.size < 20_000_000 else { error = localized("文件较大，无法作为文本打开。"); return }
        if !fromDisk, let tab, tabs.contains(where: { $0.id == tab && $0.path == entry.relativePath }), let kept = tabMemory[tab]?.text {
            install(entry,content:kept,fragment:fragment,tab:tab)
            verifyKeptText(entry,tab:tab,text:kept)
            return
        }
        loading = true; statusValue = .opening(entry.name)
        // Cloud storage can take time to download a note. Never block the window.
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                // The stamp is taken first, so a change made during the read
                // still differs from it when the tab is next checked.
                if let root { try? PageMerge.resolveConflicts(at:entry.url,base:PageBases.standard.read(root:root,path:entry.relativePath),allowedRoot:root) }
                let stamp = FileStamp(of:entry.url)
                let content = try VaultFileIO.readMarkdownSynced(at:entry.url,allowedRoot:root)
                DispatchQueue.main.async {
                    guard self.openID == request else { return }
                    self.install(entry,content:content,fragment:fragment,tab:tab)
                    self.keepFrontText(content,stamp:stamp)
                }
            } catch { DispatchQueue.main.async { guard self.openID == request else { return }; self.loading = false; self.error = self.localizedError(error) } }
        }
    }
    /// The file is still in iCloud: the current page stays up and the status
    /// line says it is downloading. Being offline only means trying again.
    private func fetchThenOpen(_ entry: VaultEntry, fragment: String, inPlace: Bool, request: UUID) {
        statusValue = .downloading(entry.name)
        DispatchQueue.global(qos:.userInitiated).async {
            let arrived = (try? CloudFiles.coordinatedRead(entry.url,timeout:120) { _ in !CloudFiles.isNotDownloaded(entry.url) }) ?? false
            DispatchQueue.main.async {
                guard self.openID == request else { return }
                if arrived { self.openAfterSnapshot(entry,fragment:fragment,skipConfirmation:true,fromDisk:true,inPlace:inPlace); return }
                DispatchQueue.main.asyncAfter(deadline:.now() + 5) {
                    if self.openID == request { self.fetchThenOpen(entry,fragment:fragment,inPlace:inPlace,request:request) }
                }
            }
        }
    }
    private func install(_ entry: VaultEntry, content: String, fragment: String, tab: UUID?) {
        showInTab(tab,path:entry.relativePath)
        followModule(to:entry.relativePath)
        selected = entry; text = Self.body(content,entry); originalText = content; typedTitle = nil; clearDraftState(); anchor = fragment
        if entry.ext == "md" { rememberBase(content,of:entry) }
        pdfPage = fragment.hasPrefix("page=") ? (Int(fragment.dropFirst(5)) ?? 1) : (activeTabID.flatMap { tabMemory[$0]?.pdfPage } ?? 1)
        pdfPageCount = 0; insertion = nil; loading = false; status = entry.relativePath; editorDocumentID = UUID()
        // A heading just dropped is saved like any other edit.
        if dirty { scheduleAutosave() }
    }
    /// Recorded for later merges, only for the real pages location (tests use their own).
    private func rememberBase(_ text: String, of entry: VaultEntry) {
        guard pagesRootOverride == nil, let root = index?.root else { return }
        let path = entry.relativePath
        DispatchQueue.global(qos:.utility).async { PageBases.standard.store(text,root:root,path:path) }
    }
    private func keepFrontText(_ text: String, stamp: FileStamp?) {
        guard let tab = activeTabID else { return }
        tabMemory[tab,default:TabMemory()].text = text; tabMemory[tab]?.stamp = stamp
    }
    /// Checks a tab shown from kept text against the file. If it changed while
    /// the tab was in the back, the page shows the file's text instead, unless
    /// it was already edited here; saving those edits then reports the conflict.
    private func verifyKeptText(_ entry: VaultEntry, tab: UUID, text kept: String) {
        let stamp = tabMemory[tab]?.stamp, documentID = editorDocumentID, root = index?.root
        DispatchQueue.global(qos:.utility).async {
            let current = FileStamp(of:entry.url)
            if let stamp, current == stamp { return }
            guard let disk = try? VaultFileIO.readMarkdownSynced(at:entry.url,allowedRoot:root,timeout:30) else { return }
            DispatchQueue.main.async {
                guard self.tabMemory[tab]?.text?.sameBytes(kept) == true else { return }
                self.tabMemory[tab]?.text = disk; self.tabMemory[tab]?.stamp = current
                guard !disk.sameBytes(kept), self.editorDocumentID == documentID, self.activeTabID == tab,
                      self.selected?.relativePath == entry.relativePath, !self.dirty else { return }
                self.originalText = disk; self.text = Self.body(disk,entry); self.status = entry.relativePath; self.editorDocumentID = UUID()
                if self.dirty { self.scheduleAutosave() }
            }
        }
    }
    private func rememberView(_ view: EditorViewState) {
        guard !isDraft, let tab = activeTabID, tabMemory[tab]?.view != view else { return }
        tabMemory[tab,default:TabMemory()].view = view; saveTabViews()
    }
    func goHome() {
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage() else { return }
            self.clearOpenDocument(); self.showingTrash = false; self.showingMarket = false; self.statusValue = .ready
            self.activeModuleID = nil; self.query = ""
        }
    }
    // Tabs are remembered per pages folder, so a relaunch reopens them.
    private var tabsKey: String { "openTabs:" + (index?.root.path ?? "") }
    private var activeTabKey: String { "activeTab:" + (index?.root.path ?? "") }
    // Each tab's last selection and scroll place, so a relaunch returns to them.
    private var tabViewsKey: String { "tabViews:" + (index?.root.path ?? "") }
    private func saveTabs() {
        guard index != nil else { return }
        preferences.set(tabs.compactMap(\.path),forKey:tabsKey)
        preferences.set(tabs.first(where: { $0.id == activeTabID })?.path,forKey:activeTabKey)
        saveTabViews()
    }
    private func saveTabViews() {
        guard index != nil else { return }
        var views: [String:[Double]] = [:]
        for tab in tabs { if let path = tab.path, let view = tabMemory[tab.id]?.view { views[path] = [Double(view.anchor),Double(view.head),Double(view.scrollPosition),view.scrollOffset] } }
        if views.isEmpty { preferences.removeObject(forKey:tabViewsKey) } else { preferences.set(views,forKey:tabViewsKey) }
    }
    private func restoreTabs(openActive: Bool) {
        guard let index else { return }
        let files = Set(index.files.map(\.relativePath)), active = preferences.string(forKey:activeTabKey)
        let views = preferences.dictionary(forKey:tabViewsKey) as? [String:[Double]] ?? [:]
        var seen = Set<String>()
        let homes = moduleHomes
        tabs = (preferences.stringArray(forKey:tabsKey) ?? []).filter { files.contains($0) && !homes.contains($0) && seen.insert($0).inserted }.map { PageTab(path:$0) }
        for tab in tabs {
            guard let path = tab.path, let view = views[path], view.count == 4, view.allSatisfy({ $0.isFinite && abs($0) < 1e12 }) else { continue }
            tabMemory[tab.id] = TabMemory(view:EditorViewState(anchor:max(0,Int(view[0])),head:max(0,Int(view[1])),scrollPosition:max(0,Int(view[2])),scrollOffset:view[3]))
        }
        saveTabViews()
        if openActive, let tab = tabs.first(where: { $0.path == active }) ?? tabs.last { selectTab(tab.id) }
    }
    private func showInTab(_ id: UUID?, path: String?) {
        guard let id, let i = tabs.firstIndex(where: { $0.id == id }) else { let tab = PageTab(path:path); tabs.append(tab); activeTabID = tab.id; return }
        // A tab that now shows another page forgets the old page's text and place.
        if tabs[i].path != path { tabs[i].path = path; if path != nil { tabMemory[id] = nil } }
        if activeTabID != id { activeTabID = id }
    }
    private func remapTabs(from old: String, to new: String) {
        let move = { (path: String) in path == old || path.hasPrefix(old + "/") ? new + path.dropFirst(old.count) : path }
        if old != new { backHistory = backHistory.map(move); forwardHistory = forwardHistory.map(move); lastVisited = lastVisited.map(move) }
        if let path = splitPath, path == old || path.hasPrefix(old + "/") { splitPath = new + path.dropFirst(old.count) }
        guard old != new, tabs.contains(where: { $0.path == old || $0.path?.hasPrefix(old + "/") == true }) else { return }
        tabs = tabs.map { tab in
            var tab = tab
            if let path = tab.path, path == old || path.hasPrefix(old + "/") { tab.path = new + path.dropFirst(old.count) }
            return tab
        }
    }
    func tabTitle(_ tab: PageTab) -> String {
        if tab.id == activeTabID, isDraft {
            let title = draftTitle.trimmingCharacters(in:.whitespacesAndNewlines)
            return title.isEmpty ? "New Page" : title
        }
        guard let path = tab.path else { return "New Page" }
        let name = (path as NSString).lastPathComponent
        return name.lowercased().hasSuffix(".md") || name.hasSuffix("." + ComponentStore.fileExtension) ? (name as NSString).deletingPathExtension : name
    }
    func selectTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }), id != activeTabID || selected == nil else { return }
        guard let path = tab.path else { newPageFromEditor(inTab:id); return }
        guard let entry = index?.files.first(where: { $0.relativePath == path }) else { closeTab(id); return }
        open(entry)
    }
    private func selectTab(near i: Int) {
        guard !tabs.isEmpty else { return }
        selectTab(tabs[min(i,tabs.count-1)].id)
    }
    /// Closing the front tab saves it first, then shows the tab to its right, or else its left.
    func closeTab(_ id: UUID) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        guard id == activeTabID, selected != nil else { tabs.remove(at:i); return }
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage(), let i = self.tabs.firstIndex(where: { $0.id == id }) else { return }
            self.tabs.remove(at:i); self.activeTabID = nil
            self.clearOpenDocument(); self.statusValue = .ready
            self.selectTab(near:i)
        }
    }
    /// Closes background tabs not shown for `idleTabLimit`. The front tab and
    /// the page open in split view stay.
    func closeIdleTabs(now: Date = Date()) {
        tabUsedAt = tabUsedAt.filter { id,_ in tabs.contains { $0.id == id } }
        var idle = Set<UUID>()
        for tab in tabs where tab.id != activeTabID && (tab.path == nil || tab.path != splitPath) {
            guard let used = tabUsedAt[tab.id] else { tabUsedAt[tab.id] = now; continue }
            if now.timeIntervalSince(used) >= Self.idleTabLimit { idle.insert(tab.id) }
        }
        if !idle.isEmpty { tabs.removeAll { idle.contains($0.id) } }
    }
    /// Command-W closes the front tab, and the window once no page is open.
    func closeCurrentTab() {
        if splitFocused, splitEntry != nil, selected != nil { closeSplit(); return }
        if let activeTabID, selected != nil { closeTab(activeTabID) }
        else { services.closeFrontWindow() }
    }
    @discardableResult func save(automatically: Bool = false) -> Bool {
        cancelAutosave()
        if isDraft { return saveDraft(automatically:automatically) }
        guard let selected, selected.ext == "md", dirty, !isReadOnly(selected.relativePath) else { return true }
        do {
            let outcome = try VaultFileIO.saveMerging(text,at:selected.url,base:originalText,allowedRoot:index?.root)
            // Another device changed the page: the editor shows the merged text.
            if case .merged(let merged) = outcome { text = Self.body(merged,selected); refreshPending = true }
            attachmentsChanged(from:originalText,to:text,page:selected.relativePath)
            originalText = text; searchSaved(selected.id,text); keepFrontText(text,stamp:nil); statusValue = .saved(Date()); lastAutosaveError = nil
            rememberBase(text,of:selected)
            return true
        } catch { reportSaveFailure(error,automatically:automatically); return false }
    }
    func reload() {
        guard persistedPage != nil else { return }
        withEditorSnapshot { self.reloadAfterSnapshot() }
    }
    private func reloadAfterSnapshot() {
        guard let selected = persistedPage else { return }
        cancelAutosave()
        guard dirty else { open(selected,skipConfirmation:true,fromDisk:true); return }
        services.confirm(title:localized("放弃本地修改并重新载入？"),detail:localized("未保存的修改将丢失，重新读取磁盘中的最新文件。"),action:localized("重新载入"),cancel:localized("取消")) { reload in
            if reload { self.open(selected,skipConfirmation:true,fromDisk:true) } else { self.scheduleAutosave() }
        }
    }
    private func recordVisit(_ path: String) {
        guard path != lastVisited else { return }
        defer { lastVisited = path }
        guard let previous = lastVisited else { return }
        if let step = historyStep, step.path == path {
            historyStep = nil
            if step.back { if backHistory.last == path { backHistory.removeLast() }; forwardHistory.append(previous) }
            else { if forwardHistory.last == path { forwardHistory.removeLast() }; backHistory.append(previous) }
            return
        }
        historyStep = nil
        if backHistory.last != previous { backHistory.append(previous) }
        if backHistory.count > 200 { backHistory.removeFirst(backHistory.count - 200) }
        forwardHistory.removeAll()
    }
    func goBack() { stepHistory(back:true) }
    func goForward() { stepHistory(back:false) }
    /// Opens the nearest page in that direction that still exists, in the current tab or its own.
    private func stepHistory(back: Bool) {
        guard let index else { return }
        var stack = back ? backHistory : forwardHistory
        while let path = stack.last, path == currentPagePath || !index.files.contains(where: { $0.relativePath == path }) { stack.removeLast() }
        if back { backHistory = stack } else { forwardHistory = stack }
        guard let path = stack.last, let entry = index.files.first(where: { $0.relativePath == path }) else { return }
        historyStep = (path,back)
        open(entry,inPlace:true)
    }
    func navigate(_ raw: String) {
        if raw.hasPrefix("#") { anchor = String(raw.dropFirst()); return }
        guard let index, let url = index.resolve(raw, from:selected?.relativePath ?? ""), let entry = index.files.first(where: { $0.url.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() }) else { error = localized("找不到链接的文件：%@\n请检查文件路径；同名文件请使用完整路径。",raw); return }
        let fragment = raw.components(separatedBy:"#").dropFirst().joined(separator:"#")
        // A link opens in the current tab, unless its page already has one.
        open(entry,fragment:fragment.removingPercentEncoding ?? fragment,inPlace:true)
        if currentPagePath == entry.relativePath {
            anchor = fragment.removingPercentEncoding ?? fragment
            if fragment.hasPrefix("page="), let n = Int(fragment.dropFirst(5).prefix(while: {$0.isNumber})) { pdfPage = max(1,n) }
        }
    }
    /// ⌘F finds in the open page, ⌥⌘F also replaces; the editor in front (main or split) opens its find bar.
    func findInPage(replace: Bool) {
        NotificationCenter.default.post(name:Notification.Name("acdianFindInPage"),object:nil,userInfo:["replace":replace,"split":splitFocused && splitEntry != nil])
    }
    /// Answers the editor's requests that need the app: the pages a [[ link can
    /// name, and the title of a web page pasted as a link. The reply is a script
    /// for the editor; returns false for any other message.
    func answerEditorRequest(_ value: [String:Any], reply: @escaping (String) -> Void) -> Bool {
        guard let type = value["type"] as? String, ["listPages","fetchTitle"].contains(type), let id = value["request"] as? Int else { return false }
        func send(_ result: Any) {
            guard let data = try? JSONSerialization.data(withJSONObject:["id":id,"result":result]), let json = String(data:data,encoding:.utf8) else { return }
            reply("window.acdianReply&&window.acdianReply(\(json));")
        }
        if type == "listPages" { send(index?.files.filter { $0.ext == "md" }.map { String($0.relativePath.dropLast(3)) } ?? []); return true }
        let raw = value["url"] as? String ?? ""
        Task { @MainActor in send(await Self.webTitle(raw) ?? NSNull()) }
        return true
    }
    /// A web page's title, from og:title or <title>, for showing a pasted link by name.
    nonisolated static func webTitle(_ raw: String) async -> String? {
        guard let url = URL(string:raw), ["http","https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        var request = URLRequest(url:url,timeoutInterval:6)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",forHTTPHeaderField:"User-Agent")
        guard let (data,response) = try? await URLSession.shared.data(for:request), let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              (http.mimeType ?? "text/html").contains("html") else { return nil }
        let head = Data(data.prefix(400_000))
        let ascii = String(decoding:head,as:UTF8.self).lowercased()
        let gbk = ascii.contains("charset=gb") || (http.textEncodingName?.lowercased().hasPrefix("gb") ?? false)
        let html = gbk ? String(data:head,encoding:String.Encoding(rawValue:CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))) ?? "" : String(decoding:head,as:UTF8.self)
        func first(_ pattern: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive,.dotMatchesLineSeparators]),
                  let match = regex.firstMatch(in:html,range:NSRange(html.startIndex...,in:html)), let range = Range(match.range(at:1),in:html) else { return nil }
            return String(html[range])
        }
        guard var title = first(#"<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']"#) ?? first(#"<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:title["']"#) ?? first(#"<title[^>]*>(.*?)</title>"#) else { return nil }
        for (entity,text) in [("&amp;","&"),("&lt;","<"),("&gt;",">"),("&quot;","\""),("&#39;","'"),("&#x27;","'"),("&nbsp;"," ")] { title = title.replacingOccurrences(of:entity,with:text) }
        title = title.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        return title.isEmpty ? nil : String(title.prefix(200))
    }
    func external(_ raw: String) {
        guard let url = URL(string:raw), ["https","http","mailto"].contains(url.scheme?.lowercased() ?? "") else { return }
        services.open(url)
    }
    func newPageFromEditor(inTab reused: UUID? = nil, completion: (() -> Void)? = nil) {
        guard ensurePageStorage() else { return }
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage(), let root = self.index?.root else { return }
            let tab = reused ?? (self.isDraft && self.draftFile == nil ? self.activeTabID : nil)
            self.clearDraftState()
            self.draftFolder = self.activeModule.map { $0.kind == .pages && !$0.readOnly } == true ? self.activeModule!.folder : ""
            let path = ".acdian-draft-\(UUID().uuidString).md"
            self.openID = UUID(); self.loadID = UUID()
            self.selected = VaultEntry(relativePath:path,url:root.appendingPathComponent(path),name:"New Page",isDirectory:false,children:nil,modified:nil,size:0)
            self.editorSelection = nil; self.pendingEditorSelection = nil
            self.isDraft = true; self.draftTitle = ""; self.text = ""; self.originalText = ""
            self.showingTrash = false; self.showingMarket = false
            self.anchor = ""; self.insertion = nil; self.pdfPage = 1; self.pdfPageCount = 0; self.loading = false
            self.editorDocumentID = UUID(); self.statusValue = .ready
            self.showInTab(tab,path:nil)
            completion?()
        }
    }
    /// The sidebar entry for a file just created at the top of the pages folder.
    private static func createdEntry(_ filename: String, at url: URL, root: URL) -> VaultEntry {
        let stamp = FileStamp(of:url)
        return VaultEntry(relativePath:filename,url:root.appendingPathComponent(filename),name:(filename as NSString).lastPathComponent,isDirectory:false,children:nil,modified:stamp?.modified ?? Date(),size:stamp?.size ?? 0)
    }
    private func clearDraftState() {
        cancelAutosave(); isDraft = false; draftTitle = ""; draftFile = nil; savedDraftContent = nil
        editorSelection = nil; pendingEditorSelection = nil; lastAutosaveError = nil
    }
    private static func editorUTF16Count(_ text: String) -> Int {
        // A CRLF pair is one newline in the editor; a lone CR is one too.
        var pairs = 0, previous: UInt8 = 0
        for byte in text.utf8 { if byte == 10 && previous == 13 { pairs += 1 }; previous = byte }
        return text.utf16.count - pairs
    }
    private static func draftFilenameBase(_ title: String) -> String {
        let reserved = CharacterSet(charactersIn:"/\\:?*\"<>|").union(.controlCharacters)
        var base = title.components(separatedBy:reserved).joined(separator:" ").split(whereSeparator: { $0.isWhitespace }).joined(separator:" ")
        base = base.trimmingCharacters(in:CharacterSet(charactersIn:". "))
        if base.lowercased().hasSuffix(".md") { base = String(base.dropLast(3)).trimmingCharacters(in:CharacterSet(charactersIn:". ")) }
        while base.utf8.count > 220 { base.removeLast() }
        return base.isEmpty ? "New Page" : base
    }
    private var draftContent: String {
        let title = draftTitle.components(separatedBy:.controlCharacters).joined(separator:" ").trimmingCharacters(in:.whitespacesAndNewlines)
        return "# \(title.isEmpty ? "New Page" : title)\n\n" + text
    }
    private func saveDraft(automatically: Bool) -> Bool {
        guard let root = index?.root, selected?.ext == "md" else { return false }
        let content = draftContent
        do {
            let file: VaultEntry
            if let existing = draftFile {
                if content != savedDraftContent {
                    try VaultFileIO.saveMarkdown(content,at:existing.url,expectedContent:savedDraftContent,allowedRoot:root)
                }
                file = existing
            } else {
                let cleanTitle = draftTitle.components(separatedBy:.controlCharacters).joined(separator:" ").trimmingCharacters(in:.whitespacesAndNewlines)
                let base = Self.draftFilenameBase(cleanTitle), fm = FileManager.default
                // A page started inside a module is saved in its folder, if it still exists.
                var isFolder: ObjCBool = false
                let folder = !draftFolder.isEmpty && fm.fileExists(atPath:root.appendingPathComponent(draftFolder).path,isDirectory:&isFolder) && isFolder.boolValue ? draftFolder + "/" : ""
                var number = 1
                while true {
                    let filename = folder + base + (number == 1 ? "" : " \(number)") + ".md"
                    let url = root.appendingPathComponent(filename)
                    if fm.fileExists(atPath:url.path) || (try? fm.destinationOfSymbolicLink(atPath:url.path)) != nil { number += 1; continue }
                    do { try VaultFileIO.saveMarkdown(content,at:url,expectedContent:nil,allowedRoot:root) }
                    catch VaultCoreError.conflict { number += 1; continue }
                    catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError { number += 1; continue }
                    // Only the backing file changes. The current editor keeps
                    // its body, title, selection, history and bridge identity.
                    file = Self.createdEntry(filename,at:url,root:root)
                    if let index, index.root == root { self.index = index.addingFile(file) }
                    break
                }
            }
            attachmentsChanged(from:savedDraftContent ?? "",to:content,page:file.relativePath)
            draftFile = file; savedDraftContent = content; originalText = text
            if let i = tabs.firstIndex(where: { $0.id == activeTabID }), tabs[i].path != file.relativePath { tabs[i].path = file.relativePath }
            searchSaved(file.id,content); keepFrontText(content,stamp:nil); statusValue = .saved(Date()); lastAutosaveError = nil
            return true
        } catch { reportSaveFailure(error,automatically:automatically); return false }
    }
    @discardableResult func newNote(_ name: String) -> Bool {
        guard let root = index?.root, saveBeforeLeaving() else { return false }
        let clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains("/"), !clean.contains(":"), !clean.hasPrefix(".") else { error = localized("请输入有效的页面名称，不包含 / 或 :。"); return false }
        let filename = clean.lowercased().hasSuffix(".md") ? clean : clean + ".md"
        let url = root.appendingPathComponent(filename)
        do {
            let content = "# \(String(filename.dropLast(3)))\n\n"
            try VaultFileIO.saveMarkdown(content,at:url,expectedContent:nil,allowedRoot:root)
            let file = Self.createdEntry(filename,at:url,root:root)
            index = index?.addingTopLevelFile(file); searchSaved(file.id,content)
            open(file,skipConfirmation:true)
            return true
        } catch { self.error = self.localizedError(error); return false }
    }
    func newNoteFromEditor(_ name: String, completion: @escaping (Bool) -> Void) {
        withEditorSnapshot({ completion(self.newNote(name)) }, onFailure:{ completion(false) })
    }
    /// Lets the user pick files to copy into the attachments folder and links
    /// them at the caret. The image picker of the slash command offers only images.
    func importAttachment(imagesOnly: Bool = false) {
        guard index != nil, selected?.ext == "md", !selectedIsReadOnly else { return }
        services.pickFiles(message:localized("附件会复制到页面的 Attachments 文件夹，并插入链接。"),imagesOnly:imagesOnly) { self.insertAttachments($0) }
    }
    /// Whether files and pictures can be pasted or dropped into the open page now.
    var acceptsAttachments: Bool { index != nil && selected?.ext == "md" && !loading }
    /// Copies files into the attachments folder and links each one at the caret.
    @discardableResult func insertAttachments(_ urls: [URL]) -> Bool {
        guard acceptsAttachments, !urls.isEmpty else { return false }
        do { insertLinks(try urls.map { source in Self.link(try storeAttachment(named:source.lastPathComponent) { try FileManager.default.copyItem(at:source,to:$0) },showingAt:CGImageSourceCreateWithURL(source as CFURL,nil).flatMap(Self.screenWidth)) }); return true }
        catch { self.error = self.localizedError(error); return false }
    }
    /// Saves a pasted or dropped picture into the attachments folder and embeds it at the caret.
    @discardableResult func insertImage(_ data: Data,ext: String) -> Bool {
        guard acceptsAttachments else { return false }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"en_US_POSIX"); formatter.dateFormat = "yyyyMMddHHmmss"
        do { insertLinks([Self.link(try storeAttachment(named:"Pasted image \(formatter.string(from:Date())).\(ext)") { try data.write(to:$0,options:.withoutOverwriting) },showingAt:CGImageSourceCreateWithData(data as CFData,nil).flatMap(Self.screenWidth))]); return true }
        catch { self.error = self.localizedError(error); return false }
    }
    /// Puts a picture from the page on the clipboard, as the file and as an image.
    #if os(macOS)
    func copyImage(_ target: String,from page: String,to pasteboard: NSPasteboard = .general) {
        guard let url = index?.resolve(target,from:page) else { return }
        pasteboard.clearContents()
        var items: [NSPasteboardWriting] = [url as NSURL]
        if let image = NSImage(contentsOf:url) { items.append(image) }
        pasteboard.writeObjects(items)
    }
    #else
    func copyImage(_ target: String,from page: String) {
        guard let url = index?.resolve(target,from:page), let data = try? Data(contentsOf:url), let image = UIImage(data:data) else { return }
        UIPasteboard.general.image = image
    }
    #endif
    func revealImage(_ target: String,from page: String) {
        guard let url = index?.resolve(target,from:page) else { return }
        services.reveal(url)
    }
    /// A screenshot from a Retina screen holds twice the pixels it showed, so it
    /// is embedded at the width it had on screen rather than twice as large.
    private static func screenWidth(_ source: CGImageSource) -> Int? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any], let pixels = properties[kCGImagePropertyPixelWidth] as? Int,
              let dpi = properties[kCGImagePropertyDPIWidth] as? Double, (143...145).contains(dpi) else { return nil }
        return pixels / 2
    }
    private static func link(_ link: String,showingAt width: Int?) -> String {
        guard let width, link.hasPrefix("![["), link.hasSuffix("]]") else { return link }
        return link.dropLast(2) + "|\(width)]]"
    }
    /// Puts the links at the caret, one per line, each on a line of its own.
    private func insertLinks(_ links: [String]) { insertion = EditorInsertion(text:links.joined(separator:"\n"),block:true) }
    /// Inserts text at the caret of the open page, or over its selection.
    func insertText(_ text: String) { insertion = EditorInsertion(text:text) }
    /// Writes one file into the attachments folder, under its own name or the
    /// name with a number added when that is taken, and returns its link:
    /// an embed for images and PDFs, a plain link for other files.
    func storeAttachment(named name: String,write: (URL) throws -> Void) throws -> String {
        guard let root = index?.root else { throw URLError(.cancelled) }
        let folder = attachmentsFolder
        let directory = root.appendingPathComponent(folder).resolvingSymlinksInPath()
        guard directory.path.hasPrefix(root.resolvingSymlinksInPath().path + "/") else { throw NSError(domain:"acdian",code:2,userInfo:[NSLocalizedDescriptionKey:"附件目录指向页面存储范围以外，无法导入。"]) }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let (base,ext) = Self.attachmentName(name)
        var dest = directory.appendingPathComponent(ext.isEmpty ? base : base + "." + ext), n = 2
        while FileManager.default.fileExists(atPath:dest.path) { dest = directory.appendingPathComponent("\(base)-\(n)" + (ext.isEmpty ? "" : "." + ext)); n += 1 }
        try FileCoordination.writing(dest) { try write(dest) }
        // The new file joins the sidebar and link lookup without rescanning the vault.
        if var updated = index {
            if Self.entry(folder,in:updated.entries) == nil { updated = updated.addingFolder(folder) }
            index = updated.addingFile(Self.createdEntry(folder + "/" + dest.lastPathComponent,at:dest,root:root))
        }
        let embed = Self.images.contains(ext.lowercased()) || ext.lowercased() == "pdf"
        return "\(embed ? "!" : "")[[\(folder)/\(dest.lastPathComponent)]]"
    }
    /// A file name that a [[link]] can hold: characters that end or split
    /// the link, or point into the file, become dashes.
    static func attachmentName(_ name: String) -> (base: String,ext: String) {
        let clean = String(name.map { "[]|#^/:\\".contains($0) || $0.isNewline ? "-" : $0 }).trimmingCharacters(in:.whitespaces)
        let url = URL(fileURLWithPath:clean.hasPrefix(".") || clean.isEmpty ? "attachment" + clean : clean)
        return (url.deletingPathExtension().lastPathComponent,url.pathExtension)
    }

    // MARK: Modules
    private var activeModuleKey: String { "activeModule:" + (index?.root.path ?? "") }
    var activeModule: PageModule? { activeModuleID.flatMap { id in modules.first { $0.id == id } } }
    func isReadOnly(_ relativePath: String) -> Bool { modules.contains { $0.readOnly && ($0.contains(relativePath) || $0.folder == relativePath) } }
    var selectedIsReadOnly: Bool { !isDraft && selected.map { isReadOnly($0.relativePath) } == true }
    /// Modules whose folder is in the vault; a deleted folder's tile comes back if it is restored.
    var presentModules: [PageModule] {
        guard let index else { return [] }
        return modules.filter { module in Self.entry(module.folder,in:index.entries)?.isDirectory == true }
    }
    var attachmentsFolder: String { modules.first { $0.kind == .attachments }?.folder ?? "Attachments" }
    private var hiddenFolders: [String] { modules.filter(\.hidden).map(\.folder) }
    /// The rows at the top of the sidebar: the active module's contents, or
    /// everything except hidden modules.
    var sidebarEntries: [VaultEntry] {
        guard let index else { return [] }
        if let module = activeModule { return Self.entry(module.folder,in:index.entries)?.children ?? [] }
        let hidden = Set(hiddenFolders)
        return index.entries.filter { !hidden.contains($0.relativePath) }
    }
    func module(containing path: String) -> PageModule? {
        modules.filter { $0.contains(path) }.max { $0.folder.count < $1.folder.count }
    }
    /// The module list as last read, for merging with another device's changes.
    private var moduleBase: [PageModule] = []
    private func loadModules() {
        guard let root = index?.root else { return }
        modules = ModuleStore.load(root:root); moduleBase = modules
        let stored = preferences.string(forKey:activeModuleKey)
        activeModuleID = modules.contains { $0.id == stored } ? stored : nil
    }
    private func saveModules() {
        guard let root = index?.root else { return }
        do { try ModuleStore.save(modules,root:root,base:moduleBase); moduleBase = modules } catch { self.error = localizedError(error) }
    }
    var moduleHomes: Set<String> { Set(modules.compactMap { $0.home }.filter { $0.hasSuffix("." + ComponentStore.fileExtension) }) }
    func enterModule(_ id: String?) {
        if let id, let module = modules.first(where: { $0.id == id }), module.home.map(moduleHomes.contains) == true, selected != nil || showingTrash || showingMarket {
            showModuleHome(id); return
        }
        guard activeModuleID != id else { return }
        activeModuleID = id; query = ""
    }
    func toggleModule(_ id: String) {
        let showingHome = selected == nil && !showingTrash && !showingMarket
        if activeModuleID == id, showingHome || modules.first(where: { $0.id == id })?.home.map(moduleHomes.contains) != true { enterModule(nil) }
        else { enterModule(id) }
    }
    func showModuleHome(_ id: String) {
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage() else { return }
            self.clearOpenDocument(); self.showingTrash = false; self.showingMarket = false; self.statusValue = .ready
            self.activeModuleID = id; self.query = ""
        }
    }
    /// A page opened from outside the active module brings its own module into the sidebar.
    private func followModule(to path: String) {
        guard let active = activeModule, !active.contains(path) else { return }
        activeModuleID = module(containing:path)?.id
    }
    /// Creates a module over a new top-level folder, or adopts an existing
    /// folder of that name, and opens it.
    @discardableResult func createModule(name typed: String, icon: String, color: String) -> Bool {
        guard ensurePageStorage(), let root = index?.root else { return false }
        let name = typed.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), !name.hasPrefix("."), name.utf8.count <= 200 else {
            error = localized("请输入有效的名称，不包含 / 或 :。"); return false
        }
        var folder = name
        if let existing = modules.first(where: { $0.folder.compare(name,options:.caseInsensitive) == .orderedSame }) {
            if presentModules.contains(existing) { error = localized("已经有名为“%@”的项目，请换一个名称。",name); return false }
            modules.removeAll { $0 == existing }
        }
        var isDirectory: ObjCBool = false
        if !(FileManager.default.fileExists(atPath:root.appendingPathComponent(name).path,isDirectory:&isDirectory) && isDirectory.boolValue) {
            do {
                folder = try PageOrganizer(root:root).createFolder(name,in:"",after:presentModules.last?.folder)
                index = index?.addingFolder(folder)
            } catch { self.error = localizedError(error); return false }
        }
        modules.append(PageModule(name:name,folder:folder,icon:icon,color:color,kind:ModuleStore.suggested(for:folder).kind))
        saveModules(); enterModule(folder)
        return true
    }
    func updateModule(_ id: String, name: String, icon: String, color: String) {
        guard let i = modules.firstIndex(where: { $0.id == id }) else { return }
        let clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
        if !clean.isEmpty { modules[i].name = clean }
        modules[i].icon = icon; modules[i].color = color
        saveModules()
    }
    func setModuleHidden(_ id: String, _ hidden: Bool) {
        guard let i = modules.firstIndex(where: { $0.id == id }) else { return }
        modules[i].hidden = hidden
        if hidden, activeModuleID == id { activeModuleID = nil }
        saveModules()
    }
    /// Takes a module off the launcher. Its folder and pages stay where they are.
    func removeModule(_ id: String) {
        modules.removeAll { $0.id == id }
        if activeModuleID == id { activeModuleID = nil }
        saveModules()
    }
    func confirmDeleteModule(_ id: String) {
        guard let module = modules.first(where: { $0.id == id }), module.kind == .pages, let index else { return }
        let count = index.files.filter { $0.relativePath.hasPrefix(module.folder + "/") }.count
        services.confirm(title:localized("删除模块“%@”？",module.name),detail:localized("文件夹和其中的 %@ 个文件会移到垃圾桶，15 天内可恢复；恢复后模块会回来。",language.number(count)),action:localized("删除"),cancel:localized("取消")) { [weak self] yes in
            if yes { self?.deleteModule(id) }
        }
    }
    func deleteModule(_ id: String, completion: ((Bool) -> Void)? = nil) {
        guard let module = modules.first(where: { $0.id == id }), module.kind == .pages, let index, let entry = Self.entry(module.folder,in:index.entries) else { completion?(false); return }
        delete(entry) { [weak self] done in
            if done, self?.activeModuleID == id { self?.activeModuleID = nil }
            completion?(done)
        }
    }
    func moveModule(_ id: String, before target: String) {
        guard id != target, let from = modules.firstIndex(where: { $0.id == id }) else { return }
        let module = modules.remove(at:from)
        modules.insert(module,at:modules.firstIndex(where: { $0.id == target }) ?? modules.endIndex)
        saveModules()
    }
    func moveModule(_ id: String, after target: String) {
        guard id != target, let from = modules.firstIndex(where: { $0.id == id }) else { return }
        let module = modules.remove(at:from)
        modules.insert(module,at:modules.firstIndex(where: { $0.id == target }).map { $0 + 1 } ?? modules.endIndex)
        saveModules()
    }
    private func moduleFolderMoved(from old: String, to new: String) {
        guard old != new, modules.contains(where: { $0.folder == old || $0.folder.hasPrefix(old + "/") }) else { return }
        let wasActive = activeModuleID
        for i in modules.indices where modules[i].folder == old || modules[i].folder.hasPrefix(old + "/") {
            if modules[i].folder == old && modules[i].name == (old as NSString).lastPathComponent { modules[i].name = (new as NSString).lastPathComponent }
            modules[i].folder = new + modules[i].folder.dropFirst(old.count)
        }
        if let wasActive, wasActive == old || wasActive.hasPrefix(old + "/") { activeModuleID = new + wasActive.dropFirst(old.count) }
        saveModules()
    }
    /// Creates a folder at the top of `folder` ("" is the vault root) and starts naming it.
    @discardableResult func newFolder(in folder: String) -> String? {
        guard let root = index?.root, !isReadOnly(folder) else { return nil }
        do {
            let path = try PageOrganizer(root:root).createFolder(localized("新建文件夹"),in:folder)
            if !folder.isEmpty { setFolderExpanded(folder,true) }
            if index?.root == root { index = index?.addingFolder(path) }
            query = ""; renamingPath = path
            return path
        } catch { self.error = localizedError(error); return nil }
    }
    /// Whether a sidebar folder shows its contents. Top rows start open, except attachment folders.
    func isExpanded(_ entry: VaultEntry, depth: Int) -> Bool {
        folderExpanded(entry.relativePath) ?? (depth == 0 && !["attachment","attachments","assets"].contains(entry.name.lowercased()))
    }
    /// Text of the pages read for search, for counting attachment links.
    var searchedPages: [(path: String, text: String)] { searchCache.map { ($0.key,$0.value) } }
    /// False while some page's text is not known, so "unused" cannot be decided.
    var allPagesSearched: Bool { (index?.files.filter { $0.ext == "md" && $0.size < 2_000_000 }.count ?? 0) <= searchCache.count }
    var searchedPageCount: Int { searchCache.count }

    enum FileKind: String, CaseIterable { case page, component, pdf, media }
    enum FileAge: Int, CaseIterable { case today = 1, week = 7, month = 30 }
    @Published var facetKinds: Set<FileKind> = []
    @Published var facetTags: Set<String> = []
    @Published var facetAge: FileAge?
    @Published var showingJump = false
    @Published var showingSearch = false
    var facetsActive: Bool { !facetKinds.isEmpty || !facetTags.isEmpty || facetAge != nil }
    func clearFacets() { facetKinds = []; facetTags = []; facetAge = nil }
    static func kind(of entry: VaultEntry) -> FileKind? {
        if entry.ext == "md" { return .page }
        if entry.ext == ComponentStore.fileExtension { return .component }
        if entry.ext == "pdf" { return .pdf }
        return MediaKinds.isMedia(entry.ext) ? .media : nil
    }
    static func titleTags(_ name: String) -> (tags: [String], title: String) {
        var tags: [String] = [], title = "", rest = Substring(name)
        while let open = rest.firstIndex(of:"【"), let close = rest[open...].firstIndex(of:"】") {
            let inner = rest[rest.index(after:open)..<close].trimmingCharacters(in:.whitespaces)
            if inner.isEmpty || inner.contains("【") { title += rest[...close]; rest = rest[rest.index(after:close)...]; continue }
            title += rest[..<open] + " "
            if !tags.contains(inner) { tags.append(inner) }
            rest = rest[rest.index(after:close)...]
        }
        title += rest
        let cleaned = title.split(separator:" ",omittingEmptySubsequences:true).joined(separator:" ")
        return (tags, cleaned)
    }
    static func tags(of entry: VaultEntry) -> [String] { entry.isDirectory ? [] : titleTags(editableName(entry)).tags }
    var scopedFiles: [VaultEntry] {
        guard let index else { return [] }
        let scope = activeModule.map { $0.folder + "/" }, hidden = hiddenFolders, covered = componentHiddenFolders, homes = moduleHomes
        return memo("scoped:\(scope ?? "")|\(hidden.joined(separator:"\n"))|\(covered.sorted().joined(separator:"\n"))|\(homes.sorted().joined(separator:"\n"))") {
            index.files.filter { file in
                if let scope, !file.relativePath.hasPrefix(scope) { return false }
                if scope == nil, hidden.contains(where: { file.relativePath.hasPrefix($0 + "/") }) { return false }
                if homes.contains(file.relativePath) { return false }
                return !covered.contains(where: { file.relativePath.hasPrefix($0 + "/") })
            }
        }
    }
    var scopedTags: [String] {
        let files = scopedFiles
        return memo("tags:\(activeModuleID ?? "")|\(files.count)") {
            var counts: [String:Int] = [:]
            for file in files { for tag in Self.tags(of:file) { counts[tag,default:0] += 1 } }
            return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        }
    }
    var filteredFiles: [VaultEntry] {
        let base = query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? scopedFiles : matches
        let now = Date()
        return base.filter { file in
            if !facetKinds.isEmpty { guard let kind = Self.kind(of:file), facetKinds.contains(kind) else { return false } }
            if !facetTags.isEmpty { guard Self.tags(of:file).contains(where:facetTags.contains) else { return false } }
            if let age = facetAge { guard let modified = file.modified, now.timeIntervalSince(modified) < Double(age.rawValue) * 86400 else { return false } }
            return true
        }.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
    }
    struct LinkFacts { var incoming = 0; var from: String?; var to: String? }
    private var linkMemo: (key: String, facts: [String:LinkFacts])?
    var linkFacts: [String:LinkFacts] {
        let key = "\(indexGeneration)|\(searchRevision)"
        if let linkMemo, linkMemo.key == key { return linkMemo.facts }
        var byTitle: [String:String] = [:]
        for file in index?.files ?? [] where file.ext == "md" {
            let title = String(file.name.dropLast(3))
            if byTitle[title] == nil { byTitle[title] = file.relativePath }
        }
        var incoming: [String:[String:Int]] = [:], outgoing: [String:[String:Int]] = [:]
        for (path,text) in searchCache where text.contains("[[") {
            var rest = text[...]
            while let open = rest.range(of:"[["), let close = rest.range(of:"]]",range:open.upperBound..<rest.endIndex) {
                let inner = rest[open.upperBound..<close.lowerBound]
                rest = rest[close.upperBound...]
                let name = inner.split(separator:"|",maxSplits:1,omittingEmptySubsequences:false).first.map { $0.split(separator:"#",maxSplits:1,omittingEmptySubsequences:false).first ?? "" } ?? ""
                let title = name.trimmingCharacters(in:.whitespaces)
                guard !title.isEmpty, let target = byTitle[title], target != path else { continue }
                incoming[target,default:[:]][path,default:0] += 1
                outgoing[path,default:[:]][target,default:0] += 1
            }
        }
        func top(_ counts: [String:Int]?) -> String? {
            counts?.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }.map { String(($0.key as NSString).lastPathComponent.dropLast(3)) }
        }
        var facts: [String:LinkFacts] = [:]
        for path in Set(incoming.keys).union(outgoing.keys) {
            facts[path] = LinkFacts(incoming:incoming[path]?.values.reduce(0,+) ?? 0,from:top(incoming[path]),to:top(outgoing[path]))
        }
        linkMemo = (key,facts)
        return facts
    }
    struct SearchHit: Identifiable { let entry: VaultEntry; let snippet: String; var id: String { entry.relativePath } }
    func searchVault(_ text: String) -> [SearchHit] {
        guard let index else { return [] }
        let raw = text.trimmingCharacters(in:.whitespacesAndNewlines), needle = Self.searchFold(raw)
        guard !needle.isEmpty else { return [] }
        let facts = linkFacts
        func snippet(_ path: String) -> String {
            guard let body = searchCache[path] as NSString? else { return "" }
            let hit = body.range(of:raw,options:[.caseInsensitive,.diacriticInsensitive])
            guard hit.location != NSNotFound else { return "" }
            let start = max(0,hit.location - 30), length = min(body.length - start,hit.length + 90)
            let part = body.substring(with:NSRange(location:start,length:length)).replacingOccurrences(of:"\n",with:" ")
            return (start > 0 ? "…" : "") + part.trimmingCharacters(in:.whitespaces)
        }
        let files = index.files.filter { $0.ext == "md" }
        let named = files.filter { Self.searchFold(Self.editableName($0)).contains(needle) }
        let names = Set(named.map(\.relativePath))
        let inText = files.filter { !names.contains($0.relativePath) && (searchFolded[$0.relativePath].map { $0.range(of:needle,options:.literal).location != NSNotFound } ?? false) }
        let rank: (VaultEntry, VaultEntry) -> Bool = { (facts[$0.relativePath]?.incoming ?? 0) > (facts[$1.relativePath]?.incoming ?? 0) }
        return (named.sorted(by:rank) + inText.sorted(by:rank)).prefix(60).map { SearchHit(entry:$0,snippet:snippet($0.relativePath)) }
    }
    func openHit(_ entry: VaultEntry, text: String) {
        showingSearch = false
        open(entry)
        let query = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        for delay in [0.5,1.2] {
            DispatchQueue.main.asyncAfter(deadline:.now() + delay) { [weak self] in
                guard self?.currentPagePath == entry.relativePath else { return }
                NotificationCenter.default.post(name:Notification.Name("acdianFindText"),object:nil,userInfo:["text":query])
            }
        }
    }
    func jumpResults(_ text: String, everywhere: Bool) -> (titles: [VaultEntry], body: [VaultEntry]) {
        guard let index else { return ([],[]) }
        let needle = Self.searchFold(text.trimmingCharacters(in:.whitespacesAndNewlines))
        let facts = linkFacts
        let scope = everywhere ? nil : activeModule.map { $0.folder + "/" }
        let hidden = hiddenFolders
        let homes = moduleHomes
        let files = index.files.filter { file in
            guard Self.kind(of:file) != nil, !homes.contains(file.relativePath) else { return false }
            if let scope { return file.relativePath.hasPrefix(scope) }
            return !hidden.contains(where: { file.relativePath.hasPrefix($0 + "/") })
        }
        func rank(_ a: VaultEntry, _ b: VaultEntry) -> Bool {
            let x = facts[a.relativePath]?.incoming ?? 0, y = facts[b.relativePath]?.incoming ?? 0
            return x != y ? x > y : (a.modified ?? .distantPast) > (b.modified ?? .distantPast)
        }
        if needle.isEmpty {
            return (Array(files.filter { $0.ext == "md" }.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }.prefix(8)),[])
        }
        let titles = files.filter { Self.searchFold(Self.editableName($0)).contains(needle) }.sorted(by:rank)
        let named = Set(titles.map(\.relativePath))
        let body = files.filter { !named.contains($0.relativePath) && (searchFolded[$0.relativePath].map { $0.range(of:needle,options:.literal).location != NSNotFound } ?? false) }.sorted(by:rank)
        return (Array(titles.prefix(8)),Array(body.prefix(6)))
    }

    // MARK: Attachment cleanup
    /// After a save: images and videos no longer linked from the page are
    /// queued for the trash, and links typed again to a trashed one bring it back.
    private func attachmentsChanged(from old: String, to new: String, page: String) {
        guard let index, old.contains("[") || new.contains("[") else { return }
        let before = AttachmentReferences.targets(in:old), after = AttachmentReferences.targets(in:new)
        guard before != after else { return }
        let folder = attachmentsFolder
        let removed = AttachmentReferences.media(in:before.subtracting(after),from:page,index:index,folder:folder)
            .subtracting(AttachmentReferences.media(in:after,from:page,index:index,folder:folder))
        let added = after.subtracting(before).filter { index.resolve($0,from:page) == nil }
        if !added.isEmpty { restoreTrashedAttachments(added,folder:folder) }
        guard !removed.isEmpty else { return }
        let due = trashNow().addingTimeInterval(attachmentCleanupDelay)
        for path in removed { pendingCleanup[path] = due }
        scheduleAttachmentCleanup()
    }
    private static let cleanupRetryDelay: TimeInterval = 30
    private func scheduleAttachmentCleanup() {
        cleanupTimer?.invalidate(); cleanupTimer = nil
        guard let next = pendingCleanup.values.min() else { return }
        cleanupTimer = Timer.scheduledTimer(withTimeInterval:max(0.01,next.timeIntervalSince(trashNow())),repeats:false) { [weak self] _ in
            Task { @MainActor [weak self] in self?.runAttachmentCleanup() }
        }
    }
    /// Moves queued attachments that no page links to any more into the
    /// 15-day trash. Every page on disk and the unsaved editor text are checked.
    func runAttachmentCleanup(completion: (() -> Void)? = nil) {
        let now = trashNow()
        let due = pendingCleanup.filter { $0.value <= now }.map(\.key)
        guard let index, !due.isEmpty else { scheduleAttachmentCleanup(); completion?(); return }
        for path in due { pendingCleanup[path] = nil }
        let folder = attachmentsFolder, root = index.root
        var editing: [(path: String, text: String)] = []
        if selected?.ext == "md" { editing.append((currentPagePath ?? selected!.relativePath,isDraft ? draftContent : text)) }
        DispatchQueue.global(qos:.utility).async {
            // A page that cannot be read yet may link to any of these, so they wait.
            let readable = AttachmentReferences.pagesOnDisk(index)
            let pages = (readable ?? []) + editing
            let unused = readable == nil ? [] : due.filter { path in
                FileManager.default.fileExists(atPath:root.appendingPathComponent(path).path)
                    && !AttachmentReferences.isReferenced(path,pages:pages,index:index,folder:folder)
            }
            DispatchQueue.main.async {
                defer { self.scheduleAttachmentCleanup(); completion?() }
                if readable == nil {
                    let retry = self.trashNow().addingTimeInterval(max(self.attachmentCleanupDelay,Self.cleanupRetryDelay))
                    for path in due where self.pendingCleanup[path] == nil { self.pendingCleanup[path] = retry }
                    return
                }
                guard self.index?.root == root, !unused.isEmpty else { return }
                do {
                    let trash = try PageTrash(root:root,nowDate:self.trashNow)
                    for path in unused where self.pendingCleanup[path] == nil {
                        try trash.moveToTrash(relativePath:path)
                        self.index = self.index?.removing(path)
                        if let i = self.tabs.firstIndex(where: { $0.path == path }), self.tabs[i].id != self.activeTabID { self.tabs.remove(at:i) }
                    }
                    self.refreshTrash(); self.statusValue = .attachmentsCleaned
                } catch { self.error = self.localizedError(error) }
            }
        }
    }
    /// Restores attachments that went to the trash from the attachments folder
    /// when a link to their file name appears again.
    private func restoreTrashedAttachments(_ targets: Set<String>, folder: String) {
        guard let root = index?.root else { return }
        let names = Set(targets.map { AttachmentReferences.fileName($0).lowercased() }.filter { MediaKinds.isMedia(($0 as NSString).pathExtension) })
        guard !names.isEmpty else { return }
        let candidates = trashEntries.filter { !$0.isDirectory && $0.originalRelativePath.hasPrefix(folder + "/") && names.contains($0.name.lowercased()) }
        var restored = Set<String>()
        do {
            let trash = try PageTrash(root:root,nowDate:trashNow)
            for entry in candidates.sorted(by: { $0.deletedAt > $1.deletedAt }) where restored.insert(entry.name.lowercased()).inserted {
                let url = try trash.restore(entry.id)
                guard let path = AttachmentReferences.relativePath(url,root:root) else { continue }
                pendingCleanup[path] = nil
                let stamp = FileStamp(of:url)
                let file = VaultEntry(relativePath:path,url:url,name:url.lastPathComponent,isDirectory:false,children:nil,modified:stamp?.modified,size:stamp?.size ?? 0)
                index = index?.addingFile(file)
            }
        } catch { self.error = localizedError(error) }
        if !restored.isEmpty { refreshTrash() }
    }

    // MARK: Components
    func showMarket() {
        guard ensurePageStorage() else { return }
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage() else { return }
            self.clearOpenDocument(); self.showingMarket = true; self.statusValue = .ready
        }
    }
    private var componentMemo: (generation: Int, list: [(file: VaultEntry, instance: ComponentInstance)]) = (-1,[])
    /// Every component placed in the pages folder.
    var componentInstances: [(file: VaultEntry, instance: ComponentInstance)] {
        guard let index else { return [] }
        if componentMemo.generation != indexGeneration {
            componentMemo = (indexGeneration,index.files.filter { $0.ext == ComponentStore.fileExtension }.compactMap { file in ComponentStore.read(file.url).map { (file,$0) } })
        }
        return componentMemo.list
    }
    /// Folders that a component shows in place of their own sidebar rows.
    var componentHiddenFolders: Set<String> { Set(componentInstances.filter { $0.instance.hideSource }.map(\.instance.source)) }
    /// Places a component in `folder` ("" is the top level) and opens it.
    @discardableResult func createComponent(_ kind: ComponentKind, name typed: String, in folder: String, source: String, hideSource: Bool) -> Bool {
        guard ensurePageStorage(), let root = index?.root else { return false }
        let name = typed.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), !name.hasPrefix("."), name.utf8.count <= 200 else {
            error = localized("请输入有效的名称，不包含 / 或 :。"); return false
        }
        do {
            let data = kind == .roadmap ? try RoadmapDocument.empty(source:source,title:name).encoded() : try ComponentStore.encode(ComponentInstance(component:kind,source:source,hideSource:hideSource))
            let directory = folder.isEmpty ? root : root.appendingPathComponent(folder,isDirectory:true)
            var number = 1, path = ""
            while true {
                let filename = PageOrganizer.numberedName(name + "." + ComponentStore.fileExtension,isDirectory:false,number:number)
                let url = directory.appendingPathComponent(filename)
                do { try FileCoordination.write(data,to:url,options:.withoutOverwriting); path = folder.isEmpty ? filename : folder + "/" + filename; break }
                catch let error as CocoaError where error.code == .fileWriteFileExists { number += 1 }
            }
            let url = root.appendingPathComponent(path), stamp = FileStamp(of:url)
            let file = VaultEntry(relativePath:path,url:url,name:url.lastPathComponent,isDirectory:false,children:nil,modified:stamp?.modified,size:stamp?.size ?? 0)
            index = index?.addingFile(file)
            if !folder.isEmpty { setFolderExpanded(folder,true) }
            open(file,skipConfirmation:true)
            return true
        } catch { self.error = localizedError(error); return false }
    }
    /// Saves a component's settings back to its file.
    func updateComponent(_ file: VaultEntry, _ instance: ComponentInstance) {
        guard instance.component != .roadmap, let root = index?.root, let data = try? ComponentStore.encode(instance) else { return }
        do {
            if CloudFiles.isSynced(root) {
                var merged = instance
                let base = ComponentStore.read(file.url)
                try FileCoordination.writing(file.url,options:.forReplacing) {
                    let disk = (try? Data(contentsOf:file.url)).flatMap { try? JSONDecoder().decode(ComponentInstance.self,from:$0) }
                    let result = MetadataMerge.saved(base:base?.saved ?? [],local:instance.saved,disk:disk?.saved ?? [],removed:(disk?.unsaved ?? [:]).merging(instance.unsaved) { max($0,$1) },now:Date().timeIntervalSince1970 * 1000)
                    merged.saved = result.saved; merged.unsaved = result.removed
                    try ComponentStore.encode(merged).write(to:file.url,options:.atomic)
                }
            } else { try VaultFileIO.checkedWrite(data,to:file.url,allowedRoot:root) }
            componentMemo = (-1,[])
        }
        catch { self.error = localizedError(error) }
    }
    /// Components keep showing their folder after it is renamed or moved.
    private func componentSourcesMoved(from old: String, to new: String) {
        guard old != new else { return }
        for (file,instance) in componentInstances where instance.source == old || instance.source.hasPrefix(old + "/") {
            var updated = instance
            updated.source = new + instance.source.dropFirst(old.count)
            // The component file itself may have moved with the folder.
            let path = file.relativePath == old || file.relativePath.hasPrefix(old + "/") ? new + file.relativePath.dropFirst(old.count) : file.relativePath
            guard let root = index?.root else { continue }
            if instance.component == .roadmap {
                let url = root.appendingPathComponent(path)
                try? FileCoordination.writing(url,options:.forReplacing) {
                    guard var document = RoadmapDocument.read(url) else { return }
                    document.source = updated.source
                    try document.encoded().write(to:url,options:.atomic)
                }
                continue
            }
            guard let data = try? ComponentStore.encode(updated) else { continue }
            try? FileCoordination.write(data,to:root.appendingPathComponent(path))
        }
        componentMemo = (-1,[])
    }

    // MARK: Roadmaps
    @Published var roadmapRevision = 0
    /// Applies changed nodes and edges and deletions to a roadmap file, joined
    /// item by item with what is on disk so another device's edits survive.
    @discardableResult func saveRoadmap(_ file: VaultEntry, nodes: [RoadmapNode] = [], edges: [RoadmapEdge] = [], removed: [String: Double] = [:]) -> RoadmapDocument? {
        guard let root = index?.root, !isReadOnly(file.relativePath) else { return nil }
        do {
            let saved: RoadmapDocument? = try FileCoordination.writing(file.url,options:.forReplacing) {
                guard let disk = RoadmapDocument.read(file.url) else { return nil }
                var change = disk
                change.nodes = nodes; change.edges = edges; change.removed = removed
                let merged = MetadataMerge.roadmap(local:change,disk:disk,now:Date().timeIntervalSince1970)
                guard merged != disk else { return disk }
                try VaultFileIO.checkedWrite(try merged.encoded(),to:file.url,allowedRoot:root)
                return merged
            }
            roadmapRevision &+= 1
            return saved
        } catch { self.error = localizedError(error); return nil }
    }
    /// Creates an empty page in a roadmap's folder for a node that has none, and attaches it.
    @discardableResult func newRoadmapPage(_ file: VaultEntry, node id: String, title: String) -> VaultEntry? {
        guard let root = index?.root, let document = RoadmapDocument.read(file.url), var node = document.nodes.first(where: { $0.id == id }), !isReadOnly(document.source), !isReadOnly(file.relativePath) else { return nil }
        let base = Self.draftFilenameBase(title.isEmpty ? node.title : title)
        do {
            let directory = document.source.isEmpty ? root : root.appendingPathComponent(document.source,isDirectory:true)
            var number = 1, filename = ""
            while true {
                filename = PageOrganizer.numberedName(base + ".md",isDirectory:false,number:number)
                do { try FileCoordination.write(Data(),to:directory.appendingPathComponent(filename),options:.withoutOverwriting); break }
                catch let error as CocoaError where error.code == .fileWriteFileExists { number += 1 }
            }
            let path = document.source.isEmpty ? filename : document.source + "/" + filename
            let url = root.appendingPathComponent(path), stamp = FileStamp(of:url)
            let page = VaultEntry(relativePath:path,url:url,name:filename,isDirectory:false,children:nil,modified:stamp?.modified,size:stamp?.size ?? 0)
            index = index?.addingFile(page)
            node.pages.append((filename as NSString).deletingPathExtension); node.draft = nil; node.updated = Date().timeIntervalSince1970
            saveRoadmap(file,nodes:[node])
            open(page)
            return page
        } catch { self.error = localizedError(error); return nil }
    }
    /// Roadmap nodes keep pointing at a page or folder after it is renamed or moved.
    private func roadmapPagesMoved(from old: String, to new: String) {
        guard old != new, let root = index?.root else { return }
        if modules.contains(where: { $0.home == old }) {
            for i in modules.indices where modules[i].home == old { modules[i].home = new }
            saveModules()
        }
        func key(_ path: String, in source: String) -> String? {
            let prefix = source.isEmpty ? "" : source + "/"
            guard path.hasPrefix(prefix) else { return nil }
            let inside = String(path.dropFirst(prefix.count))
            return inside.hasSuffix(".md") ? String(inside.dropLast(3)) : inside
        }
        for (file,instance) in componentInstances where instance.component == .roadmap {
            guard let before = key(old,in:instance.source), let after = key(new,in:instance.source) else { continue }
            let path = file.relativePath == old || file.relativePath.hasPrefix(old + "/") ? new + file.relativePath.dropFirst(old.count) : file.relativePath
            let url = root.appendingPathComponent(path)
            try? FileCoordination.writing(url,options:.forReplacing) {
                guard var document = RoadmapDocument.read(url) else { return }
                let original = document
                document.movePages(from:before,to:after,at:Date().timeIntervalSince1970)
                if document != original { try document.encoded().write(to:url,options:.atomic) }
            }
        }
        roadmapRevision &+= 1
    }

    // MARK: Importing files
    /// Copies files or folders from outside into `target.folder`, next to its
    /// anchor when there is one. Names already in use get a number; nothing is
    /// overwritten. The copy and the rescan run off the main thread.
    func importFiles(_ urls: [URL], to target: PageDropTarget) {
        guard let root = index?.root, !urls.isEmpty, !isReadOnly(target.folder) else { return }
        let destination = target.folder.isEmpty ? root : root.appendingPathComponent(target.folder,isDirectory:true)
        let request = UUID(); loadID = request; loading = true
        DispatchQueue.global(qos:.userInitiated).async {
            let fm = FileManager.default
            var copied: [String] = [], failure: Error?
            for source in urls {
                let from = source.standardizedFileURL.resolvingSymlinksInPath()
                // A folder cannot be copied into itself.
                if VaultIndex.contains(destination.resolvingSymlinksInPath(),in:from) || destination.resolvingSymlinksInPath() == from { continue }
                var isDirectory: ObjCBool = false
                guard fm.fileExists(atPath:from.path,isDirectory:&isDirectory) else { continue }
                var number = 1
                while true {
                    let name = PageOrganizer.numberedName(from.lastPathComponent,isDirectory:isDirectory.boolValue,number:number)
                    do { try fm.copyItem(at:from,to:destination.appendingPathComponent(name)); copied.append(name); break }
                    catch let error as CocoaError where error.code == .fileWriteFileExists { number += 1 }
                    catch { failure = error; break }
                }
            }
            if !copied.isEmpty {
                let organizer = PageOrganizer(root:root)
                try? organizer.updateOrder { order in
                    var names = organizer.currentOrder(of:target.folder,order:order).filter { !copied.contains($0) }
                    let at = target.anchor.flatMap { names.firstIndex(of:$0) }.map { target.after ? $0 + 1 : $0 } ?? names.count
                    names.insert(contentsOf:copied,at:at)
                    order[target.folder] = names
                }
            }
            let newIndex = try? VaultIndex(root:root)
            DispatchQueue.main.async {
                if self.loadID == request { self.loading = false }
                guard self.index?.root == root else { return }
                if let newIndex { self.index = newIndex; self.rebuildSearch() }
                if !target.folder.isEmpty, !copied.isEmpty { self.setFolderExpanded(target.folder,true) }
                if let failure { self.error = self.localizedError(failure) }
                else if !copied.isEmpty { self.statusValue = .imported(copied.count) }
            }
        }
    }

    // MARK: Split view
    // A second page shown beside the open one. A Markdown page there has an
    // editor of its own and saves on its own, a moment after typing stops.
    @Published private(set) var splitPath: String?
    @Published private(set) var splitEntry: VaultEntry?
    @Published private(set) var splitLoading = false
    @Published private(set) var splitDocumentID = UUID()
    /// The split page sits left of the open page instead of right of it.
    @Published var splitOnLeft = false
    /// The share of the width the left column takes.
    @Published var splitFraction: CGFloat = 0.5
    /// The split page's column was clicked last, so pages chosen in the sidebar open there.
    @Published var splitFocused = false
    private(set) var splitText = ""
    private var splitOriginal = ""
    private var splitTypedTitle: String?
    private var splitSaveTask: Task<Void,Never>?
    static let textExtensions: Set<String> = ["txt","json","csv","css","js","yaml","yml","canvas","xml","html","log"]
    var splitDirty: Bool { splitEntry?.ext == "md" && !splitLoading && !splitText.sameBytes(splitOriginal) }
    func openInSplit(_ entry: VaultEntry) {
        guard !entry.isDirectory, entry.relativePath != splitPath else { return }
        // With no page open there is nothing to show it beside.
        guard selected != nil, !showingTrash, !showingMarket else { open(entry); return }
        guard entry.relativePath != currentPagePath, saveSplit() else { return }
        splitTitleEditEnded()
        splitSaveTask?.cancel(); splitSaveTask = nil; splitTypedTitle = nil
        splitPath = entry.relativePath; splitEntry = entry; splitText = ""; splitOriginal = ""; splitFocused = true
        let request = UUID(); splitDocumentID = request
        guard entry.ext == "md" || Self.textExtensions.contains(entry.ext) else { splitLoading = false; return }
        guard entry.size < 20_000_000 else { error = localized("文件较大，无法作为文本打开。"); closeSplit(); return }
        splitLoading = true
        let root = index?.root
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try VaultFileIO.readMarkdownSynced(at:entry.url,allowedRoot:root) }
            DispatchQueue.main.async {
                guard self.splitDocumentID == request else { return }
                switch result {
                case .success(let content):
                    self.splitText = Self.body(content,entry); self.splitOriginal = content; self.splitLoading = false
                    if self.splitDirty { self.scheduleSplitSave() }
                case .failure(let failure): self.splitLoading = false; self.error = self.localizedError(failure); self.closeSplit()
                }
            }
        }
    }
    /// Closes the split page, saving it first. Unsaved edits that fail to save keep it open.
    @discardableResult func closeSplit() -> Bool {
        guard saveSplit() else { return false }
        splitTitleEditEnded()
        splitPath = nil; splitEntry = nil; splitText = ""; splitOriginal = ""; splitLoading = false; splitDocumentID = UUID(); splitFocused = false
        return true
    }
    /// Swaps the two columns; each page keeps its width.
    func swapSplitSides() { splitOnLeft.toggle(); splitFraction = 1 - splitFraction }
    /// A page chosen in the sidebar opens in the column in use.
    func openInFocusedColumn(_ entry: VaultEntry) {
        if entry.relativePath == splitPath { splitFocused = true; return }
        if entry.relativePath == currentPagePath { splitFocused = false; return }
        if splitFocused, splitEntry != nil, !entry.isDirectory { openInSplit(entry) } else { open(entry) }
    }
    func splitEdited(_ text: String, documentID: UUID) {
        guard documentID == splitDocumentID, !splitLoading, !splitText.sameBytes(text) else { return }
        splitText = text
        scheduleSplitSave()
    }
    private func scheduleSplitSave() {
        splitSaveTask?.cancel()
        let delay = UInt64(autosaveDelay * 1_000_000_000), documentID = splitDocumentID
        splitSaveTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds:delay) } catch { return }
            guard let self, !Task.isCancelled, self.splitDocumentID == documentID else { return }
            self.splitSaveTask = nil
            self.saveSplit(automatically:true)
        }
    }
    @discardableResult func saveSplit(automatically: Bool = false) -> Bool {
        splitSaveTask?.cancel(); splitSaveTask = nil
        guard splitDirty, let entry = splitEntry, !isReadOnly(entry.relativePath) else { return true }
        do {
            if case .merged(let merged) = try VaultFileIO.saveMerging(splitText,at:entry.url,base:splitOriginal,allowedRoot:index?.root) { splitText = Self.body(merged,entry) }
            attachmentsChanged(from:splitOriginal,to:splitText,page:entry.relativePath)
            splitOriginal = splitText; searchSaved(entry.id,splitText); lastAutosaveError = nil
            return true
        } catch { reportSaveFailure(error,automatically:automatically); return false }
    }
    // MARK: Page titles
    /// A page's title is its leading "# " heading.
    static func leadingTitle(_ text: String) -> String? {
        let line = text.prefix { !$0.isNewline }
        guard line.hasPrefix("#"), let space = line.dropFirst().first, space == " " || space == "\t" else { return nil }
        let title = line.dropFirst(2).trimmingCharacters(in:.whitespaces)
        return title.isEmpty ? nil : title
    }
    /// A page's title is its file name, shown in a block of its own above the
    /// text. A first-line heading that only repeats the name is dropped from
    /// the text; one that says something else stays there as a heading.
    static func withoutNameHeading(_ text: String, name: String) -> String {
        guard leadingTitle(text) == name else { return text }
        var rest = Substring(text).drop { !$0.isNewline }
        for _ in 0..<2 where rest.first?.isNewline == true { rest = rest.dropFirst() }
        return String(rest)
    }
    private static func body(_ text: String, _ entry: VaultEntry) -> String {
        entry.ext == "md" ? withoutNameHeading(text,name:entry.url.deletingPathExtension().lastPathComponent) : text
    }
    /// Stores the comments the editor sent for a page beside that page.
    func storeComments(_ json: String?, page path: String?) {
        guard let path, !path.isEmpty, let root = index?.root else { return }
        do { try PageComments.write(json,page:path,root:root) }
        catch { self.error = localized("评论保存失败：%@",localizedError(error)) }
    }
    /// Brings back comments of the open page that an earlier version had,
    /// from the history kept outside the pages folder.
    func restoreEarlierComments() {
        guard let entry = selected, entry.ext == "md", !isDraft, let root = index?.root else { return }
        guard saveBeforeLeaving() else { return }
        do {
            let count = try PageComments.restoreEarlier(page:entry.relativePath,root:root)
            if count > 0 { editorDocumentID = UUID() }
            self.error = count > 0 ? localized("已恢复 %d 条评论",count) : localized("这一页没有可以恢复的评论")
        } catch { self.error = localized("评论保存失败：%@",localizedError(error)) }
    }
    // MARK: Comments left behind by pages moved in other apps
    private var leftCommentsChecked = Date.distantPast
    private var leftCommentsQueued = false
    /// Looks, off the main thread, for comments whose page was renamed or moved
    /// in another app, and moves them beside the page again.
    private func findLeftComments() {
        guard let index else { return }
        let wait = 15 - Date().timeIntervalSince(leftCommentsChecked)
        if wait > 0 {
            guard !leftCommentsQueued else { return }
            leftCommentsQueued = true
            DispatchQueue.main.asyncAfter(deadline:.now() + wait) { [weak self] in self?.leftCommentsQueued = false; self?.findLeftComments() }
            return
        }
        leftCommentsChecked = Date()
        let root = index.root
        var folders = [""]
        func walk(_ entries: [VaultEntry]) { for entry in entries where entry.isDirectory { folders.append(entry.relativePath); walk(entry.children ?? []) } }
        walk(index.entries)
        let pages = index.files.filter { $0.ext == "md" }.map(\.relativePath)
        DispatchQueue.global(qos:.utility).async {
            let adopted = PageComments.adoptOrphans(root:root,orphans:PageComments.orphans(root:root,folders:folders),pages:pages)
            guard !adopted.isEmpty else { return }
            DispatchQueue.main.async {
                guard self.index?.root == root, let path = self.selected?.relativePath, adopted.contains(path), !self.dirty, !self.isDraft else { return }
                self.editorDocumentID = UUID()
            }
        }
    }
    func titleTyped(_ title: String) { typedTitle = title }
    func splitTitleTyped(_ title: String) { splitTypedTitle = title }
    /// Editing the title block has ended: it lost the keyboard, or the page is
    /// being left. A new name renames the file, and the sidebar and tabs follow;
    /// the editor stays on the page. Returns false when the page keeps its old
    /// name, so the block shows it again.
    @discardableResult func titleEditEnded() -> Bool {
        if isDraft { draftTitleEnded(); return true }
        guard let title = typedTitle else { return true }
        typedTitle = nil
        guard let entry = selected, save(), let renamed = renamePage(entry,title:title,reporting:true) else { return false }
        selected = renamed
        return true
    }
    @discardableResult func splitTitleEditEnded() -> Bool {
        guard let title = splitTypedTitle else { return true }
        splitTypedTitle = nil
        guard let entry = splitEntry, saveSplit(), let renamed = renamePage(entry,title:title,reporting:true) else { return false }
        splitEntry = renamed
        return true
    }
    func draftTitleEnded() {
        guard isDraft, let file = draftFile, save(), let renamed = renamePage(file,title:draftTitle,reporting:true) else { return }
        draftFile = renamed
    }
    /// Saves the open page before going to another, and finishes its title.
    @discardableResult func leavePage() -> Bool {
        guard saveBeforeLeaving() else { return false }
        titleEditEnded()
        return true
    }
    private func renamePage(_ entry: VaultEntry, title: String, reporting: Bool = false) -> VaultEntry? {
        guard entry.ext == "md", let root = index?.root, !isReadOnly(entry.relativePath), !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return nil }
        let name = Self.draftFilenameBase(title) + ".md"
        guard name != entry.name else { return nil }
        let newPath: String
        do { newPath = try PageOrganizer(root:root).rename(entry.relativePath,to:name) }
        catch { if reporting { self.error = localizedError(error) }; return nil }
        roadmapPagesMoved(from:entry.relativePath,to:newPath)
        remapTabs(from:entry.relativePath,to:newPath)
        guard let newIndex = index?.renaming(entry.relativePath,to:newPath) else { return nil }
        index = newIndex; rebuildSearch()
        return newIndex.files.first { $0.relativePath == newPath }
    }
    /// Keeps the split page's entry current as the index changes, and closes it once its file is gone.
    private func followSplitEntry() {
        guard let path = splitPath else { return }
        if let entry = index?.files.first(where: { $0.relativePath == path }) { splitEntry = entry }
        else { splitPath = nil; splitEntry = nil; splitText = ""; splitOriginal = ""; splitLoading = false; splitDocumentID = UUID(); splitFocused = false }
    }

    // MARK: Per-scan caches
    private var memoStore: (generation: Int, values: [String:Any]) = (-1,[:])
    /// A value worked out from the index once per scan, so views can ask for it on every redraw.
    func memo<T>(_ key: String, _ make: () -> T) -> T {
        if memoStore.generation != indexGeneration { memoStore = (indexGeneration,[:]) }
        if let value = memoStore.values[key] as? T { return value }
        let value = make(); memoStore.values[key] = value
        return value
    }
}
