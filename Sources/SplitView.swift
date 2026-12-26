import SwiftUI
import WebKit
import PDFKit

struct SplitTabBar: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    var atWindowEdge = false
    @State private var hovering = false
    @State private var swapHovering = false
    var body: some View {
        GeometryReader { geometry in
            let leading: CGFloat = !atWindowEdge || model.fullScreen ? 8 : 82
            HStack(alignment:.bottom,spacing:0) {
                ChromeTab(title:AppModel.editableName(entry),symbol:FileRow.symbol(ext:entry.ext.lowercased()),active:true,dimmed:!model.splitFocused,hovering:hovering,width:min(ChromeTab.maxWidth,max(ChromeTab.minWidth,geometry.size.width - leading - 44)),accent:Color.acPink,closeLabel:model.localized("关闭分屏")) { model.closeSplit() }
                    .onTapGesture { model.splitFocused = true }
                    .onHover { hovering = $0 }
                    .help(entry.relativePath)
                Spacer(minLength:0)
                Button {
                    withAnimation(ACPaperMotion.sheetTurn) { model.swapSplitSides() }
                } label: {
                    ACHandIcon(kind:.swap,size:15.5,hovered:swapHovering)
                        .frame(width:28,height:28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.2))
                .onHover { swapHovering = $0 }
                .frame(maxHeight:.infinity,alignment:.center)
                .help(model.localized("左右互换")).accessibilityLabel(model.localized("左右互换"))
            }.padding(.leading,leading).padding(.trailing,12).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
        }
        .background {
            ZStack(alignment:.bottom) {
                Color.rail.opacity(0.68)
                Rectangle().fill(Color.ink.opacity(0.32)).frame(height:1)
            }
        }
        .contentShape(Rectangle()).clipped()
    }
}

struct SplitPane: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    var body: some View { content.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.clear) }
    @ViewBuilder private var content: some View {
        if model.splitLoading { ACSpriteLoopView(kind:.pages,height:88,fps:5.5) }
        else { DocumentKernel.shared.splitView(for: entry, model: model) }
    }
}

struct SplitDivider: View {
    @EnvironmentObject var model: AppModel
    let width: CGFloat
    let leftWidth: CGFloat
    @Binding var dragFraction: CGFloat?
    @State private var start: CGFloat?
    @State private var hovering = false
    @State private var cursorPushed = false
    private func updateCursor() {
        let want = hovering || start != nil
        if want && !cursorPushed { NSCursor.resizeLeftRight.push(); cursorPushed = true }
        else if !want && cursorPushed { NSCursor.pop(); cursorPushed = false }
    }
    var body: some View {
        let active = hovering || start != nil
        ZStack {
            HStack(spacing:0) {
                LinearGradient(
                    colors:[.clear,Color.black.opacity(active ? 0.14 : 0.08)],
                    startPoint:.leading,
                    endPoint:.trailing
                )
                .frame(width:12)
                LinearGradient(
                    colors:[Color.black.opacity(active ? 0.14 : 0.08),.clear],
                    startPoint:.leading,
                    endPoint:.trailing
                )
                .frame(width:12)
            }
            .frame(width:24)
            .allowsHitTesting(false)

            Rectangle()
                .fill(active ? Color.acPink : Color.ink.opacity(0.28))
                .frame(width:active ? 1.5 : 1)
                .frame(maxHeight:.infinity)

            ACPerforation(axis:.vertical,color:active ? Color.acPink : Color.ink,opacity:active ? 0.88 : 0.36)
                .frame(height:active ? 44 : 26)
                .background {
                    if active {
                        Rectangle()
                            .fill(Color.canvas)
                            .overlay(Rectangle().strokeBorder(Color.acPink,lineWidth:1))
                            .frame(width:7,height:48)
                    }
                }
                .allowsHitTesting(false)
        }
        .frame(width:9)
        .frame(maxHeight:.infinity)
        .contentShape(Rectangle())
        .animation(ACPaperMotion.ticketTug,value:active)
        .onHover { inside in
            hovering = inside
            updateCursor()
        }
        .onDisappear {
            dragFraction = nil
            start = nil
            hovering = false
            if cursorPushed { NSCursor.pop(); cursorPushed = false }
        }
        .gesture(DragGesture(minimumDistance:1,coordinateSpace:.global)
            .onChanged { drag in
                let origin = start ?? leftWidth
                if start == nil { start = origin; updateCursor() }
                if width > 0 { dragFraction = min(max((origin + drag.translation.width) / width,0.2),0.8) }
            }
            .onEnded { _ in
                if let final = dragFraction { model.splitFraction = final }
                dragFraction = nil
                start = nil
                updateCursor()
            })
        .simultaneousGesture(TapGesture(count:2).onEnded {
            withAnimation(ACPaperMotion.sheetTurn) {
                dragFraction = nil
                model.splitFraction = 0.5
            }
        })
    }
}

