import SwiftUI
import WebKit
import UniformTypeIdentifiers

@MainActor final class EditorScrollMetrics: ObservableObject {
    @Published var scrollTop: CGFloat = 0
    @Published var scrollHeight: CGFloat = 0
}

@MainActor final class EditorHost: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKNavigationDelegate, ObservableObject {
    enum Role { case main, split, preview }
    static let shared = EditorHost(role:.main)
    static let split = EditorHost(role:.split)
    static let preview = EditorHost(role:.preview)
    static private(set) var isSplitInitialized = false
    let role: Role
    let view: WKWebView
    let scrollMetrics = EditorScrollMetrics()
    weak var model: AppModel? { didSet { if model !== oldValue { attachBridge() } } }
    var appearance = "dark"
    var trackScrollMetrics = false {
        didSet {
            guard trackScrollMetrics, !oldValue, ready else { return }
            view.evaluateJavaScript("var s=document.querySelector('.cm-scroller');s?{top:s.scrollTop,height:s.scrollHeight}:null;") { [weak self] res, _ in
                guard let self, self.trackScrollMetrics, let dict = res as? [String:Any] else { return }
                if let top = (dict["top"] as? NSNumber)?.doubleValue { self.scrollMetrics.scrollTop = CGFloat(top) }
                if let height = (dict["height"] as? NSNumber)?.doubleValue { self.scrollMetrics.scrollHeight = CGFloat(height) }
            }
        }
    }
    @Published private(set) var focused = false
    @Published var imageMenu: (target: String, page: String)?
    private var ready = false
    private var documentID: UUID?
    private var documentPath = ""
    private var installed = false
    private var lastSent: String?
    private var lastRevision = -1
    private var lastConfig = ""
    private var sentFilesGeneration = -1
    private var sentCommentsGeneration = -1
    private var lastAnchor = 0
    private var pendingInsertion: UUID?
    private var tasks = Set<ObjectIdentifier>()
    private var previewEntry: VaultEntry?
    private var previewText = ""
    private var previewID = UUID()

