import SwiftUI
import WebKit
import PDFKit
import UniformTypeIdentifiers

struct LiveMarkdownEditor: NSViewRepresentable {
    @ObservedObject var model: AppModel
    var centerShift: CGFloat = 0
    var leftEdge: CGFloat = 0
    var topRightInset: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        LiveEditorHost.shared.attach(to:container)
        return container
    }
    func updateNSView(_ container: NSView,context: Context) {
        let host = LiveEditorHost.shared
        host.model = model; host.appearance = colorScheme == .light ? "light" : "dark"
        host.attach(to:container); host.leftEdge = leftEdge; host.centerShift = centerShift; host.topRightInset = topRightInset; host.render()
    }
    static func dismantleNSView(_ container: NSView,coordinator: ()) { LiveEditorHost.shared.detach(from:container) }
}

@MainActor final class LiveEditorHost: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKNavigationDelegate {
    static let shared = LiveEditorHost()
    let view: EditorWebView
    weak var model: AppModel? { didSet { if model !== oldValue { attachBridge() } } }
    var appearance = "dark"
    var centerShift: CGFloat = 0 { didSet { if centerShift != oldValue { applyCenterShift() } } }
    var leftEdge: CGFloat = 0 { didSet { if leftEdge != oldValue { applyCenterShift() } } }
    var topRightInset: CGFloat = 0 { didSet { if topRightInset != oldValue { applyCenterShift() } } }
    private var ready = false
    private var documentID: UUID?
    private var documentPath = ""
    private var renamedFrom: String?
    private var documentInstalled = false
    private var focusPending = false
    private var initialSelection: (anchor:Int,head:Int)?
    private var lastJSText: String?
    private var latestJSRevision = -1
    private var syncFailures = 0
    private var syncBlocked = false
    private var lastConfig = ""
    private var sentFilesGeneration = -1
    private var sentCommentsGeneration = -1
    private var lastAnchorRequest = 0
    private var pendingInsertion: UUID?
    private var activeTasks = Set<ObjectIdentifier>()
    private override init() {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.websiteDataStore = .nonPersistent()
        let schemes = ResourceSchemeRelay()
        config.setURLSchemeHandler(schemes,forURLScheme:"acdian-resource")
        view = EditorWebView(frame:NSRect(x:0,y:0,width:900,height:700),configuration:config)
        super.init()
        schemes.host = self; view.host = self
        config.userContentController.add(MessageRelay(self),name:"acdian")
        NotificationCenter.default.addObserver(forName:Notification.Name("acdianFindText"),object:nil,queue:.main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let text = note.userInfo?["text"] as? String, let data = try? JSONSerialization.data(withJSONObject:[text]), let json = String(data:data,encoding:.utf8) else { return }
                self.view.evaluateJavaScript("window.acdianFindText&&window.acdianFindText(\(json)[0])",completionHandler:nil)
            }
        }
        NotificationCenter.default.addObserver(forName:Notification.Name("acdianStartComment"),object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isCurrent, !(self.model?.splitFocused == true && self.model?.splitEntry?.ext == "md") else { return }
                self.view.evaluateJavaScript("window.acdianStartComment&&window.acdianStartComment()",completionHandler:nil)
            }
        }
        NotificationCenter.default.addObserver(forName:Notification.Name("acdianAskAI"),object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isCurrent, !(self.model?.splitFocused == true && self.model?.splitEntry?.ext == "md") else { return }
                self.view.evaluateJavaScript("window.acdianAskAI&&window.acdianAskAI()",completionHandler:nil)
            }
        }
        NotificationCenter.default.addObserver(forName:Notification.Name("acdianFindInPage"),object:nil,queue:.main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self,
                      self.isCurrent,
                      self.model?.selected?.ext == "md",
                      self.model?.showingTrash != true,
                      self.model?.showingMarket != true,
                      self.view.superview != nil,
                      note.userInfo?["split"] as? Bool != true else { return }
                self.view.window?.makeFirstResponder(self.view)
                self.view.evaluateJavaScript("window.acdianFind&&window.acdianFind(\((note.userInfo?["replace"] as? Bool) == true))",completionHandler:nil)
            }
        }
        view.setValue(false,forKey:"drawsBackground")
        view.navigationDelegate = self
        view.isInspectable = false
        view.autoresizingMask = [.width,.height]
        load()
    }
    private func load() {
        ready = false; documentID = nil; documentInstalled = false; sentFilesGeneration = -1; sentCommentsGeneration = -1
        if let url = Bundle.main.url(forResource:"live-editor",withExtension:"html") { view.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent()) }
    }
    private func applyCenterShift() {
        guard ready else { return }
        view.evaluateJavaScript("document.documentElement.style.setProperty('--center-shift','\(Int(centerShift.rounded(.down)))px');document.documentElement.style.setProperty('--left-edge','\(Int(leftEdge.rounded(.up)))px');document.documentElement.style.setProperty('--top-right-inset','\(Int(topRightInset.rounded(.up)))px');window.dispatchEvent(new Event('acdian-relayout'));",completionHandler:nil)
    }
    func attach(to container: NSView) {
        guard view.superview !== container else { return }
        view.frame = container.bounds; container.addSubview(view)
    }
    func detach(from container: NSView) { if view.superview === container { view.removeFromSuperview() } }
    var isCurrent: Bool { guard let model, let documentID else { return false }; return model.editorDocumentID == documentID && model.selected?.relativePath == documentPath }
    private func attachBridge() {
        guard let model else { return }
        model.editorFocus = { [weak self] in
            guard let self, self.isCurrent else { return }
            self.focusPending = true
            self.focusEditorIfReady()
        }
        model.editorSnapshot = { [weak self, weak model] completion in
            guard let self, let model, model.selected?.ext == "md" else { completion(.failure(URLError(.cancelled))); return }
            guard self.ready, self.documentInstalled, self.isCurrent, let expected = self.documentID else {
                completion(.success(EditorSnapshot(text:model.text,currentPath:model.selected?.relativePath ?? ""))); return
            }
            self.view.evaluateJavaScript("window.acdianGetDocument()") { result,error in
                guard self.isCurrent, self.documentID == expected else { completion(.failure(URLError(.cancelled))); return }
                if let error { completion(.failure(error)); return }
                guard let result = result as? [String:Any], var text = result["text"] as? String, let path = result["currentPath"] as? String, path == self.documentPath || path == self.renamedFrom,
                      result["documentID"] as? String == expected.uuidString else { completion(.failure(URLError(.cannotParseResponse))); return }
                text.makeContiguousUTF8()
                let revision = result["revision"] as? Int ?? self.latestJSRevision
                let newest = revision < self.latestJSRevision ? (self.lastJSText ?? text) : text
                self.latestJSRevision = max(self.latestJSRevision,revision)
                self.lastJSText = newest
                let selection = revision < self.latestJSRevision ? model.editorSelection : nil
                completion(.success(EditorSnapshot(text:newest,currentPath:self.documentPath,selectionAnchor:selection?.anchor ?? result["selectionAnchor"] as? Int,selectionHead:selection?.head ?? result["selectionHead"] as? Int,
                                                   scrollPosition:result["scrollPosition"] as? Int,scrollOffset:(result["scrollOffset"] as? NSNumber)?.doubleValue)))
            }
        }
    }
    private func beginDocument(_ model: AppModel) {
        documentID = model.editorDocumentID; documentPath = model.selected?.relativePath ?? ""; renamedFrom = nil
        documentInstalled = false; lastJSText = nil; latestJSRevision = -1
        syncFailures = 0; syncBlocked = false; lastConfig = ""
        initialSelection = model.pendingEditorSelection; focusPending = initialSelection != nil
        model.pendingEditorSelection = nil
        model.pageScrollTracker.reset()
    }
    func focusEditorIfReady() {
        guard focusPending, ready, documentInstalled, isCurrent else { return }
        focusPending = false
        view.window?.makeFirstResponder(view)
        var script = "window.acdianEditor.focus();"
        if let selection = initialSelection {
            script = "window.acdianEditor.dispatch({selection:{anchor:Math.min(\(selection.anchor),window.acdianEditor.state.doc.length),head:Math.min(\(selection.head),window.acdianEditor.state.doc.length)},scrollIntoView:true});" + script
            initialSelection = nil
        }
        view.evaluateJavaScript(script,completionHandler:nil)
    }
    func render() {
        guard ready, let model, model.selected?.ext == "md" else { return }
        if model.editorDocumentID != documentID { beginDocument(model) }
        else if let path = model.selected?.relativePath, path != documentPath { renamedFrom = documentPath; documentPath = path }
        guard !syncBlocked, let documentID else { return }
        let accentHex = model.accentHex(dark:appearance == "dark")
        let tabIDStr = model.activeTabID?.uuidString ?? ""
        let openTabIDs = model.tabs.map(\.id.uuidString)
        let titleStr = model.isDraft ? model.draftTitle : model.selected?.name ?? ""
        let editableFlag = !model.loading && !model.selectedIsReadOnly
        let pageTitleStr = model.isDraft ? "" : (model.selected?.url.deletingPathExtension().lastPathComponent ?? "")
        let configKey = "\(documentPath)|\(documentID.uuidString)|\(tabIDStr)|\(openTabIDs.joined(separator:","))|\(titleStr)|\(model.fontSize)|\(model.widePage)|\(editableFlag)|\(model.language.rawValue)|\(appearance)|\(accentHex)|\(pageTitleStr)"
        let sendText = !documentInstalled || lastJSText.map { !model.text.sameBytes($0) } ?? true
        let sendFiles = sentFilesGeneration != model.indexGeneration
        let sendComments = documentInstalled && sentCommentsGeneration != model.commentsRefreshGeneration
        guard sendText || sendFiles || sendComments || configKey != lastConfig else {
            scroll(); insertPendingAttachment(); focusEditorIfReady()
            return
        }
        var payload: [String:Any] = ["currentPath":documentPath,"documentID":documentID.uuidString,"tabID":tabIDStr,"openTabs":openTabIDs,
                                     "title":titleStr,"draft":true,"fontSize":model.fontSize,"widePage":model.widePage,"editable":editableFlag,"language":model.language.rawValue,"appearance":appearance,"accentHex":accentHex,"pageTitle":pageTitleStr]
        if sendFiles { payload["files"] = model.index?.files.map(\.relativePath) ?? [] }
        if model.refreshPending { model.refreshPending = false; if sendText && documentInstalled { payload["refresh"] = ["base":lastJSText ?? ""] } }
        let commentPath = (model.isDraft ? model.currentPagePath : nil) ?? documentPath
        if sendText {
            payload["text"] = model.text
            if payload["refresh"] == nil, let root = model.index?.root {
                let commentURL = root.appendingPathComponent(commentPath)
                payload["comments"] = model.latestComments(for:commentPath,at:commentURL).flatMap { String(data:$0,encoding:.utf8) } ?? ""
                model.recordCommentsStamp(for:commentPath)
            }
            if let place = model.frontTabView { payload["view"] = ["anchor":place.anchor,"head":place.head,"scroll":["pos":place.scrollPosition,"offset":place.scrollOffset]] }
        } else if sendComments, let root = model.index?.root {
            let commentURL = root.appendingPathComponent(commentPath)
            payload["commentsReload"] = model.latestComments(for:commentPath,at:commentURL).flatMap { String(data:$0,encoding:.utf8) } ?? ""
        }
        if let data = try? JSONSerialization.data(withJSONObject:payload,options:[.sortedKeys]), let json = String(data:data,encoding:.utf8) {
            let textSent = payload["text"] as? String
            let genSent = model.indexGeneration
            let commentsGenSent = model.commentsRefreshGeneration
            if let textSent { lastJSText = textSent }
            if sendText && payload["refresh"] == nil { latestJSRevision = -1 }
            if sendFiles { sentFilesGeneration = genSent }
            if sendText || sendComments { sentCommentsGeneration = commentsGenSent }
            documentInstalled = true; lastConfig = configKey
            view.evaluateJavaScript("document.documentElement.style.setProperty('--pink','\(accentHex)');window.acdianSetDocument(\(json));") { [weak self] _,error in
                guard let self, self.isCurrent, self.documentID == documentID else { return }
                if let error {
                    self.lastConfig = ""
                    self.sentFilesGeneration = -1
                    self.sentCommentsGeneration = -1
                    if textSent != nil { self.documentInstalled = false; self.lastJSText = nil }
                    self.syncFailures += 1
                    if self.syncFailures < 3 { DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { if self.isCurrent { self.render() } } }
                    else { self.syncBlocked = true; self.model?.error = self.model?.localized("编辑器加载失败，请重新载入文件。\n%@",error.localizedDescription) }
                    return
                }
                self.syncFailures = 0
                self.scroll(); self.insertPendingAttachment(); self.focusEditorIfReady()
            }
        } else { scroll(); insertPendingAttachment(); focusEditorIfReady() }
    }
    func scroll() {
        guard let model, !model.anchor.isEmpty, model.anchorRequest != lastAnchorRequest, let data = try? JSONSerialization.data(withJSONObject:[model.anchor]), let json = String(data:data,encoding:.utf8) else { return }
        let request = model.anchorRequest
        view.evaluateJavaScript("window.acdianScrollTo(\(json)[0]);") { [weak self] _,error in if error == nil { self?.lastAnchorRequest = request } }
    }
    func insertPendingAttachment() {
        guard isCurrent, ready, let model, !model.loading, let insertion = model.insertion, pendingInsertion != insertion.id,
              let data = try? JSONSerialization.data(withJSONObject:[insertion.text,insertion.id.uuidString,insertion.block]), let json = String(data:data,encoding:.utf8) else { return }
        pendingInsertion = insertion.id
        view.evaluateJavaScript("window.acdianInsertText(\(json)[0], \(json)[1], \(json)[2]);") { [weak self] result,error in
            guard let self, self.isCurrent, let model = self.model else { return }
            if let error { self.pendingInsertion = nil; model.error = model.localized("附件链接插入失败：%@",error.localizedDescription); return }
            if let accepted = result as? Bool, !accepted { self.pendingInsertion = nil; return }
            if model.insertion?.id == insertion.id { model.insertion = nil }
        }
    }
    func userContentController(_ userContentController: WKUserContentController,didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let value = message.body as? [String:Any], let type = value["type"] as? String else { return }
        if type == "ready" { ready = true; applyCenterShift(); render(); return }
        if type == "textLeft" { model?.commentTextLeft = (value["left"] as? Double).map { CGFloat($0) }; return }
        if type == "pageScroll", let top = value["top"] as? Double {
            let height = (value["height"] as? Double) ?? 0
            model?.pageScrollTracker.update(top:CGFloat(top),contentHeight:CGFloat(height))
            return
        }
        if type == "comments" { model?.storeComments(value["data"] as? String,page:value["currentPath"] as? String); return }
        if model?.answerEditorRequest(value,reply:{ [weak self] script in self?.view.evaluateJavaScript(script,completionHandler:nil) }) == true { return }
        guard isCurrent, let model, let documentID, value["documentID"] as? String == documentID.uuidString else { return }
        let path = value["currentPath"] as? String ?? value["from"] as? String
        guard path == documentPath || (path != nil && path == renamedFrom) else { return }
        if type == "change", var text = value["text"] as? String {
            text.makeContiguousUTF8()
            let revision = value["revision"] as? Int ?? latestJSRevision
            guard revision >= latestJSRevision else { return }
            latestJSRevision = revision; lastJSText = text
            if let anchor = value["selectionAnchor"] as? Int, let head = value["selectionHead"] as? Int { model.editorSelection = (anchor,head) }
            if !model.text.sameBytes(text) { model.text = text }
        }
        if type == "save", let text = value["text"] as? String {
            lastJSText = text; model.text = text
            if let anchor = value["selectionAnchor"] as? Int, let head = value["selectionHead"] as? Int { model.editorSelection = (anchor,head) }
            model.save()
        }
        if type == "heading", let index = value["index"] as? Int, model.activeHeading != index { model.activeHeading = index }
        if type == "navigate", let target = value["target"] as? String { model.navigate(target) }
        if type == "external", let target = value["target"] as? String { model.external(target) }
        if type == "copyImage", let target = value["target"] as? String { model.copyImage(target,from:documentPath) }
        if type == "revealImage", let target = value["target"] as? String { model.revealImage(target,from:documentPath) }
        if type == "imageViewer" { model.imageViewerOpen = value["open"] as? Bool ?? false }
        if type == "copy", let text = value["text"] as? String { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text,forType:.string) }
        if type == "titleTyped", let title = value["title"] as? String { model.titleTyped(title) }
        if type == "titleEnded", !model.titleEditEnded() { view.evaluateJavaScript("window.acdianRefreshTitle()",completionHandler:nil) }
        if type == "paste" { pasteAttachments() }
        if type == "pickImage" { model.importAttachment(imagesOnly:true) }
        if type == "tagClicked", let tag = value["tag"] as? String { model.filterByTag(tag) }
        if type == "applyTemplate", let tplPath = value["path"] as? String { model.applyTemplate(path:tplPath) }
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
        if type == "refreshMergeNeeded" { model.handleRefreshMergeNeeded(path:documentPath) }
    }
    private func pasteAttachments() {
        guard let model else { return }
        let pasteboard = NSPasteboard.general
        let files = AttachmentPasteboard.fileURLs(pasteboard)
        if !files.isEmpty { model.insertAttachments(files) }
        else if let image = AttachmentPasteboard.image(pasteboard) { model.insertImage(image.data,ext:image.ext) }
        else if let text = pasteboard.string(forType:.string) { model.insertText(text) }
    }
    func placeDropCaret(at point: NSPoint) {
        guard isCurrent, ready else { return }
        view.evaluateJavaScript("window.acdianDropCaret(\(Double(point.x)),\(Double(point.y)));",completionHandler:nil)
    }
    func dropAttachments(_ info: NSDraggingInfo) -> Bool {
        guard isCurrent, let model, model.acceptsAttachments else { return false }
        let pasteboard = info.draggingPasteboard
        let files = AttachmentPasteboard.fileURLs(pasteboard)
        if !files.isEmpty { return model.insertAttachments(files) }
        if let receivers = pasteboard.readObjects(forClasses:[NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !receivers.isEmpty {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("acdian-drop-\(UUID().uuidString)",isDirectory:true)
            guard (try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)) != nil else { return false }
            let documentID = documentID
            var remainingByReceiver = receivers.map { max(1,$0.fileNames.count) }
            var received: [URL] = []
            var finalized = false
            let queue = OperationQueue(); queue.qualityOfService = .userInitiated
            for (index, receiver) in receivers.enumerated() {
                receiver.receivePromisedFiles(atDestination:folder,options:[:],operationQueue:queue) { url,error in
                    DispatchQueue.main.async {
                        guard !finalized, remainingByReceiver[index] > 0 else { return }
                        if error == nil {
                            received.append(url)
                            remainingByReceiver[index] -= 1
                        } else {
                            remainingByReceiver[index] = 0
                        }
                        guard remainingByReceiver.allSatisfy({ $0 == 0 }) else { return }
                        finalized = true
                        if self.isCurrent, self.documentID == documentID, !received.isEmpty { model.insertAttachments(received) }
                        try? FileManager.default.removeItem(at:folder)
                    }
                }
            }
            return true
        }
        if let image = AttachmentPasteboard.image(pasteboard) { return model.insertImage(image.data,ext:image.ext) }
        return false
    }
    func webView(_ webView: WKWebView,decidePolicyFor navigationAction: WKNavigationAction,decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(ComponentBridge.allows(navigationAction) ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }
    func webView(_ webView: WKWebView,start urlSchemeTask: WKURLSchemeTask) {
        guard let request = urlSchemeTask.request.url,
              let components = URLComponents(url:request,resolvingAgainstBaseURL:false) else { urlSchemeTask.didFailWithError(URLError(.badURL)); return }
        let path = String(components.percentEncodedPath.dropFirst())
        if components.host == "interactive" { ComponentBridge.serveInteractive(urlSchemeTask,request:request,path:path); return }
        guard let index = model?.index else { urlSchemeTask.didFailWithError(URLError(.badURL)); return }
        let from = components.queryItems?.first(where: {$0.name == "from"})?.value ?? ""
        guard let url = index.resolve(path,from:from) else { urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist)); return }
        let taskID = ObjectIdentifier(urlSchemeTask as AnyObject); activeTasks.insert(taskID)
        let pending = PendingTask(task:urlSchemeTask)
        let mime = UTType(filenameExtension:url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        DispatchQueue.global(qos:.userInitiated).async {
            let stamp = FileStamp(of:url)
            let cacheKey = "\(url.path)|\(stamp?.size ?? 0)|\(stamp?.modified?.timeIntervalSince1970 ?? 0)" as NSString
            let result: Result<Data, Error>
            if let hit = LiveEditorHost.resourceCache.object(forKey:cacheKey) {
                result = .success(hit as Data)
            } else {
                result = Result {
                    let data = try CloudFiles.coordinatedRead(url,timeout:90) { try Data(contentsOf:$0) }
                    if data.count <= 16_000_000 { LiveEditorHost.resourceCache.setObject(data as NSData,forKey:cacheKey,cost:data.count) }
                    return data
                }
            }
            DispatchQueue.main.async {
                let urlSchemeTask = pending.task
                guard self.activeTasks.remove(taskID) != nil else { return }
                switch result {
                case .success(let data):
                    let headers = ["Content-Type":mime,"Cache-Control":"public, max-age=300"]
                    let response: URLResponse = HTTPURLResponse(url:request,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) ?? URLResponse(url:request,mimeType:mime,expectedContentLength:data.count,textEncodingName:nil)
                    urlSchemeTask.didReceive(response); urlSchemeTask.didReceive(data); urlSchemeTask.didFinish()
                case .failure(let error): urlSchemeTask.didFailWithError(error)
                }
            }
        }
    }
    private nonisolated(unsafe) static let resourceCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 64_000_000
        return cache
    }()
    func webView(_ webView: WKWebView,stop urlSchemeTask: WKURLSchemeTask) { activeTasks.remove(ObjectIdentifier(urlSchemeTask as AnyObject)) }
    private struct PendingTask: @unchecked Sendable { let task: WKURLSchemeTask }
    private final class MessageRelay: NSObject, WKScriptMessageHandler {
        weak var host: LiveEditorHost?
        init(_ host: LiveEditorHost) { self.host = host }
        func userContentController(_ controller: WKUserContentController,didReceive message: WKScriptMessage) { host?.userContentController(controller,didReceive:message) }
    }
    private final class ResourceSchemeRelay: NSObject, WKURLSchemeHandler {
        weak var host: LiveEditorHost?
        func webView(_ webView: WKWebView,start task: WKURLSchemeTask) { if let host { host.webView(webView,start:task) } else { task.didFailWithError(URLError(.cancelled)) } }
        func webView(_ webView: WKWebView,stop task: WKURLSchemeTask) { host?.webView(webView,stop:task) }
    }
}

