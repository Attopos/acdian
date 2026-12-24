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
    var icon: String { switch self { case .system: return "circle.lefthalf.filled"; case .light: return "sun.max"; case .dark: return "moon" } }
    #if os(macOS)
    var nsAppearance: NSAppearance? { switch self { case .system: return nil; case .light: return NSAppearance(named:.aqua); case .dark: return NSAppearance(named:.darkAqua) } }
    #endif
}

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
enum AppIconStyle: String, CaseIterable, Identifiable {
    case pink, black
    var id: String { rawValue }
    var title: String { switch self { case .pink: return "粉底黑字"; case .black: return "黑底粉字" } }
    static func stored() -> AppIconStyle { AppIconStyle(rawValue:UserDefaults.standard.string(forKey:"appIconStyle") ?? "") ?? .pink }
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
enum SidebarDrop: Equatable { case before, after, into }
struct SidebarDropHighlight: Equatable { let path: String; let place: SidebarDrop }
@MainActor final class SidebarRowDrop: ObservableObject { @Published var place: SidebarDrop? }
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
struct EditorInsertion: Equatable { let id = UUID(); let text: String; var block = false }
struct EditorSnapshot {
    let text: String
    let currentPath: String
    var selectionAnchor: Int? = nil
    var selectionHead: Int? = nil
    var scrollPosition: Int? = nil
    var scrollOffset: Double? = nil
}
struct EditorViewState: Equatable {
    var anchor: Int
    var head: Int
    var scrollPosition: Int
    var scrollOffset: Double
}
extension String {
    func sameBytes(_ other: String) -> Bool {
        let fast = utf8.withContiguousStorageIfAvailable { a in
            other.utf8.withContiguousStorageIfAvailable { b in a.count == b.count && (a.isEmpty || memcmp(a.baseAddress!,b.baseAddress!,a.count) == 0) }
        }
        if case let same?? = fast { return same }
        return utf8.elementsEqual(other.utf8)
    }
}
struct PageTab: Identifiable { let id = UUID(); var path: String? }

@MainActor final class EditorChromeState: ObservableObject {
    @Published var activeHeading = -1
    @Published var commentTextLeft: CGFloat?
    @Published var chromeOpacity: Double = 1
    @Published var pdfPage = 1
    @Published var pdfPageCount = 0
    @Published var pdfZoomAction = 0
}

@MainActor final class AppModel: ObservableObject {
    let services: PlatformServices = makePlatformServices()
    let chrome = EditorChromeState()
    @Published var index: VaultIndex? { didSet { indexGeneration &+= 1; followSplitEntry(); findLeftComments(); aiKeyConfigured = !AIKeychain.load(vaultRoot:index?.root).isEmpty } }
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
            if let entry = selected, entry.ext == "md", !isDraft { recordModuleLastPage(entry) }
            saveAppStage()
        }
    }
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
    private var typedTitle: String?
    @Published private(set) var isDraft = false
    @Published var draftTitle = "" {
        didSet { if oldValue != draftTitle && isDraft { scheduleAutosave() } }
    }
    private var draftFile: VaultEntry?
    private var savedDraftContent: String?
    var persistedPage: VaultEntry? { isDraft ? draftFile : selected }
    var currentPagePath: String? { persistedPage?.relativePath }
    @Published private(set) var tabs: [PageTab] = [] {
        didSet { tabMemory = tabMemory.filter { id,_ in tabs.contains { $0.id == id } }; saveTabs() }
    }
    @Published private(set) var activeTabID: UUID? = nil {
        didSet { for id in [oldValue,activeTabID].compactMap({ $0 }) { tabUsedAt[id] = Date() }; saveTabs() }
    }
    static let idleTabLimit: TimeInterval = 30 * 60
    private var tabUsedAt: [UUID:Date] = [:]
    private var idleTabTimer: Timer?
    private struct TabMemory { var text: String?; var stamp: FileStamp?; var commentsStamp: FileStamp?; var view: EditorViewState?; var pdfPage: Int?; var facts: TextFacts?; var cardGroup: String? }
    private var tabMemory: [UUID:TabMemory] = [:]
    var frontTabView: EditorViewState? { activeTabID.flatMap { tabMemory[$0]?.view } }
    var frontTabCardGroup: String? {
        get { activeTabID.flatMap { tabMemory[$0]?.cardGroup } }
        set { if let tab = activeTabID { tabMemory[tab,default:TabMemory()].cardGroup = newValue } }
    }
    @Published var query = ""
    private static let cachedModulesKey = "acdian.cachedPresentModules"
    @Published private(set) var modules: [PageModule] = {
        guard let data = UserDefaults.standard.data(forKey:"acdian.cachedPresentModules"),
              let cached = try? JSONDecoder().decode([PageModule].self,from:data) else { return [] }
        return cached
    }()
    @Published var activeModuleID: String? {
        didSet { if oldValue != activeModuleID, index != nil { preferences.set(activeModuleID,forKey:activeModuleKey) } }
    }
    @Published private(set) var folderStateRevision = 0
    private var pendingCleanup: [String:Date] = [:]
    private var cleanupTimer: Timer?
    private let attachmentCleanupDelay: TimeInterval
    private var draftFolder = ""
    @Published var aiBaseURL: String = UserDefaults.standard.string(forKey:"aiBaseURL") ?? AIConfig.defaultBaseURL {
        didSet { UserDefaults.standard.set(aiBaseURL,forKey:"aiBaseURL") }
    }
    @Published var aiModel: String = UserDefaults.standard.string(forKey:"aiModel") ?? AIConfig.defaultModel {
        didSet { UserDefaults.standard.set(aiModel,forKey:"aiModel") }
    }
    @Published var geminiBaseURL: String = UserDefaults.standard.string(forKey:"geminiBaseURL") ?? AIService.defaultGeminiBaseURL {
        didSet { UserDefaults.standard.set(geminiBaseURL,forKey:"geminiBaseURL") }
    }
    @Published var geminiModel: String = UserDefaults.standard.string(forKey:"geminiModel") ?? AIService.defaultGeminiModel {
        didSet { UserDefaults.standard.set(geminiModel,forKey:"geminiModel") }
    }
    @Published var aiPrompts: [AIScenario:String] = {
        var map: [AIScenario:String] = [:]
        for s in AIScenario.allCases {
            let key = "aiPrompt." + s.rawValue
            if let saved = UserDefaults.standard.string(forKey:key), !saved.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                map[s] = saved
            } else if s == .comment, let legacy = UserDefaults.standard.string(forKey:"aiPrompt"), !legacy.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                map[s] = legacy
            } else {
                map[s] = s.defaultPrompt
            }
        }
        return map
    }()
    func prompt(for scenario: AIScenario) -> String {
        let raw = aiPrompts[scenario] ?? scenario.defaultPrompt
        return raw.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? scenario.defaultPrompt : raw
    }
    func setPrompt(_ value: String, for scenario: AIScenario) {
        aiPrompts[scenario] = value
        let trimmed = value.trimmingCharacters(in:.whitespacesAndNewlines)
        let key = "aiPrompt." + scenario.rawValue
        if trimmed.isEmpty || trimmed == scenario.defaultPrompt {
            UserDefaults.standard.removeObject(forKey:key)
            if scenario == .comment { UserDefaults.standard.removeObject(forKey:"aiPrompt") }
        } else {
            UserDefaults.standard.set(value,forKey:key)
            if scenario == .comment { UserDefaults.standard.set(value,forKey:"aiPrompt") }
        }
    }
    func resetPrompt(for scenario: AIScenario) {
        setPrompt(scenario.defaultPrompt,for:scenario)
    }
    func isCustomPrompt(for scenario: AIScenario) -> Bool {
        let cur = (aiPrompts[scenario] ?? scenario.defaultPrompt).trimmingCharacters(in:.whitespacesAndNewlines)
        return !cur.isEmpty && cur != scenario.defaultPrompt.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    var customPromptCount: Int {
        AIScenario.allCases.filter { isCustomPrompt(for:$0) }.count
    }
    func promptBinding(for scenario: AIScenario) -> Binding<String> {
        Binding(
            get:{ self.aiPrompts[scenario] ?? scenario.defaultPrompt },
            set:{ self.setPrompt($0,for:scenario) }
        )
    }
    var aiPrompt: String {
        get { prompt(for:.comment) }
        set { setPrompt(newValue,for:.comment) }
    }
    @Published var aiKeyConfigured: Bool = !AIKeychain.load().isEmpty
    func saveAIKey(_ key: String) {
        AIKeychain.save(key,vaultRoot:index?.root)
        aiKeyConfigured = !AIKeychain.load(vaultRoot:index?.root).isEmpty
    }
    func saveGeminiKey(_ key: String) {
        AIKeychain.save(key,named:"gemini-key",vaultRoot:index?.root)
    }
    var geminiAPIKey: String { AIKeychain.load(named:"gemini-key",vaultRoot:index?.root) }
    var aiConfig: AIConfig { AIConfig(baseURL:aiBaseURL,model:aiModel,apiKey:AIKeychain.load(vaultRoot:index?.root)) }
    @Published var aiSummaryTitle: String?
    @Published var aiSummaryBody: String = ""
    @Published var aiSummaryLoading = false
    @Published var aiSummaryError: String?
    private var aiSummaryTask: Task<Void,Never>?
    func dismissAISummary() {
        aiSummaryTask?.cancel(); aiSummaryTask = nil
        aiSummaryTitle = nil; aiSummaryBody = ""; aiSummaryError = nil; aiSummaryLoading = false
        if activeOverlay == .ai { activeOverlay = nil }
    }
    func summarizeCurrentPage() {
        guard let entry = selected, entry.ext == "md" else { return }
        let title = Self.editableName(entry)
        let content = String(text.prefix(16000))
        runAISummary(
            title:title,
            system:prompt(for:.pageSummary),
            user:"文章标题：《\(title)》\n\n正文：\n\(content)",
            temperature:AIScenario.pageSummary.temperature
        )
    }
    func summarizeActiveModule() {
        guard let mod = activeModule, let index else { return }
        let prefix = mod.folder + "/"
        let pages = index.files.filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" }
            .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        var corpus = ""
        for page in pages.prefix(40) {
            let sub = String(page.relativePath.dropFirst(prefix.count))
            let snippet = (searchCache[page.relativePath] ?? "").prefix(240).replacingOccurrences(of:"\n",with:" ")
            corpus += "- \(sub)：\(snippet)\n"
        }
        runAISummary(
            title:"\(mod.name) · \(localized("模块总览"))",
            system:prompt(for:.moduleOverview),
            user:"模块名：\(mod.name)（共 \(pages.count) 篇）\n\n文件与摘录：\n\(corpus)",
            temperature:AIScenario.moduleOverview.temperature
        )
    }
    private var aiCommentInFlight = false
    private var lastAISummaryAt: Date = .distantPast
    private func runAISummary(title: String, system: String, user: String, temperature: Double = 0.4) {
        let now = Date()
        guard !aiSummaryLoading, now.timeIntervalSince(lastAISummaryAt) >= 0.8 else { return }
        lastAISummaryAt = now
        let config = aiConfig
        aiSummaryTask?.cancel()
        aiSummaryTitle = title; aiSummaryBody = ""; aiSummaryError = nil; aiSummaryLoading = true
        activeOverlay = .ai
        aiSummaryTask = Task { [weak self] in
            do {
                let answer = try await AIService.complete(config:config,system:system,user:user,temperature:temperature)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.aiSummaryBody = answer
                    self?.aiSummaryLoading = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.aiSummaryError = error.localizedDescription
                    self?.aiSummaryLoading = false
                }
            }
        }
    }
    @Published var showOutline = true
    @Published var imageViewerOpen = false
    @Published var showSidebar = false
    @Published var focusMode = false
    var chromeOpacity: Double {
        get { chrome.chromeOpacity }
        set { if chrome.chromeOpacity != newValue { chrome.chromeOpacity = newValue } }
    }
    private var enteredFullScreenForFocus = false
    private var focusTransitioning = false
    func setFocusMode(_ on: Bool, toggleWindow: Bool = true) {
        guard focusMode != on, !focusTransitioning else { return }
        if on {
            focusTransitioning = true
            enteredFullScreenForFocus = !fullScreen
            withAnimation(.timingCurve(0.22,1,0.36,1,duration:0.28)) { chromeOpacity = 0 }
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.26) { [weak self] in
                guard let self else { return }
                self.focusMode = true
                self.focusTransitioning = false
                #if os(macOS)
                if toggleWindow, !self.fullScreen, let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) {
                    window.toggleFullScreen(nil)
                }
                #endif
            }
        } else {
            let shouldExitFullScreen = toggleWindow && enteredFullScreenForFocus && fullScreen
            enteredFullScreenForFocus = false
            #if os(macOS)
            if shouldExitFullScreen, let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) {
                window.toggleFullScreen(nil)
                return
            }
            #endif
            chromeOpacity = 0
            focusMode = false
            DispatchQueue.main.async { [weak self] in
                withAnimation(.timingCurve(0.22,1,0.36,1,duration:0.38)) { self?.chromeOpacity = 1 }
            }
        }
    }
    func toggleFocusMode() { setFocusMode(!focusMode) }
    func updateSticker(_ updated: HomepageSticker) {
        guard let idx = stickers.firstIndex(where: { $0.id == updated.id }) else { return }
        stickers[idx] = updated
        if let root = index?.root { StickerStore.save(stickers,root:root) }
    }
    func deleteSticker(_ id: String) {
        if stickerState.activeID == id { stickerState.select(nil) }
        stickerState.stickers.removeAll { $0.id == id }
        if let root = index?.root { StickerStore.save(stickerState.stickers,root:root) }
    }
    #if os(macOS)
    func openStickerLibrary() {
        activeOverlay = .stickers
    }
    func placeStickerFromLibrary(_ relativePath: String, for moduleFolder: String) {
        guard let root = index?.root else { return }
        let existing = stickers.filter { $0.module == moduleFolder }
        let side: HomepageSticker.Side = existing.count % 2 == 0 ? .right : .left
        let relY = min(0.82,max(0.18,0.28 + Double(existing.count % 4) * 0.16))
        let sticker = HomepageSticker(id:UUID().uuidString.lowercased(),module:moduleFolder,file:relativePath,side:side,relX:0.5,relY:relY,size:0.29,rotation:Double(existing.count % 2 == 0 ? -3 : 3),multiply:false)
        stickers.append(sticker)
        StickerStore.save(stickers,root:root)
        showingStickerLibrary = false
        stickerState.enterEdit(selecting:sticker.id)
    }
    func importStickersToLibrary(urls: [URL]) {
        guard let root = index?.root else { return }
        let imported = StickerStore.importImages(from:urls,root:root)
        if !imported.isEmpty {
            stickerLibraryRevision += 1
            refresh()
        }
    }
    func pickStickersForLibrary() {
        guard index?.root != nil else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png,.jpeg,.webP,.heic,.gif,.svg,.image]
        panel.prompt = localized("导入图片")
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        importStickersToLibrary(urls:panel.urls)
    }
    func deleteStickerFromLibrary(_ relativePath: String) {
        guard let root = index?.root else { return }
        stickers.removeAll { $0.file == relativePath }
        StickerStore.save(stickers,root:root)
        StickerStore.deleteFromLibrary(relativePath:relativePath,root:root)
        stickerLibraryRevision += 1
        refresh()
    }
    #endif
    var vaultRoot: URL? { index?.root ?? pageStorageRoot }
    var booksModule: PageModule? { modules.first { $0.kind == .books } }
    var isShowingBookLibrary: Bool { activeModule?.kind == .books && selected == nil && !showingTrash && !showingMarket }
    func openBookLibrary() {
        bookLibraryRevision += 1
        activeOverlay = nil
        if editingStickers { editingStickers = false }
        guard let mod = booksModule else { return }
        showModuleHome(mod.id)
    }
    func openBook(_ relativePath: String) {
        guard let root = index?.root ?? pageStorageRoot else { return }
        let entry = index?.files.first(where: { $0.relativePath == relativePath }) ?? Self.createdEntry(relativePath,at:root.appendingPathComponent(relativePath),root:root)
        open(entry)
    }
    func registerBookNotes(relativePath: String, content: String) {
        guard let root = index?.root else { return }
        let url = root.appendingPathComponent(relativePath)
        if var updated = index {
            if !updated.files.contains(where: { $0.relativePath == relativePath }) {
                var prefix = ""
                for folderName in relativePath.split(separator:"/").dropLast().map(String.init) {
                    prefix = prefix.isEmpty ? folderName : prefix + "/" + folderName
                    if Self.entry(prefix,in:updated.entries) == nil { updated = updated.addingFolder(prefix) }
                }
                let entry = Self.createdEntry(relativePath,at:url,root:root)
                index = updated.addingFile(entry)
                searchSaved(entry.id,content)
            } else if let existing = updated.files.first(where: { $0.relativePath == relativePath }) {
                searchSaved(existing.id,content)
            }
        }
    }
    func openBookNotes(bookTitle: String, bookRelativePath: String, author: String, bookID: String? = nil) {
        guard let root = index?.root else { return }
        let resolvedID = bookID ?? BookStore.resolvedBookID(for:bookRelativePath,root:root)
        let relPath = EPUBHighlightStore.notesRelativePath(bookTitle:bookTitle)
        let url = root.appendingPathComponent(relPath)
        if !FileManager.default.fileExists(atPath:url.path) {
            let existing = EPUBHighlightStore.load(bookID:resolvedID,bookRelativePath:bookRelativePath,root:root)
            let (_, md) = EPUBHighlightStore.writeMarkdown(highlights:existing,bookRelativePath:bookRelativePath,bookTitle:bookTitle,author:author,root:root)
            registerBookNotes(relativePath:relPath,content:md)
        }
        let entry = index?.files.first(where: { $0.relativePath == relPath }) ?? Self.createdEntry(relPath,at:url,root:root)
        open(entry)
    }
    func importBooksToLibrary(urls: [URL]) {
        guard let root = index?.root else { return }
        let imported = BookStore.importBooks(from:urls,root:root)
        if !imported.isEmpty {
            bookLibraryRevision += 1
            refresh()
        }
    }
    func importBooksToLibraryAsync(urls: [URL], openFirst: Bool = false, completion: ((Int) -> Void)? = nil) {
        guard let root = index?.root, !urls.isEmpty else {
            completion?(0)
            return
        }
        Task { [weak self] in
            let outcome: (imported: [String], firstError: Error?) = await Task.detached(priority:.userInitiated) {
                var imported: [String] = []
                var firstError: Error?
                for url in urls {
                    do {
                        let path = try BookStore.importBookThrowing(from:url,root:root)
                        imported.append(path)
                        Self.cleanupInboxCopyIfNeeded(url)
                    } catch {
                        if firstError == nil { firstError = error }
                    }
                }
                return (imported, firstError)
            }.value
            guard let self else {
                completion?(outcome.imported.count)
                return
            }
            if !outcome.imported.isEmpty {
                self.bookLibraryRevision += 1
                self.refresh()
                if openFirst {
                    self.openBook(outcome.imported[0])
                }
            } else {
                self.error = outcome.firstError?.localizedDescription ?? self.localized("导入失败")
            }
            completion?(outcome.imported.count)
        }
    }
    func importIncomingURL(_ url: URL) {
        guard url.isFileURL else { return }
        guard let root = index?.root else { return }
        let ext = url.pathExtension.lowercased()
        if BookStore.bookExtensions.contains(ext) {
            importBooksToLibraryAsync(urls:[url],openFirst:true)
            return
        }
        if ext == "md" || ext == "markdown" || ext == "txt" {
            Task.detached(priority:.userInitiated) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                do {
                    let coordinator = NSFileCoordinator(filePresenter:nil)
                    var coordError: NSError?
                    var readData: Data?
                    var readError: Error?
                    coordinator.coordinate(readingItemAt:url,options:[],error:&coordError) { readableURL in
                        do { readData = try Data(contentsOf:readableURL) }
                        catch { readError = error }
                    }
                    if let readError { throw readError }
                    if let coordError { throw coordError }
                    guard let data = readData else { throw CocoaError(.fileReadUnknown) }
                    let content = String(data:data,encoding:.utf8) ?? String(decoding:data,as:UTF8.self)
                    let stem = Self.sanitizedIncomingStem(from:url)
                    let folder = "wandering-wondering"
                    let dir = root.appendingPathComponent(folder,isDirectory:true)
                    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                    var candidate = "\(stem).md"
                    var dest = dir.appendingPathComponent(candidate)
                    var n = 2
                    while FileManager.default.fileExists(atPath:dest.path)
                            || FileManager.default.fileExists(atPath:dir.appendingPathComponent(".\(candidate).icloud").path) {
                        candidate = "\(stem)-\(n).md"
                        dest = dir.appendingPathComponent(candidate)
                        n += 1
                    }
                    let finalDest = dest
                    try FileCoordination.write(Data(content.utf8),to:finalDest)
                    Self.cleanupInboxCopyIfNeeded(url)
                    let relPath = "\(folder)/\(candidate)"
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.refresh()
                        let entry = self.index?.files.first(where: { $0.relativePath == relPath }) ?? Self.createdEntry(relPath,at:finalDest,root:root)
                        self.open(entry)
                    }
                } catch {
                    let message = error.localizedDescription
                    await MainActor.run { [weak self] in
                        self?.error = message
                    }
                }
            }
            return
        }
        let targetFolder = attachmentsFolder
        Task.detached(priority:.userInitiated) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let stem = Self.sanitizedIncomingStem(from:url)
                let dir = root.appendingPathComponent(targetFolder,isDirectory:true)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                let coordinator = NSFileCoordinator(filePresenter:nil)
                var coordError: NSError?
                var copyError: Error?
                var copiedDest: URL?
                var copiedCandidate = ""
                coordinator.coordinate(readingItemAt:url,options:[],error:&coordError) { readableURL in
                    do {
                        let resolvedExt = Self.normalizedAttachmentExtension(for:readableURL,originalExt:ext)
                        func filename(index: Int) -> String {
                            let base = index == 1 ? stem : "\(stem)-\(index)"
                            return resolvedExt.isEmpty ? base : "\(base).\(resolvedExt)"
                        }
                        var n = 1
                        var candidate = filename(index:n)
                        var dest = dir.appendingPathComponent(candidate)
                        while FileManager.default.fileExists(atPath:dest.path)
                                || FileManager.default.fileExists(atPath:dir.appendingPathComponent(".\(candidate).icloud").path) {
                            n += 1
                            candidate = filename(index:n)
                            dest = dir.appendingPathComponent(candidate)
                        }
                        try FileCoordination.writing(dest,options:.forReplacing) {
                            if FileManager.default.fileExists(atPath:dest.path) {
                                try FileManager.default.removeItem(at:dest)
                            }
                            try FileManager.default.copyItem(at:readableURL,to:dest)
                        }
                        copiedDest = dest
                        copiedCandidate = candidate
                    } catch {
                        copyError = error
                    }
                }
                if let copyError { throw copyError }
                if let coordError { throw coordError }
                guard let finalDest = copiedDest else { throw CocoaError(.fileWriteUnknown) }
                Self.cleanupInboxCopyIfNeeded(url)
                let relPath = "\(targetFolder)/\(copiedCandidate)"
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.refresh()
                    if let existing = self.index?.files.first(where: { $0.relativePath == relPath }) {
                        self.open(existing)
                    } else if FileManager.default.fileExists(atPath:finalDest.path) {
                        self.open(Self.createdEntry(relPath,at:finalDest,root:root))
                    }
                }
            } catch {
                let message = error.localizedDescription
                await MainActor.run { [weak self] in
                    self?.error = message
                }
            }
        }
    }
    nonisolated private static func sanitizedIncomingStem(from url: URL) -> String {
        let rawBase = url.deletingPathExtension().lastPathComponent
        let decoded = rawBase.removingPercentEncoding ?? rawBase
        let cleanBase = String(decoded.map { "[]|#^/:\\*?\"<>".contains($0) || $0.isNewline ? "-" : $0 })
            .trimmingCharacters(in:CharacterSet(charactersIn:".").union(.whitespacesAndNewlines))
        let clamped = clampIncomingUTF8(cleanBase,maxBytes:180)
        return clamped.isEmpty ? UUID().uuidString.lowercased() : clamped
    }
    nonisolated private static func clampIncomingUTF8(_ text: String, maxBytes: Int) -> String {
        if text.utf8.count <= maxBytes { return text }
        var result = ""
        var byteCount = 0
        for ch in text {
            let chBytes = ch.utf8.count
            if byteCount + chBytes > maxBytes { break }
            result.append(ch)
            byteCount += chBytes
        }
        return result.trimmingCharacters(in:CharacterSet(charactersIn:".").union(.whitespacesAndNewlines))
    }
    nonisolated private static func cleanupInboxCopyIfNeeded(_ url: URL) {
        guard url.isFileURL,
              let docsURL = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first else { return }
        let inboxPath = docsURL.appendingPathComponent("Inbox",isDirectory:true).standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = inboxPath.hasSuffix("/") ? inboxPath : inboxPath + "/"
        let filePath = url.standardizedFileURL.resolvingSymlinksInPath().path
        if filePath.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at:url)
        }
    }
    nonisolated private static func normalizedAttachmentExtension(for url: URL, originalExt: String) -> String {
        var bytes: [UInt8] = []
        if let handle = try? FileHandle(forReadingFrom:url) {
            defer { try? handle.close() }
            if let slice = try? handle.read(upToCount:16) {
                bytes = Array(slice)
            }
        }
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return "jpg"
        }
        if bytes.count >= 4, bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            return "png"
        }
        if bytes.count >= 4, bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38 {
            return "gif"
        }
        if bytes.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return "webp"
        }
        if bytes.count >= 12,
           bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70,
           let brand = String(bytes:bytes[8..<12],encoding:.ascii),
           ["heic","heix","hevc","mif1","msf1"].contains(brand) {
            return "heic"
        }
        if bytes.count >= 2, bytes[0] == 0x42, bytes[1] == 0x4D {
            return "bmp"
        }
        if originalExt == "pic_hd" || originalExt == "pic" {
            return "jpg"
        }
        return originalExt
    }
    #if os(macOS)
    func pickBooksForLibrary() {
        guard index?.root != nil else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension:"epub"),.pdf].compactMap { $0 }
        panel.prompt = localized("导入书籍")
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        importBooksToLibrary(urls:panel.urls)
    }
    #endif
    func deleteBookFromLibrary(_ relativePath: String) {
        guard let root = index?.root else { return }
        let matchingTabIDs = tabs.filter { $0.path == relativePath }.map(\.id)
        for tabID in matchingTabIDs {
            closeTab(tabID)
        }
        if selected?.relativePath == relativePath {
            goHome()
        }
        let resolvedID = BookStore.resolvedBookID(for:relativePath,root:root)
        DocumentKernel.shared.notifyDelete(relativePath:relativePath,root:root)
        BookStore.deleteFromLibrary(relativePath:relativePath,root:root)
        TieredSearchEngine.shared.removeBook(bookID:resolvedID)
        bookLibraryRevision += 1
        refresh()
    }
    @Published private(set) var lastPageByModule: [String:String] = UserDefaults.standard.dictionary(forKey:"lastPageByModule") as? [String:String] ?? [:]
    func recordModuleLastPage(_ entry: VaultEntry) {
        guard let mod = module(containing:entry.relativePath),
              lastPageByModule[mod.id] != entry.relativePath else { return }
        lastPageByModule[mod.id] = entry.relativePath
        UserDefaults.standard.set(lastPageByModule,forKey:"lastPageByModule")
    }
    func lastReadPage(in module: PageModule) -> VaultEntry? {
        guard let path = lastPageByModule[module.id] else { return nil }
        return index?.files.first(where: { $0.relativePath == path && $0.ext == "md" })
    }
    static let sidebarWidths: ClosedRange<Double> = 200...420
    static let defaultSidebarWidth: Double = 256
    @Published var sidebarWidth: Double = { let stored = UserDefaults.standard.double(forKey:"sidebarWidth"); return stored == 0 ? AppModel.defaultSidebarWidth : min(max(stored,AppModel.sidebarWidths.lowerBound),AppModel.sidebarWidths.upperBound) }()
    func storeSidebarWidth() { UserDefaults.standard.set(sidebarWidth,forKey:"sidebarWidth") }
    @Published var fullScreen = false
    @Published var showingTrash = false { didSet { if showingTrash { showingMarket = false }; saveAppStage() } }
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
    @Published var anchor = "" { didSet { anchorRequest &+= 1 } }
    @Published private(set) var anchorRequest = 0
    var activeHeading: Int {
        get { chrome.activeHeading }
        set { if chrome.activeHeading != newValue { chrome.activeHeading = newValue } }
    }
    var commentTextLeft: CGFloat? {
        get { chrome.commentTextLeft }
        set { if chrome.commentTextLeft != newValue { chrome.commentTextLeft = newValue } }
    }
    var pdfPage: Int {
        get { chrome.pdfPage }
        set {
            if chrome.pdfPage != newValue { chrome.pdfPage = newValue }
            if selected?.ext == "pdf", let tab = activeTabID { tabMemory[tab,default:TabMemory()].pdfPage = newValue }
        }
    }
    var pdfZoomAction: Int {
        get { chrome.pdfZoomAction }
        set { if chrome.pdfZoomAction != newValue { chrome.pdfZoomAction = newValue } }
    }
    var pdfPageCount: Int {
        get { chrome.pdfPageCount }
        set { if chrome.pdfPageCount != newValue { chrome.pdfPageCount = newValue } }
    }
    @Published var fontSize: Double = UserDefaults.standard.double(forKey: "readingFontSize") == 0 ? 16 : UserDefaults.standard.double(forKey: "readingFontSize") {
        didSet { preferences.set(fontSize, forKey: "readingFontSize") }
    }
    @Published var widePage: Bool = UserDefaults.standard.bool(forKey: "widePage") {
        didSet { preferences.set(widePage, forKey: "widePage") }
    }
    enum ActiveOverlay: Equatable { case jump, search, ai, settings, stickers }
    @Published var showBacklinks: Bool = UserDefaults.standard.bool(forKey:"showBacklinks") {
        didSet { preferences.set(showBacklinks,forKey:"showBacklinks") }
    }
    @Published var activeOverlay: ActiveOverlay? {
        didSet {
            if activeOverlay != nil, editingStickers { editingStickers = false }
            if oldValue == .ai, activeOverlay != .ai {
                aiSummaryTask?.cancel(); aiSummaryTask = nil
                aiSummaryTitle = nil; aiSummaryLoading = false
            }
        }
    }
    var showingSettings: Bool {
        get { activeOverlay == .settings }
        set { if newValue { activeOverlay = .settings } else if activeOverlay == .settings { activeOverlay = nil } }
    }
    var showingStickerLibrary: Bool {
        get { activeOverlay == .stickers }
        set { if newValue { activeOverlay = .stickers } else if activeOverlay == .stickers { activeOverlay = nil } }
    }
    var showingJump: Bool {
        get { activeOverlay == .jump }
        set { if newValue { activeOverlay = .jump } else if activeOverlay == .jump { activeOverlay = nil } }
    }
    var showingSearch: Bool {
        get { activeOverlay == .search }
        set { if newValue { activeOverlay = .search } else if activeOverlay == .search { activeOverlay = nil } }
    }
    @Published var stickerLibraryRevision = 0
    @Published var bookLibraryRevision = 0
    let stickerState = StickerEditorState()
    var stickers: [HomepageSticker] {
        get { stickerState.stickers }
        set { stickerState.stickers = newValue }
    }
    var editingStickers: Bool {
        get { stickerState.editing }
        set { stickerState.setEditing(newValue) }
    }
    func zoomIn() { fontSize = min(28, fontSize + 1) }
    func zoomOut() { fontSize = max(12, fontSize - 1) }
    func resetZoom() { fontSize = 16 }
    func toggleWidePage() { widePage.toggle() }
    private var searchCache: [String:String] = [:] { didSet { searchRevision &+= 1 } }
    func cachedSearchText(for path: String) -> String { searchCache[path] ?? "" }
    private var searchFolded: [String:NSString] = [:]
    private var rawLinksByFile: [String:[String]] = [:]
    private(set) var searchRevision = 0
    private(set) var externalSearchRevision = 0
    private var silentRefreshRunning = false
    private var lastSilentRefresh = Date.distantPast
    private var vaultSearchToken = UUID()
    private var matchMemo: (scope: String, query: String, result: [VaultEntry])?
    private var foldedPaths: (generation: Int, paths: [String:String]) = (-1,[:])
    private var foldedTitles: (generation: Int, titles: [String:String]) = (-1,[:])
    private var searchStamps: [String:FileStamp] = [:]
    private var searchSaves: [String:String] = [:]
    var editorSnapshot: ((@escaping (Result<EditorSnapshot, Error>) -> Void) -> Void)?
    var editorFocus: (() -> Void)?
    var editorSelection: (anchor: Int, head: Int)?
    var pendingEditorSelection: (anchor: Int, head: Int)?
    var dirty: Bool {
        guard let selected, selected.ext == "md", isDraft || !isReadOnly(selected.relativePath) else { return false }
        if isDraft {
            if let savedDraftContent { return !draftContent.sameBytes(savedDraftContent) }
            return !draftTitle.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !text.isEmpty
        }
        return !text.sameBytes(originalText)
    }
    var markdownCount: Int { index?.files.filter { $0.ext == "md" }.count ?? 0 }
    static let images = MediaKinds.images
    static let videos = MediaKinds.videos
    private struct TextFacts { let text: String; let headings: [(level: Int,title: String)]; let count: Int }
    private var textFacts: TextFacts?
    private var facts: TextFacts {
        if let textFacts { return textFacts }
        let tab = activeTabID
        if let tab, let kept = tabMemory[tab]?.facts, kept.text.sameBytes(text) { textFacts = kept; return kept }
        let facts = TextFacts(text:text,headings:MarkdownKnowledge.headings(in:text),count:text.count); textFacts = facts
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
        let folded = Self.searchFold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let hidden = hiddenFolders
        let scopeKey = "\(hidden.joined(separator:"\n"))|\(indexGeneration)|\(searchRevision)"
        var candidates: [VaultEntry]
        if let memo = matchMemo, memo.scope == scopeKey, folded.hasPrefix(memo.query) {
            if memo.query == folded { return memo.result }
            candidates = memo.result
        } else {
            let homes = moduleHomes
            candidates = index.files.filter { file in
                if homes.contains(file.relativePath) { return false }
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
    init(loadInitialVault: Bool = true, preferences: UserDefaults = .standard, pagesRoot: URL? = nil, trashNow: @escaping () -> Date = Date.init, autosaveDelay: TimeInterval = 0.5, attachmentCleanupDelay: TimeInterval = 2) {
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
        self.widePage = preferences.bool(forKey:"widePage")
        if preferences.double(forKey:"readingFontSize") != 0 { self.fontSize = preferences.double(forKey:"readingFontSize") }
        self.pagesBackupPath = preferences.string(forKey:"pagesBackupPath")
        if pagesRootOverride == nil { PageComments.baseStore = .standard; PageComments.history = .standard }
        guard loadInitialVault else { return }
        watchOpenPage()
        idleTabTimer = Timer.scheduledTimer(withTimeInterval:60,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeIdleTabs() }
        }
        idleTabTimer?.tolerance = 15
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
        _ = closeSplit()
        for scope in accessURLs where scope.standardizedFileURL.path != url.standardizedFileURL.path { scope.stopAccessingSecurityScopedResource() }
        accessURLs.removeAll { $0.standardizedFileURL.path != url.standardizedFileURL.path }
        pageStorageRoot = url
        let request = UUID(); loadID = request; openID = UUID(); loading = true; statusValue = .readingPages
        if let savedBook = preferences.string(forKey:"lastOpenBook:" + url.path), !savedBook.isEmpty {
            let bookURL = url.appendingPathComponent(savedBook)
            if FileManager.default.fileExists(atPath:bookURL.path) {
                restoringSession = true
                let storedMod = preferences.string(forKey:"activeModule:" + url.path)
                if let storedMod, modules.contains(where: { $0.id == storedMod }) {
                    activeModuleID = storedMod
                }
                selected = Self.createdEntry(savedBook,at:bookURL,root:url)
                restoringSession = false
            }
        }
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                Self.foldMetadataConflicts(url)
                let newIndex = try VaultIndex(root:url)
                DispatchQueue.main.async {
                    guard self.loadID == request else { return }
                    let preservedBook = (self.selected?.ext == "epub" || self.selected?.ext == "pdf") ? self.selected : nil
                    self.restoringSession = true
                    self.index = newIndex
                    if preservedBook == nil {
                        self.selected = nil; self.text = ""; self.originalText = ""; self.clearDraftState(); self.editorDocumentID = UUID()
                    }
                    self.query = ""; self.insertion = nil; self.loading = false
                    self.showingTrash = false; self.showingMarket = false; self.loadModules(preserveActiveModule:preservedBook != nil); self.rebuildSearch(); self.statusValue = .openedPages(newIndex.files.count)
                    self.refreshTrash(); self.restoreTabs(openActive:preservedBook == nil)
                    if let preservedBook {
                        if self.selected?.id != preservedBook.id {
                            self.selected = preservedBook
                        }
                        #if os(macOS)
                        if self.activeModuleID == nil {
                            self.activeModuleID = self.booksModule?.id
                        }
                        #endif
                        if !self.tabs.contains(where: { $0.path == preservedBook.relativePath }) {
                            let tab = PageTab(path:preservedBook.relativePath)
                            self.tabs.append(tab)
                            self.activeTabID = tab.id
                        } else if let existing = self.tabs.first(where: { $0.path == preservedBook.relativePath }) {
                            self.activeTabID = existing.id
                        }
                    }
                    self.restoringSession = false
                    self.saveAppStage()
                }
            } catch { DispatchQueue.main.async { guard self.loadID == request else { return }; self.loading = false; self.error = self.localizedError(error) } }
        }
    }
    @Published var movingToICloud = false
    @Published var pagesBackupPath: String?
    var canMoveToICloud: Bool {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath:iCloudTarget.path,isDirectory:&directory), directory.boolValue, let root = index?.root ?? pageStorageRoot else { return false }
        return !VaultIndex.contains(root,in:iCloudTarget) && root.standardizedFileURL.path != iCloudTarget.standardizedFileURL.path
    }
    var iCloudTarget = PagesStorage.iCloudDocuments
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
    nonisolated private static func foldMetadataConflicts(_ root: URL) {
        guard CloudFiles.isSynced(root) else { return }
        try? MetadataMerge.resolveConflicts(at:root.appendingPathComponent(PageOrganizer.orderFileName)) { current,other in
            let decoder = JSONDecoder(), encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
            return try encoder.encode(MetadataMerge.order(try decoder.decode([String:[String]].self,from:current),try decoder.decode([String:[String]].self,from:other)))
        }
        try? MetadataMerge.resolveConflicts(at:root.appendingPathComponent(ModuleStore.fileName)) { current,other in ModuleStore.mergedData(current,other) ?? current }
    }
    deinit {
        trashTimer?.invalidate(); cleanupTimer?.invalidate(); diskTimer?.invalidate(); idleTabTimer?.invalidate()
        autosaveTask?.cancel(); splitSaveTask?.cancel(); aiSummaryTask?.cancel()
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        for scope in accessURLs { scope.stopAccessingSecurityScopedResource() }
    }

    var refreshPending = false
    @Published var commentsRefreshGeneration = 0
    private var diskTimer: Timer?
    private var diskCheckRunning = false
    private var activationObserver: NSObjectProtocol?
    private func watchOpenPage() {
        diskTimer = Timer.scheduledTimer(withTimeInterval:5.0,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.services.isActive == true { self?.checkOpenPageOnDisk() } }
        }
        diskTimer?.tolerance = 1.5
        activationObserver = NotificationCenter.default.addObserver(forName:services.becameActive,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkOpenPageOnDisk()
                self?.refreshSilently()
            }
        }
    }
    func checkOpenPageOnDisk() {
        guard !diskCheckRunning, !isDraft, !loading, let entry = selected, entry.ext == "md", let tab = activeTabID,
              tabs.contains(where: { $0.id == tab && $0.path == entry.relativePath }) else { return }
        let known = tabMemory[tab]?.stamp, knownComments = tabMemory[tab]?.commentsStamp, root = index?.root, documentID = editorDocumentID, readOnly = isReadOnly(entry.relativePath)
        diskCheckRunning = true
        DispatchQueue.global(qos:.utility).async {
            if let root, entry.ext == "md", !readOnly,
               let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at:entry.url), !conflicts.isEmpty {
                _ = try? PageMerge.resolveConflicts(at:entry.url,base:PageBases.standard.read(root:root,path:entry.relativePath),allowedRoot:root)
            }
            let current = FileStamp(of:entry.url)
            let currentComments = FileStamp(of:PageComments.sidecar(of:entry.url))
            let commentsChanged = currentComments != knownComments
            var disk: String?
            if current != nil, current != known { disk = try? VaultFileIO.readMarkdownSynced(at:entry.url,allowedRoot:root,timeout:30) }
            DispatchQueue.main.async {
                self.diskCheckRunning = false
                if commentsChanged, self.editorDocumentID == documentID, self.activeTabID == tab, self.selected?.relativePath == entry.relativePath, !self.loading {
                    self.tabMemory[tab,default:TabMemory()].commentsStamp = currentComments
                    self.commentsRefreshGeneration &+= 1
                }
                guard let disk, self.editorDocumentID == documentID, self.activeTabID == tab, self.selected?.relativePath == entry.relativePath, !self.loading else { return }
                if disk.sameBytes(self.originalText) { self.tabMemory[tab]?.stamp = current; return }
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
        guard selected?.ext == "md", !loading, !selectedIsReadOnly else { return }
        guard dirty else {
            statusValue = isDraft && draftFile == nil ? .ready : .saved(Date())
            return
        }
        if case .saving = statusValue {} else { statusValue = .saving }
        let documentID = editorDocumentID, path = selected?.relativePath, root = index?.root
        let delay = UInt64(autosaveDelay * 1_000_000_000)
        autosaveTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds:delay) } catch { return }
            guard let self, !Task.isCancelled, !self.loading,
                  self.editorDocumentID == documentID, self.selected?.relativePath == path, self.index?.root == root else { return }
            self.autosaveTask = nil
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
            guard self.leavePage(), self.closeSplit() else { return }
            self.clearOpenDocument(); self.showingTrash = true
            self.refreshTrash(); self.statusValue = .ready
        }
    }
    private func clearOpenDocument() {
        let previous = selected
        openID = UUID(); selected = nil; text = ""; originalText = ""; clearDraftState()
        insertion = nil; anchor = ""; loading = false; pdfPage = 1; pdfPageCount = 0; pdfZoomAction = 0
        imageViewerOpen = false; activeHeading = -1; commentTextLeft = nil; editorDocumentID = UUID()
        if let previous {
            DocumentKernel.shared.notifyDidClose(relativePath:previous.relativePath,root:index?.root ?? pageStorageRoot,model:self)
        }
    }
    func delete(_ entry: VaultEntry, completion: ((Bool) -> Void)? = nil) {
        guard let root = index?.root, !isReadOnly(entry.relativePath) else { completion?(false); return }
        let affectsSelection = deletionAffectsSelection(entry)
        let action = {
            guard self.index?.root == root, self.saveSplit() else { completion?(false); return }
            if affectsSelection, !self.saveBeforeLeaving() { completion?(false); return }
            do {
                let epubPaths: [String]
                if entry.isDirectory {
                    let prefix = entry.relativePath + "/"
                    epubPaths = (self.index?.files ?? []).filter {
                        !$0.isDirectory && $0.ext == "epub" && ($0.relativePath == entry.relativePath || $0.relativePath.hasPrefix(prefix))
                    }.map(\.relativePath)
                } else if entry.ext == "epub" {
                    epubPaths = [entry.relativePath]
                } else {
                    epubPaths = []
                }
                let epubBookIDs = epubPaths.map { BookStore.resolvedBookID(for:$0,root:root) }
                let trash = try PageTrash(root:root,nowDate:self.trashNow)
                try trash.moveToTrash(relativePath:entry.relativePath)
                for bookID in epubBookIDs {
                    TieredSearchEngine.shared.removeBook(bookID:bookID)
                    BookStore.flushPendingProgress(for:bookID,sync:false)
                }
                self.loadID = UUID(); self.openID = UUID(); self.loading = false
                let activeIndex = self.tabs.firstIndex(where: { $0.id == self.activeTabID })
                self.tabs.removeAll { tab in (affectsSelection && tab.id == self.activeTabID) || tab.path.map { $0 == entry.relativePath || $0.hasPrefix(entry.relativePath + "/") } == true }
                if !self.tabs.contains(where: { $0.id == self.activeTabID }) { self.activeTabID = nil }
                if affectsSelection { self.clearOpenDocument() }
                self.searchRemoved(entry.relativePath)
                DocumentKernel.shared.notifyDelete(relativePath:entry.relativePath,root:root)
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
        guard (try? entry.url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true else { return false }
        let target = entry.url.standardizedFileURL.resolvingSymlinksInPath().pathComponents.map { $0.precomposedStringWithCanonicalMapping }
        let current = selected.url.standardizedFileURL.resolvingSymlinksInPath().pathComponents.map { $0.precomposedStringWithCanonicalMapping }
        return current == target || (entry.isDirectory && current.count > target.count && Array(current.prefix(target.count)) == target)
    }
    @Published var renamingPath: String? { didSet { if renamingPath != nil { renamingSession = UUID() } } }
    private(set) var renamingSession = UUID()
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
    private static func isValidSingleName(_ name: String, ending: String = "", maxUTF8: Int = 245) -> Bool {
        guard !name.isEmpty, !name.hasPrefix("."), name != "..",
              !name.contains(where: { "/:\\\0".contains($0) || $0.isNewline }) else { return false }
        for scalar in name.unicodeScalars where CharacterSet.controlCharacters.contains(scalar) { return false }
        return (name + ending).precomposedStringWithCanonicalMapping.utf8.count <= maxUTF8
    }
    func startRenaming(_ entry: VaultEntry) {
        guard !isReadOnly(entry.relativePath) else { return }
        renamingPath = entry.relativePath
    }
    nonisolated static func editableName(_ entry: VaultEntry) -> String {
        !entry.isDirectory && ["md",ComponentStore.fileExtension].contains(entry.ext) ? (entry.name as NSString).deletingPathExtension : entry.name
    }
    func finishRenaming(_ path: String, to typed: String?) {
        guard renamingPath == path else { return }
        renamingPath = nil
        guard !isReadOnly(path), let typed, let root = index?.root, let entry = index.flatMap({ Self.entry(path,in:$0.entries) }) else { return }
        var name = typed.trimmingCharacters(in:.whitespacesAndNewlines)
        guard name != Self.editableName(entry) else { return }
        let ending = !entry.isDirectory && ["md",ComponentStore.fileExtension].contains(entry.ext) ? "." + entry.ext : ""
        let page = !ending.isEmpty
        if page, name.lowercased().hasSuffix(ending) { name = String(name.dropLast(ending.count)).trimmingCharacters(in:.whitespaces) }
        guard Self.isValidSingleName(name,ending:ending) else {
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
                guard let beforeIndex = self.index else { return }
                let newIndex = beforeIndex.renaming(path,to:newPath)
                self.searchMoved(from:path,to:newPath)
                DocumentKernel.shared.notifyRenameOrMove(from:path,to:newPath,root:root)
                self.rewriteVaultLinks(from:path,to:newPath,before:beforeIndex,after:newIndex)
                self.index = newIndex; self.rebuildSearch(); self.rescanInBackground(root)
                if affectsSelection, let openPath, openPath == path || openPath.hasPrefix(path + "/"),
                   let file = newIndex.files.first(where: { $0.relativePath == newPath + openPath.dropFirst(path.count) }) {
                    self.open(file,skipConfirmation:true,fromDisk:true)
                }
            } catch { self.error = self.localizedError(error) }
        }
        if affectsSelection { withEditorSnapshot(action) } else { action() }
    }
    let drag = SidebarDragState()
    var sidebarDrop: SidebarDropHighlight? { drag.highlight }
    var draggingPath: String?
    func setSidebarDrop(_ highlight: SidebarDropHighlight?) { if highlight == nil || !dropSettling { drag.set(highlight) } }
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
                        let newIndex = self.indexGeneration == generation ? moved : current.moving(relativePath,to:newPath)
                        if self.loadID == request { self.loading = false }
                        guard newPath != relativePath else { self.index = newIndex; return }
                        if entry.isDirectory { self.moveFolderStates(from:relativePath,to:newPath); self.moduleFolderMoved(from:relativePath,to:newPath); self.componentSourcesMoved(from:relativePath,to:newPath) }
                        self.roadmapPagesMoved(from:relativePath,to:newPath)
                        self.remapTabs(from:relativePath,to:newPath); self.searchMoved(from:relativePath,to:newPath)
                        DocumentKernel.shared.notifyRenameOrMove(from:relativePath,to:newPath,root:root)
                        self.rewriteVaultLinks(from:relativePath,to:newPath,before:before,after:newIndex)
                        self.index = newIndex; self.rebuildSearch()
                        if affectsSelection, let openPath, newPath != relativePath {
                            let moved = openPath == relativePath ? newPath : newPath + openPath.dropFirst(relativePath.count)
                            if let file = newIndex.files.first(where: { $0.relativePath == moved }) { self.open(file,skipConfirmation:true,fromDisk:true) }
                        }
                    case .failure(let error): self.error = self.localizedError(error)
                    }
                }
            }
        }
        if affectsSelection { withEditorSnapshot(action) } else { action() }
    }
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
    nonisolated private static func extractLinkTargets(_ text: String) -> [String] {
        guard text.contains("[") else { return [] }
        return MarkdownKnowledge.links(in:text).compactMap { $0.target.isEmpty ? nil : $0.target }
    }
    private var searchTask: Task<Void, Never>?
    func rebuildSearch() {
        searchTask?.cancel()
        let request = UUID(); searchID = request; searchSaves = [:]
        guard let index else { searchCache = [:]; searchFolded = [:]; rawLinksByFile = [:]; searchStamps = [:]; externalSearchRevision &+= 1; return }
        let previous = searchCache, previousStamps = searchStamps, previousLinks = rawLinksByFile
        nonisolated(unsafe) let previousFolded = searchFolded
        searchTask = Task.detached(priority:.utility) {
            var cache: [String:String] = [:], folded: [String:NSString] = [:], links: [String:[String]] = [:], stamps: [String:FileStamp] = [:]
            var batch: [String:String] = [:], foldedBatch: [String:NSString] = [:], linksBatch: [String:[String]] = [:]
            func publish(_ texts: [String:String], _ foldedTexts: [String:NSString], _ linkBatch: [String:[String]]) {
                nonisolated(unsafe) let foldedCopy = foldedTexts
                DispatchQueue.main.async {
                    guard self.searchID == request else { return }
                    for (k,v) in foldedCopy where self.searchSaves[k] == nil { self.searchFolded[k] = v }
                    for (k,v) in linkBatch where self.searchSaves[k] == nil { self.rawLinksByFile[k] = v }
                    for (k,v) in texts where self.searchSaves[k] == nil { self.searchCache[k] = v }
                    self.externalSearchRevision &+= 1
                    self.objectWillChange.send()
                }
            }
            for file in index.files where file.ext == "md" && file.size < 2_000_000 {
                if Task.isCancelled { return }
                let stamp = FileStamp(file)
                if let text = previous[file.id], previousStamps[file.id] == stamp {
                    cache[file.id] = text
                    folded[file.id] = previousFolded[file.id] ?? Self.searchFold(text) as NSString
                    links[file.id] = previousLinks[file.id] ?? Self.extractLinkTargets(text)
                    stamps[file.id] = stamp
                    continue
                }
                guard !CloudFiles.isNotDownloaded(file.url), let value = try? VaultFileIO.readMarkdown(at:file.url,allowedRoot:index.root) else { continue }
                let foldedValue = Self.searchFold(value) as NSString
                let linkTargets = Self.extractLinkTargets(value)
                cache[file.id] = value; folded[file.id] = foldedValue; links[file.id] = linkTargets; stamps[file.id] = stamp
                batch[file.id] = value; foldedBatch[file.id] = foldedValue; linksBatch[file.id] = linkTargets
                if batch.count >= 1000 { publish(batch,foldedBatch,linksBatch); batch = [:]; foldedBatch = [:]; linksBatch = [:] }
            }
            if Task.isCancelled { return }
            nonisolated(unsafe) let finalFolded = folded
            DispatchQueue.main.async {
                guard self.searchID == request else { return }
                var mergedFolded = finalFolded
                for (id,text) in self.searchSaves {
                    cache[id] = text
                    mergedFolded[id] = Self.searchFold(text) as NSString
                    links[id] = Self.extractLinkTargets(text)
                    stamps[id] = nil
                }
                self.searchFolded = mergedFolded
                self.rawLinksByFile = links
                self.searchCache = cache; self.searchStamps = stamps; self.searchSaves = [:]
                self.externalSearchRevision &+= 1
                self.objectWillChange.send()
            }
        }
    }
    private func searchMoved(from old: String, to new: String) {
        let inside = old + "/"
        let keys = searchCache.keys.compactMap { key -> (String,String)? in
            if key.utf8.elementsEqual(old.utf8) { return (key,new) }
            return key.utf8.starts(with:inside.utf8) ? (key,new + key.dropFirst(old.count)) : nil
        }
        guard !keys.isEmpty else { return }
        var cache = searchCache, folded = searchFolded, links = rawLinksByFile, stamps = searchStamps
        for (key,path) in keys {
            cache[path] = cache.removeValue(forKey:key)
            folded[path] = folded.removeValue(forKey:key)
            links[path] = links.removeValue(forKey:key)
            stamps[path] = stamps.removeValue(forKey:key)
            TieredSearchEngine.shared.renameVaultDocument(from:key,to:path)
        }
        searchFolded = folded; rawLinksByFile = links; searchStamps = stamps; searchCache = cache
        externalSearchRevision &+= 1
    }
    private func searchRemoved(_ prefix: String) {
        let inside = prefix + "/"
        let doomed = searchCache.keys.filter { $0 == prefix || $0.hasPrefix(inside) }
        guard !doomed.isEmpty else { return }
        for key in doomed {
            searchFolded.removeValue(forKey:key)
            rawLinksByFile.removeValue(forKey:key)
            searchStamps.removeValue(forKey:key)
            searchSaves.removeValue(forKey:key)
            searchCache.removeValue(forKey:key)
            TieredSearchEngine.shared.removeVaultDocument(docID:key)
        }
        externalSearchRevision &+= 1
    }
    private func searchSaved(_ id: String, _ text: String) {
        searchFolded[id] = Self.searchFold(text) as NSString
        rawLinksByFile[id] = Self.extractLinkTargets(text)
        searchCache[id] = text; searchStamps[id] = nil; searchSaves[id] = text
        let title = ((id as NSString).lastPathComponent as NSString).deletingPathExtension
        TieredSearchEngine.shared.updateVaultDocument(docID:id,title:title,body:text)
        if id != currentPagePath { externalSearchRevision &+= 1 }
    }
    func refreshSilently(force: Bool = false) {
        guard !loading, !silentRefreshRunning, let current = index else { return }
        let now = Date()
        if !force, now.timeIntervalSince(lastSilentRefresh) < 2.0 { return }
        silentRefreshRunning = true
        lastSilentRefresh = now
        let root = current.root
        let oldStamps = Dictionary(current.files.map { ($0.relativePath, FileStamp($0)) }, uniquingKeysWith: { first, _ in first })
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let refreshed = try? VaultIndex(root:root)
            let changed: Bool
            if let refreshed {
                let newStamps = Dictionary(refreshed.files.map { ($0.relativePath, FileStamp($0)) }, uniquingKeysWith: { first, _ in first })
                changed = newStamps != oldStamps
            } else {
                changed = false
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.silentRefreshRunning = false
                guard changed, let refreshed, self.index?.root == root else { return }
                self.index = refreshed
                self.bookLibraryRevision += 1
                self.rebuildSearch()
            }
        }
    }
    func refresh() {
        guard ensurePageStorage(), let root = index?.root else { return }
        let request = UUID(); loadID = request; loading = true
        DispatchQueue.global(qos:.userInitiated).async {
            do { let refreshed = try VaultIndex(root:root); DispatchQueue.main.async { guard self.loadID == request else { return }; self.index = refreshed; self.bookLibraryRevision += 1; self.rebuildSearch(); self.loading = false; self.statusValue = .refreshed; self.refreshTrash() } }
            catch { DispatchQueue.main.async { guard self.loadID == request else { return }; self.loading = false; self.error = self.localizedError(error) } }
        }
    }
    @discardableResult func saveBeforeLeaving() -> Bool {
        cancelAutosave()
        return !dirty || save()
    }
    func withEditorSnapshot(_ action: @escaping () -> Void, onFailure: (() -> Void)? = nil) {
        guard selected?.ext == "md", let requestSnapshot = editorSnapshot else { action(); return }
        let hadAutosave = autosaveTask != nil
        cancelAutosave()
        let fail = {
            if hadAutosave || self.dirty { self.scheduleAutosave() }
            onFailure?()
        }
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
                  self.openID == expectedOpenID, self.loadID == expectedLoadID else { fail(); return }
            switch result {
            case .success(let snapshot):
                guard snapshot.currentPath == expectedPath else {
                    self.error = self.localized("编辑器仍在切换笔记，请稍后重试。"); fail(); return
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
                    fail(); return
                }
                self.error = self.localized("无法读取编辑器中的最新内容，已取消操作。\n%@",self.localizedError(error))
                fail()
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
    func saveFromEditor() {
        _ = saveSplit()
        withEditorSnapshot { _ = self.save() }
    }
    func open(_ entry: VaultEntry, fragment: String = "", skipConfirmation: Bool = false, fromDisk: Bool = false, inPlace: Bool = true) {
        if let module = modules.first(where: { $0.home == entry.relativePath && moduleHomes.contains(entry.relativePath) }) {
            if fragment.hasPrefix("node:") { RoadmapFocus.pending[entry.relativePath] = String(fragment.dropFirst(5)); roadmapRevision &+= 1 }
            showModuleHome(module.id); return
        }
        guard !entry.isDirectory, entry.relativePath != currentPagePath || skipConfirmation else { return }
        openID = UUID()
        if skipConfirmation { openAfterSnapshot(entry,fragment:fragment,skipConfirmation:true,fromDisk:fromDisk,inPlace:inPlace) }
        else { withEditorSnapshot { self.openAfterSnapshot(entry,fragment:fragment,skipConfirmation:false,fromDisk:fromDisk,inPlace:inPlace) } }
    }
    private func openAfterSnapshot(_ entry: VaultEntry, fragment: String, skipConfirmation: Bool, fromDisk: Bool, inPlace: Bool = true) {
        guard skipConfirmation || leavePage() else { return }
        if entry.relativePath == splitPath { guard closeSplit() else { return } }
        showingTrash = false; showingMarket = false
        let tab = tabs.first(where: { $0.path == entry.relativePath })?.id ?? (isDraft && draftFile == nil || inPlace ? activeTabID ?? tabs.first?.id : nil)
        let needsText = entry.ext == "md" || Self.textExtensions.contains(entry.ext)
        let request = UUID(); openID = request
        let root = index?.root, readOnly = isReadOnly(entry.relativePath)
        if CloudFiles.isNotDownloaded(entry.url) { fetchThenOpen(entry,fragment:fragment,inPlace:inPlace,request:request); return }
        if !needsText { install(entry,content:"",fragment:fragment,tab:tab); return }
        guard entry.size < 20_000_000 else { error = localized("文件较大，无法作为文本打开。"); return }
        if !fromDisk, let tab, tabs.contains(where: { $0.id == tab && $0.path == entry.relativePath }), let kept = tabMemory[tab]?.text {
            install(entry,content:kept,fragment:fragment,tab:tab)
            verifyKeptText(entry,tab:tab,text:kept)
            return
        }
        if !fromDisk, entry.ext == "md", let cached = searchCache[entry.id], let cachedStamp = searchStamps[entry.id], cachedStamp == FileStamp(entry) {
            install(entry,content:cached,fragment:fragment,tab:tab)
            keepFrontText(cached,stamp:cachedStamp)
            if let tab = activeTabID { verifyKeptText(entry,tab:tab,text:cached) }
            return
        }
        loading = true; statusValue = .opening(entry.name)
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                if let root, !readOnly { _ = try? PageMerge.resolveConflicts(at:entry.url,base:PageBases.standard.read(root:root,path:entry.relativePath),allowedRoot:root) }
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
        let previous = selected
        showInTab(tab,path:entry.relativePath)
        followModule(to:entry.relativePath)
        selected = entry; text = Self.body(content,entry); originalText = content; typedTitle = nil; clearDraftState(); anchor = fragment
        if entry.ext == "md" {
            rememberBase(content,of:entry)
            if !restoringSession { recordOpenedMarkdown(entry.relativePath) }
        }
        pdfPage = fragment.hasPrefix("page=") ? (Int(fragment.dropFirst(5)) ?? 1) : (activeTabID.flatMap { tabMemory[$0]?.pdfPage } ?? 1)
        pdfPageCount = 0; pdfZoomAction = 0; imageViewerOpen = false; activeHeading = -1; commentTextLeft = nil
        insertion = nil; loading = false; status = entry.relativePath; editorDocumentID = UUID()
        if let previous, previous.relativePath != entry.relativePath {
            DocumentKernel.shared.notifyDidClose(relativePath:previous.relativePath,root:index?.root ?? pageStorageRoot,model:self)
        }
        DocumentKernel.shared.notifyWillOpen(entry:entry,fragment:fragment,model:self)
        if dirty { scheduleAutosave() }
    }
    private func rememberBase(_ text: String, of entry: VaultEntry) {
        guard pagesRootOverride == nil, let root = index?.root else { return }
        let path = entry.relativePath
        DispatchQueue.global(qos:.utility).async { PageBases.standard.store(text,root:root,path:path) }
    }
    private func keepFrontText(_ text: String, stamp: FileStamp?) {
        guard let tab = activeTabID else { return }
        tabMemory[tab,default:TabMemory()].text = text; tabMemory[tab]?.stamp = stamp
    }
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
                self.originalText = disk; self.text = Self.body(disk,entry); self.status = entry.relativePath; self.refreshPending = true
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
            guard self.leavePage(), self.closeSplit() else { return }
            self.clearOpenDocument(); self.showingTrash = false; self.showingMarket = false; self.statusValue = .ready
            self.activeModuleID = nil; self.query = ""
        }
    }
    private var tabsKey: String { "openTabs:" + (index?.root.path ?? "") }
    private var activeTabKey: String { "activeTab:" + (index?.root.path ?? "") }
    private var tabViewsKey: String { "tabViews:" + (index?.root.path ?? "") }
    private var appStageKey: String { "appStage:" + ((index?.root ?? pageStorageRoot)?.path ?? "") }
    private var lastBookKey: String { "lastOpenBook:" + ((index?.root ?? pageStorageRoot)?.path ?? "") }
    private var lastMarkdownPathKey: String { "lastOpenedMarkdownPath:" + ((index?.root ?? pageStorageRoot)?.path ?? "") }
    private var lastMarkdownDateKey: String { "lastOpenedMarkdownAt:" + ((index?.root ?? pageStorageRoot)?.path ?? "") }
    private var splitStateKey: String { "splitState:" + (index?.root.path ?? "") }
    private var restoringSession = false

    var lastOpenedMarkdown: (path: String, date: Date)? {
        guard let path = preferences.string(forKey:lastMarkdownPathKey), !path.isEmpty else { return nil }
        let ts = preferences.double(forKey:lastMarkdownDateKey)
        guard ts > 0 else { return nil }
        return (path,Date(timeIntervalSince1970:ts))
    }

    private func recordOpenedMarkdown(_ path: String, at date: Date = Date()) {
        guard index != nil || pageStorageRoot != nil else { return }
        preferences.set(path,forKey:lastMarkdownPathKey)
        preferences.set(date.timeIntervalSince1970,forKey:lastMarkdownDateKey)
    }

    private func saveAppStage() {
        guard index != nil || pageStorageRoot != nil, !loading, !restoringSession else { return }
        let stage: String
        if showingTrash { stage = "trash" }
        else if selected != nil { stage = "page" }
        else { stage = "home" }
        preferences.set(stage,forKey:appStageKey)
        if let sel = selected, sel.ext == "epub" {
            preferences.set(sel.relativePath,forKey:lastBookKey)
        } else {
            preferences.removeObject(forKey:lastBookKey)
        }
    }

    func saveSplitState() {
        guard index != nil, !restoringSession else { return }
        if let splitPath {
            let payload: [String:Any] = ["path":splitPath,"fraction":Double(splitFraction),"onLeft":splitOnLeft]
            preferences.set(payload,forKey:splitStateKey)
        } else {
            preferences.removeObject(forKey:splitStateKey)
        }
    }

    private func saveTabs() {
        guard index != nil, !restoringSession else { return }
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
        let restored = (preferences.stringArray(forKey:tabsKey) ?? []).filter { path in
            (files.contains(path) || (path.lowercased().hasSuffix(".epub") && FileManager.default.fileExists(atPath:index.root.appendingPathComponent(path).path))) && !homes.contains(path) && seen.insert(path).inserted
        }
        tabs = restored.map { PageTab(path:$0) }
        for tab in tabs {
            guard let path = tab.path, let view = views[path], view.count == 4, view.allSatisfy({ $0.isFinite && abs($0) < 1e12 }) else { continue }
            tabMemory[tab.id] = TabMemory(view:EditorViewState(anchor:max(0,Int(view[0])),head:max(0,Int(view[1])),scrollPosition:max(0,Int(view[2])),scrollOffset:view[3]))
        }
        let chosenTab = active.flatMap { path in tabs.first(where: { $0.path == path }) } ?? tabs.last
        activeTabID = chosenTab?.id
        saveTabViews()
        guard openActive else { return }
        let savedStage = preferences.string(forKey:appStageKey) ?? (chosenTab != nil ? "page" : "home")
        switch savedStage {
        case "books":
            if let mod = booksModule { activeModuleID = mod.id }
            bookLibraryRevision += 1
        case "trash":
            showingTrash = true
        case "home":
            break
        default:
            if let tab = chosenTab {
                selectTab(tab.id)
                if let sp = preferences.dictionary(forKey:splitStateKey),
                   let spPath = sp["path"] as? String,
                   let spEntry = index.files.first(where: { $0.relativePath == spPath }) {
                    if let frac = sp["fraction"] as? Double { splitFraction = min(max(frac,0.2),0.8) }
                    if let onLeft = sp["onLeft"] as? Bool { splitOnLeft = onLeft }
                    openInSplit(spEntry)
                }
            }
        }
    }
    private func showInTab(_ id: UUID?, path: String?) {
        guard let id, let i = tabs.firstIndex(where: { $0.id == id }) else { let tab = PageTab(path:path); tabs.append(tab); activeTabID = tab.id; return }
        if tabs[i].path != path { tabs[i].path = path; tabMemory[id] = nil }
        if activeTabID != id { activeTabID = id }
    }
    private func remapTabs(from old: String, to new: String) {
        let move = { (path: String) in path == old || path.hasPrefix(old + "/") ? new + path.dropFirst(old.count) : path }
        if old != new {
            backHistory = backHistory.map(move); forwardHistory = forwardHistory.map(move); lastVisited = lastVisited.map(move)
            var updatedLast = lastPageByModule
            var changedLast = false
            for (mod, path) in updatedLast {
                let next = move(path)
                if next != path { updatedLast[mod] = next; changedLast = true }
            }
            if changedLast {
                lastPageByModule = updatedLast
                UserDefaults.standard.set(updatedLast,forKey:"lastPageByModule")
            }
        }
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
    func closeTab(_ id: UUID) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        guard id == activeTabID, selected != nil else {
            if let closedPath = tabs[i].path {
                DocumentKernel.shared.notifyDidClose(relativePath:closedPath,root:index?.root ?? pageStorageRoot,model:self)
            }
            tabs.remove(at:i)
            return
        }
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage(), let i = self.tabs.firstIndex(where: { $0.id == id }) else { return }
            let wasBook = self.tabs[i].path?.hasPrefix(BookStore.folderPath + "/") == true
            self.tabs.remove(at:i); self.activeTabID = nil
            self.clearOpenDocument(); self.statusValue = .ready
            if wasBook {
                if self.tabs.isEmpty { _ = self.closeSplit() }
                self.openBookLibrary()
            } else if self.tabs.isEmpty, let promoted = self.splitEntry {
                guard self.closeSplit() else { return }
                self.open(promoted,skipConfirmation:true)
            } else {
                if self.tabs.isEmpty { _ = self.closeSplit() }
                self.selectTab(near:i)
            }
        }
    }
    func closeIdleTabs(now: Date = Date()) {
        tabUsedAt = tabUsedAt.filter { id,_ in tabs.contains { $0.id == id } }
        var idle = Set<UUID>()
        for tab in tabs where tab.id != activeTabID && (tab.path == nil || tab.path != splitPath) {
            guard let used = tabUsedAt[tab.id] else { tabUsedAt[tab.id] = now; continue }
            if now.timeIntervalSince(used) >= Self.idleTabLimit { idle.insert(tab.id) }
        }
        if !idle.isEmpty { tabs.removeAll { idle.contains($0.id) } }
    }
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
            if case .merged(let merged) = outcome { text = Self.body(merged,selected); refreshPending = true }
            attachmentsChanged(from:originalText,to:text,page:selected.relativePath)
            originalText = text; searchSaved(selected.id,text); keepFrontText(text,stamp:nil); statusValue = .saved(Date()); lastAutosaveError = nil
            rememberBase(text,of:selected)
            recordOpenedMarkdown(selected.relativePath)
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
    private func stepHistory(back: Bool) {
        guard let index else { return }
        var stack = back ? backHistory : forwardHistory
        while let path = stack.last, path == currentPagePath || !index.files.contains(where: { $0.relativePath == path }) { stack.removeLast() }
        if back { backHistory = stack } else { forwardHistory = stack }
        guard let path = stack.last, let entry = index.files.first(where: { $0.relativePath == path }) else { return }
        historyStep = (path,back)
        open(entry,inPlace:true)
    }
    func resolveOrCreateForNavigation(_ raw: String, from sourcePath: String) -> VaultEntry? {
        guard let index else { return nil }
        if let entry = index.resolvedEntry(raw,from:sourcePath), index.resolve(raw,from:sourcePath) != nil {
            return entry
        }
        let root = index.root
        if let missing = index.missingMarkdownPath(for:raw,from:sourcePath),
           !isReadOnly(missing), !isReadOnly(Self.parentPath(missing)) {
            let url = root.appendingPathComponent(missing)
            let title = (missing as NSString).lastPathComponent.replacingOccurrences(of:#"\.(md|markdown)$"#,with:"",options:[.regularExpression,.caseInsensitive])
            let content = "# \(title)\n\n"
            do {
                let parent = url.deletingLastPathComponent()
                if !FileManager.default.fileExists(atPath:parent.path) {
                    try FileManager.default.createDirectory(at:parent,withIntermediateDirectories:true)
                }
                try VaultFileIO.saveMarkdown(content,at:url,expectedContent:nil,allowedRoot:root)
                let file = Self.createdEntry(missing,at:url,root:root)
                if var updated = self.index {
                    var prefix = ""
                    for folderName in missing.split(separator:"/").dropLast().map(String.init) {
                        prefix = prefix.isEmpty ? folderName : prefix + "/" + folderName
                        if Self.entry(prefix,in:updated.entries) == nil { updated = updated.addingFolder(prefix) }
                    }
                    self.index = updated.addingFile(file)
                }
                searchSaved(file.id,content)
                return file
            } catch {
                self.error = localizedError(error)
                return nil
            }
        }
        error = localized("找不到链接的文件：%@\n请检查文件路径；同名文件请使用完整路径。",raw)
        return nil
    }
    func navigate(_ raw: String) {
        if raw.hasPrefix("#") { anchor = String(raw.dropFirst()); return }
        let source = currentPagePath ?? (isDraft && !draftFolder.isEmpty ? draftFolder + "/Draft.md" : (selected?.relativePath ?? ""))
        guard let entry = resolveOrCreateForNavigation(raw,from:source) else { return }
        let fragment = MarkdownKnowledge.fragment(in:raw)
        open(entry,fragment:fragment,inPlace:true)
        if currentPagePath == entry.relativePath {
            anchor = fragment
            if fragment.hasPrefix("page="), let n = Int(fragment.dropFirst(5).prefix(while: {$0.isNumber})) { pdfPage = max(1,n) }
        }
    }
    func findInPage(replace: Bool) {
        NotificationCenter.default.post(name:Notification.Name("acdianFindInPage"),object:nil,userInfo:["replace":replace,"split":splitFocused && splitEntry != nil])
    }
    func answerEditorRequest(_ value: [String:Any], reply: @escaping (String) -> Void) -> Bool {
        guard let type = value["type"] as? String, ["listPages","fetchTitle","listHeadings","readEmbed","listTemplates","completeWord","askAIComment","getAIPrompt","setAIPrompt"].contains(type), let id = value["request"] as? Int else { return false }
        func send(_ result: Any) {
            guard let data = try? JSONSerialization.data(withJSONObject:["id":id,"result":result]), let json = String(data:data,encoding:.utf8) else { return }
            reply("window.acdianReply&&window.acdianReply(\(json));")
        }
        if type == "getAIPrompt" {
            send(["prompt":aiPrompt,"defaultPrompt":AIConfig.defaultCommentPrompt])
            return true
        }
        if type == "setAIPrompt" {
            let next = (value["prompt"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            aiPrompt = next.isEmpty ? AIConfig.defaultCommentPrompt : next
            send(["prompt":aiPrompt])
            return true
        }
        if type == "askAIComment" {
            guard !aiCommentInFlight else { return true }
            aiCommentInFlight = true
            let quote = (value["quote"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            let history = (value["history"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            let context = String((value["context"] as? String ?? text).prefix(12000))
            let customRule = aiPrompt.trimmingCharacters(in:.whitespacesAndNewlines)
            let activeRule = customRule.isEmpty ? AIConfig.defaultCommentPrompt : customRule
            let config = aiConfig
            Task { [weak self] in
                defer { Task { @MainActor [weak self] in self?.aiCommentInFlight = false } }
                do {
                    let system = "你是嵌入在私人阅读器 ACdian 里的思考伙伴。请结合文章上下文解答用户在划选片段处留下的问题，使用简洁中文 Markdown（支持加粗、列表、行内代码与 $...$ / $$...$$ LaTeX 公式）。\n\n回答规范：\n\(activeRule)"
                    let prompt = history.isEmpty
                        ? "文章上下文：\n\(context)\n\n用户划选片段：\n\(quote)"
                        : "文章上下文：\n\(context)\n\n划选原文：\n\(quote)\n\n用户批注与已有讨论：\n\(history)"
                    let raw = try await AIService.complete(config:config,system:system,user:prompt,temperature:AIScenario.comment.temperature)
                    let prefixed = raw.hasPrefix("@") ? raw : "\(config.authorTag) \(raw)"
                    await MainActor.run { send(["answer":prefixed]) }
                } catch {
                    await MainActor.run { send(["error":error.localizedDescription]) }
                }
            }
            return true
        }
        if type == "completeWord" {
            let word = (value["word"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            guard word.count >= 3 else { send([]); return true }
            let range = NSRange(location:0,length:(word as NSString).length)
            #if os(macOS)
            let hits = NSSpellChecker.shared.completions(forPartialWordRange:range,in:word,language:"en",inSpellDocumentWithTag:0) ?? []
            #else
            let hits = UITextChecker().completions(forPartialWordRange:range,in:word,language:"en") ?? []
            #endif
            send(Array(hits.prefix(12)))
            return true
        }
        if type == "listPages" { send(index?.files.filter { $0.ext == "md" }.map { String($0.relativePath.dropLast(3)) } ?? []); return true }
        if type == "listTemplates" {
            send(templateFiles.map { ["path":$0.relativePath,"title":Self.editableName($0)] })
            return true
        }
        if type == "listHeadings" {
            let target = (value["target"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            let from = value["from"] as? String ?? currentPagePath ?? ""
            let sourceText: String
            if target.isEmpty {
                sourceText = (from == splitPath && splitPath != nil) ? splitText : text
            } else if let entry = index?.resolvedEntry(target,from:from), entry.ext == "md" {
                if entry.relativePath == currentPagePath { sourceText = isDraft ? draftContent : text }
                else if entry.relativePath == splitPath { sourceText = splitText }
                else { sourceText = searchCache[entry.id] ?? ((try? VaultFileIO.readMarkdown(at:entry.url,allowedRoot:index?.root)) ?? "") }
            } else {
                send([])
                return true
            }
            send(MarkdownKnowledge.headings(in:sourceText).map { ["level":$0.level,"title":$0.title] })
            return true
        }
        if type == "readEmbed" {
            let rawTarget = (value["target"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            let from = value["from"] as? String ?? currentPagePath ?? ""
            let parsed = MarkdownKnowledge.splitWikiInner(rawTarget)
            let entry: VaultEntry?
            if parsed.target.isEmpty {
                entry = index?.files.first(where: { $0.relativePath == from })
            } else {
                entry = index?.resolvedEntry(parsed.target,from:from)
            }
            guard let entry, entry.ext == "md" else {
                send(["found":false,"target":rawTarget])
                return true
            }
            let rawContent: String
            if entry.relativePath == currentPagePath { rawContent = isDraft ? draftContent : text }
            else if entry.relativePath == splitPath { rawContent = splitText }
            else { rawContent = searchCache[entry.id] ?? ((try? VaultFileIO.readMarkdown(at:entry.url,allowedRoot:index?.root)) ?? "") }
            let excerpt = MarkdownKnowledge.extractEmbed(from:rawContent,fragment:parsed.fragment,pageName:Self.editableName(entry))
            send([
                "found":true,
                "path":entry.relativePath,
                "title":Self.editableName(entry),
                "fragment":parsed.fragment,
                "markdown":String(excerpt.prefix(12_000))
            ])
            return true
        }
        let raw = value["url"] as? String ?? ""
        Task { @MainActor in send(await Self.webTitle(raw) ?? NSNull()) }
        return true
    }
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
            let tab = reused ?? self.activeTabID ?? self.tabs.first?.id
            self.clearDraftState()
            self.draftFolder = self.activeModule.map { $0.kind == .pages && !$0.readOnly } == true ? self.activeModule!.folder : ""
            let path = ".acdian-draft-\(UUID().uuidString).md"
            self.openID = UUID(); self.loadID = UUID()
            self.selected = VaultEntry(relativePath:path,url:root.appendingPathComponent(path),name:"New Page",isDirectory:false,children:nil,modified:nil,size:0)
            self.editorSelection = nil; self.pendingEditorSelection = nil
            self.isDraft = true; self.draftTitle = ""; self.text = ""; self.originalText = ""
            self.showingTrash = false; self.showingMarket = false
            self.anchor = ""; self.insertion = nil; self.pdfPage = 1; self.pdfPageCount = 0; self.pdfZoomAction = 0
            self.imageViewerOpen = false; self.activeHeading = -1; self.commentTextLeft = nil; self.loading = false
            self.editorDocumentID = UUID(); self.statusValue = .ready
            self.showInTab(tab,path:nil)
            completion?()
        }
    }
    private static func createdEntry(_ filename: String, at url: URL, root: URL) -> VaultEntry {
        let stamp = FileStamp(of:url)
        return VaultEntry(relativePath:filename,url:root.appendingPathComponent(filename),name:(filename as NSString).lastPathComponent,isDirectory:false,children:nil,modified:stamp?.modified ?? Date(),size:stamp?.size ?? 0)
    }
    private func clearDraftState() {
        cancelAutosave(); isDraft = false; draftTitle = ""; draftFile = nil; savedDraftContent = nil
        editorSelection = nil; pendingEditorSelection = nil; lastAutosaveError = nil
    }
    private static func editorUTF16Count(_ text: String) -> Int {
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
        base = base.trimmingCharacters(in:CharacterSet(charactersIn:". "))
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
                    file = Self.createdEntry(filename,at:url,root:root)
                    if let index, index.root == root { self.index = index.addingFile(file) }
                    break
                }
            }
            let wasUnmaterialized = (draftFile == nil)
            attachmentsChanged(from:savedDraftContent ?? "",to:content,page:file.relativePath)
            draftFile = file; savedDraftContent = content; originalText = text
            if let i = tabs.firstIndex(where: { $0.id == activeTabID }), tabs[i].path != file.relativePath { tabs[i].path = file.relativePath }
            if wasUnmaterialized, let draftPath = selected?.relativePath {
                remapTabs(from:draftPath,to:file.relativePath)
                recordModuleLastPage(file)
            }
            searchSaved(file.id,content); keepFrontText(content,stamp:nil); statusValue = .saved(Date()); lastAutosaveError = nil
            return true
        } catch { reportSaveFailure(error,automatically:automatically); return false }
    }
    @discardableResult func newNote(_ name: String) -> Bool {
        guard let root = index?.root, saveBeforeLeaving() else { return false }
        var clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
        if clean.lowercased().hasSuffix(".md") { clean = String(clean.dropLast(3)).trimmingCharacters(in:.whitespaces) }
        guard Self.isValidSingleName(clean,ending:".md") else { error = localized("请输入有效的页面名称，不包含 / 或 :。"); return false }
        let filename = clean + ".md"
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
    func saveVoiceNote(inFolder preferred: String, title: String?, content: String, updating existing: VaultEntry? = nil) -> VaultEntry? {
        guard ensurePageStorage(), let root = index?.root else { return nil }
        let fm = FileManager.default
        if let existing {
            guard !isReadOnly(existing.relativePath) else { return nil }
            let cur = index?.files.first { $0.relativePath == existing.relativePath } ?? existing
            let expected = try? VaultFileIO.readMarkdown(at:cur.url,allowedRoot:root)
            do { try VaultFileIO.saveMarkdown(content,at:cur.url,expectedContent:expected,allowedRoot:root) }
            catch { self.error = localizedError(error); return nil }
            searchSaved(cur.id,content)
            var result = cur
            if let raw = title?.trimmingCharacters(in:.whitespacesAndNewlines), !raw.isEmpty {
                let base = Self.draftFilenameBase(raw), dir = cur.url.deletingLastPathComponent()
                var n = 1, candidate = base
                while candidate + ".md" != cur.name && fm.fileExists(atPath:dir.appendingPathComponent(candidate + ".md").path) {
                    n += 1; candidate = "\(base) \(n)"
                }
                if let renamed = renamePage(cur,title:candidate) { result = renamed }
            }
            if selected?.relativePath == cur.relativePath || selected?.relativePath == result.relativePath {
                open(result,skipConfirmation:true,fromDisk:true)
            }
            return result
        }
        var isDir: ObjCBool = false
        let folder: String
        if !preferred.isEmpty, fm.fileExists(atPath:root.appendingPathComponent(preferred).path,isDirectory:&isDir), isDir.boolValue, !isReadOnly(preferred) {
            folder = preferred + "/"
        } else if let active = activeModule, active.kind == .pages, !active.readOnly, fm.fileExists(atPath:root.appendingPathComponent(active.folder).path,isDirectory:&isDir), isDir.boolValue {
            folder = active.folder + "/"
        } else { folder = "" }
        let base = Self.draftFilenameBase(title ?? "Flash Card")
        var n = 1
        while true {
            let name = folder + base + (n == 1 ? "" : " \(n)") + ".md"
            let url = root.appendingPathComponent(name)
            if fm.fileExists(atPath:url.path) || (try? fm.destinationOfSymbolicLink(atPath:url.path)) != nil { n += 1; continue }
            do {
                try VaultFileIO.saveMarkdown(content,at:url,expectedContent:nil,allowedRoot:root)
                let file = Self.createdEntry(name,at:url,root:root)
                if let index, index.root == root { self.index = index.addingFile(file) }
                searchSaved(file.id,content)
                return file
            } catch VaultCoreError.conflict { n += 1 }
            catch let err as NSError where err.domain == NSCocoaErrorDomain && err.code == NSFileWriteFileExistsError { n += 1 }
            catch { self.error = localizedError(error); return nil }
        }
    }
    func importAttachment(imagesOnly: Bool = false) {
        guard index != nil, selected?.ext == "md", !selectedIsReadOnly else { return }
        services.pickFiles(message:localized("附件会复制到页面的 Attachments 文件夹，并插入链接。"),imagesOnly:imagesOnly) { self.insertAttachments($0) }
    }
    var acceptsAttachments: Bool { index != nil && selected?.ext == "md" && !loading && !selectedIsReadOnly && !isReadOnly(attachmentsFolder) }
    @discardableResult func insertAttachments(_ urls: [URL]) -> Bool {
        guard acceptsAttachments, !urls.isEmpty else { return false }
        do { insertLinks(try urls.map { source in Self.link(try storeAttachment(named:source.lastPathComponent) { try FileManager.default.copyItem(at:source,to:$0) },showingAt:CGImageSourceCreateWithURL(source as CFURL,nil).flatMap(Self.screenWidth)) }); return true }
        catch { self.error = self.localizedError(error); return false }
    }
    @discardableResult func insertImage(_ data: Data,ext: String) -> Bool {
        guard acceptsAttachments else { return false }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"en_US_POSIX"); formatter.dateFormat = "yyyyMMddHHmmss"
        do { insertLinks([Self.link(try storeAttachment(named:"Pasted image \(formatter.string(from:Date())).\(ext)") { try data.write(to:$0,options:.withoutOverwriting) },showingAt:CGImageSourceCreateWithData(data as CFData,nil).flatMap(Self.screenWidth))]); return true }
        catch { self.error = self.localizedError(error); return false }
    }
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
    private static func screenWidth(_ source: CGImageSource) -> Int? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any], let pixels = properties[kCGImagePropertyPixelWidth] as? Int,
              let dpi = properties[kCGImagePropertyDPIWidth] as? Double, (143...145).contains(dpi) else { return nil }
        return pixels / 2
    }
    private static func link(_ link: String,showingAt width: Int?) -> String {
        guard let width, link.hasPrefix("![["), link.hasSuffix("]]") else { return link }
        return link.dropLast(2) + "|\(width)]]"
    }
    private func insertLinks(_ links: [String]) { insertion = EditorInsertion(text:links.joined(separator:"\n"),block:true) }
    func insertText(_ text: String) { insertion = EditorInsertion(text:text) }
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
        if var updated = index {
            if Self.entry(folder,in:updated.entries) == nil { updated = updated.addingFolder(folder) }
            index = updated.addingFile(Self.createdEntry(folder + "/" + dest.lastPathComponent,at:dest,root:root))
        }
        let embed = Self.images.contains(ext.lowercased()) || ext.lowercased() == "pdf"
        return "\(embed ? "!" : "")[[\(folder)/\(dest.lastPathComponent)]]"
    }
    static func attachmentName(_ name: String) -> (base: String,ext: String) {
        let clean = String(name.map { "[]|#^/:\\".contains($0) || $0.isNewline ? "-" : $0 }).trimmingCharacters(in:.whitespaces)
        let url = URL(fileURLWithPath:clean.hasPrefix(".") || clean.isEmpty ? "attachment" + clean : clean)
        return (url.deletingPathExtension().lastPathComponent,url.pathExtension)
    }

    private var activeModuleKey: String { "activeModule:" + (index?.root.path ?? "") }
    var activeModule: PageModule? { activeModuleID.flatMap { id in modules.first { $0.id == id } } }
    func isReadOnly(_ relativePath: String) -> Bool { modules.contains { $0.readOnly && ($0.contains(relativePath) || $0.folder == relativePath) } }
    var selectedIsReadOnly: Bool { !isDraft && selected.map { isReadOnly($0.relativePath) } == true }
    var presentModules: [PageModule] {
        guard let index else { return modules }
        let key = "presentModules:\(modules.map { "\($0.folder):\($0.hidden):\($0.readOnly)" }.joined(separator:"|"))"
        return memo(key) {
            modules.filter { module in module.kind == .books || Self.entry(module.folder,in:index.entries)?.isDirectory == true }
        }
    }
    var attachmentsFolder: String { modules.first { $0.kind == .attachments }?.folder ?? "Attachments" }
    private var hiddenFolders: [String] { modules.filter(\.hidden).map(\.folder) }
    var sidebarEntries: [VaultEntry] {
        guard let index else { return [] }
        if let module = activeModule { return Self.entry(module.folder,in:index.entries)?.children ?? [] }
        let hidden = Set(hiddenFolders)
        return index.entries.filter { !hidden.contains($0.relativePath) }
    }
    func module(containing path: String) -> PageModule? {
        modules.filter { $0.contains(path) }.max { $0.folder.count < $1.folder.count }
    }
    private var moduleBase: [PageModule] = []
    private func loadModules(preserveActiveModule: Bool = false) {
        guard let root = index?.root else { return }
        modules = ModuleStore.load(root:root); moduleBase = modules
        stickers = StickerStore.load(root:root)
        if preserveActiveModule {
            if let current = activeModuleID, !modules.contains(where: { $0.id == current }) {
                activeModuleID = nil
            }
        } else {
            let stored = preferences.string(forKey:activeModuleKey)
            activeModuleID = modules.contains { $0.id == stored } ? stored : nil
        }
        let visible = presentModules
        if let encoded = try? JSONEncoder().encode(visible) {
            UserDefaults.standard.set(encoded,forKey:Self.cachedModulesKey)
        }
    }
    private func saveModules() {
        guard let root = index?.root else { return }
        do { try ModuleStore.save(modules,root:root,base:moduleBase); moduleBase = modules } catch { self.error = localizedError(error) }
    }
    var moduleHomes: Set<String> { Set(modules.compactMap { $0.home }.filter { $0.hasSuffix("." + ComponentStore.fileExtension) }) }
    func enterModule(_ id: String?) {
        if let id, let module = modules.first(where: { $0.id == id }),
           (module.kind == .books || module.home.map(moduleHomes.contains) == true),
           selected != nil || showingTrash || showingMarket {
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
    func showModuleHome(_ id: String, completion: (() -> Void)? = nil) {
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage(), self.closeSplit() else { return }
            self.clearOpenDocument(); self.showingTrash = false; self.showingMarket = false; self.statusValue = .ready
            self.activeModuleID = id; self.query = ""
            if self.modules.first(where: { $0.id == id })?.kind == .books {
                self.bookLibraryRevision += 1
            }
            completion?()
        }
    }
    private func followModule(to path: String) {
        guard let active = activeModule, !active.contains(path) else { return }
        activeModuleID = module(containing:path)?.id
    }
    @discardableResult func createModule(name typed: String, icon: String, color: String) -> Bool {
        guard ensurePageStorage(), let root = index?.root else { return false }
        let name = typed.trimmingCharacters(in:.whitespacesAndNewlines)
        guard Self.isValidSingleName(name,maxUTF8:200) else {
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
    func removeModule(_ id: String) {
        modules.removeAll { $0.id == id }
        if activeModuleID == id { activeModuleID = nil }
        saveModules()
    }
    func confirmDeleteModule(_ id: String) {
        guard let module = modules.first(where: { $0.id == id }), module.kind == .pages, !module.readOnly, !isReadOnly(module.folder), let index else { return }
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
        guard old != new else { return }
        var changedModules = false
        let wasActive = activeModuleID
        for i in modules.indices {
            if modules[i].folder == old || modules[i].folder.hasPrefix(old + "/") {
                if modules[i].folder == old && modules[i].name == (old as NSString).lastPathComponent { modules[i].name = (new as NSString).lastPathComponent }
                modules[i].folder = new + modules[i].folder.dropFirst(old.count)
                changedModules = true
            }
            if let home = modules[i].home, home == old || home.hasPrefix(old + "/") {
                modules[i].home = new + home.dropFirst(old.count)
                changedModules = true
            }
        }
        if let wasActive, wasActive == old || wasActive.hasPrefix(old + "/") { activeModuleID = new + wasActive.dropFirst(old.count) }
        if changedModules { saveModules() }
        var changedStickers = false
        var nextStickers = stickers
        for i in nextStickers.indices {
            if nextStickers[i].module == old || nextStickers[i].module.hasPrefix(old + "/") {
                nextStickers[i].module = new + nextStickers[i].module.dropFirst(old.count)
                changedStickers = true
            }
            if nextStickers[i].file == old || nextStickers[i].file.hasPrefix(old + "/") {
                nextStickers[i].file = new + nextStickers[i].file.dropFirst(old.count)
                changedStickers = true
            }
        }
        if changedStickers {
            stickers = nextStickers
            if let root = index?.root { StickerStore.save(nextStickers,root:root) }
        }
    }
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
    func isExpanded(_ entry: VaultEntry, depth: Int) -> Bool {
        folderExpanded(entry.relativePath) ?? (depth == 0 && !["attachment","attachments","assets"].contains(entry.name.lowercased()))
    }
    var searchedPages: [(path: String, text: String)] { searchCache.map { ($0.key,$0.value) } }
    var allPagesSearched: Bool { (index?.files.filter { $0.ext == "md" && $0.size < 2_000_000 }.count ?? 0) <= searchCache.count }
    var searchedPageCount: Int { searchCache.count }

    enum FileKind: String, CaseIterable { case page, component, pdf, media }
    @Published var facetKinds: Set<FileKind> = []
    @Published var facetTags: Set<String> = []
    var facetsActive: Bool { !facetKinds.isEmpty || !facetTags.isEmpty }
    func clearFacets() { facetKinds = []; facetTags = [] }
    static func kind(of entry: VaultEntry) -> FileKind? {
        if entry.ext == "md" { return .page }
        if entry.ext == ComponentStore.fileExtension { return .component }
        if entry.ext == "pdf" { return .pdf }
        return MediaKinds.isMedia(entry.ext) ? .media : nil
    }
    static func titleTags(_ name: String) -> (tags: [String], title: String) {
        ([], name)
    }
    static func tags(of entry: VaultEntry) -> [String] { entry.isDirectory ? [] : titleTags(editableName(entry)).tags }
    private var contentTagCache: (revision: Int, tags: [String:[String]]) = (-1,[:])
    func allTags(of entry: VaultEntry) -> [String] {
        guard !entry.isDirectory else { return [] }
        var result = Self.tags(of:entry)
        guard entry.ext == "md" else { return result }
        if contentTagCache.revision != searchRevision { contentTagCache = (searchRevision,[:]) }
        let bodyTags: [String]
        if let cached = contentTagCache.tags[entry.id] {
            bodyTags = cached
        } else if let text = searchCache[entry.id] {
            let parsed = MarkdownKnowledge.tags(in:text)
            contentTagCache.tags[entry.id] = parsed
            bodyTags = parsed
        } else {
            bodyTags = []
        }
        for tag in bodyTags where !result.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
            result.append(tag)
        }
        return result
    }
    func filterByTag(_ raw: String) {
        let clean = raw.trimmingCharacters(in:CharacterSet(charactersIn:"# \t\n"))
        guard !clean.isEmpty else { return }
        showingJump = false; showingSearch = false
        query = "#\(clean)"
        showingSearch = true
    }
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
        return memo("tags:\(activeModuleID ?? "")|\(files.count)|\(searchRevision)") {
            var counts: [String:Int] = [:]
            var canonical: [String:String] = [:]
            for file in files {
                for tag in allTags(of:file) {
                    let key = tag.lowercased()
                    if canonical[key] == nil { canonical[key] = tag }
                    counts[canonical[key]!,default:0] += 1
                }
            }
            return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        }
    }
    private var filteredFilesMemo: (key: String, files: [VaultEntry])?
    var filteredFiles: [VaultEntry] {
        let trimmed = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let key = "\(trimmed)|\(facetKinds.map(\.rawValue).sorted().joined(separator:","))|\(facetTags.sorted().joined(separator:","))|\(activeModuleID ?? "")|\(indexGeneration)|\(searchRevision)"
        if let filteredFilesMemo, filteredFilesMemo.key == key { return filteredFilesMemo.files }
        let base = trimmed.isEmpty ? scopedFiles : matches
        let result = base.filter { file in
            if !facetKinds.isEmpty { guard let kind = Self.kind(of:file), facetKinds.contains(kind) else { return false } }
            if !facetTags.isEmpty {
                let fileTags = allTags(of:file)
                guard fileTags.contains(where: { tag in facetTags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } }) else { return false }
            }
            return true
        }.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        filteredFilesMemo = (key, result)
        return result
    }
    struct LinkFacts { var incoming = 0; var from: String?; var to: String? }
    private var linkMemo: (key: String, facts: [String:LinkFacts])?
    var linkFacts: [String:LinkFacts] {
        let key = "\(indexGeneration)|\(searchRevision)"
        if let linkMemo, linkMemo.key == key { return linkMemo.facts }
        guard let index else { return [:] }
        var incoming: [String:[String:Int]] = [:], outgoing: [String:[String:Int]] = [:]
        for (path,text) in searchCache {
            let targets = rawLinksByFile[path] ?? Self.extractLinkTargets(text)
            guard !targets.isEmpty else { continue }
            for target in targets {
                guard let entry = index.resolvedEntry(target,from:path), entry.ext == "md", entry.relativePath != path else { continue }
                incoming[entry.relativePath,default:[:]][path,default:0] += 1
                outgoing[path,default:[:]][entry.relativePath,default:0] += 1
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
    struct BacklinkItem: Identifiable {
        let id: String
        let entry: VaultEntry
        let snippet: String
        let matchText: String
        let rangeLocation: Int?
        let rangeLength: Int?
    }
    func linkedBacklinkCount(for targetPath: String) -> Int {
        guard !targetPath.isEmpty else { return 0 }
        return linkFacts[targetPath]?.incoming ?? 0
    }
    private var backlinkMemo: (key: String, linked: [BacklinkItem], unlinked: [BacklinkItem])?
    func backlinks(for targetPath: String) -> (linked: [BacklinkItem], unlinked: [BacklinkItem]) {
        guard let index, !targetPath.isEmpty, !(targetPath as NSString).lastPathComponent.hasPrefix(".") else { return ([],[]) }
        let key = "\(targetPath)|\(indexGeneration)|\(externalSearchRevision)"
        if let backlinkMemo, backlinkMemo.key == key { return (backlinkMemo.linked,backlinkMemo.unlinked) }
        guard let targetEntry = index.files.first(where: { $0.relativePath == targetPath }) else { return ([],[]) }
        let fullStem = Self.editableName(targetEntry)
        let cleanTitle = Self.titleTags(fullStem).title.trimmingCharacters(in:.whitespacesAndNewlines)
        var candidateNames: [String] = []
        for candidate in [fullStem, cleanTitle] where candidate.count >= 2 && !candidateNames.contains(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }) {
            candidateNames.append(candidate)
        }
        let foldedCandidates = candidateNames.map(Self.searchFold)
        let homes = moduleHomes
        var linked: [BacklinkItem] = []
        var unlinked: [BacklinkItem] = []
        for file in index.files where file.ext == "md" && file.relativePath != targetPath && !homes.contains(file.relativePath) {
            guard let content = searchCache[file.id], !content.isEmpty else { continue }
            var foundLink: MarkdownKnowledge.LinkOccurrence? = nil
            if let indexedTargets = rawLinksByFile[file.id] {
                if indexedTargets.contains(where: { index.resolvedEntry($0,from:file.relativePath)?.relativePath == targetPath }) {
                    for link in MarkdownKnowledge.links(in:content) where !link.target.isEmpty {
                        if index.resolvedEntry(link.target,from:file.relativePath)?.relativePath == targetPath {
                            foundLink = link
                            break
                        }
                    }
                }
            } else if content.contains("[") {
                for link in MarkdownKnowledge.links(in:content) where !link.target.isEmpty {
                    if index.resolvedEntry(link.target,from:file.relativePath)?.relativePath == targetPath {
                        foundLink = link
                        break
                    }
                }
            }
            if let foundLink {
                let needle = (foundLink.alias?.trimmingCharacters(in:.whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? foundLink.target
                let snip = Self.snippet(in:content,needle:needle)
                linked.append(BacklinkItem(id:"linked:\(file.relativePath)",entry:file,snippet:snip,matchText:needle,rangeLocation:nil,rangeLength:nil))
            } else if !candidateNames.isEmpty {
                let hasCandidate: Bool
                if let folded = searchFolded[file.id] {
                    hasCandidate = foldedCandidates.contains { folded.range(of:$0,options:.literal).location != NSNotFound }
                } else {
                    hasCandidate = candidateNames.contains { content.localizedCaseInsensitiveContains($0) }
                }
                guard hasCandidate else { continue }
                let mentions = MarkdownKnowledge.findUnlinkedMentions(of:candidateNames,in:content,limit:2)
                for mention in mentions {
                    unlinked.append(BacklinkItem(id:"unlinked:\(file.relativePath):\(mention.location)",entry:file,snippet:mention.snippet,matchText:mention.match,rangeLocation:mention.location,rangeLength:mention.length))
                }
            }
        }
        linked.sort { ($0.entry.modified ?? .distantPast) > ($1.entry.modified ?? .distantPast) }
        unlinked.sort { ($0.entry.modified ?? .distantPast) > ($1.entry.modified ?? .distantPast) }
        backlinkMemo = (key,linked,unlinked)
        return (linked,unlinked)
    }
    private static func snippet(in text: String, needle: String) -> String {
        let ns = text as NSString
        let hit = ns.range(of:needle,options:[.caseInsensitive,.diacriticInsensitive])
        guard hit.location != NSNotFound else { return String(text.prefix(100)).replacingOccurrences(of:"\n",with:" ") }
        let start = max(0,hit.location - 28), len = min(ns.length - start,hit.length + 76)
        return (start > 0 ? "…" : "") + ns.substring(with:NSRange(location:start,length:len)).replacingOccurrences(of:"\n",with:" ").trimmingCharacters(in:.whitespaces)
    }
    func linkUnlinkedMention(_ item: BacklinkItem, to targetPath: String) {
        guard let index, !isReadOnly(item.entry.relativePath) else { return }
        let root = index.root
        guard let disk = try? VaultFileIO.readMarkdown(at:item.entry.url,allowedRoot:root) else { return }
        let ns = disk as NSString
        var replaceRange: NSRange? = nil
        if let loc = item.rangeLocation, let len = item.rangeLength, loc >= 0, loc + len <= ns.length {
            let sub = ns.substring(with:NSRange(location:loc,length:len))
            if sub.compare(item.matchText,options:[.caseInsensitive,.diacriticInsensitive]) == .orderedSame {
                replaceRange = NSRange(location:loc,length:len)
            }
        }
        if replaceRange == nil, let fallback = MarkdownKnowledge.findUnlinkedMentions(of:[item.matchText],in:disk,limit:1).first {
            replaceRange = NSRange(location:fallback.location,length:fallback.length)
        }
        guard let replaceRange else { return }
        let matched = ns.substring(with:replaceRange)
        let wiki = MarkdownKnowledge.shortestWikiTarget(to:targetPath,from:item.entry.relativePath,in:index)
        let replacement: String
        if index.resolvedEntry(matched,from:item.entry.relativePath)?.relativePath == targetPath {
            replacement = "[[\(matched)]]"
        } else {
            replacement = "[[\(wiki)|\(matched)]]"
        }
        let updated = ns.replacingCharacters(in:replaceRange,with:replacement)
        do {
            let outcome = try VaultFileIO.saveMerging(updated,at:item.entry.url,base:disk,allowedRoot:root)
            let finalText: String
            if case .merged(let merged) = outcome { finalText = merged } else { finalText = updated }
            searchSaved(item.entry.id,finalText)
            backlinkMemo = nil
            if item.entry.relativePath == currentPagePath, !isDraft {
                originalText = finalText; text = Self.body(finalText,item.entry); refreshPending = true
            } else if item.entry.relativePath == splitPath {
                splitOriginal = finalText; splitText = Self.body(finalText,item.entry); splitRefreshPending = true
            }
            for tab in tabs where tab.path == item.entry.relativePath {
                tabMemory[tab.id]?.text = finalText; tabMemory[tab.id]?.stamp = FileStamp(of:item.entry.url)
            }
        } catch {
            self.error = localizedError(error)
        }
    }
    var templateFiles: [VaultEntry] {
        guard let index else { return [] }
        let homes = moduleHomes
        let activePrefix = activeModule.map { $0.folder + "/" }
        let found = index.files.filter { file in
            guard file.ext == "md", !homes.contains(file.relativePath) else { return false }
            let parts = file.relativePath.split(separator:"/").map { $0.lowercased() }
            let folders = parts.dropLast()
            if folders.contains(where: { ["templates","template","模板","_templates"].contains($0) }) { return true }
            let stem = Self.editableName(file).lowercased()
            return stem == "prompt" || stem == "template" || stem == "模板" || stem.contains("template") || stem.contains("模板")
        }
        return found.sorted { a,b in
            let aInScope = activePrefix.map { a.relativePath.hasPrefix($0) } ?? false
            let bInScope = activePrefix.map { b.relativePath.hasPrefix($0) } ?? false
            if aInScope != bInScope { return aInScope }
            return Self.editableName(a).localizedStandardCompare(Self.editableName(b)) == .orderedAscending
        }
    }
    func applyTemplate(_ template: VaultEntry) {
        guard let root = index?.root else { return }
        let raw = searchCache[template.id] ?? ((try? VaultFileIO.readMarkdown(at:template.url,allowedRoot:root)) ?? "")
        let modName = activeModule?.name ?? (selected.flatMap { module(containing:$0.relativePath)?.name } ?? "")
        if selected == nil || selected?.ext != "md" || selectedIsReadOnly {
            newPageFromEditor { [weak self] in
                guard let self else { return }
                let rendered = MarkdownKnowledge.substituteTemplate(raw,title:self.localized("新建页面"),moduleName:modName)
                self.text = rendered
                self.editorDocumentID = UUID()
                self.scheduleAutosave()
            }
            return
        }
        let currentTitle: String
        if isDraft {
            let trimmed = draftTitle.trimmingCharacters(in:.whitespacesAndNewlines)
            currentTitle = trimmed.isEmpty ? localized("新建页面") : trimmed
        } else {
            currentTitle = selected.map(Self.editableName) ?? localized("新建页面")
        }
        let rendered = MarkdownKnowledge.substituteTemplate(raw,title:currentTitle,moduleName:modName)
        if text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, editorSnapshot == nil {
            text = rendered
            editorDocumentID = UUID()
            scheduleAutosave()
        } else {
            insertion = EditorInsertion(text:rendered,block:!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
    }
    func applyTemplate(path: String) {
        guard let entry = index?.files.first(where: { $0.relativePath == path }) else { return }
        applyTemplate(entry)
    }
    struct SearchHit: Identifiable, Equatable {
        let entry: VaultEntry
        let snippet: String
        let titleMatch: Bool
        init(entry: VaultEntry, snippet: String, titleMatch: Bool = false) {
            self.entry = entry
            self.snippet = snippet
            self.titleMatch = titleMatch
        }
        var id: String { entry.relativePath }
        static func == (lhs: SearchHit, rhs: SearchHit) -> Bool {
            lhs.entry.relativePath == rhs.entry.relativePath && lhs.snippet == rhs.snippet && lhs.titleMatch == rhs.titleMatch
        }
    }
    nonisolated private static func fastSnippet(body: NSString, raw: String, hintLocation: Int?, before: Int = 30, after: Int = 90) -> String {
        let length = body.length
        guard length > 0 else { return "" }
        var hit = NSRange(location:NSNotFound,length:0)
        if let loc = hintLocation, loc >= 0, loc < length {
            let winStart = max(0,loc - 64)
            let winEnd = min(length,loc + raw.utf16.count + 64)
            if winEnd > winStart {
                hit = body.range(of:raw,options:[.caseInsensitive,.diacriticInsensitive],range:NSRange(location:winStart,length:winEnd - winStart))
            }
        }
        if hit.location == NSNotFound {
            hit = body.range(of:raw,options:[.caseInsensitive,.diacriticInsensitive])
        }
        guard hit.location != NSNotFound else { return "" }
        let start = max(0,hit.location - before), sliceLength = min(length - start,hit.length + after)
        let part = body.substring(with:NSRange(location:start,length:sliceLength)).replacingOccurrences(of:"\n",with:" ")
        return (start > 0 ? "…" : "") + part.trimmingCharacters(in:.whitespaces)
    }
    private func searchSnippet(for path: String, raw: String, before: Int = 30, after: Int = 90, hintLocation: Int? = nil) -> String {
        guard let body = searchCache[path] as NSString? else { return "" }
        return Self.fastSnippet(body:body,raw:raw,hintLocation:hintLocation,before:before,after:after)
    }
    private var currentFoldedTitles: [String:String] {
        guard let index else { return [:] }
        if foldedTitles.generation != indexGeneration {
            foldedTitles = (indexGeneration,Dictionary(index.files.map { ($0.id,Self.searchFold(Self.editableName($0))) },uniquingKeysWith:{ first,_ in first }))
        }
        return foldedTitles.titles
    }
    func sidebarSearchResults() -> (names: [VaultEntry], content: [SearchHit]) {
        let raw = query.trimmingCharacters(in:.whitespacesAndNewlines), needle = Self.searchFold(raw)
        guard !needle.isEmpty else { return ([],[]) }
        let files = filteredFiles
        let titlesMap = currentFoldedTitles
        var names: [(entry: VaultEntry, folded: String)] = [], content: [SearchHit] = []
        for file in files {
            let title = titlesMap[file.id] ?? Self.searchFold(Self.editableName(file))
            if title.contains(needle) || Self.searchFold(file.name).contains(needle) {
                names.append((file,title))
            } else if content.count < 200 {
                let loc = searchFolded[file.relativePath]?.range(of:needle,options:.literal).location
                content.append(SearchHit(entry:file,snippet:searchSnippet(for:file.relativePath,raw:raw,before:20,after:70,hintLocation:loc == NSNotFound ? nil : loc)))
            }
        }
        names.sort { a,b in
            let ea = a.folded == needle, eb = b.folded == needle
            if ea != eb { return ea }
            let pa = a.folded.hasPrefix(needle), pb = b.folded.hasPrefix(needle)
            if pa != pb { return pa }
            return (a.entry.modified ?? .distantPast) > (b.entry.modified ?? .distantPast)
        }
        return (names.prefix(200).map(\.entry),content)
    }
    func paletteSearch(_ text: String) -> (names: [VaultEntry], content: [SearchHit]) {
        guard let index else { return ([],[]) }
        let raw = text.trimmingCharacters(in:.whitespacesAndNewlines), needle = Self.searchFold(raw)
        guard !needle.isEmpty else { return ([],[]) }
        let hidden = hiddenFolders, covered = componentHiddenFolders, homes = moduleHomes
        let activePrefix = activeModule.map { $0.folder + "/" }
        let titlesMap = currentFoldedTitles
        var named: [(entry: VaultEntry, folded: String)] = []
        var bodyHits: [(entry: VaultEntry, loc: Int)] = []
        for file in index.files {
            if hidden.contains(where: { file.relativePath.hasPrefix($0 + "/") }) { continue }
            if homes.contains(file.relativePath) { continue }
            if covered.contains(where: { file.relativePath.hasPrefix($0 + "/") }) { continue }
            let title = titlesMap[file.id] ?? Self.searchFold(Self.editableName(file))
            if title.contains(needle) || (file.ext != "md" && Self.searchFold(file.name).contains(needle)) {
                named.append((file,title))
            } else if file.ext == "md", let folded = searchFolded[file.relativePath] {
                let r = folded.range(of:needle,options:.literal)
                if r.location != NSNotFound { bodyHits.append((file,r.location)) }
            }
        }
        named.sort { a,b in
            let ea = a.folded == needle, eb = b.folded == needle
            if ea != eb { return ea }
            let pa = a.folded.hasPrefix(needle), pb = b.folded.hasPrefix(needle)
            if pa != pb { return pa }
            if let activePrefix {
                let ia = a.entry.relativePath.hasPrefix(activePrefix), ib = b.entry.relativePath.hasPrefix(activePrefix)
                if ia != ib { return ia }
            }
            return (a.entry.modified ?? .distantPast) > (b.entry.modified ?? .distantPast)
        }
        bodyHits.sort { a,b in
            if let activePrefix {
                let ia = a.entry.relativePath.hasPrefix(activePrefix), ib = b.entry.relativePath.hasPrefix(activePrefix)
                if ia != ib { return ia }
            }
            return (a.entry.modified ?? .distantPast) > (b.entry.modified ?? .distantPast)
        }
        let topNames = named.prefix(40).map(\.entry)
        let topContent = bodyHits.prefix(40).map { item in
            SearchHit(entry:item.entry,snippet:searchSnippet(for:item.entry.relativePath,raw:raw,before:24,after:80,hintLocation:item.loc))
        }
        return (topNames,topContent)
    }
    func pagesWithTag(_ raw: String) -> [VaultEntry] {
        guard let index else { return [] }
        let needle = raw.trimmingCharacters(in:CharacterSet(charactersIn:"# \t\n")).lowercased()
        let hidden = hiddenFolders, covered = componentHiddenFolders, homes = moduleHomes
        let activePrefix = activeModule.map { $0.folder + "/" }
        let matched = index.files.filter { file in
            if hidden.contains(where: { file.relativePath.hasPrefix($0 + "/") }) { return false }
            if homes.contains(file.relativePath) { return false }
            if covered.contains(where: { file.relativePath.hasPrefix($0 + "/") }) { return false }
            let tags = allTags(of:file)
            if needle.isEmpty { return !tags.isEmpty }
            return tags.contains { $0.lowercased().contains(needle) }
        }
        return Array(matched.sorted { a,b in
            if let activePrefix {
                let ia = a.relativePath.hasPrefix(activePrefix), ib = b.relativePath.hasPrefix(activePrefix)
                if ia != ib { return ia }
            }
            return (a.modified ?? .distantPast) > (b.modified ?? .distantPast)
        }.prefix(60))
    }
    nonisolated private static func computeVaultHits(files: [VaultEntry], prefoldedTitles: [String:String], foldedBodies: [String:NSString], rawBodies: [String:String], incoming: [String:Int], raw: String, needle: String, limit: Int) -> [SearchHit] {
        var named: [(entry: VaultEntry, foldedTitle: String)] = []
        var inText: [(entry: VaultEntry, loc: Int)] = []
        for file in files {
            let foldedTitle = prefoldedTitles[file.id] ?? Self.searchFold(Self.editableName(file))
            if foldedTitle.contains(needle) {
                named.append((file,foldedTitle))
            } else if let folded = foldedBodies[file.relativePath] {
                let r = folded.range(of:needle,options:.literal)
                if r.location != NSNotFound { inText.append((file,r.location)) }
            }
        }
        named.sort { a,b in
            let ea = a.foldedTitle == needle, eb = b.foldedTitle == needle
            if ea != eb { return ea }
            let pa = a.foldedTitle.hasPrefix(needle), pb = b.foldedTitle.hasPrefix(needle)
            if pa != pb { return pa }
            let ia = incoming[a.entry.relativePath] ?? 0, ib = incoming[b.entry.relativePath] ?? 0
            if ia != ib { return ia > ib }
            return (a.entry.modified ?? .distantPast) > (b.entry.modified ?? .distantPast)
        }
        inText.sort { a,b in
            let ia = incoming[a.entry.relativePath] ?? 0, ib = incoming[b.entry.relativePath] ?? 0
            if ia != ib { return ia > ib }
            return (a.entry.modified ?? .distantPast) > (b.entry.modified ?? .distantPast)
        }
        var results: [SearchHit] = []
        results.reserveCapacity(min(limit,named.count + inText.count))
        for item in named {
            if results.count >= limit { break }
            let snippet: String
            if let body = rawBodies[item.entry.relativePath] as NSString? {
                let loc = foldedBodies[item.entry.relativePath]?.range(of:needle,options:.literal).location
                snippet = Self.fastSnippet(body:body,raw:raw,hintLocation:loc == NSNotFound ? nil : loc)
            } else {
                snippet = ""
            }
            results.append(SearchHit(entry:item.entry,snippet:snippet,titleMatch:true))
        }
        for item in inText {
            if results.count >= limit { break }
            let snippet = (rawBodies[item.entry.relativePath] as NSString?).map { Self.fastSnippet(body:$0,raw:raw,hintLocation:item.loc) } ?? ""
            results.append(SearchHit(entry:item.entry,snippet:snippet,titleMatch:false))
        }
        return results
    }
    nonisolated private static func appendTieredBookHits(into results: inout [SearchHit], raw: String, epubFiles: [VaultEntry], root: URL, limit: Int) {
        guard results.count < limit, !epubFiles.isEmpty else { return }
        let bookHits = TieredSearchEngine.shared.searchBooks(query:raw,limit:20)
        guard !bookHits.isEmpty else { return }
        var byBookID: [String:VaultEntry] = [:]
        for file in epubFiles {
            let id = BookStore.resolvedBookID(for:file.relativePath,root:root)
            if byBookID[id] == nil { byBookID[id] = file }
        }
        var seenPaths = Set(results.map(\.entry.relativePath))
        for hit in bookHits {
            if results.count >= limit { break }
            guard let entry = byBookID[hit.bookID], seenPaths.insert(entry.relativePath).inserted else { continue }
            results.append(SearchHit(entry:entry,snippet:hit.snippet,titleMatch:false))
        }
    }
    func searchVault(_ text: String) -> [SearchHit] {
        guard let index else { return [] }
        let raw = text.trimmingCharacters(in:.whitespacesAndNewlines), needle = Self.searchFold(raw)
        guard !needle.isEmpty else { return [] }
        let incoming = linkFacts.mapValues(\.incoming)
        let files = index.files.filter { $0.ext == "md" }
        var results = Self.computeVaultHits(files:files,prefoldedTitles:currentFoldedTitles,foldedBodies:searchFolded,rawBodies:searchCache,incoming:incoming,raw:raw,needle:needle,limit:60)
        let epubFiles = index.files.filter { $0.ext == "epub" }
        Self.appendTieredBookHits(into:&results,raw:raw,epubFiles:epubFiles,root:index.root,limit:60)
        return results
    }
    func searchVaultAsync(_ text: String, limit: Int = 40, completion: @escaping ([SearchHit]) -> Void) {
        let token = UUID()
        vaultSearchToken = token
        let raw = text.trimmingCharacters(in:.whitespacesAndNewlines), needle = Self.searchFold(raw)
        guard !needle.isEmpty, let index else { completion([]); return }
        let files = index.files.filter { $0.ext == "md" }
        let epubFiles = index.files.filter { $0.ext == "epub" }
        let root = index.root
        let titlesMap = currentFoldedTitles
        nonisolated(unsafe) let foldedBodies = searchFolded
        let rawBodies = searchCache
        let incoming = (linkMemo?.facts ?? [:]).mapValues(\.incoming)
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var hits = Self.computeVaultHits(files:files,prefoldedTitles:titlesMap,foldedBodies:foldedBodies,rawBodies:rawBodies,incoming:incoming,raw:raw,needle:needle,limit:limit)
            Self.appendTieredBookHits(into:&hits,raw:raw,epubFiles:epubFiles,root:root,limit:limit)
            DispatchQueue.main.async {
                guard self?.vaultSearchToken == token else { return }
                completion(hits)
            }
        }
    }
    func openHit(_ entry: VaultEntry, text: String) {
        showingSearch = false
        splitFocused = false
        open(entry)
        let query = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.35) { [weak self] in
            guard let self, self.currentPagePath == entry.relativePath else { return }
            if self.loading {
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.65) { [weak self] in
                    guard self?.currentPagePath == entry.relativePath else { return }
                    NotificationCenter.default.post(name:Notification.Name("acdianFindText"),object:nil,userInfo:["text":query])
                }
            } else {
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
        let titlesMap = currentFoldedTitles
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
        let titles = files.filter { (titlesMap[$0.id] ?? Self.searchFold(Self.editableName($0))).contains(needle) }.sorted(by:rank)
        let named = Set(titles.map(\.relativePath))
        let body = files.filter { !named.contains($0.relativePath) && (searchFolded[$0.relativePath].map { $0.range(of:needle,options:.literal).location != NSNotFound } ?? false) }.sorted(by:rank)
        return (Array(titles.prefix(8)),Array(body.prefix(6)))
    }

    private func attachmentsChanged(from old: String, to new: String, page: String) {
        guard let index, old.contains("[") || new.contains("[") || old.contains("<") || new.contains("<") else { return }
        let before = AttachmentReferences.targets(in:old), after = AttachmentReferences.targets(in:new)
        guard before != after else { return }
        let removed = AttachmentReferences.media(in:before.subtracting(after),from:page,index:index)
            .subtracting(AttachmentReferences.media(in:after,from:page,index:index))
            .filter { !isReadOnly($0) }
        let added = after.subtracting(before).filter { index.resolve($0,from:page) == nil }
        if !added.isEmpty { restoreTrashedAttachments(added) }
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
    func runAttachmentCleanup(completion: (() -> Void)? = nil) {
        let now = trashNow()
        let due = pendingCleanup.filter { $0.value <= now }.map(\.key)
        guard let index, !due.isEmpty else { scheduleAttachmentCleanup(); completion?(); return }
        for path in due { pendingCleanup[path] = nil }
        let root = index.root
        var editing: [(path: String, text: String)] = []
        if selected?.ext == "md" {
            let fallbackDraftPath = !draftFolder.isEmpty ? draftFolder + "/Draft.md" : selected!.relativePath
            editing.append((currentPagePath ?? fallbackDraftPath,isDraft ? draftContent : text))
        }
        if let splitEntry, splitEntry.ext == "md" { editing.append((splitEntry.relativePath,splitText)) }
        DispatchQueue.global(qos:.utility).async {
            let readable = AttachmentReferences.pagesOnDisk(index)
            let pages = (readable ?? []) + editing
            let unused = readable == nil ? [] : due.filter { path in
                FileManager.default.fileExists(atPath:root.appendingPathComponent(path).path)
                    && !AttachmentReferences.isReferenced(path,pages:pages,index:index)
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
                    var moved = false
                    for path in unused where self.pendingCleanup[path] == nil && !self.isReadOnly(path) && self.selected?.relativePath != path {
                        try trash.moveToTrash(relativePath:path)
                        moved = true
                        self.searchRemoved(path)
                        self.index = self.index?.removing(path)
                        if self.splitPath == path { self.closeSplit() }
                        if let i = self.tabs.firstIndex(where: { $0.path == path }), self.tabs[i].id != self.activeTabID { self.tabs.remove(at:i) }
                    }
                    if moved { self.refreshTrash(); self.statusValue = .attachmentsCleaned }
                } catch { self.error = self.localizedError(error) }
            }
        }
    }
    private func restoreTrashedAttachments(_ targets: Set<String>) {
        guard let root = index?.root else { return }
        let names = Set(targets.map { AttachmentReferences.fileName($0).lowercased() }.filter { MediaKinds.isMedia(($0 as NSString).pathExtension) })
        guard !names.isEmpty else { return }
        let candidates = trashEntries.filter { !$0.isDirectory && names.contains($0.name.lowercased()) }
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

    func showMarket() {
        guard ensurePageStorage() else { return }
        openID = UUID()
        withEditorSnapshot {
            guard self.leavePage() else { return }
            self.clearOpenDocument(); self.showingMarket = true; self.statusValue = .ready
        }
    }
    private(set) var componentRevision = 0
    private var componentMemo: (generation: Int, list: [(file: VaultEntry, instance: ComponentInstance)]) = (-1,[])
    var componentInstances: [(file: VaultEntry, instance: ComponentInstance)] {
        guard let index else { return [] }
        if componentMemo.generation != indexGeneration {
            componentMemo = (indexGeneration,index.files.filter { $0.ext == ComponentStore.fileExtension }.compactMap { file in ComponentStore.read(file.url).map { (file,$0) } })
        }
        return componentMemo.list
    }
    var componentHiddenFolders: Set<String> { Set(componentInstances.filter { $0.instance.hideSource }.map(\.instance.source)) }
    @discardableResult func createComponent(_ kind: ComponentKind, name typed: String, in folder: String, source: String, hideSource: Bool) -> Bool {
        guard ensurePageStorage(), let root = index?.root, !isReadOnly(folder) else { return false }
        let name = typed.trimmingCharacters(in:.whitespacesAndNewlines)
        guard Self.isValidSingleName(name,ending:"." + ComponentStore.fileExtension,maxUTF8:245) else {
            error = localized("请输入有效的名称，不包含 / 或 :。"); return false
        }
        do {
            let data: Data
            switch kind {
            case .roadmap: data = try RoadmapDocument.empty(source:source,title:name).encoded()
            case .workspace: data = try WorkspaceDocument.empty(source:source,title:name).encoded()
            case .cardIndex: data = try ComponentStore.encode(ComponentInstance(component:kind,source:source,hideSource:hideSource))
            }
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
    func updateComponent(_ file: VaultEntry, _ instance: ComponentInstance) {
        guard instance.component == .cardIndex, let root = index?.root, !isReadOnly(file.relativePath), let data = try? ComponentStore.encode(instance) else { return }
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
            componentRevision &+= 1
        }
        catch { self.error = localizedError(error) }
    }
    private func componentSourcesMoved(from old: String, to new: String) {
        guard old != new else { return }
        for (file,instance) in componentInstances where instance.source == old || instance.source.hasPrefix(old + "/") {
            var updated = instance
            updated.source = new + instance.source.dropFirst(old.count)
            let path = file.relativePath == old || file.relativePath.hasPrefix(old + "/") ? new + file.relativePath.dropFirst(old.count) : file.relativePath
            guard let root = index?.root else { continue }
            let url = root.appendingPathComponent(path)
            switch instance.component {
            case .roadmap:
                try? FileCoordination.writing(url,options:.forReplacing) {
                    guard var document = RoadmapDocument.read(url) else { return }
                    document.source = updated.source
                    try document.encoded().write(to:url,options:.atomic)
                }
                RoadmapPayload.invalidate(url)
            case .workspace:
                try? FileCoordination.writing(url,options:.forReplacing) {
                    guard var document = WorkspaceDocument.read(url) else { return }
                    document.source = updated.source
                    try document.encoded().write(to:url,options:.atomic)
                }
            case .cardIndex:
                guard let data = try? ComponentStore.encode(updated) else { continue }
                try? FileCoordination.write(data,to:url)
            }
        }
        componentMemo = (-1,[])
        componentRevision &+= 1
    }

    @Published var roadmapRevision = 0
    @discardableResult func saveRoadmap(_ file: VaultEntry, nodes: [RoadmapNode] = [], edges: [RoadmapEdge] = [], removed: [String: Double] = [:]) -> RoadmapDocument? {
        guard let root = index?.root, !isReadOnly(file.relativePath) else { return nil }
        let canonicalRoot = root.standardizedFileURL.resolvingSymlinksInPath()
        let targetParent = file.url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        guard targetParent.pathComponents == canonicalRoot.pathComponents || VaultIndex.contains(targetParent,in:canonicalRoot),
              (try? file.url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true else {
            self.error = localizedError(VaultCoreError.unsafeLocation(file.url))
            return nil
        }
        do {
            let saved: RoadmapDocument? = try FileCoordination.writing(file.url,options:.forReplacing) {
                guard let disk = RoadmapDocument.read(file.url) else { return nil }
                var change = disk
                change.nodes = nodes; change.edges = edges; change.removed = removed
                let merged = MetadataMerge.roadmap(local:change,disk:disk,now:Date().timeIntervalSince1970)
                guard merged != disk else { return disk }
                try merged.encoded().write(to:file.url,options:.atomic)
                return merged
            }
            RoadmapPayload.invalidate(file.url)
            roadmapRevision &+= 1
            return saved
        } catch { self.error = localizedError(error); return nil }
    }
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
    private func roadmapPagesMoved(from old: String, to new: String) {
        guard old != new, let root = index?.root else { return }
        if modules.contains(where: { $0.home == old || $0.home?.hasPrefix(old + "/") == true }) {
            for i in modules.indices {
                if let home = modules[i].home, home == old || home.hasPrefix(old + "/") {
                    modules[i].home = new + home.dropFirst(old.count)
                }
            }
            saveModules()
        }
        RoadmapPayload.invalidate()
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

    func importFiles(_ urls: [URL], to target: PageDropTarget) {
        guard let root = index?.root, !urls.isEmpty, !isReadOnly(target.folder) else { return }
        let destination = target.folder.isEmpty ? root : root.appendingPathComponent(target.folder,isDirectory:true)
        let request = UUID(); loadID = request; loading = true
        DispatchQueue.global(qos:.userInitiated).async {
            let fm = FileManager.default
            var copied: [String] = [], failure: Error?
            for source in urls {
                let from = source.standardizedFileURL.resolvingSymlinksInPath()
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

    @Published private(set) var splitPath: String? { didSet { saveSplitState() } }
    @Published private(set) var splitEntry: VaultEntry?
    @Published private(set) var splitLoading = false
    @Published private(set) var splitDocumentID = UUID()
    @Published var splitOnLeft = false { didSet { saveSplitState() } }
    @Published var splitFraction: CGFloat = 0.5 { didSet { saveSplitState() } }
    @Published var splitFocused = false
    var splitRefreshPending = false
    private(set) var splitText = ""
    private(set) var splitOriginal = ""
    private var splitTypedTitle: String?
    private var splitSaveTask: Task<Void,Never>?
    static let textExtensions: Set<String> = ["txt","json","csv","css","js","yaml","yml","canvas","xml","html","log"]
    var splitDirty: Bool {
        guard let splitEntry, splitEntry.ext == "md", !splitLoading, !isReadOnly(splitEntry.relativePath) else { return false }
        return !splitText.sameBytes(splitOriginal)
    }
    func openInSplit(_ entry: VaultEntry) {
        guard !entry.isDirectory, entry.relativePath != splitPath else { return }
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
    @discardableResult func closeSplit() -> Bool {
        guard saveSplit(), splitTitleEditEnded() else { return false }
        splitSaveTask?.cancel(); splitSaveTask = nil; splitTypedTitle = nil; splitRefreshPending = false
        splitPath = nil; splitEntry = nil; splitText = ""; splitOriginal = ""; splitLoading = false; splitDocumentID = UUID(); splitFocused = false
        imageViewerOpen = false
        return true
    }
    func swapSplitSides() { splitOnLeft.toggle(); splitFraction = 1 - splitFraction }
    func openInFocusedColumn(_ entry: VaultEntry) {
        guard selected != nil, !showingTrash, !showingMarket else { open(entry); return }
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
            if case .merged(let merged) = try VaultFileIO.saveMerging(splitText,at:entry.url,base:splitOriginal,allowedRoot:index?.root) {
                splitText = Self.body(merged,entry)
                splitRefreshPending = true
                objectWillChange.send()
            }
            attachmentsChanged(from:splitOriginal,to:splitText,page:entry.relativePath)
            splitOriginal = splitText; searchSaved(entry.id,splitText); lastAutosaveError = nil
            return true
        } catch { reportSaveFailure(error,automatically:automatically); return false }
    }
    static func leadingTitle(_ text: String) -> String? {
        let line = text.prefix { !$0.isNewline }
        guard line.hasPrefix("#"), let space = line.dropFirst().first, space == " " || space == "\t" else { return nil }
        let title = line.dropFirst(2).trimmingCharacters(in:.whitespaces)
        return title.isEmpty ? nil : title
    }
    static func withoutNameHeading(_ text: String, name: String) -> String {
        guard let h1 = leadingTitle(text) else { return text }
        let base = draftFilenameBase(h1)
        let matches = h1 == name
            || h1.caseInsensitiveCompare(name) == .orderedSame
            || base.caseInsensitiveCompare(name) == .orderedSame
            || (!base.isEmpty && name.lowercased().hasPrefix(base.lowercased() + " "))
        guard matches else { return text }
        var rest = Substring(text).drop { !$0.isNewline }
        for _ in 0..<2 where rest.first?.isNewline == true { rest = rest.dropFirst() }
        return String(rest)
    }
    private static func body(_ text: String, _ entry: VaultEntry) -> String {
        entry.ext == "md" ? withoutNameHeading(text,name:entry.url.deletingPathExtension().lastPathComponent) : text
    }
    func recordCommentsStamp(for path: String) {
        guard !path.isEmpty, let root = index?.root else { return }
        let stamp = FileStamp(of:PageComments.sidecar(of:root.appendingPathComponent(path)))
        for tab in tabs where tab.path == path {
            tabMemory[tab.id,default:TabMemory()].commentsStamp = stamp
        }
    }
    private static let commentSaveQueue = DispatchQueue(label:"com.acdian.comments.save",qos:.utility)
    func storeComments(_ json: String?, page path: String?) {
        guard let rawPath = path, !rawPath.isEmpty, let root = index?.root else { return }
        var resolved = rawPath
        if isDraft, rawPath == selected?.relativePath {
            if draftFile == nil { _ = saveDraft(automatically:true) }
            guard let persisted = currentPagePath else { return }
            resolved = persisted
        }
        guard !isReadOnly(resolved) else { return }
        let targetPath = resolved
        Self.commentSaveQueue.async {
            do {
                try PageComments.write(json,page:targetPath,root:root)
                DispatchQueue.main.async { self.recordCommentsStamp(for:targetPath) }
            } catch {
                DispatchQueue.main.async { self.error = self.localized("评论保存失败：%@",self.localizedError(error)) }
            }
        }
    }
    func restoreEarlierComments() {
        guard let entry = selected, entry.ext == "md", !isDraft, let root = index?.root else { return }
        guard saveBeforeLeaving() else { return }
        do {
            let count = try PageComments.restoreEarlier(page:entry.relativePath,root:root)
            if count > 0 { editorDocumentID = UUID() }
            self.error = count > 0 ? localized("已恢复 %d 条评论",count) : localized("这一页没有可以恢复的评论")
        } catch { self.error = localized("评论保存失败：%@",localizedError(error)) }
    }
    private var leftCommentsChecked = Date.distantPast
    private var leftCommentsQueued = false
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
    @discardableResult func leavePage() -> Bool {
        guard saveBeforeLeaving() else { return false }
        return titleEditEnded()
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
        guard let beforeIndex = index else { return nil }
        let newIndex = beforeIndex.renaming(entry.relativePath,to:newPath)
        searchMoved(from:entry.relativePath,to:newPath)
        DocumentKernel.shared.notifyRenameOrMove(from:entry.relativePath,to:newPath,root:root)
        rewriteVaultLinks(from:entry.relativePath,to:newPath,before:beforeIndex,after:newIndex)
        index = newIndex; rebuildSearch()
        return newIndex.files.first { $0.relativePath == newPath }
    }
    private func rewriteVaultLinks(from oldPrefix: String, to newPrefix: String, before: VaultIndex, after: VaultIndex) {
        guard oldPrefix != newPrefix else { return }
        let root = after.root
        var moved: [String:String] = [:]
        for file in before.files where file.relativePath == oldPrefix || file.relativePath.hasPrefix(oldPrefix + "/") {
            moved[file.relativePath] = newPrefix + file.relativePath.dropFirst(oldPrefix.count)
        }
        guard !moved.isEmpty else { return }
        if selected?.ext == "md", dirty { _ = save(automatically:isDraft) }
        if splitDirty { _ = saveSplit() }
        for file in after.files where file.ext == "md" && !isReadOnly(file.relativePath) && file.size < 2_000_000 && !CloudFiles.isNotDownloaded(file.url) {
            let oldSourcePath: String
            if file.relativePath == newPrefix || file.relativePath.hasPrefix(newPrefix + "/") {
                oldSourcePath = oldPrefix + file.relativePath.dropFirst(newPrefix.count)
            } else {
                oldSourcePath = file.relativePath
            }
            if let cached = searchCache[file.id], searchStamps[file.id] == FileStamp(file) {
                if !cached.contains("[") { continue }
                let preview = MarkdownKnowledge.rewriteLinks(in:cached,oldSourcePath:oldSourcePath,newSourcePath:file.relativePath,before:before,after:after,moved:moved)
                if preview == cached { continue }
            }
            guard let disk = try? VaultFileIO.readMarkdown(at:file.url,allowedRoot:root) else { continue }
            guard disk.contains("[") else { continue }
            let updated = MarkdownKnowledge.rewriteLinks(in:disk,oldSourcePath:oldSourcePath,newSourcePath:file.relativePath,before:before,after:after,moved:moved)
            guard updated != disk else { continue }
            try? VaultFileIO.saveMarkdown(updated,at:file.url,expectedContent:disk,allowedRoot:root)
            searchSaved(file.id,updated)
            for tab in tabs where tab.path == file.relativePath {
                tabMemory[tab.id]?.text = updated
                tabMemory[tab.id]?.stamp = FileStamp(of:file.url)
            }
            if isDraft, draftFile?.relativePath == file.relativePath {
                savedDraftContent = updated
                let stripped = Self.body(updated,file)
                text = Self.withoutNameHeading(stripped,name:draftTitle.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "New Page" : draftTitle.trimmingCharacters(in:.whitespacesAndNewlines))
                originalText = text
                refreshPending = true
            } else if selected?.relativePath == file.relativePath, !isDraft {
                originalText = updated
                text = Self.body(updated,file)
                refreshPending = true
            }
            if splitEntry?.relativePath == file.relativePath {
                splitOriginal = updated
                splitText = Self.body(updated,file)
                splitRefreshPending = true
            }
        }
        linkMemo = nil
        backlinkMemo = nil
    }
    private func followSplitEntry() {
        guard let path = splitPath else { return }
        if let entry = index?.files.first(where: { $0.relativePath == path }) { splitEntry = entry }
        else {
            splitSaveTask?.cancel(); splitSaveTask = nil; splitTypedTitle = nil; splitRefreshPending = false
            splitPath = nil; splitEntry = nil; splitText = ""; splitOriginal = ""; splitLoading = false; splitDocumentID = UUID(); splitFocused = false
        }
    }

    private var memoStore: (generation: Int, values: [String:Any]) = (-1,[:])
    func memo<T>(_ key: String, _ make: () -> T) -> T {
        if memoStore.generation != indexGeneration { memoStore = (indexGeneration,[:]) }
        if let raw = memoStore.values[key], let value = raw as? T { return value }
        if memoStore.values.count > 256 { memoStore.values.removeAll(keepingCapacity:true) }
        let value = make(); memoStore.values[key] = value
        return value
    }
}