    private nonisolated(unsafe) static let resourceCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 64_000_000
        return cache
    }()

    private static let touchBasics: String = {
        let css = Bundle.main.url(forResource:"reader-touch",withExtension:"css").flatMap { try? String(contentsOf:$0,encoding:.utf8) } ?? ""
        let literal = (try? JSONSerialization.data(withJSONObject:[css])).flatMap { String(data:$0,encoding:.utf8) } ?? "[\"\"]"
        return """
        (function(){
          var meta=document.querySelector('meta[name=viewport]');
          if(meta)meta.setAttribute('content','width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no');
          var style=document.createElement('style');style.textContent=\(literal)[0];document.head.appendChild(style);
        })();
        """
    }()

    private init(role: Role) {
        self.role = role
        if role == .split { Self.isSplitInitialized = true }
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.websiteDataStore = .nonPersistent()
        let schemes = SchemeRelay()
        config.setURLSchemeHandler(schemes,forURLScheme:"acdian-resource")
        let collapsed = UserDefaults.standard.bool(forKey:"commentsCollapsed") ? "1" : "0"
        config.userContentController.addUserScript(WKUserScript(source:"window.acdianTouch=true;try{localStorage.setItem('acdian.commentsCollapsed','\(collapsed)')}catch(e){}",injectionTime:.atDocumentStart,forMainFrameOnly:true))
        config.userContentController.addUserScript(WKUserScript(source:Self.touchBasics,injectionTime:.atDocumentEnd,forMainFrameOnly:true))
        if role == .main && UIDevice.current.userInterfaceIdiom == .pad {
            let scrollScript = """
            (function(){
              var bound=null,raf=0,lastTop=-1,lastHeight=-1,observer=null,resizer=null;
              function send(){
                raf=0;
                if(!bound)return;
                var top=bound.scrollTop,height=bound.scrollHeight;
                if(Math.abs(top-lastTop)<0.5&&Math.abs(height-lastHeight)<0.5)return;
                lastTop=top;lastHeight=height;
                window.webkit.messageHandlers.acdian.postMessage({type:'scrollMetrics',top:top,height:height});
              }
              function queue(){ if(!raf)raf=requestAnimationFrame(send); }
              function hook(){
                var sc=document.querySelector('.cm-scroller');
                if(sc&&sc!==bound){
                  bound=sc;
                  sc.addEventListener('scroll',queue,{passive:true});
                  if(observer){observer.disconnect();observer=null;}
                  var content=sc.querySelector('.cm-content');
                  if(content&&typeof ResizeObserver==='function'){
                    resizer=new ResizeObserver(queue);
                    resizer.observe(content);
                  }
                  send();
                }
              }
              observer=new MutationObserver(hook);
              observer.observe(document.documentElement,{childList:true,subtree:true});
              hook();
            })();
            """
            config.userContentController.addUserScript(WKUserScript(source:scrollScript,injectionTime:.atDocumentEnd,forMainFrameOnly:true))
        }
        let webView = MenuFreeWebView(frame:.zero,configuration:config)
        webView.allowsStandardEdit = true
        view = webView
        super.init()
        schemes.host = self
        config.userContentController.add(MessageRelay(self),name:"acdian")
        view.isOpaque = false; view.backgroundColor = .clear; view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false; view.scrollView.bounces = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.allowsLinkPreview = false
        view.isFindInteractionEnabled = true
        view.navigationDelegate = self
        load()
    }
    private func load() {
        ready = false; documentID = nil; installed = false; lastSent = nil; lastRevision = -1; lastConfig = ""; sentFilesGeneration = -1; sentCommentsGeneration = -1
        if let url = Bundle.main.url(forResource:"live-editor",withExtension:"html") { view.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent()) }
    }
    func presentFind(replace: Bool = false) {
        view.findInteraction?.presentFindNavigator(showingReplace:replace)
    }
    private var isCurrent: Bool {
        guard let model, let documentID else { return false }
        if role == .split { return model.splitDocumentID == documentID }
        return model.editorDocumentID == documentID && model.selected?.relativePath == documentPath
    }
    private func attachBridge() {
        guard let model else { return }
        if role == .split {
            model.splitEditorSnapshot = { [weak self] done in
                guard let self else { done(nil); return }
                self.snapshotSplit(done)
            }
            return
        }
        guard role == .main else { return }
        model.editorFocus = { [weak self] in
            guard let self else { return }
            self.view.becomeFirstResponder()
            self.view.evaluateJavaScript("window.acdianEditor.focus();",completionHandler:nil)
        }
        model.editorSnapshot = { [weak self, weak model] completion in
            guard let self, let model, model.selected?.ext == "md" else { completion(.failure(URLError(.cancelled))); return }
            guard self.ready, self.installed, self.isCurrent, let expected = self.documentID else {
                completion(.success(EditorSnapshot(text:model.text,currentPath:model.selected?.relativePath ?? ""))); return
            }
            self.view.evaluateJavaScript("window.acdianGetDocument()") { result,error in
                guard self.isCurrent, self.documentID == expected else { completion(.failure(URLError(.cancelled))); return }
                if let error { completion(.failure(error)); return }
                guard let result = result as? [String:Any], let text = result["text"] as? String, result["documentID"] as? String == expected.uuidString else { completion(.failure(URLError(.cannotParseResponse))); return }
                let revision = result["revision"] as? Int ?? self.lastRevision
                let isStale = revision < self.lastRevision
                let newest = isStale ? (self.lastSent ?? text) : text
                self.lastRevision = max(self.lastRevision,revision)
                self.lastSent = newest
                let selection = isStale ? model.editorSelection : nil
                completion(.success(EditorSnapshot(text:newest,currentPath:self.documentPath,selectionAnchor:selection?.anchor ?? result["selectionAnchor"] as? Int,selectionHead:selection?.head ?? result["selectionHead"] as? Int,scrollPosition:result["scrollPosition"] as? Int,scrollOffset:(result["scrollOffset"] as? NSNumber)?.doubleValue)))
            }
        }
    }
    func snapshotSplit(_ completion: @escaping (EditorSnapshot?) -> Void) {
        guard role == .split, let model, let entry = model.splitEntry, entry.ext == "md", !model.splitLoading else {
            completion(nil); return
        }
        guard ready, installed, isCurrent, let expected = documentID else {
            completion(EditorSnapshot(text:model.splitText,currentPath:entry.relativePath)); return
        }
        let expectedPath = entry.relativePath
        view.evaluateJavaScript("window.acdianGetDocument()") { [weak self, weak model] result, error in
            guard let self, let model, self.isCurrent, self.documentID == expected, model.splitDocumentID == expected else { completion(nil); return }
            guard error == nil,
                  let result = result as? [String:Any],
                  var text = result["text"] as? String,
                  result["documentID"] as? String == expected.uuidString else {
                completion(EditorSnapshot(text:model.splitText,currentPath:expectedPath)); return
            }
            text.makeContiguousUTF8()
            let revision = result["revision"] as? Int ?? self.lastRevision
            let newest = revision < self.lastRevision ? (self.lastSent ?? text) : text
            self.lastRevision = max(self.lastRevision,revision)
            self.lastSent = newest
            model.splitEdited(newest,documentID:expected)
            completion(EditorSnapshot(
                text:newest,
                currentPath:expectedPath,
                selectionAnchor:result["selectionAnchor"] as? Int,
                selectionHead:result["selectionHead"] as? Int,
                scrollPosition:result["scrollPosition"] as? Int,
                scrollOffset:(result["scrollOffset"] as? NSNumber)?.doubleValue
            ))
        }
    }
    func setPreview(entry: VaultEntry, text: String, model: AppModel) {
        self.model = model
        if previewEntry?.relativePath != entry.relativePath || !previewText.sameBytes(text) {
            previewEntry = entry
            previewText = text
            previewID = UUID()
            installed = false
            lastSent = nil
            lastConfig = ""
        }
        render()
    }
    func render() {
        if role == .split { renderSplit(); return }
        if role == .preview { renderPreview(); return }
        guard ready, let model, model.selected?.ext == "md" else { return }
        if model.editorDocumentID != documentID {
            documentID = model.editorDocumentID; documentPath = model.selected?.relativePath ?? ""
            installed = false; lastSent = nil; lastRevision = -1; lastConfig = ""
        } else if let path = model.selected?.relativePath, path != documentPath { documentPath = path }
        guard let documentID else { return }
        let effectiveFont = UIDevice.current.userInterfaceIdiom == .phone ? max(18, model.fontSize) : model.fontSize
        let tabIDStr = model.activeTabID?.uuidString ?? ""
        let openTabIDs = model.tabs.map(\.id.uuidString)
        let titleStr = model.isDraft ? model.draftTitle : model.selected?.name ?? ""
        let editableFlag = !model.loading && !model.selectedIsReadOnly
        let pageTitleStr = model.isDraft ? "" : (model.selected?.url.deletingPathExtension().lastPathComponent ?? "")
        let accentHex = model.accentHex(dark:appearance == "dark")
        let configKey = "\(documentPath)|\(documentID.uuidString)|\(tabIDStr)|\(openTabIDs.joined(separator:","))|\(titleStr)|\(effectiveFont)|\(model.widePage)|\(editableFlag)|\(model.language.rawValue)|\(appearance)|\(accentHex)|\(pageTitleStr)"
        let sendText = !installed || lastSent.map { !model.text.sameBytes($0) } ?? true
        let sendFiles = sentFilesGeneration != model.indexGeneration
        let sendComments = installed && sentCommentsGeneration != model.commentsRefreshGeneration
        guard sendText || sendFiles || sendComments || configKey != lastConfig else { afterRender(); return }
        var payload: [String:Any] = ["currentPath":documentPath,"documentID":documentID.uuidString,"tabID":tabIDStr,"openTabs":openTabIDs,
                                     "title":titleStr,"draft":true,"fontSize":effectiveFont,"widePage":model.widePage,"editable":editableFlag,"language":model.language.rawValue,"appearance":appearance,
                                     "pageTitle":pageTitleStr]
        if sendFiles { payload["files"] = model.index?.files.map(\.relativePath) ?? [] }
        if model.refreshPending { model.refreshPending = false; if sendText && installed { payload["refresh"] = ["base":lastSent ?? ""] } }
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
        guard let data = try? JSONSerialization.data(withJSONObject:payload,options:[.sortedKeys]), let json = String(data:data,encoding:.utf8) else { afterRender(); return }
        if sendText && payload["refresh"] == nil { lastRevision = -1 }
        if sendText { lastSent = model.text }
        if sendFiles { sentFilesGeneration = model.indexGeneration }
        if sendText || sendComments { sentCommentsGeneration = model.commentsRefreshGeneration }
        installed = true; lastConfig = configKey
        view.evaluateJavaScript("document.documentElement.style.setProperty('--pink','\(accentHex)');window.acdianSetDocument(\(json));") { [weak self] _,error in
            guard let self, self.isCurrent, self.documentID == documentID else { return }
            if error != nil { self.lastConfig = ""; self.sentFilesGeneration = -1; self.sentCommentsGeneration = -1; if sendText { self.installed = false; self.lastSent = nil }; return }
            self.afterRender()
        }
    }
    private func renderSplit() {
        guard ready, let model, let entry = model.splitEntry, entry.ext == "md", !model.splitLoading else { return }
        let id = model.splitDocumentID
        if documentID != id { documentID = id; documentPath = entry.relativePath; installed = false; lastSent = nil; lastRevision = -1; lastConfig = "" }
        else if entry.relativePath != documentPath { documentPath = entry.relativePath }
        let editableFlag = !model.isReadOnly(entry.relativePath)
        let pageTitleStr = entry.url.deletingPathExtension().lastPathComponent
        let accentHex = ModuleStyle.accentHex(model.moduleColor(for:entry),dark:appearance == "dark")
        let configKey = "\(documentPath)|\(id.uuidString)|\(entry.name)|\(model.fontSize)|\(editableFlag)|\(model.language.rawValue)|\(appearance)|\(accentHex)|\(pageTitleStr)"
        let sendText = !installed || lastSent.map { !model.splitText.sameBytes($0) } ?? true
        let sendFiles = sentFilesGeneration != model.indexGeneration
        guard sendText || sendFiles || configKey != lastConfig else { return }
        var payload: [String:Any] = ["currentPath":documentPath,"documentID":id.uuidString,"tabID":id.uuidString,"openTabs":[id.uuidString],"title":entry.name,"draft":true,"fontSize":model.fontSize,
                                     "editable":editableFlag,"language":model.language.rawValue,"appearance":appearance,"pageTitle":pageTitleStr]
        if sendFiles { payload["files"] = model.index?.files.map(\.relativePath) ?? [] }
        if model.splitRefreshPending {
            model.splitRefreshPending = false
            if sendText && installed { payload["refresh"] = ["base":lastSent ?? ""] }
        }
        if sendText {
            payload["text"] = model.splitText
            if payload["refresh"] == nil {
                payload["comments"] = model.latestComments(for:documentPath,at:entry.url).flatMap { String(data:$0,encoding:.utf8) } ?? ""
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject:payload,options:[.sortedKeys]), let json = String(data:data,encoding:.utf8) else { return }
        if sendText && payload["refresh"] == nil { lastRevision = -1 }
        if sendText { lastSent = model.splitText }
        if sendFiles { sentFilesGeneration = model.indexGeneration }
        installed = true; lastConfig = configKey
        view.evaluateJavaScript("document.documentElement.style.setProperty('--pink','\(accentHex)');window.acdianSetDocument(\(json));") { [weak self] _,error in
            if error != nil { self?.lastConfig = ""; self?.sentFilesGeneration = -1; if sendText { self?.installed = false; self?.lastSent = nil } }
        }
    }
    private func renderPreview() {
        guard ready, let model, let entry = previewEntry else { return }
        let id = previewID
        documentID = id
        documentPath = entry.relativePath
        let effectiveFont = UIDevice.current.userInterfaceIdiom == .phone ? max(18, model.fontSize) : model.fontSize
        let pageTitleStr = entry.url.deletingPathExtension().lastPathComponent
        let accentHex = ModuleStyle.accentHex(model.moduleColor(for:entry),dark:appearance == "dark")
        let configKey = "\(documentPath)|\(id.uuidString)|\(effectiveFont)|\(model.language.rawValue)|\(appearance)|\(accentHex)|\(pageTitleStr)"
        let sendText = !installed || lastSent.map { !previewText.sameBytes($0) } ?? true
        let sendFiles = sentFilesGeneration != model.indexGeneration
        guard sendText || sendFiles || configKey != lastConfig else { return }
        var payload: [String:Any] = [
            "currentPath":documentPath,"documentID":id.uuidString,"tabID":id.uuidString,"openTabs":[id.uuidString],
            "title":entry.name,"draft":true,"fontSize":effectiveFont,"widePage":false,"editable":false,
            "language":model.language.rawValue,"appearance":appearance,"pageTitle":pageTitleStr
        ]
        if sendFiles { payload["files"] = model.index?.files.map(\.relativePath) ?? [] }
        if sendText {
            payload["text"] = previewText
            payload["comments"] = ""
            payload["view"] = ["anchor":0,"head":0,"scroll":["pos":0,"offset":0]]
        }
        guard let data = try? JSONSerialization.data(withJSONObject:payload,options:[.sortedKeys]), let json = String(data:data,encoding:.utf8) else { return }
        if sendText { lastSent = previewText }
        if sendFiles { sentFilesGeneration = model.indexGeneration }
        installed = true; lastConfig = configKey
        view.evaluateJavaScript("document.documentElement.style.setProperty('--pink','\(accentHex)');window.acdianSetDocument(\(json));") { [weak self] _,error in
            if error != nil { self?.lastConfig = ""; self?.sentFilesGeneration = -1; if sendText { self?.installed = false; self?.lastSent = nil } }
        }
    }
    private func afterRender() {
        guard let model else { return }
        if !model.anchor.isEmpty, model.anchorRequest != lastAnchor, let data = try? JSONSerialization.data(withJSONObject:[model.anchor]), let json = String(data:data,encoding:.utf8) {
            lastAnchor = model.anchorRequest
            view.evaluateJavaScript("window.acdianScrollTo(\(json)[0]);",completionHandler:nil)
        }
        if isCurrent, !model.loading, let insertion = model.insertion, pendingInsertion != insertion.id, let data = try? JSONSerialization.data(withJSONObject:[insertion.text,insertion.id.uuidString,insertion.block]), let json = String(data:data,encoding:.utf8) {
            pendingInsertion = insertion.id
            view.evaluateJavaScript("window.acdianInsertText(\(json)[0], \(json)[1], \(json)[2]);") { [weak self] result,error in
                guard let self, let model = self.model else { return }
                if error != nil || (result as? Bool) == false { self.pendingInsertion = nil; return }
                if model.insertion?.id == insertion.id { model.insertion = nil }
            }
        }
    }
    func toggleComments() {
        EditorHost.shared.view.evaluateJavaScript("window.acdianToggleComments&&window.acdianToggleComments();",completionHandler:nil)
        if EditorHost.isSplitInitialized {
            EditorHost.split.view.evaluateJavaScript("window.acdianToggleComments&&window.acdianToggleComments();",completionHandler:nil)
        }
    }
    func format(_ action: String) { view.evaluateJavaScript("window.acdianFormat&&window.acdianFormat('\(action)');",completionHandler:nil) }
    func dismissKeyboard() { view.evaluateJavaScript("document.activeElement&&document.activeElement.blur();",completionHandler:nil) }

    private static func pasteboardImageData() -> (data: Data, ext: String)? {
        let pb = UIPasteboard.general
        let candidates: [(UTType, String)] = [
            (.heic, "heic"),
            (.jpeg, "jpg"),
            (.png, "png"),
            (.gif, "gif"),
            (.webP, "webp")
        ]
        for (ut, ext) in candidates {
            if let data = pb.data(forPasteboardType:ut.identifier), !data.isEmpty {
                return (data, ext)
            }
        }
        return nil
    }

    private func insertIntoSplit(_ text: String, block: Bool) {
        guard let data = try? JSONSerialization.data(withJSONObject:[text,UUID().uuidString,block]),
              let json = String(data:data,encoding:.utf8) else { return }
        view.evaluateJavaScript("window.acdianInsertText(\(json)[0],\(json)[1],\(json)[2]);",completionHandler:nil)
    }

    private func insertImageIntoSplit(_ data: Data, ext: String, model: AppModel) {
        guard let entry = model.splitEntry, !model.isReadOnly(entry.relativePath), !model.isReadOnly(model.attachmentsFolder) else { return }
        let fmt = DateFormatter(); fmt.locale = Locale(identifier:"en_US_POSIX"); fmt.dateFormat = "yyyyMMddHHmmss"
        do {
            let link = try model.storeAttachment(named:"Pasted image \(fmt.string(from:Date())).\(ext)") { try data.write(to:$0,options:.withoutOverwriting) }
            insertIntoSplit(link,block:true)
        } catch {
            model.error = model.localizedError(error)
        }
    }

    private func pasteIntoEditor(model: AppModel, isSplit: Bool) {
        let expectedDocID = self.documentID
        if let raw = Self.pasteboardImageData() {
            guard self.isCurrent, self.documentID == expectedDocID else { return }
            if isSplit {
                insertImageIntoSplit(raw.data,ext:raw.ext,model:model)
            } else {
                model.insertImage(raw.data,ext:raw.ext)
            }
            return
        }
        if let image = UIPasteboard.general.image {
            DispatchQueue.global(qos:.userInitiated).async { [weak self, weak model] in
                guard let png = image.pngData() else { return }
                DispatchQueue.main.async {
                    guard let self, let model, self.isCurrent, self.documentID == expectedDocID else { return }
                    if isSplit {
                        self.insertImageIntoSplit(png,ext:"png",model:model)
                    } else {
                        model.insertImage(png,ext:"png")
                    }
                }
            }
            return
        }
        if let text = UIPasteboard.general.string {
            if isSplit {
                insertIntoSplit(text,block:false)
            } else {
                model.insertText(text)
            }
        }
    }

    private func pickImageForSplit(model: AppModel) {
        guard let entry = model.splitEntry, !model.isReadOnly(entry.relativePath), !model.isReadOnly(model.attachmentsFolder) else { return }
        let expectedDocID = self.documentID
        model.services.pickFiles(message:model.localized("附件会复制到页面的 Attachments 文件夹，并插入链接。"),imagesOnly:true) { [weak self, weak model] urls in
            guard let self, let model, self.isCurrent, self.documentID == expectedDocID, !urls.isEmpty else { return }
            do {
                let links = try urls.map { src in try model.storeAttachment(named:src.lastPathComponent) { try FileManager.default.copyItem(at:src,to:$0) } }
                self.insertIntoSplit(links.joined(separator:"\n"),block:true)
            } catch {
                model.error = model.localizedError(error)
            }
        }
    }

    private func applyTemplateToSplit(path: String, model: AppModel) {
        guard let entry = model.splitEntry, !model.isReadOnly(entry.relativePath),
              let root = model.index?.root,
              let tpl = model.index?.files.first(where: { $0.relativePath == path }) else { return }
        let raw = (try? VaultFileIO.readMarkdown(at:tpl.url,allowedRoot:root)) ?? ""
        let modName = model.module(containing:entry.relativePath)?.name ?? ""
        let rendered = MarkdownKnowledge.substituteTemplate(raw,title:AppModel.editableName(entry),moduleName:modName)
        insertIntoSplit(rendered,block:!model.splitText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let value = message.body as? [String:Any], let type = value["type"] as? String else { return }
        if type == "ready" { ready = true; render(); return }
        if type == "commentsCollapsed" { UserDefaults.standard.set(value["collapsed"] as? Bool ?? false,forKey:"commentsCollapsed"); return }
        if type == "focus" { focused = value["focused"] as? Bool ?? false; return }
        if type == "scrollMetrics" {
            guard trackScrollMetrics else { return }
            if let top = (value["top"] as? NSNumber)?.doubleValue, abs(scrollMetrics.scrollTop - CGFloat(top)) > 0.5 { scrollMetrics.scrollTop = CGFloat(top) }
            if let height = (value["height"] as? NSNumber)?.doubleValue, abs(scrollMetrics.scrollHeight - CGFloat(height)) > 0.5 { scrollMetrics.scrollHeight = CGFloat(height) }
            return
        }
        if type == "imageMenu", let target = value["target"] as? String { imageMenu = (target,documentPath); return }
        if type == "comments" { model?.storeComments(value["data"] as? String,page:value["currentPath"] as? String); return }
        if model?.answerEditorRequest(value,reply:{ [weak self] script in self?.view.evaluateJavaScript(script,completionHandler:nil) }) == true { return }
        guard isCurrent, let model, let documentID, value["documentID"] as? String == documentID.uuidString else { return }
        if type == "openCommands" {
            let query = value["query"] as? String ?? ""
            NotificationCenter.default.post(name:Notification.Name("acdianOpenCommands"),object:nil,userInfo:["query":query,"split":role == .split])
            return
        }
        if type == "refreshMergeNeeded" {
            model.handleRefreshMergeNeeded(path:documentPath)
            return
        }
        if role == .split {
            if type == "change", let text = value["text"] as? String {
                let revision = value["revision"] as? Int ?? lastRevision
                guard revision >= lastRevision else { return }
                lastRevision = revision; lastSent = text
                model.splitEdited(text,documentID:documentID)
            }
            if type == "save" {
                if let text = value["text"] as? String {
                    lastSent = text
                    model.splitEdited(text,documentID:documentID)
                }
                _ = model.saveSplit()
            }
            if type == "navigate", let target = value["target"] as? String { model.navigate(target) }
            if type == "external", let target = value["target"] as? String { model.external(target) }
            if type == "copyImage", let target = value["target"] as? String { model.copyImage(target,from:documentPath) }
            if type == "copy", let text = value["text"] as? String { UIPasteboard.general.string = text }
            if type == "titleTyped", let title = value["title"] as? String { model.splitTitleTyped(title) }
            if type == "titleEnded", !model.splitTitleEditEnded() { view.evaluateJavaScript("window.acdianRefreshTitle()",completionHandler:nil) }
            if type == "paste" { pasteIntoEditor(model:model,isSplit:true) }
            if type == "pickImage" { pickImageForSplit(model:model) }
            if type == "applyTemplate", let tplPath = value["path"] as? String { applyTemplateToSplit(path:tplPath,model:model) }
            return
        }
        if type == "change", let text = value["text"] as? String {
            let revision = value["revision"] as? Int ?? lastRevision
            guard revision >= lastRevision else { return }
            lastRevision = revision; lastSent = text
            if let anchor = value["selectionAnchor"] as? Int, let head = value["selectionHead"] as? Int { model.editorSelection = (anchor,head) }
            if !model.text.sameBytes(text) { model.text = text }
        }
        if type == "save", let text = value["text"] as? String { lastSent = text; model.text = text; model.save() }
        if type == "heading", let index = value["index"] as? Int, model.activeHeading != index { model.activeHeading = index }
        if type == "navigate", let target = value["target"] as? String { model.navigate(target) }
        if type == "external", let target = value["target"] as? String { model.external(target) }
        if type == "copyImage", let target = value["target"] as? String { model.copyImage(target,from:documentPath) }
        if type == "copy", let text = value["text"] as? String { UIPasteboard.general.string = text }
        if type == "titleTyped", let title = value["title"] as? String { model.titleTyped(title) }
        if type == "titleEnded", !model.titleEditEnded() { view.evaluateJavaScript("window.acdianRefreshTitle()",completionHandler:nil) }
        if type == "paste" { pasteIntoEditor(model:model,isSplit:false) }
        if type == "pickImage" { model.importAttachment(imagesOnly:true) }
        if type == "applyTemplate", let tplPath = value["path"] as? String { model.applyTemplate(path:tplPath) }
    }
    func setScrollTop(_ y: CGFloat) {
        if trackScrollMetrics { scrollMetrics.scrollTop = y }
        view.evaluateJavaScript("var s=document.querySelector('.cm-scroller');if(s)s.scrollTop=\(Double(y));",completionHandler:nil)
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(ComponentBridge.allows(action) ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let request = task.request.url, let components = URLComponents(url:request,resolvingAgainstBaseURL:false) else { task.didFailWithError(URLError(.badURL)); return }
        let path = String(components.percentEncodedPath.dropFirst())
        if components.host == "interactive" { ComponentBridge.serveInteractive(task,request:request,path:path); return }
        let from = components.queryItems?.first { $0.name == "from" }?.value ?? ""
        guard let url = model?.index?.resolve(path,from:from) else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
        let id = ObjectIdentifier(task as AnyObject); tasks.insert(id)
        let pending = PendingTask(task:task)
        let mime = UTType(filenameExtension:url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        Task {
            let result: Result<Data,Error>
            let stamp = FileStamp(of:url)
            let cacheKey = "\(url.path)|\(stamp?.size ?? 0)|\(stamp?.modified?.timeIntervalSince1970 ?? 0)" as NSString
            if let hit = Self.resourceCache.object(forKey:cacheKey) {
                result = .success(hit as Data)
            } else {
                do {
                    let data = try await ReaderFiles.data(url)
                    if data.count <= 16_000_000 { Self.resourceCache.setObject(data as NSData,forKey:cacheKey,cost:data.count) }
                    result = .success(data)
                } catch {
                    result = .failure(error)
                }
            }
            let task = pending.task
            guard tasks.remove(id) != nil else { return }
            switch result {
            case .success(let data):
                let headers = ["Content-Type":mime,"Cache-Control":"public, max-age=3600"]
                let response: URLResponse = HTTPURLResponse(url:request,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers)
                    ?? URLResponse(url:request,mimeType:mime,expectedContentLength:data.count,textEncodingName:nil)
                task.didReceive(response)
                task.didReceive(data)
                task.didFinish()
            case .failure(let error): task.didFailWithError(error)
            }
        }
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { tasks.remove(ObjectIdentifier(task as AnyObject)) }
    private struct PendingTask: @unchecked Sendable { let task: WKURLSchemeTask }
    private final class MessageRelay: NSObject, WKScriptMessageHandler {
        weak var host: EditorHost?
        init(_ host: EditorHost) { self.host = host }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { MainActor.assumeIsolated { host?.userContentController(controller,didReceive:message) } }
    }
    private final class SchemeRelay: NSObject, WKURLSchemeHandler {
        weak var host: EditorHost?
        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) { MainActor.assumeIsolated { if let host { host.webView(webView,start:task) } else { task.didFailWithError(URLError(.cancelled)) } } }
        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { MainActor.assumeIsolated { host?.webView(webView,stop:task) } }
    }
}

final class HostAttachmentContainer: UIView {
    var onMoveToWindow: ((HostAttachmentContainer) -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onMoveToWindow?(self) }
    }
}

struct EditorWebView: UIViewRepresentable {
    @ObservedObject var model: AppModel
    var host: EditorHost = .shared
    @Environment(\.colorScheme) private var colorScheme
    func makeUIView(context: Context) -> HostAttachmentContainer {
        let container = HostAttachmentContainer()
        container.onMoveToWindow = { [weak host] target in
            guard let host else { return }
            Self.attach(host.view,to:target)
        }
        Self.attach(host.view,to:container)
        return container
    }
    func updateUIView(_ container: HostAttachmentContainer, context: Context) {
        host.model = model; host.appearance = colorScheme == .light ? "light" : "dark"
        container.onMoveToWindow = { [weak host] target in
            guard let host else { return }
            Self.attach(host.view,to:target)
        }
        Self.attach(host.view,to:container); host.render()
    }
    static func dismantleUIView(_ container: HostAttachmentContainer, coordinator: ()) {
        for subview in container.subviews where subview is WKWebView {
            subview.removeFromSuperview()
        }
    }
    private static func attach(_ view: WKWebView, to container: UIView) {
        guard view.superview !== container, view.window == nil || container.window != nil else { return }
        view.frame = container.bounds; view.autoresizingMask = [.flexibleWidth,.flexibleHeight]; container.addSubview(view)
    }
}

struct BlindBoxBodyWebView: UIViewRepresentable {
    @ObservedObject var model: AppModel
    let entry: VaultEntry
    let text: String
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> HostAttachmentContainer {
        let container = HostAttachmentContainer()
        container.backgroundColor = .clear
        container.onMoveToWindow = { target in
            Self.attach(EditorHost.preview.view,to:target)
        }
        Self.attach(EditorHost.preview.view,to:container)
        return container
    }

    func updateUIView(_ container: HostAttachmentContainer, context: Context) {
        let host = EditorHost.preview
        host.appearance = colorScheme == .light ? "light" : "dark"
        container.onMoveToWindow = { target in
            Self.attach(EditorHost.preview.view,to:target)
        }
        Self.attach(host.view,to:container)
        host.setPreview(entry:entry,text:text,model:model)
    }

    static func dismantleUIView(_ container: HostAttachmentContainer, coordinator: ()) {
        let view = EditorHost.preview.view
        if view.superview === container { view.removeFromSuperview() }
    }

    private static func attach(_ view: WKWebView, to container: UIView) {
        guard view.superview !== container, view.window == nil || container.window != nil else { return }
        view.frame = container.bounds
        view.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        container.addSubview(view)
    }
}

final class MenuFreeWebView: WKWebView {
    var allowsStandardEdit = false
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with:builder)
        guard builder.system == .context else { return }
        var removed: [UIMenu.Identifier] = [.lookup,.learn,.share,.replace,.find,.speech,.format,.textStyle,.spelling,.substitutions,.transformations,.writingDirection,.autoFill]
        if !allowsStandardEdit { removed.append(.standardEdit) }
        for menu in removed { builder.remove(menu:menu) }
    }
}
