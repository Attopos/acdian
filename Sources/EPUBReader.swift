import SwiftUI
import AppKit
import WebKit

struct EPUBQuickMetadata {
    let title: String
    let author: String
    let publisher: String
    let descriptionText: String
    let coverEntryPath: String?
}

struct EPUBChapter: Identifiable, Equatable {
    let index: Int
    let id: String
    let relativePath: String
    let title: String
}

struct EPUBTOCItem: Identifiable, Equatable {
    let id: String
    let title: String
    let depth: Int
    let chapterIndex: Int
    let fragment: String?
}

struct EPUBBook: Equatable {
    let title: String
    let author: String
    let publisher: String
    let extractedRoot: URL
    let opfDirectory: String
    let chapters: [EPUBChapter]
    let toc: [EPUBTOCItem]
}

enum EPUBFontFamily: String, CaseIterable, Codable, Identifiable {
    case songti, mincho, kaiti, pingfang, yuanti
    var id: String { rawValue }
    var label: String {
        switch self {
        case .songti: return "宋体"
        case .mincho: return "明朝"
        case .kaiti: return "楷体"
        case .pingfang: return "黑体"
        case .yuanti: return "圆体"
        }
    }
    var cssStack: String {
        switch self {
        case .songti: return "\"Songti SC\", \"STSong\", \"Noto Serif CJK SC\", Georgia, serif"
        case .mincho: return "\"Hiragino Mincho ProN\", \"Iowan Old Style\", \"Songti SC\", Georgia, serif"
        case .kaiti: return "\"Kaiti SC\", \"STKaiti\", \"BiauKai\", \"Songti SC\", serif"
        case .pingfang: return "\"PingFang SC\", \"Hiragino Sans GB\", -apple-system, BlinkMacSystemFont, sans-serif"
        case .yuanti: return "\"Yuanti SC\", \"STYuanti-SC-Regular\", \"PingFang SC\", sans-serif"
        }
    }
}

enum EPUBLayoutMode: String, CaseIterable, Codable, Identifiable {
    case single, spread, scroll
    var id: String { rawValue }
    var label: String {
        switch self {
        case .single: return "单页"
        case .spread: return "双页"
        case .scroll: return "滚动"
        }
    }
    var icon: String {
        switch self {
        case .single: return "doc.plaintext"
        case .spread: return "book"
        case .scroll: return "scroll"
        }
    }
}

enum EPUBPageAnimation: String, CaseIterable, Codable, Identifiable {
    case curl, slide, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .curl: return "仿真"
        case .slide: return "滑动"
        case .none: return "无"
        }
    }
}

enum EPUBThemeMode: String, CaseIterable, Codable, Identifiable {
    case auto, white, paper, night
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "自动"
        case .white: return "纯白"
        case .paper: return "暖纸"
        case .night: return "静夜"
        }
    }
    var swatchColor: Color {
        switch self {
        case .auto: return Color(red:0.98,green:0.976,blue:0.965)
        case .white: return .white
        case .paper: return Color(red:0.965,green:0.941,blue:0.886)
        case .night: return Color(red:0.09,green:0.09,blue:0.085)
        }
    }
    func palette(systemDark: Bool) -> (bg: String, ink: String, muted: String, faint: String, dark: Bool) {
        switch self {
        case .auto:
            return systemDark
                ? ("#171614","#E5E3DC","#9E9B93","rgba(255,255,255,0.10)",true)
                : ("#FAF9F6","#242220","#6E6A63","rgba(0,0,0,0.08)",false)
        case .white:
            return ("#FFFFFF","#1D1D1F","#6E6E73","rgba(0,0,0,0.08)",false)
        case .paper:
            return ("#F6F0E2","#3B3126","#7A6B58","rgba(59,49,38,0.11)",false)
        case .night:
            return ("#141413","#DEDCD5","#8E8B84","rgba(255,255,255,0.10)",true)
        }
    }
}

enum EPUBMarginSize: String, CaseIterable, Codable, Identifiable {
    case narrow, medium, wide
    var id: String { rawValue }
    var label: String {
        switch self {
        case .narrow: return "窄"
        case .medium: return "适中"
        case .wide: return "宽"
        }
    }
    var horizontalPx: Int {
        switch self {
        case .narrow: return 38
        case .medium: return 68
        case .wide: return 108
        }
    }
}

struct EPUBPreferences: Codable, Equatable {
    var font: EPUBFontFamily = .songti
    var fontSize: Double = 18
    var lineHeight: Double = 1.88
    var letterSpacing: Double = 0.02
    var paragraphSpacing: Double = 0.85
    var margin: EPUBMarginSize = .medium
    var layout: EPUBLayoutMode = .spread
    var animation: EPUBPageAnimation = .curl
    var theme: EPUBThemeMode = .auto
    var justify: Bool = true
    var firstLineIndent: Bool = true

    private static let key = "acdian.epubPreferences.v1"

    static func load() -> EPUBPreferences {
        guard let data = UserDefaults.standard.data(forKey:key),
              let decoded = try? JSONDecoder().decode(EPUBPreferences.self,from:data) else {
            return EPUBPreferences()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data,forKey:Self.key)
        }
    }
}