struct PaneClickWatcher: NSViewRepresentable {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var blindBoxState = BlindBoxOverlayState.shared
    let onClick: () -> Void
    init(onClick: @escaping () -> Void) {
        self.onClick = onClick
    }
    func makeNSView(context: Context) -> WatcherView {
        let view = WatcherView()
        view.onClick = onClick
        view.isEnabled = model.activeOverlay == nil && !blindBoxState.isOpen
        return view
    }
    func updateNSView(_ view: WatcherView, context: Context) {
        view.onClick = onClick
        view.isEnabled = model.activeOverlay == nil && !blindBoxState.isOpen
    }
    static func dismantleNSView(_ view: WatcherView, coordinator: ()) { view.stop() }
    final class WatcherView: NSView {
        var onClick: () -> Void = {}
        var isEnabled = true
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow(); stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] event in
                guard let self, self.isEnabled, !BlindBoxOverlayState.shared.isOpen, !self.isHiddenOrHasHiddenAncestor,
                      let window = self.window, event.window === window, window.attachedSheet == nil,
                      let contentView = window.contentView,
                      let hit = contentView.hitTest(event.locationInWindow),
                      hit.isDescendant(of:contentView) else { return event }
                if self.bounds.contains(self.convert(event.locationInWindow,from:nil)) { self.onClick() }
                return event
            }
        }
        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
        deinit { stop() }
    }
}

