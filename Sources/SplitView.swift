import SwiftUI
import WebKit
import PDFKit

struct SplitTabBar: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    var atWindowEdge = false
    @State private var hovering = false
    var body: some View {
        GeometryReader { geometry in
            let leading: CGFloat = !atWindowEdge || model.fullScreen ? 8 : 76
            HStack(alignment:.bottom,spacing:0) {
                ChromeTab(title:AppModel.editableName(entry),symbol:FileRow.symbol(ext:entry.ext.lowercased()),active:true,dimmed:!model.splitFocused,hovering:hovering,width:min(ChromeTab.maxWidth,max(ChromeTab.minWidth,geometry.size.width - leading - 40)),accent:ModuleStyle.accentColor(model.moduleColor(for:entry)),closeLabel:model.localized("关闭分屏")) { model.closeSplit() }
                    .onTapGesture { model.splitFocused = true }
                    .onHover { hovering = $0 }
                    .help(entry.relativePath)
                Spacer(minLength:0)
                Button { model.swapSplitSides() } label: { Image(systemName:"arrow.left.arrow.right").font(.system(size:11)).frame(width:28,height:28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).padding(.bottom,(ChromeTab.height - 28) / 2)
                    .help(model.localized("左右互换")).accessibilityLabel(model.localized("左右互换"))
            }.padding(.leading,leading).padding(.trailing,8).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
        }.background(Color.adaptive(dark:NSColor.white.withAlphaComponent(0.025),light:NSColor.black.withAlphaComponent(0.028))).contentShape(Rectangle()).clipped()
    }
}

struct SplitPane: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    var body: some View { content.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.clear) }
    @ViewBuilder private var content: some View {
        if model.splitLoading { ProgressView().controlSize(.small) }
        else if entry.ext == "md" { SplitMarkdownEditor(model:model) }
        else if entry.ext == ComponentStore.fileExtension { ComponentPage(file:entry).id(entry.id) }
        else if entry.ext == "epub" { EPUBPane(url:entry.url,relativePath:entry.relativePath,model:model).id(entry.id) }
        else if entry.ext == "pdf" { SplitPDFView(url:entry.url).id(entry.id) }
        else if AppModel.images.contains(entry.ext) { ImagePane(url:entry.url).id(entry.id) }
        else if AppModel.videos.contains(entry.ext) { VideoPane(url:entry.url).id(entry.id) }
        else if AppModel.textExtensions.contains(entry.ext) { BookScrollView(accent:model.accentColor,inset:18,trailing:6) { Text(model.splitText).font(.system(size:13,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(28) } }
        else {
            VStack(spacing:14) {
                Image(systemName:"doc").font(.system(size:40,weight:.ultraLight)).foregroundStyle(Color.acPink)
                Text(model.localized("此类文件可在系统默认应用中打开。")).foregroundStyle(.secondary)
                Button(model.localized("打开文件")) { NSWorkspace.shared.open(entry.url) }.buttonStyle(.bordered)
            }
        }
    }
}

struct SplitDivider: View {
    @EnvironmentObject var model: AppModel
    let width: CGFloat
    let leftWidth: CGFloat
    @State private var start: CGFloat?
    @State private var cursorPushed = false
    var body: some View {
        Rectangle().fill(Color.faint).frame(width:1).frame(maxHeight:.infinity)
            .frame(width:9).contentShape(Rectangle())
            .onHover { inside in
                if inside && !cursorPushed { NSCursor.resizeLeftRight.push(); cursorPushed = true }
                else if !inside && cursorPushed { NSCursor.pop(); cursorPushed = false }
            }
            .onDisappear {
                if cursorPushed { NSCursor.pop(); cursorPushed = false }
            }
            .gesture(DragGesture(minimumDistance:1,coordinateSpace:.global)
                .onChanged { drag in
                    let origin = start ?? leftWidth; start = origin
                    if width > 0 { model.splitFraction = min(max((origin + drag.translation.width) / width,0.2),0.8) }
                }
                .onEnded { _ in start = nil })
            .simultaneousGesture(TapGesture(count:2).onEnded { model.splitFraction = 0.5 })
    }
}

struct PaneClickWatcher: NSViewRepresentable {
    let onClick: () -> Void
    func makeNSView(context: Context) -> WatcherView { let view = WatcherView(); view.onClick = onClick; return view }
    func updateNSView(_ view: WatcherView, context: Context) { view.onClick = onClick }
    static func dismantleNSView(_ view: WatcherView, coordinator: ()) { view.stop() }
    final class WatcherView: NSView {
        var onClick: () -> Void = {}
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow(); stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] event in
                if let self, event.window === self.window, self.bounds.contains(self.convert(event.locationInWindow,from:nil)) { self.onClick() }
                return event
            }
        }
        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }
}