enum EPUBParser {
    private static func runUnzip(arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
        process.arguments = arguments
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? data : nil
        } catch {
            return nil
        }
    }

    static func extractEntryData(epubURL: URL, entryPath: String) -> Data? {
        runUnzip(arguments:["-p",epubURL.path,entryPath])
    }

    private static func containerOPFPath(from data: Data) -> String? {
        let parser = ContainerXMLParser()
        let xml = XMLParser(data:data)
        xml.delegate = parser
        xml.parse()
        return parser.opfPath
    }

    static func quickMetadata(at url: URL) -> EPUBQuickMetadata? {
        guard let containerData = extractEntryData(epubURL:url,entryPath:"META-INF/container.xml"),
              let opfPath = containerOPFPath(from:containerData),
              let opfData = extractEntryData(epubURL:url,entryPath:opfPath) else { return nil }
        let opfDir = (opfPath as NSString).deletingLastPathComponent
        let parsed = OPFXMLParser.parse(data:opfData)
        let coverHref = resolveCoverHref(parsed:parsed)
        let coverEntry = coverHref.map { joinPath(opfDir,$0) }
        return EPUBQuickMetadata(
            title:parsed.title,
            author:parsed.author,
            publisher:parsed.publisher,
            descriptionText:parsed.descriptionText,
            coverEntryPath:coverEntry
        )
    }

    static func openBook(at url: URL) throws -> EPUBBook {
        let vals = try? url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
        let stamp = "\(url.path)|\(vals?.fileSize ?? 0)|\(vals?.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0)"
        var h: UInt64 = 1469598103934665603
        for b in stamp.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        let key = String(format:"%016llx",h)
        let caches = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first ?? FileManager.default.temporaryDirectory
        let dest = caches.appendingPathComponent("ACdian/epub/\(key)",isDirectory:true)
        let marker = dest.appendingPathComponent(".acdian-extracted")
        if !FileManager.default.fileExists(atPath:marker.path) {
            try? FileManager.default.removeItem(at:dest)
            try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
            proc.arguments = ["-oq",url.path,"-d",dest.path]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else {
                throw NSError(domain:"acdian.epub",code:1,userInfo:[NSLocalizedDescriptionKey:"无法解压 EPUB 文件。"])
            }
            try? Data("1".utf8).write(to:marker)
        }

        let containerURL = dest.appendingPathComponent("META-INF/container.xml")
        let containerData = try Data(contentsOf:containerURL)
        guard let opfPath = containerOPFPath(from:containerData) else {
            throw NSError(domain:"acdian.epub",code:2,userInfo:[NSLocalizedDescriptionKey:"无效的 EPUB 结构（缺少 OPF 索引）。"])
        }
        let opfURL = dest.appendingPathComponent(opfPath)
        let opfData = try Data(contentsOf:opfURL)
        let opfDir = (opfPath as NSString).deletingLastPathComponent
        let parsed = OPFXMLParser.parse(data:opfData)

        var chapters: [EPUBChapter] = []
        var pathToIndex: [String:Int] = [:]
        for idref in parsed.spine {
            guard let item = parsed.manifest[idref] else { continue }
            let decodedHref = item.href.removingPercentEncoding ?? item.href
            let rel = normalizePath(joinPath(opfDir,decodedHref))
            let idx = chapters.count
            pathToIndex[rel.lowercased()] = idx
            let fallback = ((decodedHref as NSString).lastPathComponent as NSString).deletingPathExtension
            chapters.append(EPUBChapter(index:idx,id:idref,relativePath:rel,title:fallback))
        }

        var toc: [EPUBTOCItem] = []
        let ncxItem = parsed.spineTOC.flatMap { parsed.manifest[$0] } ?? parsed.manifest.values.first { $0.mediaType.lowercased().contains("ncx") || $0.href.lowercased().hasSuffix(".ncx") }
        if let ncxItem {
            let ncxHref = ncxItem.href.removingPercentEncoding ?? ncxItem.href
            let ncxRel = normalizePath(joinPath(opfDir,ncxHref))
            let ncxDir = (ncxRel as NSString).deletingLastPathComponent
            if let ncxData = try? Data(contentsOf:dest.appendingPathComponent(ncxRel)) {
                let rawPoints = NCXXMLParser.parse(data:ncxData)
                for (i, pt) in rawPoints.enumerated() {
                    let (filePart, frag) = splitFragment(pt.src)
                    let decoded = filePart.removingPercentEncoding ?? filePart
                    let full = normalizePath(joinPath(ncxDir,decoded))
                    if let chIdx = pathToIndex[full.lowercased()] {
                        toc.append(EPUBTOCItem(id:"toc-\(i)",title:pt.title,depth:pt.depth,chapterIndex:chIdx,fragment:frag))
                    }
                }
            }
        }
        if toc.isEmpty, let navItem = parsed.manifest.values.first(where: { $0.properties.split(separator:" ").contains("nav") }) {
            let navHref = navItem.href.removingPercentEncoding ?? navItem.href
            let navRel = normalizePath(joinPath(opfDir,navHref))
            let navDir = (navRel as NSString).deletingLastPathComponent
            if let navText = try? String(contentsOf:dest.appendingPathComponent(navRel),encoding:.utf8) {
                let rawLinks = parseHTMLNavLinks(navText)
                for (i, link) in rawLinks.enumerated() {
                    let (filePart, frag) = splitFragment(link.href)
                    let decoded = filePart.removingPercentEncoding ?? filePart
                    let full = normalizePath(joinPath(navDir,decoded))
                    if let chIdx = pathToIndex[full.lowercased()] {
                        toc.append(EPUBTOCItem(id:"nav-\(i)",title:link.title,depth:0,chapterIndex:chIdx,fragment:frag))
                    }
                }
            }
        }

        var titleByChapter: [Int:String] = [:]
        for item in toc where titleByChapter[item.chapterIndex] == nil {
            titleByChapter[item.chapterIndex] = item.title
        }
        let titledChapters = chapters.map { ch in
            EPUBChapter(index:ch.index,id:ch.id,relativePath:ch.relativePath,title:titleByChapter[ch.index] ?? ch.title)
        }
        if toc.isEmpty {
            toc = titledChapters.map { EPUBTOCItem(id:"ch-\($0.index)",title:$0.title,depth:0,chapterIndex:$0.index,fragment:nil) }
        }

        let bookTitle = parsed.title.isEmpty ? BookStore.cleanFilenameTitle(url.deletingPathExtension().lastPathComponent) : parsed.title
        return EPUBBook(
            title:bookTitle,
            author:parsed.author,
            publisher:parsed.publisher,
            extractedRoot:dest,
            opfDirectory:opfDir,
            chapters:titledChapters,
            toc:toc
        )
    }

    static func joinPath(_ dir: String, _ href: String) -> String {
        if dir.isEmpty || dir == "." { return href }
        if href.hasPrefix("/") { return String(href.dropFirst()) }
        return dir + "/" + href
    }

    static func normalizePath(_ raw: String) -> String {
        var stack: [String] = []
        for part in raw.split(separator:"/") {
            let s = String(part)
            if s.isEmpty || s == "." { continue }
            if s == ".." { if !stack.isEmpty { stack.removeLast() } }
            else { stack.append(s) }
        }
        return stack.joined(separator:"/")
    }

    static func splitFragment(_ src: String) -> (String, String?) {
        if let hash = src.firstIndex(of:"#") {
            let file = String(src[..<hash])
            let frag = String(src[src.index(after:hash)...])
            return (file,frag.isEmpty ? nil : frag)
        }
        return (src,nil)
    }

    private static func resolveCoverHref(parsed: OPFResult) -> String? {
        if let item = parsed.manifest.values.first(where: { $0.properties.split(separator:" ").contains("cover-image") }) {
            return item.href.removingPercentEncoding ?? item.href
        }
        if let coverID = parsed.coverMetaID {
            if let item = parsed.manifest[coverID], item.mediaType.hasPrefix("image/") {
                return item.href.removingPercentEncoding ?? item.href
            }
            if let item = parsed.manifest.values.first(where: { $0.mediaType.hasPrefix("image/") && ($0.id == coverID || $0.href.hasSuffix(coverID)) }) {
                return item.href.removingPercentEncoding ?? item.href
            }
        }
        if let item = parsed.manifest.values.first(where: { $0.mediaType.hasPrefix("image/") && ($0.id.lowercased().contains("cover") || $0.href.lowercased().contains("cover")) }) {
            return item.href.removingPercentEncoding ?? item.href
        }
        return nil
    }

    private static func parseHTMLNavLinks(_ html: String) -> [(title: String, href: String)] {
        let pattern = #"<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive]) else { return [] }
        let ns = html as NSString
        var out: [(String, String)] = []
        for match in regex.matches(in:html,range:NSRange(location:0,length:ns.length)) {
            let href = ns.substring(with:match.range(at:1)).trimmingCharacters(in:.whitespacesAndNewlines)
            let rawTitle = ns.substring(with:match.range(at:2))
                .replacingOccurrences(of:#"<[^>]+>"#,with:"",options:.regularExpression)
                .trimmingCharacters(in:.whitespacesAndNewlines)
            if !href.isEmpty && !rawTitle.isEmpty {
                out.append((rawTitle,href))
            }
        }
        return out
    }
}

private final class ContainerXMLParser: NSObject, XMLParserDelegate {
    var opfPath: String?
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let local = elementName.components(separatedBy:":").last ?? elementName
        if local == "rootfile", let path = attributeDict["full-path"], opfPath == nil {
            opfPath = path
        }
    }
}

private struct OPFManifestItem {
    let id: String
    let href: String
    let mediaType: String
    let properties: String
}

private struct OPFResult {
    var title = ""
    var author = ""
    var publisher = ""
    var descriptionText = ""
    var coverMetaID: String?
    var spineTOC: String?
    var manifest: [String:OPFManifestItem] = [:]
    var spine: [String] = []
}

private final class OPFXMLParser: NSObject, XMLParserDelegate {
    private var result = OPFResult()
    private var currentElement = ""
    private var buffer = ""

