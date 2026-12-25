import Foundation
import UniformTypeIdentifiers
import WebKit

@MainActor final class ComponentBridge {
    let page: String
    weak var view: WKWebView?
    var appearance = "dark"
    var state: () -> String = { "" }
    var payload: (String) -> [String: Any]? = { _ in nil }
    var handle: ([String: Any]) -> Bool = { _ in false }
    var savedView: () -> [String: Double]? = { nil }
    private var ready = false
    private var sent = false
    private var lastState = ""
    private var lastJSON = ""

    init(page: String) { self.page = page }

    var receiver: String { "acdian" + page.prefix(1).uppercased() + page.dropFirst() }

    func load() {
        reset()
        guard let view, let url = Bundle.main.url(forResource:page,withExtension:"html",subdirectory:page) else { return }
        view.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent().deletingLastPathComponent())
    }

    func refresh(silently: Bool = false) {
        guard ready else { return }
        let key = state() + "|" + appearance
        guard key != lastState else { return }
        lastState = key
        guard var message = payload(appearance),
              let fingerprint = Self.json(message,sorted:true), fingerprint != lastJSON else { return }
        lastJSON = fingerprint
        if silently && sent { return }
        message["type"] = sent ? "update" : "load"
        if !sent, let saved = savedView() { message["view"] = saved }
        sent = true
        send(message)
    }

    func send(_ message: [String: Any]) {
        guard let view, let json = Self.json(message) else { return }
        view.evaluateJavaScript("window.\(receiver)&&window.\(receiver).receive(\(json));",completionHandler:nil)
    }

    func receive(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let value = message.body as? [String: Any], let type = value["type"] as? String else { return }
        if type == "ready" { reset(); ready = true; refresh(); return }
        let ok = handle(value)
        if type == "save" {
            lastState = ""
            if ok {
                refresh(silently:true)
            } else {
                lastJSON = ""
                refresh(silently:false)
            }
        } else if ok {
            lastState = ""
            refresh(silently:false)
        }
    }

    static func allows(_ action: WKNavigationAction) -> Bool {
        guard let url = action.request.url, action.navigationType != .linkActivated else { return false }
        return url.isFileURL || url.scheme == "acdian-resource" || url.scheme == "about"
    }

    static func json(_ object: Any, sorted: Bool = false) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject:object,options:sorted ? [.sortedKeys] : []) else { return nil }
        return String(data:data,encoding:.utf8)
    }

    static let interactivePolicy = "default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval' acdian-resource://interactive; style-src 'unsafe-inline' acdian-resource://interactive; img-src data: blob: acdian-resource://interactive; font-src data: acdian-resource://interactive; media-src data: blob:; connect-src 'none'; frame-src 'none'; worker-src 'none'; form-action 'none'; base-uri 'none'"

    private static var interactiveCache: [String: (Data, String)] = [:]

    static func serveInteractive(_ task: WKURLSchemeTask, request: URL, path: String) {
        let parts = (path.removingPercentEncoding ?? "").split(separator:"/").map(String.init)
        guard let resources = Bundle.main.resourceURL, !parts.isEmpty, !parts.contains(where: { $0.hasPrefix(".") }) else { task.didFailWithError(URLError(.badURL)); return }
        let cacheKey = parts.joined(separator:"/")
        let cached: (Data, String)
        if let hit = interactiveCache[cacheKey] {
            cached = hit
        } else {
            let library = parts[0] == "lib"
            let rest = library ? Array(parts.dropFirst()) : parts
            let url = rest.reduce(resources.appendingPathComponent(library ? "vendor" : "interactive",isDirectory:true)) { $0.appendingPathComponent($1) }
            guard !rest.isEmpty, let data = try? Data(contentsOf:url) else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
            var mime = UTType(filenameExtension:url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            if ["html","js","css"].contains(url.pathExtension) { mime += "; charset=utf-8" }
            cached = (data, mime)
            interactiveCache[cacheKey] = cached
        }
        let headers = ["Content-Type":cached.1,"Content-Security-Policy":interactivePolicy,"Access-Control-Allow-Origin":"*","Cache-Control":"public, max-age=3600"]
        guard let response = HTTPURLResponse(url:request,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) else { task.didFailWithError(URLError(.badServerResponse)); return }
        task.didReceive(response); task.didReceive(cached.0); task.didFinish()
    }

    private func reset() { ready = false; sent = false; lastState = ""; lastJSON = "" }
}