struct SplitPDFView: NSViewRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView(); view.autoScales = true; view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical; view.backgroundColor = NSColor(calibratedWhite:0.09,alpha:1)
        context.coordinator.view = view
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {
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
        host.attach(to:container)
        host.render()
    }
    static func dismantleNSView(_ container: NSView, coordinator: ()) { SplitEditorHost.shared.detach(from:container) }
}

@MainActor final class SplitEditorHost: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = SplitEditorHost()
    let view: WKWebView
    weak var model: AppModel?
    var appearance = "dark"
    private var ready = false
    private var installed: UUID?
    private var lastConfig = ""
    private var lastJSText: String?
    private var sentFilesGeneration = -1
    private var latestRevision = -1
    private var pendingAnchor: String?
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
    func focusEditor() {
        guard ready, installed == model?.splitDocumentID else { return }
        view.window?.makeFirstResponder(view)
        view.evaluateJavaScript("window.acdianEditor&&window.acdianEditor.focus();",completionHandler:nil)
    }
    func attach(to container: NSView) {
        guard view.superview !== container else { return }
        view.frame = container.bounds; container.addSubview(view)
    }
    func detach(from container: NSView) { if view.superview === container { view.removeFromSuperview() } }
    func render() {
        guard ready, let model, let entry = model.splitEntry, entry.ext == "md", !model.splitLoading else { return }
        let id = model.splitDocumentID
        let accentHex = ModuleStyle.accentHex(model.moduleColor(for:entry),dark:appearance == "dark")
        let editableFlag = !model.isReadOnly(entry.relativePath)
        let pageTitleStr = entry.url.deletingPathExtension().lastPathComponent
        let configKey = "\(entry.relativePath)|\(id.uuidString)|\(entry.name)|\(model.fontSize)|\(model.widePage)|\(editableFlag)|\(model.language.rawValue)|\(appearance)|\(accentHex)|\(pageTitleStr)"
        let newDocument = installed != id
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
            if payload["refresh"] == nil, let root = model.index?.root { payload["comments"] = PageComments.read(page:entry.relativePath,root:root) ?? "" }
        }
        guard let json = ComponentBridge.json(payload,sorted:true) else { return }
        if newDocument { latestRevision = -1 }
        if sendText { lastJSText = model.splitText }
        if sendFiles { sentFilesGeneration = model.indexGeneration }
        installed = id; lastConfig = configKey
        view.evaluateJavaScript("document.documentElement.style.setProperty('--pink','\(accentHex)');window.acdianSetDocument(\(json));") { [weak self] _,error in
            guard let self else { return }
            if error != nil { if self.installed == id { self.installed = nil; self.lastConfig = ""; self.lastJSText = nil; self.sentFilesGeneration = -1 }; return }
            if let anchor = self.pendingAnchor { self.pendingAnchor = nil; self.scroll(to:anchor) }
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
        if type == "pickImage" { pickImageForSplit() }
        if type == "applyTemplate", let tplPath = value["path"] as? String { applyTemplateToSplit(path:tplPath) }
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
            if entry.relativePath == model.splitPath { if let anchor = pendingAnchor { pendingAnchor = nil; scroll(to:anchor) } }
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
    private func pickImageForSplit() {
        guard let model, let entry = model.splitEntry, !model.isReadOnly(entry.relativePath), !model.isReadOnly(model.attachmentsFolder) else { return }
        model.services.pickFiles(message:model.localized("附件会复制到页面的 Attachments 文件夹，并插入链接。"),imagesOnly:true) { [weak self, weak model] urls in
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