    static func parse(data: Data) -> OPFResult {
        let delegate = OPFXMLParser()
        let xml = XMLParser(data:data)
        xml.delegate = delegate
        xml.parse()
        return delegate.result
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let local = elementName.components(separatedBy:":").last?.lowercased() ?? elementName.lowercased()
        currentElement = local
        buffer = ""
        if local == "meta" {
            let name = (attributeDict["name"] ?? "").lowercased()
            let content = attributeDict["content"] ?? ""
            if name == "cover", !content.isEmpty {
                result.coverMetaID = content
            }
        } else if local == "item" {
            if let id = attributeDict["id"], let href = attributeDict["href"] {
                result.manifest[id] = OPFManifestItem(
                    id:id,
                    href:href,
                    mediaType:attributeDict["media-type"] ?? "",
                    properties:attributeDict["properties"] ?? ""
                )
            }
        } else if local == "spine" {
            if let toc = attributeDict["toc"], !toc.isEmpty {
                result.spineTOC = toc
            }
        } else if local == "itemref" {
            if let idref = attributeDict["idref"] {
                let linear = (attributeDict["linear"] ?? "yes").lowercased()
                if linear != "no" {
                    result.spine.append(idref)
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if currentElement == "title" || currentElement == "creator" || currentElement == "publisher" || currentElement == "description" {
            buffer += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.components(separatedBy:":").last?.lowercased() ?? elementName.lowercased()
        let trimmed = buffer.trimmingCharacters(in:.whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if local == "title", result.title.isEmpty { result.title = trimmed }
            else if local == "creator", result.author.isEmpty { result.author = trimmed }
            else if local == "publisher", result.publisher.isEmpty { result.publisher = trimmed }
            else if local == "description", result.descriptionText.isEmpty { result.descriptionText = trimmed }
        }
        currentElement = ""
        buffer = ""
    }
}

private struct NCXPoint {
    let title: String
    let src: String
    let depth: Int
}

private final class NCXXMLParser: NSObject, XMLParserDelegate {
    private var points: [NCXPoint] = []
    private var stack: [(title: String, src: String, depth: Int)] = []
    private var inNavLabel = false
    private var inText = false
    private var textBuffer = ""

    static func parse(data: Data) -> [NCXPoint] {
        let delegate = NCXXMLParser()
        let xml = XMLParser(data:data)
        xml.delegate = delegate
        xml.parse()
        return delegate.points
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let local = elementName.components(separatedBy:":").last?.lowercased() ?? elementName.lowercased()
        if local == "navpoint" {
            stack.append(("", "", stack.count))
        } else if local == "navlabel" {
            inNavLabel = true
        } else if local == "text", inNavLabel {
            inText = true
            textBuffer = ""
        } else if local == "content", !stack.isEmpty {
            if let src = attributeDict["src"], stack[stack.count - 1].src.isEmpty {
                stack[stack.count - 1].src = src
                let cur = stack[stack.count - 1]
                if !cur.title.isEmpty && !cur.src.isEmpty {
                    points.append(NCXPoint(title:cur.title,src:cur.src,depth:cur.depth))
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { textBuffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.components(separatedBy:":").last?.lowercased() ?? elementName.lowercased()
        if local == "text", inText {
            inText = false
            if !stack.isEmpty {
                stack[stack.count - 1].title = textBuffer.trimmingCharacters(in:.whitespacesAndNewlines)
            }
        } else if local == "navlabel" {
            inNavLabel = false
        } else if local == "navpoint", !stack.isEmpty {
            stack.removeLast()
        }
    }
}

final class EPUBSchemeHandler: NSObject, WKURLSchemeHandler {
    var bookRoot: URL?
    var prefs = EPUBPreferences()
    var systemDark = false
    var accentHex = "#d93b86"
    var bookTitle = ""
    var chapterTitle = ""

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let reqURL = urlSchemeTask.request.url, let root = bookRoot else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        var rel = reqURL.path
        if rel.hasPrefix("/") { rel.removeFirst() }
        rel = rel.removingPercentEncoding ?? rel
        let fileURL = root.appendingPathComponent(rel).standardizedFileURL
        let rootStd = root.standardizedFileURL.path
        guard fileURL.path.hasPrefix(rootStd + "/") || fileURL.path == rootStd,
              let rawData = try? Data(contentsOf:fileURL) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let ext = fileURL.pathExtension.lowercased()
        if ext == "xhtml" || ext == "html" || ext == "htm" {
            let html = String(data:rawData,encoding:.utf8) ?? String(decoding:rawData,as:UTF8.self)
            let injected = injectReaderAssets(into:html)
            let data = Data(injected.utf8)
            let response = URLResponse(url:reqURL,mimeType:"text/html",expectedContentLength:data.count,textEncodingName:"utf-8")
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
            return
        }
        let mime = Self.mimeType(for:ext)
        let response = URLResponse(url:reqURL,mimeType:mime,expectedContentLength:rawData.count,textEncodingName:mime.hasPrefix("text/") ? "utf-8" : nil)
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(rawData)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private static func jsEscape(_ raw: String) -> String {
        raw.replacingOccurrences(of:"\\",with:"\\\\")
            .replacingOccurrences(of:"\"",with:"\\\"")
            .replacingOccurrences(of:"\n",with:"\\n")
            .replacingOccurrences(of:"\r",with:"")
            .replacingOccurrences(of:"</",with:"<\\/")
    }

    func prefsJSON() -> String {
        let pal = prefs.theme.palette(systemDark:systemDark)
        let obj: [String:Any] = [
            "bg": pal.bg,
            "ink": pal.ink,
            "muted": pal.muted,
            "faint": pal.faint,
            "dark": pal.dark,
            "accent": accentHex,
            "font": prefs.font.cssStack,
            "fontSize": Int(prefs.fontSize),
            "lineHeight": prefs.lineHeight,
            "letterSpacing": prefs.letterSpacing,
            "paragraphSpacing": prefs.paragraphSpacing,
            "margin": prefs.margin.horizontalPx,
            "layout": prefs.layout.rawValue,
            "animation": prefs.animation.rawValue,
            "justify": prefs.justify,
            "indent": prefs.firstLineIndent,
            "bookTitle": bookTitle,
            "chapterTitle": chapterTitle
        ]
        guard let data = try? JSONSerialization.data(withJSONObject:obj),
              let str = String(data:data,encoding:.utf8) else { return "{}" }
        return str
    }

    private func injectReaderAssets(into html: String) -> String {
        let initialJSON = prefsJSON().replacingOccurrences(of:"</",with:"<\\/")
        let assets = """
        <style id="acdian-epub-style">
        :root {
          --ac-bg: #FAF9F6;
          --ac-ink: #242220;
          --ac-muted: #6E6A63;
          --ac-faint: rgba(0,0,0,0.08);
          --ac-accent: #d93b86;
          --ac-font: "Songti SC", "STSong", Georgia, serif;
          --ac-font-size: 18px;
          --ac-line-height: 1.88;
          --ac-letter-spacing: 0.02em;
          --ac-para-gap: 0.85em;
          --ac-margin-x: 68px;
          --ac-indent: 2em;
          --ac-align: justify;
        }
        html, body {
          background-color: var(--ac-bg) !important;
          color: var(--ac-ink) !important;
          margin: 0 !important;
          padding: 0 !important;
          -webkit-font-smoothing: antialiased;
          text-rendering: optimizeLegibility;
        }
        html.ac-mode-paged, html.ac-mode-paged body {
          width: 100vw !important;
          height: 100vh !important;
          overflow: hidden !important;
          position: relative !important;
        }
        html.ac-mode-scroll body {
          overflow-y: auto !important;
          overflow-x: hidden !important;
          max-width: calc(740px + var(--ac-margin-x) * 2) !important;
          margin: 0 auto !important;
          padding: 58px var(--ac-margin-x) 130px !important;
          box-sizing: border-box !important;
        }
        #ac-epub-viewport {
          position: fixed;
          inset: 0;
          overflow: hidden;
          background: var(--ac-bg);
          perspective: 2000px;
        }
        #ac-epub-stage {
          position: absolute;
          inset: 0;
          transform-origin: center center;
          will-change: transform, opacity;
        }
        #ac-epub-content {
          box-sizing: border-box;
          font-family: var(--ac-font) !important;
          font-size: var(--ac-font-size) !important;
          line-height: var(--ac-line-height) !important;
          letter-spacing: var(--ac-letter-spacing) !important;
          text-align: var(--ac-align) !important;
          color: var(--ac-ink) !important;
          word-break: break-word;
          overflow-wrap: break-word;
        }
        html.ac-mode-paged #ac-epub-content {
          height: 100vh;
          padding-top: 56px;
          padding-bottom: 64px;
          column-fill: auto;
          will-change: transform;
          transform: translate3d(0, 0, 0);
        }
        #ac-epub-content *, #ac-epub-content p, #ac-epub-content div, #ac-epub-content span,
        #ac-epub-content li, #ac-epub-content blockquote, #ac-epub-content td, #ac-epub-content th,
        #ac-epub-content h1, #ac-epub-content h2, #ac-epub-content h3, #ac-epub-content h4,
        #ac-epub-content h5, #ac-epub-content h6 {
          color: inherit !important;
          background-color: transparent !important;
          font-family: inherit !important;
        }
        #ac-epub-content p {
          margin: var(--ac-para-gap) 0 !important;
          font-size: var(--ac-font-size) !important;
          line-height: var(--ac-line-height) !important;
          letter-spacing: var(--ac-letter-spacing) !important;
          text-indent: var(--ac-indent) !important;
          text-align: var(--ac-align) !important;
          orphans: 2;
          widows: 2;
        }
        #ac-epub-content h1, #ac-epub-content h2, #ac-epub-content h3, #ac-epub-content h4 {
          font-weight: 600 !important;
          line-height: 1.38 !important;
          margin: 1.35em 0 0.65em !important;
          text-indent: 0 !important;
          text-align: left !important;
          break-after: avoid;
          page-break-after: avoid;
        }
        #ac-epub-content h1 { font-size: 1.55em !important; }
        #ac-epub-content h2 { font-size: 1.32em !important; }
        #ac-epub-content h3 { font-size: 1.15em !important; }
        #ac-epub-content a {
          color: var(--ac-accent) !important;
          text-decoration: none;
          border-bottom: 1px solid color-mix(in srgb, var(--ac-accent) 32%, transparent);
        }
        #ac-epub-content img, #ac-epub-content svg {
          max-width: 100% !important;
          max-height: calc(100vh - 150px) !important;
          height: auto !important;
          width: auto !important;
          object-fit: contain !important;
          display: block !important;
          margin: 18px auto !important;
          border-radius: 4px;
          break-inside: avoid;
        }
        #ac-epub-content blockquote {
          margin: 1.1em 0 !important;
          padding: 4px 0 4px 16px !important;
          border-left: 2.5px solid var(--ac-faint) !important;
          color: var(--ac-muted) !important;
          text-indent: 0 !important;
        }
        #ac-epub-content blockquote p { text-indent: 0 !important; }
        #ac-epub-content hr {
          border: none;
          border-top: 1px solid var(--ac-faint);
          margin: 1.8em 0;
        }
        #ac-epub-gutter {
          position: fixed;
          top: 0;
          bottom: 0;
          left: 50%;
          width: 48px;
          transform: translateX(-50%);
          pointer-events: none;
          z-index: 20;
          display: none;
          background: linear-gradient(90deg,
            rgba(0,0,0,0) 0%,
            rgba(0,0,0,0.025) 34%,
            rgba(0,0,0,0.07) 49%,
            rgba(255,255,255,0.06) 50%,
            rgba(0,0,0,0.045) 54%,
            rgba(0,0,0,0) 100%);
        }
        html.ac-dark #ac-epub-gutter {
          background: linear-gradient(90deg,
            rgba(0,0,0,0) 0%,
            rgba(0,0,0,0.16) 34%,
            rgba(0,0,0,0.36) 49%,
            rgba(255,255,255,0.04) 50%,
            rgba(0,0,0,0.24) 54%,
            rgba(0,0,0,0) 100%);
        }
        html.ac-mode-paged.ac-is-spread #ac-epub-gutter { display: block; }
        #ac-epub-header {
          position: fixed;
          top: 16px;
          left: 58px;
          right: 58px;
          display: flex;
          justify-content: space-between;
          align-items: center;
          font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
          font-size: 11px;
          letter-spacing: 0.02em;
          color: var(--ac-muted);
          opacity: 0.62;
          pointer-events: none;
          z-index: 25;
        }
        #ac-epub-header span {
          max-width: 44%;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        html.ac-mode-scroll #ac-epub-header { display: none; }
        #ac-epub-curl-veil {
          position: fixed;
          inset: 0;
          pointer-events: none;
          z-index: 40;
          opacity: 0;
        }
        @keyframes acCurlForward {
          0% { opacity: 0.0; transform: translateX(65%) skewX(-3deg); }
          25% { opacity: 0.9; }
          100% { opacity: 0.0; transform: translateX(-115%) skewX(-3deg); }
        }
        @keyframes acCurlBackward {
          0% { opacity: 0.0; transform: translateX(-65%) skewX(3deg); }
          25% { opacity: 0.9; }
          100% { opacity: 0.0; transform: translateX(115%) skewX(3deg); }
        }
        @keyframes acLeafForward {
          0% { transform: perspective(2000px) rotateY(4.5deg) translateX(28px) scale(0.992); opacity: 0.72; }
          100% { transform: perspective(2000px) rotateY(0deg) translateX(0) scale(1); opacity: 1; }
        }
        @keyframes acLeafBackward {
          0% { transform: perspective(2000px) rotateY(-4.5deg) translateX(-28px) scale(0.992); opacity: 0.72; }
          100% { transform: perspective(2000px) rotateY(0deg) translateX(0) scale(1); opacity: 1; }
        }
        .ac-curl-sweep-fwd {
          background: linear-gradient(90deg, rgba(0,0,0,0) 0%, rgba(0,0,0,0.09) 42%, rgba(255,255,255,0.22) 50%, rgba(0,0,0,0.06) 58%, rgba(0,0,0,0) 100%);
          animation: acCurlForward 340ms cubic-bezier(0.22, 1, 0.36, 1) forwards;
        }
        .ac-curl-sweep-bwd {
          background: linear-gradient(90deg, rgba(0,0,0,0) 0%, rgba(0,0,0,0.06) 42%, rgba(255,255,255,0.22) 50%, rgba(0,0,0,0.09) 58%, rgba(0,0,0,0) 100%);
          animation: acCurlBackward 340ms cubic-bezier(0.22, 1, 0.36, 1) forwards;
        }
        .ac-leaf-fwd { animation: acLeafForward 320ms cubic-bezier(0.22, 1, 0.36, 1); }
        .ac-leaf-bwd { animation: acLeafBackward 320ms cubic-bezier(0.22, 1, 0.36, 1); }
        ::selection {
          background: color-mix(in srgb, var(--ac-accent) 24%, transparent);
        }
        </style>
        <script id="acdian-epub-bridge">
        (function(){
          var state = {
            prefs: \(initialJSON),
            pageIndex: 0,
            pageCount: 1,
            pageStride: 1,
            isSpread: false,
            animating: false,
            wheelLockUntil: 0,
            wheelAccum: 0,
            ready: false
          };
          var post = function(msg){
            window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.acdianEpub && window.webkit.messageHandlers.acdianEpub.postMessage(msg);
          };
          var els = { viewport: null, stage: null, content: null, gutter: null, header: null, veil: null };

          function ensureShell() {
            if (els.content) return;
            var body = document.body;
            if (!body) return;
            var content = document.createElement('div');
            content.id = 'ac-epub-content';
            while (body.firstChild) content.appendChild(body.firstChild);

            var stage = document.createElement('div');
            stage.id = 'ac-epub-stage';
            stage.appendChild(content);

            var viewport = document.createElement('div');
            viewport.id = 'ac-epub-viewport';
            viewport.appendChild(stage);

            var gutter = document.createElement('div');
            gutter.id = 'ac-epub-gutter';
            var header = document.createElement('div');
            header.id = 'ac-epub-header';
            header.innerHTML = '<span id="ac-h-book"></span><span id="ac-h-ch"></span>';
            var veil = document.createElement('div');
            veil.id = 'ac-epub-curl-veil';

            body.appendChild(viewport);
            body.appendChild(gutter);
            body.appendChild(header);
            body.appendChild(veil);
            els = { viewport: viewport, stage: stage, content: content, gutter: gutter, header: header, veil: veil };
          }

          function applyCSSVars() {
            var p = state.prefs;
            var r = document.documentElement.style;
            r.setProperty('--ac-bg', p.bg || '#FAF9F6');
            r.setProperty('--ac-ink', p.ink || '#242220');
            r.setProperty('--ac-muted', p.muted || '#6E6A63');
            r.setProperty('--ac-faint', p.faint || 'rgba(0,0,0,0.08)');
            r.setProperty('--ac-accent', p.accent || '#d93b86');
            r.setProperty('--ac-font', p.font || '"Songti SC", Georgia, serif');
            r.setProperty('--ac-font-size', (p.fontSize || 18) + 'px');
            r.setProperty('--ac-line-height', String(p.lineHeight || 1.88));
            r.setProperty('--ac-letter-spacing', (p.letterSpacing || 0) + 'em');
            r.setProperty('--ac-para-gap', (p.paragraphSpacing || 0.85) + 'em');
            r.setProperty('--ac-margin-x', (p.margin || 68) + 'px');
            r.setProperty('--ac-indent', p.indent ? '2em' : '0');
            r.setProperty('--ac-align', p.justify ? 'justify' : 'left');
            document.documentElement.classList.toggle('ac-dark', !!p.dark);
            if (els.header) {
              var b = document.getElementById('ac-h-book');
              var c = document.getElementById('ac-h-ch');
              if (b) b.textContent = p.bookTitle || '';
              if (c) c.textContent = p.chapterTitle || '';
            }
          }

          function layoutContent(keepFraction) {
            ensureShell();
            if (!els.content) return;
            var p = state.prefs;
            var paged = p.layout !== 'scroll';
            var vw = Math.max(320, window.innerWidth);
            var spread = paged && p.layout === 'spread' && vw >= 820;
            state.isSpread = spread;
            document.documentElement.classList.toggle('ac-mode-paged', paged);
            document.documentElement.classList.toggle('ac-mode-scroll', !paged);
            document.documentElement.classList.toggle('ac-is-spread', spread);

            if (!paged) {
              els.viewport.style.position = 'static';
              els.viewport.style.overflow = 'visible';
              els.stage.style.position = 'static';
              els.content.style.columnWidth = '';
              els.content.style.columnCount = '';
              els.content.style.columnGap = '';
              els.content.style.paddingLeft = '';
              els.content.style.paddingRight = '';
              els.content.style.width = '';
              els.content.style.height = '';
              els.content.style.transform = '';
              els.content.style.transition = '';
              state.pageIndex = 0;
              state.pageCount = 1;
              if (typeof keepFraction === 'number' && keepFraction > 0) {
                var maxY = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
                window.scrollTo(0, Math.round(maxY * keepFraction));
              }
              reportMetrics();
              return;
            }

            els.viewport.style.position = 'fixed';
            els.viewport.style.overflow = 'hidden';
            els.stage.style.position = 'absolute';
            var padX = spread ? Math.min(p.margin || 68, Math.floor(vw * 0.08)) : Math.min(Math.max(p.margin || 68, (vw - 740) / 2), Math.floor(vw * 0.28));
            padX = Math.max(28, Math.round(padX));
            var gap = spread ? Math.max(56, Math.round(padX * 1.15)) : padX * 2;
            var colW = spread ? Math.floor((vw - padX * 2 - gap) / 2) : Math.max(220, vw - padX * 2);
            els.content.style.paddingLeft = padX + 'px';
            els.content.style.paddingRight = padX + 'px';
            els.content.style.width = vw + 'px';
            els.content.style.height = window.innerHeight + 'px';
            els.content.style.columnWidth = colW + 'px';
            els.content.style.columnGap = gap + 'px';
            els.content.style.transition = 'none';
            els.content.style.transform = 'translate3d(0, 0, 0)';

            var stride = spread ? (colW * 2 + gap * 2) : (colW + gap);
            state.pageStride = Math.max(1, stride);
            var totalW = els.content.scrollWidth;
            var count = Math.max(1, Math.ceil((totalW - padX + 4) / state.pageStride));
            state.pageCount = count;
            if (typeof keepFraction === 'number') {
              state.pageIndex = Math.max(0, Math.min(count - 1, Math.round(keepFraction * Math.max(0, count - 1))));
            } else {
              state.pageIndex = Math.max(0, Math.min(count - 1, state.pageIndex));
            }
            applyPageOffset(false, 0);
            reportMetrics();
          }

          function applyPageOffset(animated, dir) {
            if (state.prefs.layout === 'scroll' || !els.content) return;
            var anim = animated ? state.prefs.animation : 'none';
            var x = -state.pageIndex * state.pageStride;
            if (anim === 'slide') {
              els.content.style.transition = 'transform 320ms cubic-bezier(0.22, 1, 0.36, 1)';
              els.content.style.transform = 'translate3d(' + x + 'px, 0, 0)';
            } else if (anim === 'curl') {
              els.content.style.transition = 'none';
              els.content.style.transform = 'translate3d(' + x + 'px, 0, 0)';
              els.stage.classList.remove('ac-leaf-fwd', 'ac-leaf-bwd');
              els.veil.classList.remove('ac-curl-sweep-fwd', 'ac-curl-sweep-bwd');
              void els.stage.offsetWidth;
              els.stage.classList.add(dir >= 0 ? 'ac-leaf-fwd' : 'ac-leaf-bwd');
              els.veil.classList.add(dir >= 0 ? 'ac-curl-sweep-fwd' : 'ac-curl-sweep-bwd');
            } else {
              els.content.style.transition = 'none';
              els.content.style.transform = 'translate3d(' + x + 'px, 0, 0)';
            }
          }

          function currentFraction() {
            if (state.prefs.layout === 'scroll') {
              var maxY = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
              return Math.min(1, Math.max(0, window.scrollY / maxY));
            }
            if (state.pageCount <= 1) return 0;
            return Math.min(1, Math.max(0, state.pageIndex / (state.pageCount - 1)));
          }

          function reportMetrics() {
            post({
              type: 'metrics',
              pageIndex: state.pageIndex,
              pageCount: state.pageCount,
              fraction: currentFraction()
            });
          }

          function turnPage(delta) {
            if (state.prefs.layout === 'scroll') {
              var step = Math.round(window.innerHeight * 0.85) * (delta > 0 ? 1 : -1);
              window.scrollBy({ top: step, behavior: 'smooth' });
              return;
            }
            var target = state.pageIndex + (delta > 0 ? 1 : -1);
            if (target >= state.pageCount) {
              post({ type: 'chapterEdge', delta: 1 });
              return;
            }
            if (target < 0) {
              post({ type: 'chapterEdge', delta: -1 });
              return;
            }
            state.pageIndex = target;
            applyPageOffset(true, delta);
            reportMetrics();
          }

          window.acdianEpubTurn = function(delta) { turnPage(delta); };

          window.acdianEpubApplyPrefs = function(nextPrefs) {
            var frac = currentFraction();
            state.prefs = Object.assign({}, state.prefs, nextPrefs || {});
            applyCSSVars();
            layoutContent(frac);
          };

          window.acdianEpubGoTo = function(fraction, fragment, entryDirection) {
            ensureShell();
            layoutContent(typeof fraction === 'number' ? fraction : 0);
            if (fragment) {
              var el = document.getElementById(fragment) || document.querySelector('[name="' + fragment + '"]');
              if (el) {
                if (state.prefs.layout === 'scroll') {
                  el.scrollIntoView({ behavior: 'auto', block: 'start' });
                } else {
                  var rect = el.getBoundingClientRect();
                  var absLeft = rect.left + state.pageIndex * state.pageStride;
                  var page = Math.max(0, Math.min(state.pageCount - 1, Math.floor(absLeft / state.pageStride)));
                  state.pageIndex = page;
                  applyPageOffset(false, 0);
                }
              }
            }
            if (entryDirection && state.prefs.layout !== 'scroll' && state.prefs.animation !== 'none') {
              applyPageOffset(true, entryDirection);
            }
            reportMetrics();
          };

          function init() {
            ensureShell();
            applyCSSVars();
            layoutContent(0);
            state.ready = true;
            var imgs = els.content ? els.content.querySelectorAll('img') : [];
            for (var i = 0; i < imgs.length; i++) {
              if (!imgs[i].complete) {
                imgs[i].addEventListener('load', function(){ layoutContent(currentFraction()); }, { once: true });
              }
            }
            post({ type: 'ready' });
          }

          if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
          else init();

          var resizeTimer = null;
          window.addEventListener('resize', function(){
            if (resizeTimer) clearTimeout(resizeTimer);
            resizeTimer = setTimeout(function(){ layoutContent(currentFraction()); }, 80);
          });

          var scrollTimer = null;
          window.addEventListener('scroll', function(){
            if (state.prefs.layout !== 'scroll') return;
            if (scrollTimer) clearTimeout(scrollTimer);
            scrollTimer = setTimeout(reportMetrics, 160);
          }, { passive: true });

          window.addEventListener('wheel', function(e){
            if (state.prefs.layout === 'scroll') return;
            e.preventDefault();
            var now = performance.now();
            if (now < state.wheelLockUntil) return;
            var primary = Math.abs(e.deltaX) >= Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
            state.wheelAccum += primary;
            if (Math.abs(state.wheelAccum) >= 34) {
              var dir = state.wheelAccum > 0 ? 1 : -1;
              state.wheelAccum = 0;
              state.wheelLockUntil = now + 320;
              turnPage(dir);
            }
          }, { passive: false });

          document.addEventListener('click', function(e){
            var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
            if (a) {
              var href = a.getAttribute('href');
              if (!href) return;
              if (/^https?:\\/\\//i.test(href) || /^mailto:/i.test(href)) {
                e.preventDefault();
                post({ type: 'external', href: href });
                return;
              }
              if (href.startsWith('#')) {
                e.preventDefault();
                window.acdianEpubGoTo(0, href.slice(1), 0);
                return;
              }
              e.preventDefault();
              post({ type: 'navigate', href: href });
              return;
            }
            if (state.prefs.layout === 'scroll') return;
            var sel = window.getSelection && window.getSelection();
            if (sel && !sel.isCollapsed) return;
            var ratio = e.clientX / Math.max(1, window.innerWidth);
            if (ratio <= 0.18) turnPage(-1);
            else if (ratio >= 0.82) turnPage(1);
          }, true);

          document.addEventListener('keydown', function(e){
            if (e.metaKey || e.ctrlKey || e.altKey) return;
            var sel = window.getSelection && window.getSelection();
            if (sel && !sel.isCollapsed) return;
            if (e.key === 'ArrowRight' || e.key === 'PageDown' || (e.key === ' ' && !e.shiftKey)) {
              if (state.prefs.layout !== 'scroll' || e.key === 'ArrowRight') { e.preventDefault(); turnPage(1); }
            } else if (e.key === 'ArrowLeft' || e.key === 'PageUp' || (e.key === ' ' && e.shiftKey)) {
              if (state.prefs.layout !== 'scroll' || e.key === 'ArrowLeft') { e.preventDefault(); turnPage(-1); }
            }
          });

          document.addEventListener('contextmenu', function(e){ e.preventDefault(); });
        })();
        </script>
        """
        if let range = html.range(of:"</head>",options:.caseInsensitive) {
            var copy = html
            copy.insert(contentsOf:assets,at:range.lowerBound)
            return copy
        }
        return assets + html
    }

    private static func mimeType(for ext: String) -> String {
        switch ext {
        case "css": return "text/css"
        case "js": return "application/javascript"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        default: return "application/octet-stream"
        }
    }
}

struct EPUBWebView: NSViewRepresentable {
    let book: EPUBBook
    let chapterIndex: Int
    let pendingTarget: (fraction: Double, fragment: String?, direction: Int)?
    let turnSignal: (id: Int, delta: Int)
    let prefs: EPUBPreferences
    let systemDark: Bool
    let accentHex: String
    let onMetrics: (Int, Int, Double) -> Void
    let onNavigateHref: (String) -> Void
    let onChapterEdge: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent:self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let handler = EPUBSchemeHandler()
        handler.bookRoot = book.extractedRoot
        handler.prefs = prefs
        handler.systemDark = systemDark
        handler.accentHex = accentHex
        handler.bookTitle = book.title
        handler.chapterTitle = chapterTitle(for:chapterIndex)
        context.coordinator.schemeHandler = handler
        config.setURLSchemeHandler(handler,forURLScheme:"acdian-epub")
        config.userContentController.add(context.coordinator,name:"acdianEpub")
        let web = WKWebView(frame:.zero,configuration:config)
        web.setValue(false,forKey:"drawsBackground")
        web.navigationDelegate = context.coordinator
        context.coordinator.webView = web
        context.coordinator.loadIfNeeded(book:book,chapterIndex:chapterIndex,target:pendingTarget)
        return web
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
        c.schemeHandler?.bookRoot = book.extractedRoot
        c.schemeHandler?.prefs = prefs
        c.schemeHandler?.systemDark = systemDark
        c.schemeHandler?.accentHex = accentHex
        c.schemeHandler?.bookTitle = book.title
        c.schemeHandler?.chapterTitle = chapterTitle(for:chapterIndex)
        let loaded = c.loadIfNeeded(book:book,chapterIndex:chapterIndex,target:pendingTarget)
        if !loaded {
            if c.lastPrefs != prefs || c.lastSystemDark != systemDark || c.lastAccent != accentHex {
                c.lastPrefs = prefs
                c.lastSystemDark = systemDark
                c.lastAccent = accentHex
                if let json = c.schemeHandler?.prefsJSON() {
                    webView.evaluateJavaScript("window.acdianEpubApplyPrefs && window.acdianEpubApplyPrefs(\(json))")
                }
            }
            if c.lastTurnID != turnSignal.id {
                c.lastTurnID = turnSignal.id
                if turnSignal.delta != 0 {
                    webView.evaluateJavaScript("window.acdianEpubTurn && window.acdianEpubTurn(\(turnSignal.delta))")
                }
            }
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName:"acdianEpub")
        webView.navigationDelegate = nil
    }

    private func chapterTitle(for idx: Int) -> String {
        (idx >= 0 && idx < book.chapters.count) ? book.chapters[idx].title : ""
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: EPUBWebView
        weak var webView: WKWebView?
        var schemeHandler: EPUBSchemeHandler?
        var loadedBookRoot: URL?
        var loadedChapterIndex: Int = -1
        var pendingAfterReady: (fraction: Double, fragment: String?, direction: Int)?
        var lastPrefs: EPUBPreferences
        var lastSystemDark: Bool
        var lastAccent: String
        var lastTurnID: Int

        init(parent: EPUBWebView) {
            self.parent = parent
            self.lastPrefs = parent.prefs
            self.lastSystemDark = parent.systemDark
            self.lastAccent = parent.accentHex
            self.lastTurnID = parent.turnSignal.id
        }

        @discardableResult
        func loadIfNeeded(book: EPUBBook, chapterIndex: Int, target: (fraction: Double, fragment: String?, direction: Int)?) -> Bool {
            guard chapterIndex >= 0, chapterIndex < book.chapters.count else { return false }
            if loadedBookRoot == book.extractedRoot && loadedChapterIndex == chapterIndex {
                if let frag = target?.fragment, !frag.isEmpty {
                    let escaped = frag.replacingOccurrences(of:"'",with:"\\'")
                    webView?.evaluateJavaScript("window.acdianEpubGoTo && window.acdianEpubGoTo(0, '\(escaped)', 0)")
                }
                return false
            }
            loadedBookRoot = book.extractedRoot
            loadedChapterIndex = chapterIndex
            pendingAfterReady = target
            lastPrefs = parent.prefs
            lastSystemDark = parent.systemDark
            lastAccent = parent.accentHex
            lastTurnID = parent.turnSignal.id
            let rel = book.chapters[chapterIndex].relativePath
            let encoded = rel.split(separator:"/").map { String($0).addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? String($0) }.joined(separator:"/")
            if let url = URL(string:"acdian-epub://book/\(encoded)") {
                webView?.load(URLRequest(url:url))
            }
            return true
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String:Any], let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                if let target = pendingAfterReady {
                    pendingAfterReady = nil
                    let fragJS = target.fragment.map { "'\($0.replacingOccurrences(of:"'",with:"\\'"))'" } ?? "null"
                    webView?.evaluateJavaScript("window.acdianEpubGoTo && window.acdianEpubGoTo(\(target.fraction), \(fragJS), \(target.direction))")
                }
            case "metrics":
                let pIdx = body["pageIndex"] as? Int ?? 0
                let pCnt = max(1,body["pageCount"] as? Int ?? 1)
                let frac = body["fraction"] as? Double ?? 0
                parent.onMetrics(pIdx,pCnt,frac)
            case "navigate":
                if let href = body["href"] as? String {
                    parent.onNavigateHref(href)
                }
            case "external":
                if let href = body["href"] as? String, let url = URL(string:href) {
                    NSWorkspace.shared.open(url)
                }
            case "chapterEdge":
                if let delta = body["delta"] as? Int {
                    parent.onChapterEdge(delta)
                }
            default:
                break
            }
        }
    }
}

struct EPUBPane: View {
    let url: URL
    let relativePath: String
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var book: EPUBBook?
    @State private var loadError: String?
    @State private var chapterIndex = 0
    @State private var pageIndex = 0
    @State private var pageCount = 1
    @State private var scrollFraction: Double = 0
    @State private var pendingTarget: (fraction: Double, fragment: String?, direction: Int)? = nil
    @State private var turnSignal: (id: Int, delta: Int) = (0, 0)
    @State private var showTOC = false
    @State private var showAppearance = false
    @State private var tocFilter = ""
    @State private var prefs = EPUBPreferences.load()

    private var accentHex: String {
        let ns = NSColor(model.accentColor).usingColorSpace(.sRGB) ?? NSColor(red:0.85,green:0.23,blue:0.53,alpha:1)
        return String(format:"#%02x%02x%02x",Int(ns.redComponent * 255),Int(ns.greenComponent * 255),Int(ns.blueComponent * 255))
    }

    private var readerBackground: Color {
        switch prefs.theme {
        case .auto: return Color.canvas
        case .white: return .white
        case .paper: return Color(red:0.965,green:0.941,blue:0.886)
        case .night: return Color(red:0.078,green:0.078,blue:0.075)
        }
    }

    var body: some View {
        ZStack {
            if let book {
                HStack(spacing:0) {
                    if showTOC {
                        tocSidebar(book:book)
                            .frame(width:284)
                            .transition(.move(edge:.leading).combined(with:.opacity))
                        Rectangle().fill(Color.faint).frame(width:1)
                    }
                    ZStack {
                        EPUBWebView(
                            book:book,
                            chapterIndex:chapterIndex,
                            pendingTarget:pendingTarget,
                            turnSignal:turnSignal,
                            prefs:prefs,
                            systemDark:scheme == .dark,
                            accentHex:accentHex,
                            onMetrics:{ pIdx, pCnt, frac in
                                pageIndex = pIdx
                                pageCount = pCnt
                                scrollFraction = frac
                                persistProgress(book:book,chapter:chapterIndex,fraction:frac)
                            },
                            onNavigateHref:{ href in
                                navigateHref(href,in:book)
                            },
                            onChapterEdge:{ delta in
                                stepChapter(delta:delta,in:book)
                            }
                        )
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                    .overlay(alignment:.topLeading) {
                        if !model.focusMode {
                            Button {
                                withAnimation(.easeOut(duration:0.18)) { showTOC.toggle() }
                            } label: {
                                Image(systemName:showTOC ? "sidebar.left" : "list.bullet")
                                    .font(.system(size:12.5,weight:.medium))
                                    .foregroundStyle(showTOC ? model.accentColor : Color.secondary)
                                    .frame(width:30,height:30)
                                    .background(.ultraThinMaterial,in:Circle())
                                    .overlay(Circle().strokeBorder(Color.faint,lineWidth:1))
                                    .shadow(color:.black.opacity(0.06),radius:6,y:2)
                            }
                            .buttonStyle(.plain)
                            .help(model.localized("目录"))
                            .padding(.top,14)
                            .padding(.leading,16)
                            .opacity(model.chromeOpacity)
                        }
                    }
                    .overlay(alignment:.topTrailing) {
                        if !model.focusMode {
                            Button { showAppearance.toggle() } label: {
                                Text("Aa")
                                    .font(.editorial(13,weight:.semibold))
                                    .foregroundStyle(showAppearance ? model.accentColor : Color.secondary)
                                    .frame(width:32,height:30)
                                    .background(.ultraThinMaterial,in:Capsule())
                                    .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))
                                    .shadow(color:.black.opacity(0.06),radius:6,y:2)
                            }
                            .buttonStyle(.plain)
                            .help(model.localized("字体与排版"))
                            .popover(isPresented:$showAppearance,arrowEdge:.bottom) {
                                appearancePopover
                            }
                            .padding(.top,14)
                            .padding(.trailing,18)
                            .opacity(model.chromeOpacity)
                        }
                    }
                    .overlay(alignment:.bottom) {
                        if !model.focusMode {
                            controlsBar(book:book)
                                .padding(.bottom,14)
                                .opacity(model.chromeOpacity)
                        }
                    }
                }
            } else if let loadError {
                VStack(spacing:14) {
                    Image(systemName:"book.closed").font(.system(size:42,weight:.ultraLight)).foregroundStyle(model.accentColor)
                    Text(loadError).font(.system(size:13)).foregroundStyle(.secondary)
                    Button(model.localized("在系统默认应用中打开")) { NSWorkspace.shared.open(url) }.buttonStyle(.bordered)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                VStack(spacing:12) {
                    ProgressView().controlSize(.small)
                    Text(model.localized("正在打开电子书…")).font(.editorial(13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .background(readerBackground)
        .onChange(of:prefs) { _, updated in updated.save() }
        .task(id:url) {
            loadError = nil
            do {
                let loaded = try await Task.detached(priority:.userInitiated) { try EPUBParser.openBook(at:url) }.value
                let saved = BookStore.progress(for:relativePath)
                let startChapter = saved.map { max(0,min(loaded.chapters.count - 1,$0.chapterIndex)) } ?? 0
                let startScroll = saved?.scrollFraction ?? 0
                chapterIndex = startChapter
                scrollFraction = startScroll
                pendingTarget = (startScroll,nil,0)
                book = loaded
                persistProgress(book:loaded,chapter:startChapter,fraction:startScroll)
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    private var appearancePopover: some View {
        let accent = model.accentColor
        return VStack(alignment:.leading,spacing:14) {
            HStack(spacing:8) {
                Text(model.localized("渲染模式")).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary)
                Spacer()
                HStack(spacing:4) {
                    ForEach(EPUBLayoutMode.allCases) { mode in
                        let on = prefs.layout == mode
                        Button { prefs.layout = mode } label: {
                            HStack(spacing:4) {
                                Image(systemName:mode.icon).font(.system(size:10.5))
                                Text(model.localized(mode.label)).font(.system(size:11.5,weight:on ? .semibold : .regular))
                            }
                            .foregroundStyle(on ? accent : Color.primary)
                            .padding(.horizontal,9).padding(.vertical,5)
                            .background(on ? accent.opacity(0.12) : Color.wash,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if prefs.layout != .scroll {
                HStack(spacing:8) {
                    Text(model.localized("翻页动画")).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing:4) {
                        ForEach(EPUBPageAnimation.allCases) { anim in
                            let on = prefs.animation == anim
                            Button { prefs.animation = anim } label: {
                                Text(model.localized(anim.label))
                                    .font(.system(size:11.5,weight:on ? .semibold : .regular))
                                    .foregroundStyle(on ? accent : Color.primary)
                                    .padding(.horizontal,10).padding(.vertical,5)
                                    .background(on ? accent.opacity(0.12) : Color.wash,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Divider()

            VStack(alignment:.leading,spacing:7) {
                Text(model.localized("纸张主题")).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary)
                HStack(spacing:8) {
                    ForEach(EPUBThemeMode.allCases) { mode in
                        let on = prefs.theme == mode
                        Button { prefs.theme = mode } label: {
                            VStack(spacing:4) {
                                Circle()
                                    .fill(mode.swatchColor)
                                    .frame(width:26,height:26)
                                    .overlay(Circle().strokeBorder(on ? accent : Color.faint,lineWidth:on ? 2 : 1))
                                Text(model.localized(mode.label))
                                    .font(.system(size:10.5,weight:on ? .semibold : .regular))
                                    .foregroundStyle(on ? accent : .secondary)
                            }
                            .frame(maxWidth:.infinity)
                            .padding(.vertical,4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment:.leading,spacing:7) {
                Text(model.localized("字体")).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary)
                HStack(spacing:5) {
                    ForEach(EPUBFontFamily.allCases) { fam in
                        let on = prefs.font == fam
                        Button { prefs.font = fam } label: {
                            Text(model.localized(fam.label))
                                .font(.system(size:12,weight:on ? .semibold : .regular))
                                .foregroundStyle(on ? accent : Color.primary)
                                .frame(maxWidth:.infinity)
                                .padding(.vertical,6)
                                .background(on ? accent.opacity(0.12) : Color.wash,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing:10) {
                Text(model.localized("字号")).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary).frame(width:44,alignment:.leading)
                Button { prefs.fontSize = max(13,prefs.fontSize - 1) } label: {
                    Text("A-").font(.system(size:12,weight:.medium)).frame(width:34,height:26).background(Color.wash,in:RoundedRectangle(cornerRadius:6,style:.continuous))
                }.buttonStyle(.plain)
                Text("\(Int(prefs.fontSize))").font(.system(size:12).monospacedDigit()).frame(minWidth:28)
                Button { prefs.fontSize = min(28,prefs.fontSize + 1) } label: {
                    Text("A+").font(.system(size:12,weight:.medium)).frame(width:34,height:26).background(Color.wash,in:RoundedRectangle(cornerRadius:6,style:.continuous))
                }.buttonStyle(.plain)
                Spacer()
            }

            VStack(spacing:8) {
                sliderRow(title:"行距",value:$prefs.lineHeight,range:1.45...2.35,step:0.05,display:String(format:"%.2f",prefs.lineHeight))
                sliderRow(title:"字距",value:$prefs.letterSpacing,range:0.0...0.12,step:0.01,display:String(format:"%.2f",prefs.letterSpacing))
                sliderRow(title:"段距",value:$prefs.paragraphSpacing,range:0.35...1.6,step:0.05,display:String(format:"%.2f",prefs.paragraphSpacing))
            }

            HStack(spacing:8) {
                Text(model.localized("页边距")).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary)
                Spacer()
                HStack(spacing:4) {
                    ForEach(EPUBMarginSize.allCases) { m in
                        let on = prefs.margin == m
                        Button { prefs.margin = m } label: {
                            Text(model.localized(m.label))
                                .font(.system(size:11.5,weight:on ? .semibold : .regular))
                                .foregroundStyle(on ? accent : Color.primary)
                                .padding(.horizontal,11).padding(.vertical,5)
                                .background(on ? accent.opacity(0.12) : Color.wash,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing:12) {
                Toggle(isOn:$prefs.firstLineIndent) { Text(model.localized("首行缩进")).font(.system(size:11.5)) }.toggleStyle(.checkbox)
                Toggle(isOn:$prefs.justify) { Text(model.localized("两端对齐")).font(.system(size:11.5)) }.toggleStyle(.checkbox)
                Spacer()
            }
        }
        .padding(16)
        .frame(width:308)
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, display: String) -> some View {
        HStack(spacing:8) {
            Text(model.localized(title)).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary).frame(width:36,alignment:.leading)
            Slider(value:value,in:range,step:step).controlSize(.small)
            Text(display).font(.system(size:11).monospacedDigit()).foregroundStyle(.secondary).frame(width:32,alignment:.trailing)
        }
    }

    private func tocSidebar(book: EPUBBook) -> some View {
        let needle = tocFilter.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        let filtered = needle.isEmpty ? book.toc : book.toc.filter { $0.title.lowercased().contains(needle) }
        return VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:4) {
                Text(book.title)
                    .font(.editorial(15,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                if !book.author.isEmpty {
                    Text(book.author)
                        .font(.system(size:11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing:6) {
                    Image(systemName:"magnifyingglass").font(.system(size:10.5)).foregroundStyle(.tertiary)
                    TextField(model.localized("筛选目录…"),text:$tocFilter)
                        .textFieldStyle(.plain)
                        .font(.system(size:12))
                    if !tocFilter.isEmpty {
                        Button { tocFilter = "" } label: { Image(systemName:"xmark.circle.fill").font(.system(size:11)).foregroundStyle(.tertiary) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal,8).padding(.vertical,5)
                .background(Color.wash,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                .padding(.top,6)
            }
            .padding(.horizontal,16)
            .padding(.top,16)
            .padding(.bottom,12)

            Rectangle().fill(Color.faint).frame(height:1)

            BookScrollView(accent:model.accentColor,inset:10,trailing:4) {
                LazyVStack(alignment:.leading,spacing:2) {
                    ForEach(filtered) { item in
                        let isCurrent = item.chapterIndex == chapterIndex
                        Button {
                            pendingTarget = (0,item.fragment,0)
                            chapterIndex = item.chapterIndex
                            scrollFraction = 0
                            persistProgress(book:book,chapter:item.chapterIndex,fraction:0)
                        } label: {
                            Text(item.title)
                                .font(item.depth == 0 ? .editorial(12.5,weight:isCurrent ? .semibold : .medium) : .editorial(12,weight:isCurrent ? .semibold : .regular))
                                .foregroundStyle(isCurrent ? model.accentColor : Color.ink.opacity(item.depth == 0 ? 0.88 : 0.72))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth:.infinity,alignment:.leading)
                                .padding(.leading,CGFloat(min(3,item.depth)) * 14 + 10)
                                .padding(.trailing,10)
                                .padding(.vertical,6)
                                .background(isCurrent ? model.accentColor.opacity(0.09) : Color.clear,in:RoundedRectangle(cornerRadius:6,style:.continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal,8)
                .padding(.vertical,10)
            }
        }
        .background(PaperSurface())
    }

    private func controlsBar(book: EPUBBook) -> some View {
        let totalChapters = max(1,book.chapters.count)
        let overall = Int((BookReadingProgress(chapterIndex:chapterIndex,scrollFraction:scrollFraction,chapterCount:totalChapters,lastReadAt:Date()).overallFraction * 100).rounded())
        let currentTitle = (chapterIndex >= 0 && chapterIndex < book.chapters.count) ? book.chapters[chapterIndex].title : ""
        return HStack(spacing:10) {
            Button { triggerTurn(-1,in:book) } label: { Image(systemName:"chevron.left") }
                .disabled(chapterIndex <= 0 && (prefs.layout == .scroll || pageIndex <= 0))
                .help(prefs.layout == .scroll ? model.localized("上一章") : model.localized("上一页"))
            HStack(spacing:7) {
                if !currentTitle.isEmpty {
                    Text(currentTitle)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth:180)
                }
                if prefs.layout != .scroll {
                    Text("\(pageIndex + 1)/\(max(1,pageCount))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Text("·")
                    .foregroundStyle(.tertiary)
                Text("\(overall)%")
                    .monospacedDigit()
                    .foregroundStyle(model.accentColor.opacity(0.9))
            }
            .font(.system(size:11.5))
            Button { triggerTurn(1,in:book) } label: { Image(systemName:"chevron.right") }
                .disabled(chapterIndex >= book.chapters.count - 1 && (prefs.layout == .scroll || pageIndex >= pageCount - 1))
                .help(prefs.layout == .scroll ? model.localized("下一章") : model.localized("下一页"))
            if totalChapters > 1 {
                Divider().frame(height:13)
                Slider(
                    value:Binding(
                        get:{ Double(chapterIndex) },
                        set:{ next in
                            let target = max(0,min(totalChapters - 1,Int(next.rounded())))
                            if target != chapterIndex {
                                pendingTarget = (0,nil,0)
                                chapterIndex = target
                                scrollFraction = 0
                                persistProgress(book:book,chapter:target,fraction:0)
                            }
                        }
                    ),
                    in:0...Double(totalChapters - 1)
                )
                .controlSize(.mini)
                .frame(width:88)
            }
        }
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
        .padding(.horizontal,14)
        .padding(.vertical,7)
        .background(.ultraThinMaterial,in:Capsule())
        .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))
        .shadow(color:.black.opacity(0.08),radius:8,y:2)
    }

    private func triggerTurn(_ delta: Int, in book: EPUBBook) {
        if prefs.layout == .scroll {
            stepChapter(delta:delta,in:book)
        } else {
            turnSignal = (turnSignal.id + 1, delta)
        }
    }

    private func stepChapter(delta: Int, in book: EPUBBook) {
        let target = chapterIndex + (delta > 0 ? 1 : -1)
        guard target >= 0, target < book.chapters.count else { return }
        let startFrac: Double = (delta < 0 && prefs.layout != .scroll) ? 1.0 : 0.0
        pendingTarget = (startFrac,nil,delta)
        chapterIndex = target
        scrollFraction = startFrac
        persistProgress(book:book,chapter:target,fraction:startFrac)
    }

    private func navigateHref(_ href: String, in book: EPUBBook) {
        let (filePart, frag) = EPUBParser.splitFragment(href)
        let currentRel = (chapterIndex >= 0 && chapterIndex < book.chapters.count) ? book.chapters[chapterIndex].relativePath : ""
        let currentDir = (currentRel as NSString).deletingLastPathComponent
        let decoded = filePart.removingPercentEncoding ?? filePart
        let resolved = EPUBParser.normalizePath(EPUBParser.joinPath(currentDir,decoded)).lowercased()
        if let idx = book.chapters.firstIndex(where: { $0.relativePath.lowercased() == resolved }) {
            pendingTarget = (0,frag,0)
            chapterIndex = idx
            scrollFraction = 0
            persistProgress(book:book,chapter:idx,fraction:0)
        }
    }

    private func persistProgress(book: EPUBBook, chapter: Int, fraction: Double) {
        BookStore.saveProgress(
            BookReadingProgress(chapterIndex:chapter,scrollFraction:fraction,chapterCount:book.chapters.count,lastReadAt:Date()),
            for:relativePath
        )
    }
}