struct SplitPDFView: View {
    @EnvironmentObject var model: AppModel
    let url: URL
    @StateObject private var controller = SplitPDFController()
    @State private var showFind = false
    @State private var findQuery = ""
    @FocusState private var findFocused: Bool
    var body: some View {
        ZStack(alignment:.topTrailing) {
            SplitPDFCanvas(url:url,controller:controller)
            if showFind {
                HStack(spacing:6) {
                    ACCropMark(size:7,opacity:0.55)
                    Image(systemName:"magnifyingglass")
                        .font(.system(size:11,weight:.bold))
                        .foregroundStyle(Color.ink.opacity(0.62))
                    TextField("",text:$findQuery)
                        .textFieldStyle(.plain)
                        .font(ACFont.tech(12))
                        .foregroundStyle(Color.ink)
                        .frame(width:150)
                        .focused($findFocused)
                        .accessibilityLabel(model.localized("在页面中查找"))
                        .onSubmit { controller.nextMatch() }
                        .onExitCommand { closeFind() }
                    if !findQuery.isEmpty {
                        Text(controller.matches.isEmpty ? "0/0" : "\(controller.matchIndex + 1)/\(controller.matches.count)")
                            .font(ACFont.tech(10.5,weight:.bold))
                            .monospacedDigit()
                            .foregroundStyle(controller.matches.isEmpty ? Color.acPink : Color.ink.opacity(0.72))
                    }
                    Button { controller.previousMatch() } label: {
                        Image(systemName:"chevron.up")
                            .font(.system(size:10,weight:.bold))
                            .foregroundStyle(Color.ink)
                            .frame(width:22,height:22)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2))
                    .disabled(controller.matches.isEmpty)
                    .opacity(controller.matches.isEmpty ? 0.35 : 1)
                    Button { controller.nextMatch() } label: {
                        Image(systemName:"chevron.down")
                            .font(.system(size:10,weight:.bold))
                            .foregroundStyle(Color.ink)
                            .frame(width:22,height:22)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2))
                    .disabled(controller.matches.isEmpty)
                    .opacity(controller.matches.isEmpty ? 0.35 : 1)
                    Button { closeFind() } label: {
                        Image(systemName:"xmark")
                            .font(.system(size:10,weight:.bold))
                            .foregroundStyle(Color.ink)
                            .frame(width:22,height:22)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2))
                }
                .padding(.horizontal,10)
                .padding(.vertical,7)
                .background(PaperSurface().clipped())
                .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
                .overlay(alignment:.top) { Rectangle().fill(Color.acPink).frame(height:2) }
                .background {
                    Rectangle()
                        .fill(Color.ink)
                        .offset(x:3,y:3)
                }
                .padding(.top,10)
                .padding(.trailing,12)
            }
        }
        .onChange(of:findQuery) { _, value in controller.find(value) }
        .onChange(of:url) { _, _ in closeFind() }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { note in
            guard note.userInfo?["split"] as? Bool == true else { return }
            showFind = true
            DispatchQueue.main.async { findFocused = true }
        }
    }
    private func closeFind() {
        showFind = false
        findQuery = ""
        controller.clearFind()
    }
}

@MainActor private final class SplitPDFController: ObservableObject {
    weak var view: PDFView?
    @Published var matches: [PDFSelection] = []
    @Published var matchIndex = 0
    func find(_ query: String) {
        let trimmed = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty, let view, let doc = view.document else {
            clearFind()
            return
        }
        let found = doc.findString(trimmed,withOptions:[.caseInsensitive,.diacriticInsensitive])
        matches = found
        matchIndex = 0
        view.highlightedSelections = found
        if let first = found.first {
            view.setCurrentSelection(first,animate:true)
            view.go(to:first)
        } else {
            view.clearSelection()
        }
    }
    func nextMatch() {
        guard !matches.isEmpty, let view else { return }
        matchIndex = (matchIndex + 1) % matches.count
        let target = matches[matchIndex]
        view.setCurrentSelection(target,animate:true)
        view.go(to:target)
    }
    func previousMatch() {
        guard !matches.isEmpty, let view else { return }
        matchIndex = (matchIndex - 1 + matches.count) % matches.count
        let target = matches[matchIndex]
        view.setCurrentSelection(target,animate:true)
        view.go(to:target)
    }
    func clearFind() {
        matches = []
        matchIndex = 0
        view?.highlightedSelections = nil
        view?.clearSelection()
    }
}

