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
    var isDark = false
    var fontSize: Double = 17
    var accentHex = "#d93b86"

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

    private func injectReaderAssets(into html: String) -> String {
        let darkClass = isDark ? "dark" : "light"
        let style = """
        <style id="acdian-epub-style">
        :root {
          --ac-bg: \(isDark ? "#171614" : "#FAF9F6");
          --ac-ink: \(isDark ? "#E5E3DC" : "#242220");
          --ac-muted: \(isDark ? "#9E9B93" : "#6E6A63");
          --ac-faint: \(isDark ? "rgba(255,255,255,0.10)" : "rgba(0,0,0,0.08)");
          --ac-accent: \(accentHex);
          --ac-font-size: \(Int(fontSize))px;
        }
        html, body {
          background-color: var(--ac-bg) !important;
          color: var(--ac-ink) !important;
          margin: 0 !important;
          padding: 0 !important;
          -webkit-font-smoothing: antialiased;
        }
        body {
          max-width: 720px !important;
          margin: 0 auto !important;
          padding: 58px 44px 128px !important;
          font-family: "Songti SC", "STSong", "Noto Serif CJK SC", Georgia, "PingFang SC", serif !important;
          font-size: var(--ac-font-size) !important;
          line-height: 1.88 !important;
          word-break: break-word;
          box-sizing: border-box;
        }
        body *, p, div, span, li, blockquote, td, th, h1, h2, h3, h4, h5, h6 {
          color: inherit !important;
          background-color: transparent !important;
          font-family: inherit !important;
        }
        p {
          margin: 0.9em 0 !important;
          font-size: var(--ac-font-size) !important;
          line-height: 1.88 !important;
        }
        h1, h2, h3, h4 {
          font-weight: 600 !important;
          line-height: 1.4 !important;
          margin: 1.6em 0 0.7em !important;
          letter-spacing: -0.01em;
        }
        h1 { font-size: 1.65em !important; }
        h2 { font-size: 1.38em !important; }
        h3 { font-size: 1.18em !important; }
        a {
          color: var(--ac-accent) !important;
          text-decoration: none;
          border-bottom: 1px solid color-mix(in srgb, var(--ac-accent) 35%, transparent);
        }
        img, svg {
          max-width: 100% !important;
          height: auto !important;
          display: block;
          margin: 22px auto !important;
          border-radius: 4px;
        }
        blockquote {
          margin: 1.2em 0 !important;
          padding: 4px 0 4px 18px !important;
          border-left: 2.5px solid var(--ac-faint) !important;
          color: var(--ac-muted) !important;
        }
        hr {
          border: none;
          border-top: 1px solid var(--ac-faint);
          margin: 2em 0;
        }
        ::selection {
          background: color-mix(in srgb, var(--ac-accent) 24%, transparent);
        }
        </style>
        <script id="acdian-epub-bridge">
        (function(){
          document.documentElement.dataset.theme = "\(darkClass)";
          var post = function(msg){ window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.acdianEpub && window.webkit.messageHandlers.acdianEpub.postMessage(msg); };
          window.acdianEpubSetTheme = function(dark, size, accent){
            var r = document.documentElement.style;
            r.setProperty('--ac-bg', dark ? '#171614' : '#FAF9F6');
            r.setProperty('--ac-ink', dark ? '#E5E3DC' : '#242220');
            r.setProperty('--ac-muted', dark ? '#9E9B93' : '#6E6A63');
            r.setProperty('--ac-faint', dark ? 'rgba(255,255,255,0.10)' : 'rgba(0,0,0,0.08)');
            r.setProperty('--ac-font-size', Math.round(size) + 'px');
            if (accent) r.setProperty('--ac-accent', accent);
          };
          window.acdianEpubScrollTo = function(fraction, fragment){
            if (fragment) {
              var el = document.getElementById(fragment) || document.querySelector('[name="' + fragment + '"]');
              if (el) { el.scrollIntoView({behavior:'auto', block:'start'}); return; }
            }
            if (typeof fraction === 'number' && fraction > 0) {
              var max = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
              window.scrollTo(0, Math.round(max * fraction));
            }
          };
          var timer = null;
          window.addEventListener('scroll', function(){
            if (timer) clearTimeout(timer);
            timer = setTimeout(function(){
              var max = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
              var frac = Math.min(1, Math.max(0, window.scrollY / max));
              post({type:'scroll', fraction: frac});
            }, 180);
          }, {passive:true});
          document.addEventListener('click', function(e){
            var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
            if (!a) return;
            var href = a.getAttribute('href');
            if (!href) return;
            if (/^https?:\\/\\//i.test(href) || /^mailto:/i.test(href)) {
              e.preventDefault();
              post({type:'external', href: href});
              return;
            }
            if (href.startsWith('#')) return;
            e.preventDefault();
            post({type:'navigate', href: href});
          }, true);
          document.addEventListener('keydown', function(e){
            if (e.metaKey || e.ctrlKey || e.altKey) return;
            if (window.getSelection && !window.getSelection().isCollapsed) return;
            if (e.key === 'ArrowRight') { post({type:'step', delta: 1}); }
            else if (e.key === 'ArrowLeft') { post({type:'step', delta: -1}); }
          });
          document.addEventListener('contextmenu', function(e){ e.preventDefault(); });
        })();
        </script>
        """
        if let range = html.range(of:"</head>",options:.caseInsensitive) {
            var copy = html
            copy.insert(contentsOf:style,at:range.lowerBound)
            return copy
        }
        return style + html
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
    let pendingScroll: (fraction: Double, fragment: String?)?
    let isDark: Bool
    let fontSize: Double
    let accentHex: String
    let onScroll: (Double) -> Void
    let onNavigateHref: (String) -> Void
    let onStepChapter: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent:self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let handler = EPUBSchemeHandler()
        handler.bookRoot = book.extractedRoot
        handler.isDark = isDark
        handler.fontSize = fontSize
        handler.accentHex = accentHex
        context.coordinator.schemeHandler = handler
        config.setURLSchemeHandler(handler,forURLScheme:"acdian-epub")
        config.userContentController.add(context.coordinator,name:"acdianEpub")
        let web = WKWebView(frame:.zero,configuration:config)
        web.setValue(false,forKey:"drawsBackground")
        web.navigationDelegate = context.coordinator
        context.coordinator.webView = web
        context.coordinator.loadIfNeeded(book:book,chapterIndex:chapterIndex,scroll:pendingScroll)
        return web
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
        c.schemeHandler?.bookRoot = book.extractedRoot
        c.schemeHandler?.isDark = isDark
        c.schemeHandler?.fontSize = fontSize
        c.schemeHandler?.accentHex = accentHex
        let loaded = c.loadIfNeeded(book:book,chapterIndex:chapterIndex,scroll:pendingScroll)
        if !loaded && (c.lastDark != isDark || c.lastFontSize != fontSize || c.lastAccent != accentHex) {
            c.lastDark = isDark
            c.lastFontSize = fontSize
            c.lastAccent = accentHex
            webView.evaluateJavaScript("window.acdianEpubSetTheme && window.acdianEpubSetTheme(\(isDark ? "true" : "false"), \(Int(fontSize)), '\(accentHex)')")
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName:"acdianEpub")
        webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: EPUBWebView
        weak var webView: WKWebView?
        var schemeHandler: EPUBSchemeHandler?
        var loadedBookRoot: URL?
        var loadedChapterIndex: Int = -1
        var pendingScrollAfterLoad: (fraction: Double, fragment: String?)?
        var lastDark = false
        var lastFontSize: Double = 17
        var lastAccent = "#d93b86"

        init(parent: EPUBWebView) {
            self.parent = parent
            self.lastDark = parent.isDark
            self.lastFontSize = parent.fontSize
            self.lastAccent = parent.accentHex
        }

        @discardableResult
        func loadIfNeeded(book: EPUBBook, chapterIndex: Int, scroll: (fraction: Double, fragment: String?)?) -> Bool {
            guard chapterIndex >= 0, chapterIndex < book.chapters.count else { return false }
            if loadedBookRoot == book.extractedRoot && loadedChapterIndex == chapterIndex {
                if let frag = scroll?.fragment, !frag.isEmpty {
                    let escaped = frag.replacingOccurrences(of:"'",with:"\\'")
                    webView?.evaluateJavaScript("window.acdianEpubScrollTo && window.acdianEpubScrollTo(0, '\(escaped)')")
                }
                return false
            }
            loadedBookRoot = book.extractedRoot
            loadedChapterIndex = chapterIndex
            pendingScrollAfterLoad = scroll
            lastDark = parent.isDark
            lastFontSize = parent.fontSize
            lastAccent = parent.accentHex
            let rel = book.chapters[chapterIndex].relativePath
            let encoded = rel.split(separator:"/").map { String($0).addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? String($0) }.joined(separator:"/")
            if let url = URL(string:"acdian-epub://book/\(encoded)") {
                webView?.load(URLRequest(url:url))
            }
            return true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let scroll = pendingScrollAfterLoad {
                pendingScrollAfterLoad = nil
                let fragJS = scroll.fragment.map { "'\($0.replacingOccurrences(of:"'",with:"\\'"))'" } ?? "null"
                webView.evaluateJavaScript("window.acdianEpubScrollTo && window.acdianEpubScrollTo(\(scroll.fraction), \(fragJS))")
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String:Any], let type = body["type"] as? String else { return }
            switch type {
            case "scroll":
                if let frac = body["fraction"] as? Double {
                    parent.onScroll(frac)
                }
            case "navigate":
                if let href = body["href"] as? String {
                    parent.onNavigateHref(href)
                }
            case "external":
                if let href = body["href"] as? String, let url = URL(string:href) {
                    NSWorkspace.shared.open(url)
                }
            case "step":
                if let delta = body["delta"] as? Int {
                    parent.onStepChapter(delta)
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
    @State private var scrollFraction: Double = 0
    @State private var pendingScroll: (fraction: Double, fragment: String?)? = nil
    @State private var showTOC = false
    @State private var readerFontSize: Double = 17

    private var accentHex: String {
        let ns = NSColor(model.accentColor).usingColorSpace(.sRGB) ?? NSColor(red:0.85,green:0.23,blue:0.53,alpha:1)
        return String(format:"#%02x%02x%02x",Int(ns.redComponent * 255),Int(ns.greenComponent * 255),Int(ns.blueComponent * 255))
    }

    var body: some View {
        ZStack {
            if let book {
                HStack(spacing:0) {
                    if showTOC {
                        tocSidebar(book:book)
                            .frame(width:276)
                            .transition(.move(edge:.leading).combined(with:.opacity))
                        Rectangle().fill(Color.faint).frame(width:1)
                    }
                    ZStack {
                        EPUBWebView(
                            book:book,
                            chapterIndex:chapterIndex,
                            pendingScroll:pendingScroll,
                            isDark:scheme == .dark,
                            fontSize:readerFontSize,
                            accentHex:accentHex,
                            onScroll:{ frac in
                                scrollFraction = frac
                                persistProgress(book:book,chapter:chapterIndex,fraction:frac)
                            },
                            onNavigateHref:{ href in
                                navigateHref(href,in:book)
                            },
                            onStepChapter:{ delta in
                                jumpChapter(chapterIndex + delta,in:book)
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
                    .overlay(alignment:.bottom) {
                        if !model.focusMode {
                            controlsBar(book:book)
                                .padding(.bottom,16)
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
        .background(Color.canvas)
        .task(id:url) {
            loadError = nil
            readerFontSize = max(14,min(24,Double(model.fontSize) + 1))
            do {
                let loaded = try await Task.detached(priority:.userInitiated) { try EPUBParser.openBook(at:url) }.value
                let saved = BookStore.progress(for:relativePath)
                let startChapter = saved.map { max(0,min(loaded.chapters.count - 1,$0.chapterIndex)) } ?? 0
                let startScroll = saved?.scrollFraction ?? 0
                chapterIndex = startChapter
                scrollFraction = startScroll
                pendingScroll = startScroll > 0 ? (startScroll,nil) : nil
                book = loaded
                persistProgress(book:loaded,chapter:startChapter,fraction:startScroll)
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    private func tocSidebar(book: EPUBBook) -> some View {
        VStack(alignment:.leading,spacing:0) {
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
            }
            .padding(.horizontal,18)
            .padding(.top,18)
            .padding(.bottom,14)

            Rectangle().fill(Color.faint).frame(height:1)

            BookScrollView(accent:model.accentColor,inset:10,trailing:4) {
                LazyVStack(alignment:.leading,spacing:2) {
                    ForEach(book.toc) { item in
                        let isCurrent = item.chapterIndex == chapterIndex
                        Button {
                            pendingScroll = (0,item.fragment)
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
        let total = max(1,book.chapters.count)
        let currentTitle = (chapterIndex >= 0 && chapterIndex < book.chapters.count) ? book.chapters[chapterIndex].title : ""
        return HStack(spacing:12) {
            Button { jumpChapter(chapterIndex - 1,in:book) } label: { Image(systemName:"chevron.left") }
                .disabled(chapterIndex <= 0)
                .help(model.localized("上一章"))
            HStack(spacing:6) {
                if !currentTitle.isEmpty {
                    Text(currentTitle)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth:200)
                }
                Text("\(chapterIndex + 1) / \(total)")
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            .font(.system(size:11.5))
            Button { jumpChapter(chapterIndex + 1,in:book) } label: { Image(systemName:"chevron.right") }
                .disabled(chapterIndex >= book.chapters.count - 1)
                .help(model.localized("下一章"))
            Divider().frame(height:14)
            Button { readerFontSize = max(13,readerFontSize - 1) } label: { Text("A-").font(.system(size:11,weight:.medium)) }
                .help(model.localized("缩小字号"))
            Button { readerFontSize = min(26,readerFontSize + 1) } label: { Text("A+").font(.system(size:11,weight:.medium)) }
                .help(model.localized("放大字号"))
        }
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
        .padding(.horizontal,14)
        .padding(.vertical,7)
        .background(.ultraThinMaterial,in:Capsule())
        .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))
        .shadow(color:.black.opacity(0.08),radius:8,y:2)
    }

    private func jumpChapter(_ target: Int, in book: EPUBBook) {
        guard target >= 0, target < book.chapters.count, target != chapterIndex else { return }
        pendingScroll = (0,nil)
        chapterIndex = target
        scrollFraction = 0
        persistProgress(book:book,chapter:target,fraction:0)
    }

    private func navigateHref(_ href: String, in book: EPUBBook) {
        let (filePart, frag) = EPUBParser.splitFragment(href)
        let currentRel = (chapterIndex >= 0 && chapterIndex < book.chapters.count) ? book.chapters[chapterIndex].relativePath : ""
        let currentDir = (currentRel as NSString).deletingLastPathComponent
        let decoded = filePart.removingPercentEncoding ?? filePart
        let resolved = EPUBParser.normalizePath(EPUBParser.joinPath(currentDir,decoded)).lowercased()
        if let idx = book.chapters.firstIndex(where: { $0.relativePath.lowercased() == resolved }) {
            pendingScroll = (0,frag)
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