final class EditorWebView: WKWebView {
    weak var host: LiveEditorHost?
    private var takesDrop = false
    private var lastDropPoint: NSPoint?
    override init(frame: NSRect,configuration: WKWebViewConfiguration) {
        super.init(frame:frame,configuration:configuration)
        registerForDraggedTypes(Array(Set(registeredDraggedTypes + AttachmentPasteboard.dragTypes)))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    private func pagePoint(_ info: NSDraggingInfo) -> NSPoint {
        let point = convert(info.draggingLocation,from:nil)
        return isFlipped ? point : NSPoint(x:point.x,y:bounds.height-point.y)
    }
    private func follow(_ info: NSDraggingInfo) -> NSDragOperation {
        let point = pagePoint(info)
        if point != lastDropPoint { lastDropPoint = point; host?.placeDropCaret(at:point) }
        return .copy
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
        takesDrop = info.draggingSource == nil && host?.isCurrent == true && host?.model?.acceptsAttachments == true && AttachmentPasteboard.offersAttachments(info.draggingPasteboard)
        guard takesDrop else { return super.draggingEntered(info) }
        lastDropPoint = nil; window?.makeFirstResponder(self)
        return follow(info)
    }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { takesDrop ? follow(info) : super.draggingUpdated(info) }
    override func draggingExited(_ info: NSDraggingInfo?) { if !takesDrop { super.draggingExited(info) } }
    override func prepareForDragOperation(_ info: NSDraggingInfo) -> Bool { takesDrop || super.prepareForDragOperation(info) }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool { takesDrop ? host?.dropAttachments(info) ?? false : super.performDragOperation(info) }
    override func concludeDragOperation(_ info: NSDraggingInfo?) { if !takesDrop { super.concludeDragOperation(info) } }
}

final class MenuFreePDFView: PDFView { override func menu(for event: NSEvent) -> NSMenu? { nil } }

struct PDFPane: NSViewRepresentable {
    let url: URL
    @ObservedObject var model: AppModel
    @ObservedObject var chrome: EditorChromeState
    @Environment(\.colorScheme) private var colorScheme
    init(url: URL, model: AppModel) { self.url = url; self.model = model; self.chrome = model.chrome }
    private static func pdfBackgroundColor(for scheme: ColorScheme) -> NSColor {
        scheme == .dark
            ? NSColor(srgbRed:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2,alpha:1)
            : NSColor(srgbRed:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2,alpha:1)
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> PDFView {
        let view = MenuFreePDFView(); view.autoScales = true; view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical; view.backgroundColor = Self.pdfBackgroundColor(for:context.environment.colorScheme)
        context.coordinator.view = view; context.coordinator.model = model; context.coordinator.lastZoom = model.pdfZoomAction
        NotificationCenter.default.addObserver(context.coordinator,selector:#selector(Coordinator.pageChanged),name: .PDFViewPageChanged,object:view)
        NotificationCenter.default.addObserver(context.coordinator,selector:#selector(Coordinator.remoteProgressChanged(_:)),name: .acdianBookProgressDidChange,object:nil)
        return view
    }
    func updateNSView(_ view: PDFView,context: Context) {
        view.backgroundColor = Self.pdfBackgroundColor(for:colorScheme)
        let c = context.coordinator
        c.model = model
        if c.url != url {
            c.flush()
            c.url = url
            let targetURL = url
            let rel = model.selected?.url == url ? model.selected?.relativePath : nil
            let root = model.index?.root
            let hasExplicitPage = model.anchor.hasPrefix("page=") || model.pdfPage > 1
            let isLibraryBook = rel.map(BookStore.isLibraryBookPath) == true && root != nil
            c.loadGeneration &+= 1
            let gen = c.loadGeneration
            c.restoring = true
            c.bookID = nil
            c.relativePath = rel
            c.vaultRoot = root
            c.lastSavedPage = nil
            c.lastPersistedAt = .distantPast
            view.document = nil
            DispatchQueue.global(qos:.userInitiated).async {
                let doc = PDFDocument(url:targetURL)
                var resolvedBookID: String?
                var savedProgress: BookReadingProgress?
                if isLibraryBook, let rel, let root {
                    BookStore.syncProgressFromVault(root:root)
                    let bid = BookStore.resolvedBookID(for:rel,root:root)
                    resolvedBookID = bid
                    savedProgress = BookStore.progress(for:bid,legacyRelativePath:rel,root:root)
                }
                DispatchQueue.main.async {
                    guard c.loadGeneration == gen, c.url == targetURL, let pdfView = c.view else { return }
                    c.bookID = resolvedBookID
                    c.lastPersistedAt = savedProgress?.lastReadAt ?? .distantPast
                    c.restoring = true
                    pdfView.document = doc
                    pdfView.autoScales = true
                    c.model?.pdfPageCount = doc?.pageCount ?? 0
                    guard let doc else {
                        c.restoring = false
                        if let model = c.model {
                            model.error = model.localized("无法读取 PDF，文件可能已损坏或受密码保护。")
                        }
                        return
                    }
                    var targetIdx: Int?
                    if hasExplicitPage, let model = c.model, model.pdfPage > 0, model.pdfPage <= doc.pageCount {
                        targetIdx = model.pdfPage - 1
                    } else if !hasExplicitPage, let saved = savedProgress, doc.pageCount > 0 {
                        let rawIdx = saved.chapterIndex > 0
                            ? saved.chapterIndex
                            : (saved.overallFraction > 0 && doc.pageCount > 1 ? Int((saved.overallFraction * Double(doc.pageCount - 1)).rounded()) : 0)
                        if rawIdx > 0 {
                            targetIdx = min(rawIdx,doc.pageCount - 1)
                        }
                    }
                    if let idx = targetIdx, let page = doc.page(at:idx) {
                        pdfView.go(to:page)
                        c.model?.pdfPage = idx + 1
                        DispatchQueue.main.async {
                            guard c.loadGeneration == gen, let pdfView = c.view, let page = pdfView.document?.page(at:idx) else { return }
                            if pdfView.currentPage.flatMap({ pdfView.document?.index(for:$0) }) != idx {
                                pdfView.go(to:page)
                            }
                            c.lastSavedPage = idx
                            c.restoring = false
                        }
                    } else {
                        DispatchQueue.main.async {
                            guard c.loadGeneration == gen else { return }
                            c.restoring = false
                        }
                    }
                }
            }
        }
        if !c.restoring, let document = view.document, model.pdfPage > 0, model.pdfPage <= document.pageCount, let page = document.page(at:model.pdfPage-1), page != view.currentPage { view.go(to:page) }
        if c.lastZoom != model.pdfZoomAction {
            let diff = model.pdfZoomAction - c.lastZoom
            if diff > 0 { view.zoomIn(nil) } else { view.zoomOut(nil) }
            c.lastZoom = model.pdfZoomAction
        }
    }
    static func dismantleNSView(_ view: PDFView,coordinator: Coordinator) {
        coordinator.flush()
    }
    final class Coordinator: NSObject {
        var url: URL?; weak var view: PDFView?; weak var model: AppModel?; var lastZoom = 0; var loadGeneration = 0
        var bookID: String?; var relativePath: String?; var vaultRoot: URL?; var restoring = false; var lastSavedPage: Int?
        var lastPersistedAt: Date = .distantPast
        func flush() {
            if let bid = bookID {
                BookStore.flushPendingProgress(for:bid,sync:false)
            }
        }
        @objc func remoteProgressChanged(_ note: Notification) {
            if let source = note.userInfo?["source"] as? String, source == "local" { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      !self.restoring,
                      let bookID = self.bookID,
                      let pdfView = self.view,
                      let doc = pdfView.document,
                      doc.pageCount > 0 else { return }
                guard let latest = BookStore.progress(for:bookID,legacyRelativePath:self.relativePath,root:self.vaultRoot),
                      latest.lastReadAt > self.lastPersistedAt.addingTimeInterval(1.0) else { return }
                self.lastPersistedAt = latest.lastReadAt
                let rawIdx = latest.chapterIndex > 0
                    ? latest.chapterIndex
                    : (latest.overallFraction > 0 && doc.pageCount > 1 ? Int((latest.overallFraction * Double(doc.pageCount - 1)).rounded()) : 0)
                let clamped = min(max(0,rawIdx),doc.pageCount - 1)
                guard clamped != self.lastSavedPage, let page = doc.page(at:clamped) else { return }
                self.restoring = true
                self.lastSavedPage = clamped
                pdfView.go(to:page)
                self.model?.pdfPage = clamped + 1
                DispatchQueue.main.async { [weak self] in
                    self?.restoring = false
                }
            }
        }
        @objc func pageChanged() {
            guard let view, let page = view.currentPage, let doc = view.document else { return }
            let idx = doc.index(for:page)
            guard idx != NSNotFound else { return }
            let n = idx + 1
            DispatchQueue.main.async {
                self.model?.pdfPage = n
                self.model?.pdfPageCount = doc.pageCount
                guard !self.restoring,
                      let bookID = self.bookID,
                      let relativePath = self.relativePath,
                      let vaultRoot = self.vaultRoot,
                      doc.pageCount > 0,
                      idx != self.lastSavedPage else { return }
                self.lastSavedPage = idx
                let total = doc.pageCount
                let fraction = Double(idx) / Double(max(1,total - 1))
                let now = Date()
                self.lastPersistedAt = now
                let prog = BookReadingProgress(
                    bookID:bookID,
                    chapterIndex:idx,
                    scrollFraction:0,
                    chapterCount:total,
                    lastReadAt:now,
                    fractionFallback:fraction
                )
                BookStore.saveProgress(prog,for:bookID,legacyRelativePath:relativePath,root:vaultRoot)
            }
        }
        deinit { NotificationCenter.default.removeObserver(self); flush() }
    }
}

struct ImagePane: View {
    @EnvironmentObject var model: AppModel
    let url: URL
    @State private var zoom: CGFloat = 1
    @State private var image: NSImage?
    @State private var loadDone = false

    var body: some View {
        ZStack {
            PaperSurface()
            if let image {
                GeometryReader { geometry in
                    let maxW = max(200,geometry.size.width - 96)
                    let maxH = max(180,geometry.size.height - 112)
                    let fitSize: CGSize = {
                        let imgW = image.size.width
                        let imgH = image.size.height
                        guard imgW > 0, imgH > 0 else { return CGSize(width:maxW,height:maxH) }
                        let scale = min(maxW / imgW, maxH / imgH)
                        return CGSize(width:imgW * scale,height:imgH * scale)
                    }()
                    ScrollView([.horizontal,.vertical]) {
                        Image(nsImage:image)
                            .resizable()
                            .scaledToFit()
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1))
                            .shadow(color:.black.opacity(0.18),radius:8,y:4)
                            .frame(
                                width:fitSize.width * zoom,
                                height:fitSize.height * zoom
                            )
                            .padding(.top,32)
                            .padding(.bottom,78)
                            .padding(.horizontal,40)
                            .frame(minWidth:geometry.size.width,minHeight:geometry.size.height)
                    }
                }
                .animation(ACPaperMotion.sheetTurn,value:zoom)
            } else if loadDone {
                VStack(spacing:14) {
                    ACSignalArtwork(kind:.portal,height:96)
                    Text(model.language == .english ? "Cannot preview" : model.language == .spanish ? "Sin vista previa" : "无法预览")
                        .font(.editorial(15,weight:.bold))
                        .foregroundStyle(Color.ink)
                }
                .padding(28)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ACSpriteLoopView(kind:.pages,height:88,fps:5.5)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .overlay(alignment:.topLeading) { ACCropMark(size:10,opacity:0.36).padding(18) }
        .overlay(alignment:.topTrailing) { ACCropMark(size:10,opacity:0.36).padding(18) }
        .overlay(alignment:.bottomLeading) { ACCropMark(size:10,opacity:0.36).padding(18) }
        .overlay(alignment:.bottomTrailing) { ACCropMark(size:10,opacity:0.36).padding(18) }
        .overlay(alignment:.bottom) {
            if image != nil {
                imageControlsBar
                    .padding(.bottom,18)
            }
        }
        .task(id:url) {
            loadDone = false
            image = nil
            zoom = 1
            let target = url
            let loaded = await Task.detached(priority:.userInitiated) { NSImage(contentsOf:target) }.value
            image = loaded
            loadDone = true
        }
    }

    private var imageControlsBar: some View {
        HStack(spacing:10) {
            ACCropMark(size:8,color:Color.canvas,opacity:0.45)

            Button {
                withAnimation(ACPaperMotion.sheetTurn) { zoom = max(0.2,zoom - 0.25) }
            } label: {
                Image(systemName:"minus.magnifyingglass")
                    .font(.system(size:11.5,weight:.semibold))
                    .frame(width:22,height:22)
                    .contentShape(Rectangle())
            }
            .disabled(zoom <= 0.21)
            .opacity(zoom <= 0.21 ? 0.35 : 1)
            .help(model.localized("缩小"))

            Text("\(Int((zoom * 100).rounded()))%")
                .font(ACFont.tech(11.5,weight:.bold))
                .tracking(0.6)
                .monospacedDigit()
                .frame(minWidth:44)

            Button {
                withAnimation(ACPaperMotion.sheetTurn) { zoom = min(4,zoom + 0.25) }
            } label: {
                Image(systemName:"plus.magnifyingglass")
                    .font(.system(size:11.5,weight:.semibold))
                    .frame(width:22,height:22)
                    .contentShape(Rectangle())
            }
            .disabled(zoom >= 3.99)
            .opacity(zoom >= 3.99 ? 0.35 : 1)
            .help(model.localized("放大"))

            Rectangle()
                .fill(Color.canvas.opacity(0.28))
                .frame(width:1,height:14)

            Button {
                withAnimation(ACPaperMotion.sheetTurn) { zoom = 1 }
            } label: {
                Image(systemName:"arrow.up.left.and.arrow.down.right")
                    .font(.system(size:10.5,weight:.semibold))
                    .frame(width:24,height:22)
                    .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.32),lineWidth:1))
                    .contentShape(Rectangle())
            }
            .help(model.localized("适应窗口"))
            .accessibilityLabel(model.localized("适应窗口"))
        }
        .foregroundStyle(Color.canvas)
        .buttonStyle(ACStampPressStyle(depth:1.5))
        .padding(.horizontal,12)
        .padding(.vertical,6)
        .background {
            ZStack {
                Rectangle().fill(Color.ink)
                ACWornInkOverlay(seed:0x55B8E109,opacity:0.13)
            }
        }
        .overlay {
            Rectangle().strokeBorder(Color.ink,lineWidth:1)
        }
        .overlay(alignment:.top) {
            Rectangle().fill(Color.acPink).frame(height:2)
        }
        .shadow(color:Color.black.opacity(0.32),radius:0,x:4,y:4)
    }
}