private struct SplitPDFCanvas: NSViewRepresentable {
    let url: URL
    let controller: SplitPDFController
    @Environment(\.colorScheme) private var colorScheme
    private static func pdfBackgroundColor(for scheme: ColorScheme) -> NSColor {
        scheme == .dark
            ? NSColor(srgbRed:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2,alpha:1)
            : NSColor(srgbRed:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2,alpha:1)
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> PDFView {
        let view = MenuFreePDFView(); view.autoScales = true; view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical; view.backgroundColor = Self.pdfBackgroundColor(for:context.environment.colorScheme)
        context.coordinator.view = view
        controller.view = view
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {
        view.backgroundColor = Self.pdfBackgroundColor(for:colorScheme)
        controller.view = view
        let c = context.coordinator
        guard c.url != url else { return }
        c.url = url
        c.generation &+= 1
        let gen = c.generation, targetURL = url
        view.document = nil
        DispatchQueue.global(qos:.userInitiated).async {
            let doc = PDFDocument(url:targetURL)
            DispatchQueue.main.async {
                guard c.generation == gen, c.url == targetURL, let pdfView = c.view else { return }
                pdfView.document = doc
                pdfView.autoScales = true
            }
        }
    }
    final class Coordinator {
        var url: URL?; weak var view: PDFView?; var generation = 0
    }
}

struct SplitMarkdownEditor: NSViewRepresentable {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        SplitEditorHost.shared.attach(to:container)
        return container
    }
    func updateNSView(_ container: NSView, context: Context) {
        let host = SplitEditorHost.shared
        host.model = model; host.appearance = colorScheme == .light ? "light" : "dark"
        if LiveEditorHost.shared.model == nil { LiveEditorHost.shared.model = model }
        host.attach(to:container)
        host.render()
    }
    static func dismantleNSView(_ container: NSView, coordinator: ()) { SplitEditorHost.shared.detach(from:container) }
}

@MainActor final class SplitEditorHost: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = SplitEditorHost()
    let view: WKWebView
    weak var model: AppModel? { didSet { if model !== oldValue { attachBridge() } } }
    var appearance = "dark"
    private var ready = false
    private var installed: UUID?
    private var lastConfig = ""
    private var lastJSText: String?
    private var sentFilesGeneration = -1
    private var latestRevision = -1
    private var pendingAnchor: String?
    private var pendingAnchorPath: String?
    private override init() {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(SchemeRelay(),forURLScheme:"acdian-resource")
        view = WKWebView(frame:NSRect(x:0,y:0,width:600,height:700),configuration:config)
        super.init()
        config.userContentController.add(MessageRelay(self),name:"acdian")
        NotificationCenter.default.addObserver(forName:Notification.Name("acdianFindInPage"),object:nil,queue:.main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, note.userInfo?["split"] as? Bool == true else { return }
                self.view.window?.makeFirstResponder(self.view)
                self.view.evaluateJavaScript("window.acdianFind&&window.acdianFind(\((note.userInfo?["replace"] as? Bool) == true))",completionHandler:nil)
            }
        }
        NotificationCenter.default.addObserver(forName:Notification.Name("acdianStartComment"),object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model?.splitFocused == true, self.model?.splitEntry?.ext == "md", self.installed == self.model?.splitDocumentID else { return }
                self.view.window?.makeFirstResponder(self.view)
                self.view.evaluateJavaScript("window.acdianStartComment&&window.acdianStartComment()",completionHandler:nil)
            }
        }
        NotificationCenter.default.addObserver(forName:Notification.Name("acdianAskAI"),object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model?.splitFocused == true, self.model?.splitEntry?.ext == "md", self.installed == self.model?.splitDocumentID else { return }
                self.view.window?.makeFirstResponder(self.view)
                self.view.evaluateJavaScript("window.acdianAskAI&&window.acdianAskAI()",completionHandler:nil)
            }
        }
        view.setValue(false,forKey:"drawsBackground")
        view.navigationDelegate = self
        view.isInspectable = false
        view.autoresizingMask = [.width,.height]
        load()
    }
    private func load() {
        ready = false; installed = nil; lastConfig = ""; lastJSText = nil; sentFilesGeneration = -1
        if let url = Bundle.main.url(forResource:"live-editor",withExtension:"html") { view.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent()) }
    }
    private func attachBridge() {
        guard let model else { return }
        model.splitEditorSnapshot = { [weak self] done in
            guard let self else { done(nil); return }
            self.snapshot(done)
        }
    }
    func focusEditor() {
        guard ready, installed == model?.splitDocumentID else { return }
        view.window?.makeFirstResponder(view)
        view.evaluateJavaScript("window.acdianEditor&&window.acdianEditor.focus();",completionHandler:nil)
    }
    func attach(to container: NSView) {
        guard view.superview !== container else { return }
        view.frame = container.bounds; container.addSubview(view)
    }
    func detach(from container: NSView) {
        if view.superview === container { view.removeFromSuperview() }
        if model?.splitEntry?.ext != "md" { pendingAnchor = nil; pendingAnchorPath = nil }
    }
    func snapshot(_ done: @escaping (EditorSnapshot?) -> Void) {
        guard let model, let entry = model.splitEntry, entry.ext == "md", !model.splitLoading else { done(nil); return }
        guard ready, installed == model.splitDocumentID else {
            done(EditorSnapshot(text:model.splitText,currentPath:entry.relativePath))
            return
        }
        let expected = model.splitDocumentID
        let expectedPath = entry.relativePath
        view.evaluateJavaScript("window.acdianGetDocument()") { [weak self] result, error in
            guard let self, let model = self.model, self.installed == expected, model.splitDocumentID == expected else { done(nil); return }
            guard error == nil,
                  let result = result as? [String:Any],
                  var text = result["text"] as? String,
                  result["documentID"] as? String == expected.uuidString else {
                done(EditorSnapshot(text:model.splitText,currentPath:expectedPath))
                return
            }
            text.makeContiguousUTF8()
            let revision = result["revision"] as? Int ?? self.latestRevision
            let newest = revision < self.latestRevision ? (self.lastJSText ?? text) : text
            self.latestRevision = max(self.latestRevision,revision)
            self.lastJSText = newest
            model.splitEdited(newest,documentID:expected)
            done(EditorSnapshot(
                text:newest,
                currentPath:expectedPath,
                selectionAnchor:result["selectionAnchor"] as? Int,
                selectionHead:result["selectionHead"] as? Int,
                scrollPosition:result["scrollPosition"] as? Int,
                scrollOffset:(result["scrollOffset"] as? NSNumber)?.doubleValue
            ))
        }
    }
    func render() {
        guard ready, let model else { return }
        guard let entry = model.splitEntry, entry.ext == "md", !model.splitLoading else {
            if model.splitEntry?.ext != "md" { pendingAnchor = nil; pendingAnchorPath = nil }
            return
        }
        let id = model.splitDocumentID
        let accentHex = ModuleStyle.accentHex(model.moduleColor(for:entry),dark:appearance == "dark")
        let editableFlag = !model.isReadOnly(entry.relativePath)
        let pageTitleStr = entry.url.deletingPathExtension().lastPathComponent
        let configKey = "\(entry.relativePath)|\(id.uuidString)|\(entry.name)|\(model.fontSize)|\(model.widePage)|\(editableFlag)|\(model.language.rawValue)|\(appearance)|\(accentHex)|\(pageTitleStr)"
        let newDocument = installed != id
        if newDocument && pendingAnchorPath != entry.relativePath { pendingAnchor = nil; pendingAnchorPath = nil }
        let refreshPending = model.splitRefreshPending
        let sendText = newDocument || (refreshPending && (lastJSText.map { !model.splitText.sameBytes($0) } ?? true))
        let sendFiles = sentFilesGeneration != model.indexGeneration
        guard sendText || sendFiles || configKey != lastConfig else { return }
        var payload: [String:Any] = ["currentPath":entry.relativePath,"documentID":id.uuidString,"tabID":"split","openTabs":["split"],"title":entry.name,"draft":true,"fontSize":model.fontSize,"widePage":model.widePage,
                                     "editable":editableFlag,"language":model.language.rawValue,"appearance":appearance,"accentHex":accentHex,"pageTitle":pageTitleStr]
        if sendFiles { payload["files"] = model.index?.files.map(\.relativePath) ?? [] }
        if refreshPending {
            model.splitRefreshPending = false
            if sendText && !newDocument { payload["refresh"] = ["base":lastJSText ?? ""] }
        }
        if sendText {
            payload["text"] = model.splitText
            if payload["refresh"] == nil {
                payload["comments"] = model.latestComments(for:entry.relativePath,at:entry.url).flatMap { String(data:$0,encoding:.utf8) } ?? ""
            }
        }
        guard let json = ComponentBridge.json(payload,sorted:true) else { return }
        if newDocument || (sendText && payload["refresh"] == nil) { latestRevision = -1 }
        if sendText { lastJSText = model.splitText }
        if sendFiles { sentFilesGeneration = model.indexGeneration }
        installed = id; lastConfig = configKey
        view.evaluateJavaScript("document.documentElement.style.setProperty('--pink','\(accentHex)');window.acdianSetDocument(\(json));") { [weak self] _,error in
            guard let self else { return }
            if error != nil { if self.installed == id { self.installed = nil; self.lastConfig = ""; self.lastJSText = nil; self.sentFilesGeneration = -1 }; return }
            if self.installed == id, let anchor = self.pendingAnchor, self.pendingAnchorPath == entry.relativePath {
                self.pendingAnchor = nil; self.pendingAnchorPath = nil; self.scroll(to:anchor)
            }
        }
    }
    private func scroll(to anchor: String) {
        guard let json = ComponentBridge.json([anchor]) else { return }
        view.evaluateJavaScript("window.acdianScrollTo(\(json)[0]);",completionHandler:nil)
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let value = message.body as? [String:Any], let type = value["type"] as? String else { return }
        if type == "ready" { ready = true; installed = nil; render(); return }
        if type == "comments" { model?.storeComments(value["data"] as? String,page:value["currentPath"] as? String); return }
        if model?.answerEditorRequest(value,reply:{ [weak self] script in self?.view.evaluateJavaScript(script,completionHandler:nil) }) == true { return }
        guard let model, let id = installed, id == model.splitDocumentID, value["documentID"] as? String == id.uuidString else { return }
        if type == "change", var text = value["text"] as? String {
            let revision = value["revision"] as? Int ?? latestRevision
            guard revision >= latestRevision else { return }
            latestRevision = revision
            text.makeContiguousUTF8()
            lastJSText = text
            model.splitEdited(text,documentID:id)
        }
        if type == "save", var text = value["text"] as? String {
            text.makeContiguousUTF8()
            lastJSText = text
            model.splitEdited(text,documentID:id)
            _ = model.saveSplit()
        }
        if type == "paste" { pasteIntoSplit() }
        if type == "pickImage" { importAttachment(imagesOnly:true) }
        if type == "applyTemplate", let tplPath = value["path"] as? String { applyTemplateToSplit(path:tplPath) }
        if type == "openCommands" {
            let query = (value["query"] as? String) ?? ""
            if query.hasPrefix("template:") {
                model.showingSearch = false
                model.showingJump = true
            } else {
                model.showingJump = false
                if !query.isEmpty { model.query = query }
                model.showingSearch = true
            }
        }
        if type == "refreshMergeNeeded" { model.handleRefreshMergeNeeded(path:model.splitPath ?? "") }
        if type == "external", let target = value["target"] as? String { model.external(target) }
        if type == "copyImage", let target = value["target"] as? String { model.copyImage(target,from:model.splitPath ?? "") }
        if type == "revealImage", let target = value["target"] as? String { model.revealImage(target,from:model.splitPath ?? "") }
        if type == "imageViewer" { model.imageViewerOpen = value["open"] as? Bool ?? false }
        if type == "copy", let text = value["text"] as? String { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text,forType:.string) }
        if type == "titleTyped", let title = value["title"] as? String { model.splitTitleTyped(title) }
        if type == "titleEnded", !model.splitTitleEditEnded() { view.evaluateJavaScript("window.acdianRefreshTitle()",completionHandler:nil) }
        if type == "tagClicked", let tag = value["tag"] as? String { model.filterByTag(tag) }
        if type == "navigate", let target = value["target"] as? String {
            if target.hasPrefix("#") { scroll(to:String(target.dropFirst())); return }
            guard let entry = model.resolveOrCreateForNavigation(target,from:model.splitPath ?? "") else { return }
            let fragment = MarkdownKnowledge.fragment(in:target)
            if entry.relativePath == model.currentPagePath { if !fragment.isEmpty { model.anchor = fragment }; return }
            pendingAnchor = fragment.isEmpty ? nil : fragment
            pendingAnchorPath = fragment.isEmpty ? nil : entry.relativePath
            if entry.relativePath == model.splitPath { if let anchor = pendingAnchor { pendingAnchor = nil; pendingAnchorPath = nil; scroll(to:anchor) } }
            else { model.openInSplit(entry) }
        }
    }
    private func insertIntoSplit(_ text: String, block: Bool) {
        guard let json = ComponentBridge.json([text,UUID().uuidString,block]) else { return }
        view.evaluateJavaScript("window.acdianInsertText(\(json)[0],\(json)[1],\(json)[2]);",completionHandler:nil)
    }
    private func pasteIntoSplit() {
        guard let model, let entry = model.splitEntry, !model.isReadOnly(entry.relativePath), !model.isReadOnly(model.attachmentsFolder) else { return }
        let pb = NSPasteboard.general
        let files = AttachmentPasteboard.fileURLs(pb)
        if !files.isEmpty {
            do {
                let links = try files.map { src in try model.storeAttachment(named:src.lastPathComponent) { try FileManager.default.copyItem(at:src,to:$0) } }
                insertIntoSplit(links.joined(separator:"\n"),block:true)
            } catch { model.error = model.localizedError(error) }
        } else if let img = AttachmentPasteboard.image(pb) {
            let fmt = DateFormatter(); fmt.locale = Locale(identifier:"en_US_POSIX"); fmt.dateFormat = "yyyyMMddHHmmss"
            do {
                let link = try model.storeAttachment(named:"Pasted image \(fmt.string(from:Date())).\(img.ext)") { try img.data.write(to:$0,options:.withoutOverwriting) }
                insertIntoSplit(link,block:true)
            } catch { model.error = model.localizedError(error) }
        } else if let text = pb.string(forType:.string) {
            insertIntoSplit(text,block:false)
        }
    }
    func importAttachment(imagesOnly: Bool = false) {
        guard let model, let entry = model.splitEntry, entry.ext == "md", !model.isReadOnly(entry.relativePath), !model.isReadOnly(model.attachmentsFolder) else { return }
        model.services.pickFiles(message:"",imagesOnly:imagesOnly) { [weak self, weak model] urls in
            guard let self, let model, !urls.isEmpty else { return }
            do {
                let links = try urls.map { src in try model.storeAttachment(named:src.lastPathComponent) { try FileManager.default.copyItem(at:src,to:$0) } }
                self.insertIntoSplit(links.joined(separator:"\n"),block:true)
            } catch { model.error = model.localizedError(error) }
        }
    }
    private func applyTemplateToSplit(path: String) {
        guard let model, let root = model.index?.root, let entry = model.splitEntry, !model.isReadOnly(entry.relativePath),
              let tpl = model.index?.files.first(where: { $0.relativePath == path }) else { return }
        let raw = (try? VaultFileIO.readMarkdown(at:tpl.url,allowedRoot:root)) ?? ""
        let modName = model.module(containing:entry.relativePath)?.name ?? ""
        let rendered = MarkdownKnowledge.substituteTemplate(raw,title:AppModel.editableName(entry),moduleName:modName)
        insertIntoSplit(rendered,block:!model.splitText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(ComponentBridge.allows(navigationAction) ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }
    private final class SchemeRelay: NSObject, WKURLSchemeHandler {
        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) { MainActor.assumeIsolated { LiveEditorHost.shared.webView(webView,start:task) } }
        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { MainActor.assumeIsolated { LiveEditorHost.shared.webView(webView,stop:task) } }
    }
    private final class MessageRelay: NSObject, WKScriptMessageHandler {
        weak var host: SplitEditorHost?
        init(_ host: SplitEditorHost) { self.host = host }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { host?.userContentController(controller,didReceive:message) }
    }
}
