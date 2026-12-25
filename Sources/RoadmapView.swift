import SwiftUI
import WebKit

struct RoadmapView: NSViewRepresentable {
    @ObservedObject var model: AppModel
    let file: VaultEntry
    @Environment(\.colorScheme) private var colorScheme
    func makeCoordinator() -> RoadmapHost { RoadmapHost.host(model,file) }
    func makeNSView(context: Context) -> WKWebView { context.coordinator.web.view }
    func updateNSView(_ view: WKWebView, context: Context) {
        let host = context.coordinator
        host.file = file
        host.web.bridge.appearance = colorScheme == .light ? "light" : "dark"
        host.web.bridge.refresh()
    }
    static func dismantleNSView(_ view: WKWebView, coordinator: RoadmapHost) { coordinator.release() }
}

@MainActor final class RoadmapHost {
    private static var kept: [String: RoadmapHost] = [:]
    private static func key(_ model: AppModel, _ path: String) -> String { (model.index?.root.path ?? "") + "|" + path }
    private static func evictStale(for model: AppModel, keeping keepKey: String? = nil) {
        let vaultPrefix = (model.index?.root.path ?? "") + "|"
        for (oldKey, oldHost) in kept {
            if oldKey == keepKey { continue }
            let wrongVault = !oldKey.hasPrefix(vaultPrefix) || oldHost.model == nil || oldHost.model !== model
            let detached = oldHost.web.view.superview == nil
            if wrongVault || detached {
                oldHost.web.close()
                kept.removeValue(forKey:oldKey)
            }
        }
    }
    static func evictAll() {
        for (_, oldHost) in kept { oldHost.web.close() }
        kept.removeAll()
    }
    static func host(_ model: AppModel, _ file: VaultEntry) -> RoadmapHost {
        let key = key(model,file.relativePath)
        evictStale(for:model,keeping:key)
        if let host = kept[key], host.model === model, host.web.view.superview == nil { host.file = file; return host }
        let host = RoadmapHost(model:model,file:file,kept:kept[key] == nil)
        if host.isKept { kept[key] = host }
        return host
    }
    static func prewarm(_ model: AppModel, _ files: [VaultEntry], appearance: String) {
        evictStale(for:model)
        for file in files.prefix(2) where kept[key(model,file.relativePath)] == nil {
            let host = RoadmapHost(model:model,file:file,kept:true)
            host.web.bridge.appearance = appearance
            kept[key(model,file.relativePath)] = host
        }
    }
    let web = ComponentWebHost(page:"roadmap")
    weak var model: AppModel?
    var file: VaultEntry
    private let rootPath: String
    private let cacheKey: String
    private let isKept: Bool
    private init(model: AppModel, file: VaultEntry, kept: Bool) {
        self.model = model; self.file = file; isKept = kept
        self.rootPath = model.index?.root.path ?? ""
        self.cacheKey = Self.key(model,file.relativePath)
        let bridge = web.bridge
        web.activePath = { [weak self] in self?.file.relativePath }
        bridge.state = { [weak self] in
            guard let self, let model = self.model else { return "" }
            return "\(model.indexGeneration)|\(model.roadmapRevision)|\(model.language.rawValue)|\(self.file.relativePath)|\(self.file.modified?.timeIntervalSince1970 ?? 0)"
        }
        bridge.payload = { [weak self] appearance in
            guard let self else { return nil }
            return self.model?.roadmapPayload(self.file,appearance:appearance,platform:"mac")
        }
        bridge.handle = { [weak self] value in
            guard let self else { return false }
            return self.model?.roadmapMessage(value,file:self.file) ?? false
        }
        bridge.savedView = { [weak self] in
            guard let self else { return nil }
            return self.model?.roadmapView(self.file)
        }
        web.start()
    }
    func release() {
        web.bridge.send(["type":"flush"])
        let vaultChanged = model == nil || (model?.index?.root.path ?? "") != rootPath
        if !isKept || vaultChanged {
            if Self.kept[cacheKey] === self { Self.kept.removeValue(forKey:cacheKey) }
            web.close()
        }
    }
}

@MainActor final class ComponentWebHost: NSObject, WKNavigationDelegate {
    let view: WKWebView
    let bridge: ComponentBridge
    var activePath: () -> String? = { nil }
    private var observer: NSObjectProtocol?
    init(page: String) {
        bridge = ComponentBridge(page:page)
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(SchemeRelay(),forURLScheme:"acdian-resource")
        view = WKWebView(frame:NSRect(x:0,y:0,width:900,height:700),configuration:config)
        super.init()
        config.userContentController.add(MessageRelay(self),name:"acdian")
        view.setValue(false,forKey:"drawsBackground")
        view.navigationDelegate = self
        view.isInspectable = false
        view.allowsMagnification = false
        bridge.view = view
        observer = NotificationCenter.default.addObserver(forName:Notification.Name("acdianFindInPage"),object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.view.window != nil, !self.view.isHiddenOrHasHiddenAncestor else { return }
                if let appModel = LiveEditorHost.shared.model, appModel.selected != nil {
                    let focusedEntry = (appModel.splitFocused && appModel.splitEntry != nil) ? appModel.splitEntry : appModel.selected
                    guard let path = self.activePath(), focusedEntry?.relativePath == path else { return }
                }
                self.view.window?.makeFirstResponder(self.view)
                self.bridge.send(["type":"find"])
            }
        }
    }
    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
    func start() { bridge.load() }
    func close() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        bridge.send(["type":"flush"])
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName:"acdian")
        view.navigationDelegate = nil
        bridge.view = nil
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(ComponentBridge.allows(navigationAction) ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { bridge.load() }
    private final class SchemeRelay: NSObject, WKURLSchemeHandler {
        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) { MainActor.assumeIsolated { LiveEditorHost.shared.webView(webView,start:task) } }
        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { MainActor.assumeIsolated { LiveEditorHost.shared.webView(webView,stop:task) } }
    }
    private final class MessageRelay: NSObject, WKScriptMessageHandler {
        weak var host: ComponentWebHost?
        init(_ host: ComponentWebHost) { self.host = host }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { MainActor.assumeIsolated { host?.bridge.receive(message) } }
    }
}
