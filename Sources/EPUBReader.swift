import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
import CoreText
#endif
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
    let unifiedHTMLPath: String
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
        case .songti: return "\"ACSongti\", \"Songti SC\", \"STSong\", \"Noto Serif CJK SC\", \"PingFang SC\", serif"
        case .mincho: return "\"ACSongti\", \"Songti SC\", \"Iowan Old Style\", \"PingFang SC\", Georgia, serif"
        case .kaiti: return "\"ACKaiti\", \"Kaiti SC\", \"STKaiti\", \"BiauKai\", \"PingFang SC\", serif"
        case .pingfang: return "\"PingFang SC\", \"Hiragino Sans GB\", -apple-system, BlinkMacSystemFont, sans-serif"
        case .yuanti: return "\"ACYuanti\", \"Yuanti SC\", \"STYuanti-SC-Regular\", \"PingFang SC\", sans-serif"
        }
    }
    var customFaceName: String? {
        switch self {
        case .songti: return "ACSongti"
        case .kaiti: return "ACKaiti"
        case .yuanti: return "ACYuanti"
        case .mincho, .pingfang: return nil
        }
    }
    var iosPostScriptName: String? {
        switch self {
        case .songti: return "STSongti-SC-Regular"
        case .kaiti: return "STKaitiSC-Regular"
        case .yuanti: return "STYuanti-SC-Regular"
        case .mincho, .pingfang: return nil
        }
    }
}

#if os(iOS)
final class EPUBFontLoader: ObservableObject {
    static let shared = EPUBFontLoader()
    @Published var downloading: Set<EPUBFontFamily> = []
    @Published var revision: Int = 0
    private let lock = NSLock()
    private var resolvedURLs: [EPUBFontFamily:URL] = [:]

    private func resolveLocalURL(for family: EPUBFontFamily) -> URL? {
        lock.lock()
        if let cached = resolvedURLs[family] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        guard let ps = family.iosPostScriptName else { return nil }
        let attrs: [CFString:Any] = [kCTFontNameAttribute: ps]
        let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        if let matched = CTFontDescriptorCreateMatchingFontDescriptor(desc, nil),
           let url = CTFontDescriptorCopyAttribute(matched, kCTFontURLAttribute) as? URL {
            lock.lock()
            resolvedURLs[family] = url
            lock.unlock()
            return url
        }
        return nil
    }

    func fontFileURL(for family: EPUBFontFamily) -> URL? {
        resolveLocalURL(for:family)
    }

    func warmFontData(for family: EPUBFontFamily) {
        DispatchQueue.global(qos:.utility).async { [weak self] in
            guard let self, let url = self.resolveLocalURL(for:family) else { return }
            let key = url.path as NSString
            if EPUBSchemeHandler.fontDataCache.object(forKey:key) != nil { return }
            if let loaded = try? Data(contentsOf:url,options:.mappedIfSafe) {
                EPUBSchemeHandler.fontDataCache.setObject(loaded as NSData,forKey:key,cost:loaded.count)
            }
        }
    }

    func fontFaceCSS(for activeFamily: EPUBFontFamily? = nil) -> String {
        let targets: [EPUBFontFamily] = activeFamily.map { [$0] } ?? EPUBFontFamily.allCases
        var rules: [String] = []
        for fam in targets {
            guard let face = fam.customFaceName, resolveLocalURL(for:fam) != nil else { continue }
            rules.append("@font-face { font-family: \"\(face)\"; src: url(\"acdian-epub://book/__acdian_font__/\(fam.rawValue)?v=\(revision)\"); font-weight: 100 900; font-style: normal; font-display: swap; }")
        }
        return rules.joined(separator:"\n")
    }

    func isInstalled(_ family: EPUBFontFamily) -> Bool {
        guard family.iosPostScriptName != nil else { return true }
        return resolveLocalURL(for:family) != nil
    }

    func ensureFont(_ family: EPUBFontFamily) {
        guard let ps = family.iosPostScriptName else { return }
        if isInstalled(family) {
            warmFontData(for:family)
            return
        }
        if downloading.contains(family) { return }
        downloading.insert(family)
        let attrs: [CFString:Any] = [kCTFontNameAttribute: ps]
        let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        CTFontDescriptorMatchFontDescriptorsWithProgressHandler([desc] as CFArray, nil) { [weak self] state, _ in
            if state == .didFinish {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.downloading.remove(family)
                    _ = self.resolveLocalURL(for:family)
                    self.warmFontData(for:family)
                    self.revision += 1
                }
            } else if state == .didFailWithError {
                DispatchQueue.main.async {
                    self?.downloading.remove(family)
                }
            }
            return true
        }
    }

    func preloadCommonFonts() {
        ensureFont(.songti)
    }

    func swiftUIFont(for family: EPUBFontFamily, size: CGFloat, bold: Bool) -> Font {
        let weight: Font.Weight = bold ? .semibold : .regular
        switch family {
        case .songti, .mincho:
            if UIFont(name:"STSongti-SC-Regular",size:size) != nil {
                return .custom(bold ? "STSongti-SC-Bold" : "STSongti-SC-Regular",size:size)
            }
            return .system(size:size,weight:weight,design:.serif)
        case .kaiti:
            if UIFont(name:"STKaitiSC-Regular",size:size) != nil {
                return .custom(bold ? "STKaitiSC-Bold" : "STKaitiSC-Regular",size:size)
            }
            return .system(size:size,weight:weight,design:.serif)
        case .pingfang:
            return .system(size:size,weight:weight,design:.default)
        case .yuanti:
            if UIFont(name:"STYuanti-SC-Regular",size:size) != nil {
                return .custom(bold ? "STYuanti-SC-Bold" : "STYuanti-SC-Regular",size:size)
            }
            return .system(size:size,weight:weight,design:.rounded)
        }
    }
}
#endif

enum EPUBLayoutMode: String, CaseIterable, Codable, Identifiable {
    case spread, single, scroll
    var id: String { rawValue }
    var label: String {
        switch self {
        case .spread: return "双页"
        case .single: return "单页"
        case .scroll: return "滚动"
        }
    }
    var icon: String {
        switch self {
        case .spread: return "book"
        case .single: return "doc.plaintext"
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
    case paper, auto, white, night
    var id: String { rawValue }
    var label: String {
        switch self {
        case .paper: return "暖纸"
        case .auto: return "自动"
        case .white: return "纯白"
        case .night: return "静夜"
        }
    }
    var swatchColor: Color {
        switch self {
        case .paper: return Color(red:0.937,green:0.890,blue:0.808)
        case .auto: return Color(red:0.980,green:0.976,blue:0.965)
        case .white: return .white
        case .night: return Color(red:0.090,green:0.090,blue:0.086)
        }
    }
    func palette(systemDark: Bool) -> (bg: String, ink: String, heading: String, muted: String, faint: String, dark: Bool) {
        switch self {
        case .paper:
            return ("#EFE3CE","#362F29","#486B83","#8A7B68","rgba(54,47,41,0.12)",false)
        case .auto:
            return systemDark
                ? ("#171614","#E5E3DC","#82A8C2","#928E86","rgba(255,255,255,0.10)",true)
                : ("#FAF8F3","#262320","#486B83","#7E7870","rgba(0,0,0,0.09)",false)
        case .white:
            return ("#FFFFFF","#1D1D1F","#3E627A","#7A7A80","rgba(0,0,0,0.08)",false)
        case .night:
            return ("#141413","#CFCBC2","#82A8C2","#827F78","rgba(255,255,255,0.10)",true)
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
        case .narrow: return 60
        case .medium: return 96
        case .wide: return 144
        }
    }
}

struct EPUBPreferences: Codable, Equatable {
    var font: EPUBFontFamily = .songti
    var fontSize: Double = 18
    var lineHeight: Double = 1.92
    var letterSpacing: Double = 0.02
    var paragraphSpacing: Double = 1.02
    var margin: EPUBMarginSize = .medium
    var verticalMargin: EPUBMarginSize = .medium
    var layout: EPUBLayoutMode = .spread
    var animation: EPUBPageAnimation = .curl
    var theme: EPUBThemeMode = .auto
    var justify: Bool = true
    var firstLineIndent: Bool = false
    var boldText: Bool = false

    private static let key = "acdian.epubPreferences.v2"

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        font = try c.decodeIfPresent(EPUBFontFamily.self,forKey:.font) ?? .songti
        fontSize = try c.decodeIfPresent(Double.self,forKey:.fontSize) ?? 18
        lineHeight = try c.decodeIfPresent(Double.self,forKey:.lineHeight) ?? 1.92
        letterSpacing = try c.decodeIfPresent(Double.self,forKey:.letterSpacing) ?? 0.02
        paragraphSpacing = try c.decodeIfPresent(Double.self,forKey:.paragraphSpacing) ?? 1.02
        margin = try c.decodeIfPresent(EPUBMarginSize.self,forKey:.margin) ?? .medium
        verticalMargin = try c.decodeIfPresent(EPUBMarginSize.self,forKey:.verticalMargin) ?? .medium
        layout = try c.decodeIfPresent(EPUBLayoutMode.self,forKey:.layout) ?? .spread
        animation = try c.decodeIfPresent(EPUBPageAnimation.self,forKey:.animation) ?? .curl
        theme = try c.decodeIfPresent(EPUBThemeMode.self,forKey:.theme) ?? .auto
        justify = try c.decodeIfPresent(Bool.self,forKey:.justify) ?? true
        firstLineIndent = try c.decodeIfPresent(Bool.self,forKey:.firstLineIndent) ?? false
        boldText = try c.decodeIfPresent(Bool.self,forKey:.boldText) ?? false
    }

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
    static func extractEntryData(epubURL: URL, entryPath: String) -> Data? {
        EPUBZipArchive.extractEntry(at:epubURL,entryPath:entryPath)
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
        let marker = dest.appendingPathComponent(".acdian-extracted-v3")
        if !FileManager.default.fileExists(atPath:marker.path) {
            try? FileManager.default.removeItem(at:dest)
            try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
            try EPUBZipArchive.extractAll(at:url,to:dest)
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

        let unifiedName = "__acdian_book__.html"
        let unifiedURL = dest.appendingPathComponent(unifiedName)
        if !FileManager.default.fileExists(atPath:unifiedURL.path) || !FileManager.default.fileExists(atPath:marker.path) {
            let html = buildUnifiedBookHTML(chapters:titledChapters,root:dest,pathToIndex:pathToIndex)
            try Data(html.utf8).write(to:unifiedURL,options:.atomic)
            try? Data("2".utf8).write(to:marker)
        }

        let bookTitle = parsed.title.isEmpty ? BookStore.cleanFilenameTitle(url.deletingPathExtension().lastPathComponent) : parsed.title
        return EPUBBook(
            title:bookTitle,
            author:parsed.author,
            publisher:parsed.publisher,
            extractedRoot:dest,
            opfDirectory:opfDir,
            chapters:titledChapters,
            toc:toc,
            unifiedHTMLPath:unifiedName
        )
    }

    private static let bodyExtractRegex = try? NSRegularExpression(pattern:#"<body\b[^>]*>([\s\S]*?)</body>"#,options:[.caseInsensitive])
    private static let selfClosingNonVoidRegex = try? NSRegularExpression(pattern:#"<(a|div|span|p|section|h[1-6]|blockquote)\b([^>]*?)/>"#,options:[.caseInsensitive])
    private static let attrURLRegex = try? NSRegularExpression(pattern:#"\b(src|href|xlink:href)\s*=\s*(["'])([^"']+)\2"#,options:[.caseInsensitive])
    private static let idAttrRegex = try? NSRegularExpression(pattern:#"\b(id|name)\s*=\s*(["'])([^"']+)\2"#,options:[.caseInsensitive])

    private static let imgTagRegex = try? NSRegularExpression(pattern:#"<img\b(?![^>]*\bloading\s*=)"#,options:[.caseInsensitive])

    private static func buildUnifiedBookHTML(chapters: [EPUBChapter], root: URL, pathToIndex: [String:Int]) -> String {
        var out = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>Book</title></head><body><div id=\"ac-epub-viewport\"><div id=\"ac-epub-frame\"><div id=\"ac-epub-content\" class=\"ac-flow\">"
        out.reserveCapacity(256_000)
        for ch in chapters {
            let fileURL = root.appendingPathComponent(ch.relativePath)
            guard let rawData = try? Data(contentsOf:fileURL) else { continue }
            let rawHTML = String(data:rawData,encoding:.utf8) ?? String(decoding:rawData,as:UTF8.self)
            let nsRaw = rawHTML as NSString
            var body: String
            if let match = bodyExtractRegex?.firstMatch(in:rawHTML,range:NSRange(location:0,length:nsRaw.length)) {
                body = nsRaw.substring(with:match.range(at:1))
            } else {
                body = rawHTML
            }
            if let scRegex = selfClosingNonVoidRegex {
                body = scRegex.stringByReplacingMatches(in:body,range:NSRange(location:0,length:(body as NSString).length),withTemplate:"<$1$2></$1>")
            }
            let chDir = (ch.relativePath as NSString).deletingLastPathComponent
            body = rewriteChapterAttributes(body,chapterIndex:ch.index,chapterDir:chDir,pathToIndex:pathToIndex)
            let isCover = ch.index == 0 && (ch.relativePath.lowercased().contains("cover") || ch.title.contains("封面"))
            if !isCover, let imgRegex = imgTagRegex {
                body = imgRegex.stringByReplacingMatches(in:body,range:NSRange(location:0,length:(body as NSString).length),withTemplate:"<img loading=\"lazy\" decoding=\"async\"")
            }
            let cls = isCover ? "ac-chapter ac-cover-chapter" : "ac-chapter"
            out += "<section class=\"\(cls)\" id=\"ac-ch-\(ch.index)\" data-chapter=\"\(ch.index)\"><div class=\"ac-ch-anchor\" id=\"ac-anchor-\(ch.index)\"></div>\(body)</section>\n"
        }
        out += "</div></div></div></body></html>"
        return out
    }

    private static func rewriteChapterAttributes(_ html: String, chapterIndex: Int, chapterDir: String, pathToIndex: [String:Int]) -> String {
        var current = html
        if let idRegex = idAttrRegex {
            let ns = current as NSString
            let matches = idRegex.matches(in:current,range:NSRange(location:0,length:ns.length)).reversed()
            let mutable = NSMutableString(string:current)
            for m in matches {
                let attr = ns.substring(with:m.range(at:1))
                let quote = ns.substring(with:m.range(at:2))
                let val = ns.substring(with:m.range(at:3))
                mutable.replaceCharacters(in:m.range,with:"\(attr)=\(quote)ac-c\(chapterIndex)-\(val)\(quote)")
            }
            current = mutable as String
        }
        if let urlRegex = attrURLRegex {
            let ns = current as NSString
            let matches = urlRegex.matches(in:current,range:NSRange(location:0,length:ns.length)).reversed()
            let mutable = NSMutableString(string:current)
            for m in matches {
                let attr = ns.substring(with:m.range(at:1))
                let quote = ns.substring(with:m.range(at:2))
                let rawVal = ns.substring(with:m.range(at:3)).trimmingCharacters(in:.whitespacesAndNewlines)
                if rawVal.isEmpty || rawVal.hasPrefix("http://") || rawVal.hasPrefix("https://") || rawVal.hasPrefix("mailto:") || rawVal.hasPrefix("data:") {
                    continue
                }
                if attr.lowercased() == "href" {
                    if rawVal.hasPrefix("#") {
                        let frag = String(rawVal.dropFirst())
                        mutable.replaceCharacters(in:m.range,with:"href=\(quote)#ac-c\(chapterIndex)-\(frag)\(quote)")
                    } else {
                        let (filePart, frag) = splitFragment(rawVal)
                        let decoded = filePart.removingPercentEncoding ?? filePart
                        let resolved = normalizePath(joinPath(chapterDir,decoded))
                        if let targetCh = pathToIndex[resolved.lowercased()] {
                            let targetID = frag.map { "ac-c\(targetCh)-\($0)" } ?? "ac-ch-\(targetCh)"
                            mutable.replaceCharacters(in:m.range,with:"href=\(quote)#\(targetID)\(quote)")
                        } else {
                            let encoded = resolved.split(separator:"/").map { String($0).addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? String($0) }.joined(separator:"/")
                            mutable.replaceCharacters(in:m.range,with:"href=\(quote)\(encoded)\(quote)")
                        }
                    }
                } else {
                    let (filePart, _) = splitFragment(rawVal)
                    let decoded = filePart.removingPercentEncoding ?? filePart
                    let resolved = normalizePath(joinPath(chapterDir,decoded))
                    let encoded = resolved.split(separator:"/").map { String($0).addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? String($0) }.joined(separator:"/")
                    mutable.replaceCharacters(in:m.range,with:"\(attr)=\(quote)\(encoded)\(quote)")
                }
            }
            current = mutable as String
        }
        return current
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
    var uiLabels: [String:String] = [:]
    var initialFraction: Double = 0
    var initialSafeTop: Int = 0
    var initialSafeBot: Int = 0
    var initialChromeVisible: Bool = false

    private var activeTasks = Set<ObjectIdentifier>()
    private struct PendingTask: @unchecked Sendable { let task: WKURLSchemeTask }
    static let fontDataCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 96_000_000
        return cache
    }()

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let reqURL = urlSchemeTask.request.url, let root = bookRoot else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        var rel = reqURL.path
        if rel.hasPrefix("/") { rel.removeFirst() }
        rel = rel.removingPercentEncoding ?? rel
        let taskID = ObjectIdentifier(urlSchemeTask as AnyObject)
        activeTasks.insert(taskID)
        let pending = PendingTask(task:urlSchemeTask)
        #if os(iOS)
        if rel.hasPrefix("__acdian_font__/") {
            let key = String(rel.dropFirst("__acdian_font__/".count))
            guard let fam = EPUBFontFamily(rawValue:key),
                  let fontURL = EPUBFontLoader.shared.fontFileURL(for:fam) else {
                activeTasks.remove(taskID)
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let mime = Self.mimeType(for:fontURL.pathExtension.lowercased())
            let cacheKey = fontURL.path as NSString
            DispatchQueue.global(qos:.userInitiated).async {
                let data: Data?
                if let hit = Self.fontDataCache.object(forKey:cacheKey) {
                    data = hit as Data
                } else if let loaded = try? Data(contentsOf:fontURL,options:.mappedIfSafe) {
                    Self.fontDataCache.setObject(loaded as NSData,forKey:cacheKey,cost:loaded.count)
                    data = loaded
                } else {
                    data = nil
                }
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    guard let fontData = data else { pending.task.didFailWithError(URLError(.fileDoesNotExist)); return }
                    let headers = ["Content-Type":mime,"Cache-Control":"public, max-age=3600"]
                    let response: URLResponse = HTTPURLResponse(url:reqURL,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) ?? URLResponse(url:reqURL,mimeType:mime,expectedContentLength:fontData.count,textEncodingName:nil)
                    pending.task.didReceive(response)
                    pending.task.didReceive(fontData)
                    pending.task.didFinish()
                }
            }
            return
        }
        #endif
        let fileURL = root.appendingPathComponent(rel).standardizedFileURL
        let rootStd = root.standardizedFileURL.path
        guard fileURL.path.hasPrefix(rootStd + "/") || fileURL.path == rootStd else {
            activeTasks.remove(taskID)
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let ext = fileURL.pathExtension.lowercased()
        let isHTML = ext == "xhtml" || ext == "html" || ext == "htm"
        let mime = isHTML ? "text/html" : Self.mimeType(for:ext)
        let snapPrefs = prefs
        let snapDark = systemDark
        let snapAccent = accentHex
        let snapTitle = bookTitle
        let snapLabels = uiLabels
        let snapFrac = initialFraction
        let snapSafeTop = initialSafeTop
        let snapSafeBot = initialSafeBot
        let snapChrome = initialChromeVisible
        DispatchQueue.global(qos:.userInitiated).async {
            guard let rawData = try? Data(contentsOf:fileURL,options:.mappedIfSafe) else {
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    pending.task.didFailWithError(URLError(.fileDoesNotExist))
                }
                return
            }
            let payload: Data
            if isHTML {
                let html = String(data:rawData,encoding:.utf8) ?? String(decoding:rawData,as:UTF8.self)
                let injected = Self.injectReaderAssets(
                    into:html,
                    prefs:snapPrefs,
                    systemDark:snapDark,
                    accentHex:snapAccent,
                    bookTitle:snapTitle,
                    uiLabels:snapLabels,
                    initialFraction:snapFrac,
                    initialSafeTop:snapSafeTop,
                    initialSafeBot:snapSafeBot,
                    initialChromeVisible:snapChrome
                )
                payload = Data(injected.utf8)
            } else {
                payload = rawData
            }
            DispatchQueue.main.async {
                guard self.activeTasks.remove(taskID) != nil else { return }
                if isHTML {
                    let response = URLResponse(url:reqURL,mimeType:"text/html",expectedContentLength:payload.count,textEncodingName:"utf-8")
                    pending.task.didReceive(response)
                    pending.task.didReceive(payload)
                    pending.task.didFinish()
                } else {
                    let headers = ["Content-Type":mime.hasPrefix("text/") ? "\(mime); charset=utf-8" : mime,"Cache-Control":"public, max-age=3600"]
                    let response: URLResponse = HTTPURLResponse(url:reqURL,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) ?? URLResponse(url:reqURL,mimeType:mime,expectedContentLength:payload.count,textEncodingName:mime.hasPrefix("text/") ? "utf-8" : nil)
                    pending.task.didReceive(response)
                    pending.task.didReceive(payload)
                    pending.task.didFinish()
                }
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        activeTasks.remove(ObjectIdentifier(urlSchemeTask as AnyObject))
    }

    func prefsJSON() -> String {
        Self.prefsJSON(
            prefs:prefs,
            systemDark:systemDark,
            accentHex:accentHex,
            bookTitle:bookTitle,
            uiLabels:uiLabels,
            initialFraction:initialFraction,
            initialSafeTop:initialSafeTop,
            initialSafeBot:initialSafeBot,
            initialChromeVisible:initialChromeVisible
        )
    }

    private static func prefsJSON(
        prefs: EPUBPreferences,
        systemDark: Bool,
        accentHex: String,
        bookTitle: String,
        uiLabels: [String:String],
        initialFraction: Double,
        initialSafeTop: Int,
        initialSafeBot: Int,
        initialChromeVisible: Bool
    ) -> String {
        let pal = prefs.theme.palette(systemDark:systemDark)
        let obj: [String:Any] = [
            "bg": pal.bg,
            "ink": pal.ink,
            "heading": pal.heading,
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
            "verticalMargin": prefs.verticalMargin.horizontalPx,
            "layout": prefs.layout.rawValue,
            "animation": prefs.animation.rawValue,
            "justify": prefs.justify,
            "indent": prefs.firstLineIndent,
            "bold": prefs.boldText,
            "bookTitle": bookTitle,
            "ui": uiLabels,
            "initialFraction": initialFraction,
            "safeTop": initialSafeTop,
            "safeBot": initialSafeBot,
            "chromeVisible": initialChromeVisible
        ]
        guard let data = try? JSONSerialization.data(withJSONObject:obj),
              let str = String(data:data,encoding:.utf8) else { return "{}" }
        return str
    }

    private static func injectReaderAssets(
        into html: String,
        prefs: EPUBPreferences,
        systemDark: Bool,
        accentHex: String,
        bookTitle: String,
        uiLabels: [String:String],
        initialFraction: Double,
        initialSafeTop: Int,
        initialSafeBot: Int,
        initialChromeVisible: Bool
    ) -> String {
        let pal = prefs.theme.palette(systemDark:systemDark)
        let initialJSON = prefsJSON(
            prefs:prefs,
            systemDark:systemDark,
            accentHex:accentHex,
            bookTitle:bookTitle,
            uiLabels:uiLabels,
            initialFraction:initialFraction,
            initialSafeTop:initialSafeTop,
            initialSafeBot:initialSafeBot,
            initialChromeVisible:initialChromeVisible
        ).replacingOccurrences(of:"</",with:"<\\/")
        #if os(iOS)
        let fontFaceRules = EPUBFontLoader.shared.fontFaceCSS(for:prefs.font)
        #else
        let fontFaceRules = ""
        #endif
        let assets = """
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover">
        <style id="acdian-epub-fonts">\(fontFaceRules)</style>
        <style id="acdian-epub-style">
        :root {
          --ac-bg: \(pal.bg);
          --ac-ink: \(pal.ink);
          --ac-heading: \(pal.heading);
          --ac-muted: \(pal.muted);
          --ac-faint: \(pal.faint);
          --ac-accent: \(accentHex);
          --ac-font: \(prefs.font.cssStack);
          --ac-font-size: \(Int(prefs.fontSize))px;
          --ac-line-height: \(prefs.lineHeight);
          --ac-letter-spacing: \(prefs.letterSpacing)em;
          --ac-para-gap: \(prefs.paragraphSpacing)em;
          --ac-margin-x: \(prefs.margin.horizontalPx)px;
          --ac-indent: \(prefs.firstLineIndent ? "2em" : "0");
          --ac-align: \(prefs.justify ? "justify" : "left");
        }
        html, body {
          background-color: var(--ac-bg) !important;
          color: var(--ac-ink) !important;
          margin: 0 !important;
          padding: 0 !important;
          -webkit-font-smoothing: antialiased;
          text-rendering: auto;
        }
        html.ac-mode-paged, html.ac-mode-paged body {
          width: 100vw !important;
          height: 100vh !important;
          overflow: hidden !important;
          user-select: text;
        }
        html.ac-mode-scroll body {
          overflow-y: auto !important;
          overflow-x: hidden !important;
          max-width: 760px !important;
          margin: 0 auto !important;
          padding: var(--ac-scroll-pad-y, 64px) var(--ac-scroll-pad-x, 48px) !important;
          box-sizing: border-box !important;
        }
        #ac-epub-viewport {
          position: fixed;
          inset: 0;
          overflow: hidden;
          background: var(--ac-bg);
        }
        html.ac-mode-scroll #ac-epub-viewport {
          position: static;
          overflow: visible;
        }
        #ac-epub-frame {
          position: absolute;
          overflow: hidden;
        }
        html.ac-mode-scroll #ac-epub-frame {
          position: static;
          overflow: visible;
        }
        .ac-flow {
          box-sizing: border-box;
          font-family: var(--ac-font) !important;
          font-size: var(--ac-font-size) !important;
          font-weight: 500;
          -webkit-text-stroke: 0.16px currentColor;
          line-height: var(--ac-line-height) !important;
          letter-spacing: var(--ac-letter-spacing) !important;
          text-align: var(--ac-align) !important;
          color: var(--ac-ink) !important;
          word-break: break-word;
          overflow-wrap: break-word;
          hanging-punctuation: allow-end;
          line-break: strict;
        }
        html.ac-mode-paged .ac-flow {
          column-fill: auto;
          will-change: transform;
          transform: translate3d(0, 0, 0);
        }
        .ac-chapter {
          break-before: column;
          -webkit-column-break-before: always;
        }
        .ac-chapter:first-child {
          break-before: auto;
          -webkit-column-break-before: auto;
        }
        html.ac-mode-scroll .ac-chapter {
          break-before: auto;
          padding-bottom: 44px;
          margin-bottom: 44px;
          border-bottom: 1px solid var(--ac-faint);
        }
        .ac-ch-anchor {
          height: 0;
          margin: 0;
          padding: 0;
          overflow: hidden;
          break-after: avoid;
        }
        .ac-flow *, .ac-flow p, .ac-flow div, .ac-flow span,
        .ac-flow li, .ac-flow blockquote, .ac-flow td, .ac-flow th {
          color: inherit !important;
          background-color: transparent !important;
          font-family: inherit !important;
        }
        .ac-flow div, .ac-flow li, .ac-flow blockquote, .ac-flow dd, .ac-flow dt {
          line-height: var(--ac-line-height) !important;
          orphans: 1 !important;
          widows: 1 !important;
        }
        .ac-flow span, .ac-flow a, .ac-flow em, .ac-flow strong,
        .ac-flow b, .ac-flow i, .ac-flow u, .ac-flow mark {
          line-height: inherit !important;
        }
        .ac-flow strong, .ac-flow b {
          font-weight: 700 !important;
        }
        .ac-flow sup, .ac-flow sub {
          line-height: 0 !important;
          font-size: 0.72em !important;
        }
        .ac-flow li, .ac-flow dd, .ac-flow blockquote {
          font-size: var(--ac-font-size) !important;
          letter-spacing: var(--ac-letter-spacing) !important;
        }
        .ac-flow p {
          margin: 0 0 var(--ac-para-gap) 0 !important;
          padding: 0 !important;
          font-size: var(--ac-font-size) !important;
          font-weight: 500 !important;
          line-height: var(--ac-line-height) !important;
          letter-spacing: var(--ac-letter-spacing) !important;
          text-indent: var(--ac-indent) !important;
          text-align: var(--ac-align) !important;
          border: none !important;
          orphans: 1 !important;
          widows: 1 !important;
          hanging-punctuation: allow-end;
          line-break: strict;
        }
        html.ac-bold .ac-flow, html.ac-bold .ac-flow p, html.ac-bold .ac-flow li {
          font-weight: 700 !important;
          -webkit-text-stroke: 0.34px currentColor;
        }
        .ac-flow h1, .ac-flow h2, .ac-flow h3, .ac-flow h4, .ac-flow h5, .ac-flow h6 {
          color: var(--ac-heading) !important;
          background-color: transparent !important;
          font-family: inherit !important;
          font-weight: 700 !important;
          -webkit-text-stroke: 0;
          line-height: 1.42 !important;
          margin: 0.4em 0 1.05em 0 !important;
          padding: 0 !important;
          text-indent: 0 !important;
          text-align: left !important;
          letter-spacing: 0.01em;
          break-after: avoid;
          -webkit-column-break-after: avoid;
        }
        .ac-flow h1 { font-size: 1.36em !important; }
        .ac-flow h2 { font-size: 1.18em !important; }
        .ac-flow h3 { font-size: 1.08em !important; }
        .ac-cover-chapter h1 { margin: 0 !important; text-align: center !important; }
        .ac-flow a {
          color: var(--ac-heading) !important;
          text-decoration: none;
          border-bottom: 1px solid color-mix(in srgb, var(--ac-heading) 35%, transparent);
        }
        .ac-flow a.duokan-footnote {
          border-bottom: none !important;
        }
        .ac-flow img, .ac-flow svg {
          max-width: 100% !important;
          max-height: calc(100vh - 136px) !important;
          height: auto !important;
          width: auto !important;
          object-fit: contain !important;
          display: block !important;
          margin: 12px auto !important;
          border-radius: 3px;
          break-inside: avoid;
          -webkit-column-break-inside: avoid;
        }
        .ac-cover-chapter img {
          max-height: calc(100vh - 116px) !important;
          margin: 0 auto !important;
        }
        .ac-flow a.duokan-footnote img, .ac-flow sup img {
          display: inline-block !important;
          width: 0.88em !important;
          height: 0.88em !important;
          max-height: none !important;
          margin: 0 2px !important;
          vertical-align: super !important;
        }
        .ac-flow blockquote {
          margin: 1.05em 0 !important;
          padding: 2px 0 2px 16px !important;
          border-left: 2px solid var(--ac-faint) !important;
          color: var(--ac-muted) !important;
          text-indent: 0 !important;
        }
        .ac-flow blockquote p { text-indent: 0 !important; }
        .ac-flow hr {
          border: none;
          border-top: 1px solid var(--ac-faint);
          margin: 1.6em 0;
        }
        #ac-top-title {
          position: fixed;
          top: 20px;
          left: 0;
          right: 0;
          text-align: center;
          font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
          font-size: 11.5px;
          font-weight: 500;
          letter-spacing: 0.03em;
          color: var(--ac-muted);
          pointer-events: none;
          z-index: 38;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
          padding: 0 160px;
          transition: opacity 160ms ease;
        }
        .ac-page-num {
          position: fixed;
          bottom: 22px;
          transform: translateX(-50%);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
          font-size: 11px;
          font-weight: 500;
          font-variant-numeric: tabular-nums;
          color: var(--ac-muted);
          pointer-events: none;
          z-index: 15;
          transition: opacity 160ms ease;
        }
        html.ac-chrome-shown #ac-top-title,
        html.ac-chrome-shown .ac-page-num {
          opacity: 0 !important;
        }
        html.ac-mode-scroll #ac-top-title,
        html.ac-mode-scroll .ac-page-num { display: none !important; }

        #ac-flip-rig {
          position: fixed;
          inset: 0;
          z-index: 35;
          display: none;
          perspective: 2400px;
          perspective-origin: 50% 50%;
          pointer-events: none;
        }
        .ac-rig-under {
          position: absolute;
          top: 0;
          bottom: 0;
          overflow: hidden;
          background: var(--ac-bg);
        }
        .ac-rig-shadow {
          position: absolute;
          inset: 0;
          pointer-events: none;
          opacity: 0;
        }
        #ac-rig-leaf {
          position: absolute;
          top: 0;
          bottom: 0;
          transform-origin: left center;
          transform-style: preserve-3d;
          -webkit-transform-style: preserve-3d;
          will-change: transform;
        }
        .ac-leaf-face {
          position: absolute;
          inset: 0;
          overflow: hidden;
          background: var(--ac-bg);
          backface-visibility: hidden;
          -webkit-backface-visibility: hidden;
        }
        #ac-leaf-back {
          transform: rotateY(180deg);
          -webkit-transform: rotateY(180deg);
        }
        .ac-face-shade {
          position: absolute;
          inset: 0;
          pointer-events: none;
          opacity: 0;
        }
        .ac-face-title {
          position: absolute;
          top: 16px;
          font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
          font-size: 11.5px;
          letter-spacing: 0.03em;
          color: var(--ac-muted);
          white-space: nowrap;
          pointer-events: none;
        }
        .ac-face-num {
          position: absolute;
          bottom: 18px;
          transform: translateX(-50%);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
          font-size: 11px;
          font-variant-numeric: tabular-nums;
          color: var(--ac-muted);
          pointer-events: none;
        }
        ::selection {
          background: transparent !important;
        }
        #ac-hl-layer {
          position: fixed;
          inset: 0;
          pointer-events: none;
          z-index: 18;
        }
        .ac-hl-rect {
          position: fixed;
          border-radius: 3.5px;
          background: rgba(224, 114, 146, 0.30);
          mix-blend-mode: multiply;
          pointer-events: none;
          transition: box-shadow 220ms ease;
        }
        html.ac-dark .ac-hl-rect {
          background: rgba(218, 108, 140, 0.32);
          mix-blend-mode: normal;
        }
        .ac-hl-rect.ac-hl-flash {
          box-shadow: 0 0 0 2px rgba(217, 107, 138, 0.72);
        }
        #ac-sel-layer {
          position: fixed;
          inset: 0;
          pointer-events: none;
          z-index: 20;
        }
        .ac-sel-rect {
          position: fixed;
          border-radius: 3.5px;
          background: rgba(224, 114, 146, 0.24);
          mix-blend-mode: multiply;
          pointer-events: none;
        }
        html.ac-dark .ac-sel-rect {
          background: rgba(218, 108, 140, 0.26);
          mix-blend-mode: normal;
        }
        .ac-flow mark.ac-hl {
          color: inherit !important;
          background: transparent !important;
          padding: 0 !important;
          margin: 0 !important;
          border: none !important;
          cursor: pointer;
        }
        #ac-hl-pop {
          position: fixed;
          z-index: 60;
          display: none;
          flex-direction: column;
          gap: 8px;
          padding: 7px 10px;
          border-radius: 10px;
          background: rgba(252, 249, 243, 0.96);
          border: 1px solid rgba(54, 47, 41, 0.12);
          box-shadow: 0 8px 24px rgba(0, 0, 0, 0.14);
          backdrop-filter: blur(14px);
          -webkit-backdrop-filter: blur(14px);
          font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
          font-size: 12px;
          color: #2f2924;
          user-select: none;
          -webkit-user-select: none;
        }
        html.ac-dark #ac-hl-pop {
          background: rgba(34, 33, 31, 0.96);
          border-color: rgba(255, 255, 255, 0.14);
          box-shadow: 0 10px 28px rgba(0, 0, 0, 0.45);
          color: #e6e3dc;
        }
        .ac-hl-row {
          display: flex;
          align-items: center;
          gap: 7px;
        }
        .ac-hl-dot {
          width: 18px;
          height: 18px;
          border-radius: 50%;
          border: 1.5px solid rgba(0, 0, 0, 0.14);
          cursor: pointer;
          padding: 0;
          transition: transform 110ms ease, box-shadow 110ms ease;
        }
        .ac-hl-dot:hover { transform: scale(1.12); }
        .ac-hl-dot.active { box-shadow: 0 0 0 2px var(--ac-heading); }
        .ac-hl-dot[data-c="pink"]   { background: #d96b8a; }
        .ac-hl-sep {
          width: 1px;
          height: 15px;
          background: rgba(128, 120, 110, 0.25);
          margin: 0 2px;
        }
        .ac-hl-btn {
          border: none;
          background: transparent;
          color: inherit;
          font-size: 11.5px;
          padding: 3px 7px;
          border-radius: 6px;
          cursor: pointer;
          white-space: nowrap;
        }
        .ac-hl-btn:hover { background: rgba(128, 120, 110, 0.14); }
        .ac-hl-btn.danger { color: #c94545; }
        .ac-hl-note-wrap {
          display: flex;
          align-items: center;
          gap: 6px;
        }
        .ac-hl-note-input {
          width: 210px;
          padding: 4px 8px;
          border-radius: 6px;
          border: 1px solid rgba(128, 120, 110, 0.28);
          background: rgba(255, 255, 255, 0.72);
          color: inherit;
          font-size: 12px;
          outline: none;
        }
        html.ac-dark .ac-hl-note-input {
          background: rgba(255, 255, 255, 0.08);
        }
        </style>
        <script id="acdian-epub-bridge">
        (function(){
          var state = {
            prefs: \(initialJSON),
            spreadIndex: 0,
            spreadCount: 1,
            totalCols: 1,
            isSpread: true,
            padX: 86,
            topY: 54,
            botY: 50,
            gap: 120,
            colW: 500,
            colStep: 620,
            frameW: 1120,
            frameH: 700,
            vw: 1280,
            vh: 800,
            chapters: [],
            chStartCol: [],
            animFrame: 0,
            flipping: false,
            wheelLockUntil: 0,
            wheelAccum: 0,
            chromeShown: false,
            chromeVisible: false,
            prefsRaf: 0,
            highlights: [],
            pendingSel: null,
            activeHlId: null
          };

          var post = function(msg){
            window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.acdianEpub && window.webkit.messageHandlers.acdianEpub.postMessage(msg);
          };

          var els = {};

          function ensureShell() {
            if (els.content) return;
            var body = document.body;
            if (!body) return;
            var viewport = document.getElementById('ac-epub-viewport');
            var frame = document.getElementById('ac-epub-frame');
            var content = document.getElementById('ac-epub-content');
            if (!viewport || !frame || !content) {
              content = document.createElement('div');
              content.id = 'ac-epub-content';
              content.className = 'ac-flow';
              while (body.firstChild) content.appendChild(body.firstChild);

              frame = document.createElement('div');
              frame.id = 'ac-epub-frame';
              frame.appendChild(content);

              viewport = document.createElement('div');
              viewport.id = 'ac-epub-viewport';
              viewport.appendChild(frame);
              body.appendChild(viewport);
            }

            var topTitle = document.createElement('div');
            topTitle.id = 'ac-top-title';

            var numLeft = document.createElement('div');
            numLeft.id = 'ac-num-left';
            numLeft.className = 'ac-page-num';

            var numRight = document.createElement('div');
            numRight.id = 'ac-num-right';
            numRight.className = 'ac-page-num';

            var rig = document.createElement('div');
            rig.id = 'ac-flip-rig';
            rig.innerHTML =
              '<div id="ac-under-left" class="ac-rig-under"><div class="ac-face-body"></div><div class="ac-rig-shadow" id="ac-sh-left"></div></div>' +
              '<div id="ac-under-right" class="ac-rig-under"><div class="ac-face-body"></div><div class="ac-rig-shadow" id="ac-sh-right"></div></div>' +
              '<div id="ac-rig-leaf">' +
                '<div id="ac-leaf-front" class="ac-leaf-face"><div class="ac-face-body"></div><div class="ac-face-shade" id="ac-sh-front"></div></div>' +
                '<div id="ac-leaf-back" class="ac-leaf-face"><div class="ac-face-body"></div><div class="ac-face-shade" id="ac-sh-back"></div></div>' +
              '</div>';

            var hlLayer = document.createElement('div');
            hlLayer.id = 'ac-hl-layer';

            var selLayer = document.createElement('div');
            selLayer.id = 'ac-sel-layer';

            var hlPop = document.createElement('div');
            hlPop.id = 'ac-hl-pop';

            body.appendChild(topTitle);
            body.appendChild(numLeft);
            body.appendChild(numRight);
            body.appendChild(hlLayer);
            body.appendChild(selLayer);
            body.appendChild(rig);
            body.appendChild(hlPop);

            els = {
              viewport: viewport,
              frame: frame,
              content: content,
              topTitle: topTitle,
              numLeft: numLeft,
              numRight: numRight,
              hlLayer: hlLayer,
              selLayer: selLayer,
              rig: rig,
              hlPop: hlPop,
              underLeft: document.getElementById('ac-under-left'),
              underRight: document.getElementById('ac-under-right'),
              shLeft: document.getElementById('ac-sh-left'),
              shRight: document.getElementById('ac-sh-right'),
              leaf: document.getElementById('ac-rig-leaf'),
              leafFront: document.getElementById('ac-leaf-front'),
              leafBack: document.getElementById('ac-leaf-back'),
              shFront: document.getElementById('ac-sh-front'),
              shBack: document.getElementById('ac-sh-back')
            };
            state.chapters = Array.prototype.slice.call(content.querySelectorAll('section.ac-chapter'));
          }

          function applyCSSVars() {
            var p = state.prefs;
            var r = document.documentElement.style;
            r.setProperty('--ac-bg', p.bg || '#EFE3CE');
            r.setProperty('--ac-ink', p.ink || '#362F29');
            r.setProperty('--ac-heading', p.heading || '#486B83');
            r.setProperty('--ac-muted', p.muted || '#8A7B68');
            r.setProperty('--ac-faint', p.faint || 'rgba(54,47,41,0.12)');
            r.setProperty('--ac-accent', p.accent || '#d93b86');
            r.setProperty('--ac-font', p.font || '"Songti SC", Georgia, serif');
            r.setProperty('--ac-font-size', (p.fontSize || 18) + 'px');
            r.setProperty('--ac-line-height', String(p.lineHeight || 1.92));
            r.setProperty('--ac-letter-spacing', (p.letterSpacing || 0) + 'em');
            r.setProperty('--ac-para-gap', (p.paragraphSpacing || 1.02) + 'em');
            r.setProperty('--ac-margin-x', (p.margin || 86) + 'px');
            r.setProperty('--ac-indent', p.indent ? '2em' : '0');
            r.setProperty('--ac-align', p.justify ? 'justify' : 'left');
            document.documentElement.classList.toggle('ac-dark', !!p.dark);
            document.documentElement.classList.toggle('ac-bold', !!p.bold);
            if (els.topTitle) els.topTitle.textContent = p.bookTitle || '';
          }

          function layoutContent(keepFraction) {
            ensureShell();
            if (!els.content) return;
            cancelFlip();
            var p = state.prefs;
            var paged = p.layout !== 'scroll';
            var vw = Math.max(320, window.innerWidth);
            var vh = Math.max(260, window.innerHeight);
            state.vw = vw;
            state.vh = vh;
            var spread = paged && p.layout === 'spread' && vw >= 980;
            state.isSpread = spread;
            document.documentElement.classList.toggle('ac-mode-paged', paged);
            document.documentElement.classList.toggle('ac-mode-scroll', !paged);

            var baseVMargin = p.verticalMargin || 96;
            if (!paged) {
              var scrollMargin = p.margin || 96;
              var scrollPadX = vw < 740 ? (scrollMargin <= 70 ? 24 : (scrollMargin >= 120 ? 52 : 36)) : Math.max(40, Math.round(scrollMargin * 0.72));
              var safeTopS = parseInt(getComputedStyle(document.documentElement).getPropertyValue('--ac-safe-top') || '0', 10) || 0;
              var safeBotS = parseInt(getComputedStyle(document.documentElement).getPropertyValue('--ac-safe-bottom') || '0', 10) || 0;
              var baseBandS = Math.max(safeTopS, safeBotS, vw < 740 ? 44 : 36);
              var vExtraS = baseVMargin <= 70 ? 18 : (baseVMargin >= 120 ? 52 : 34);
              var scrollPadY = baseBandS + vExtraS;
              document.documentElement.style.setProperty('--ac-scroll-pad-x', scrollPadX + 'px');
              document.documentElement.style.setProperty('--ac-scroll-pad-y', scrollPadY + 'px');
              els.frame.removeAttribute('style');
              els.content.removeAttribute('style');
              state.spreadIndex = 0;
              state.spreadCount = 1;
              state.totalCols = 1;
              if (typeof keepFraction === 'number' && keepFraction > 0) {
                var maxY = Math.max(0, document.documentElement.scrollHeight - vh);
                window.scrollTo(0, Math.round(maxY * keepFraction));
              }
              renderHighlightOverlay();
              reportMetrics();
              return;
            }

            var vExtra = baseVMargin <= 70 ? 12 : (baseVMargin >= 120 ? 38 : 24);
            var topY = 52 + vExtra;
            var botY = 44 + vExtra;
            if (vw < 740) {
              var rawSafeTop = parseInt(getComputedStyle(document.documentElement).getPropertyValue('--ac-safe-top') || '0', 10) || 0;
              var rawSafeBot = parseInt(getComputedStyle(document.documentElement).getPropertyValue('--ac-safe-bottom') || '0', 10) || 0;
              var safeTop = rawSafeTop > 0 ? rawSafeTop : (vh >= 780 ? 54 : 20);
              var safeBot = rawSafeBot > 0 ? rawSafeBot : (vh >= 780 ? 34 : 0);
              var gapHud = baseVMargin <= 70 ? 8 : (baseVMargin >= 120 ? 36 : 20);
              topY = safeTop + 42 + gapHud;
              botY = safeBot + 50 + gapHud;
              if (els.topTitle) {
                els.topTitle.style.top = Math.round(safeTop + 15) + 'px';
                els.topTitle.style.padding = '0 64px';
              }
              if (els.numLeft) {
                els.numLeft.style.bottom = Math.round(safeBot + 18) + 'px';
              }
            } else if (els.topTitle) {
              els.topTitle.style.padding = '0 160px';
            }
            var rawFrameH = Math.max(160, vh - topY - botY);
            var linePx = Math.max(12, (p.fontSize || 18) * (p.lineHeight || 1.92));
            var linesFit = Math.max(4, Math.floor(rawFrameH / linePx));
            var frameH = Math.round(linesFit * linePx);
            var extraSlack = Math.max(0, rawFrameH - frameH);
            if (extraSlack > 0) {
              var addTop = Math.floor(extraSlack / 2);
              topY += addTop;
              botY += (extraSlack - addTop);
            }
            var baseMargin = p.margin || 86;
            var padX, gap, colW, frameW;
            if (spread) {
              padX = Math.round(Math.max(40, Math.min(vw * 0.12, baseMargin * (vw / 1280))));
              var usable = vw - padX * 2;
              gap = Math.round(Math.max(68, Math.min(usable * 0.14, padX * 1.42)));
              if ((usable - gap) % 2 !== 0) gap += 1;
              colW = Math.max(180, (usable - gap) / 2);
              frameW = colW * 2 + gap;
            } else if (vw < 740) {
              var mobileMargin = baseMargin <= 70 ? 24 : (baseMargin >= 120 ? 52 : 36);
              padX = mobileMargin;
              colW = Math.max(180, vw - padX * 2);
              gap = 40;
              frameW = colW;
            } else {
              var targetCol = Math.min(680, vw - Math.max(64, baseMargin));
              colW = Math.max(220, Math.round(targetCol));
              padX = Math.floor((vw - colW) / 2);
              gap = 80;
              frameW = colW;
            }

            state.padX = padX;
            state.topY = topY;
            state.botY = botY;
            state.gap = gap;
            state.colW = colW;
            state.colStep = colW + gap;
            state.frameW = frameW;
            state.frameH = frameH;

            els.frame.style.left = padX + 'px';
            els.frame.style.top = topY + 'px';
            els.frame.style.width = frameW + 'px';
            els.frame.style.height = frameH + 'px';

            els.content.style.width = frameW + 'px';
            els.content.style.height = frameH + 'px';
            els.content.style.columnWidth = colW + 'px';
            els.content.style.columnGap = gap + 'px';
            els.content.style.transition = 'none';
            els.content.style.transform = 'translate3d(0, 0, 0)';

            var scrollW = els.content.scrollWidth;
            state.lastScrollW = scrollW;
            var totalCols = Math.max(1, Math.round((scrollW + gap) / state.colStep));
            state.totalCols = totalCols;
            state.spreadCount = spread ? Math.max(1, Math.ceil(totalCols / 2)) : totalCols;

            var frameLeft = els.frame.getBoundingClientRect().left;
            state.chStartCol = state.chapters.map(function(sec){
              var anchor = sec.firstElementChild || sec;
              var r = anchor.getBoundingClientRect();
              return Math.max(0, Math.min(totalCols - 1, Math.round((r.left - frameLeft) / state.colStep)));
            });

            if (typeof keepFraction === 'number') {
              var targetColIdx = Math.round(keepFraction * Math.max(0, totalCols - 1));
              state.spreadIndex = spread ? Math.floor(targetColIdx / 2) : targetColIdx;
            }
            state.spreadIndex = Math.max(0, Math.min(state.spreadCount - 1, state.spreadIndex));
            syncStaticSpread();
            reportMetrics();
          }

          function syncStaticSpread() {
            if (state.prefs.layout === 'scroll' || !els.content) return;
            clearSelOverlay();
            var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
            var x = -leftCol * state.colStep;
            els.content.style.transition = 'none';
            els.content.style.transform = 'translate3d(' + x + 'px, 0, 0)';
            updatePageNumbers(leftCol);
            renderHighlightOverlay();
          }

          function updatePageNumbers(leftCol) {
            if (!els.numLeft || !els.numRight) return;
            if (state.isSpread) {
              els.numLeft.style.left = (state.padX + state.colW / 2) + 'px';
              els.numLeft.textContent = String(leftCol + 1);
              els.numLeft.style.display = 'block';
              var rightCol = leftCol + 1;
              if (rightCol < state.totalCols) {
                els.numRight.style.left = (state.vw - state.padX - state.colW / 2) + 'px';
                els.numRight.textContent = String(rightCol + 1);
                els.numRight.style.display = 'block';
              } else {
                els.numRight.style.display = 'none';
              }
            } else {
              els.numLeft.style.left = (state.vw / 2) + 'px';
              els.numLeft.textContent = state.vw < 740 ? ((leftCol + 1) + ' / ' + state.totalCols) : String(leftCol + 1);
              els.numLeft.style.display = 'block';
              els.numRight.style.display = 'none';
            }
          }

          function chapterForCol(col) {
            var arr = state.chStartCol;
            if (!arr.length) return 0;
            var lo = 0, hi = arr.length - 1, ans = 0;
            while (lo <= hi) {
              var mid = (lo + hi) >> 1;
              if (arr[mid] <= col) { ans = mid; lo = mid + 1; }
              else hi = mid - 1;
            }
            return ans;
          }

          function populateFace(container, colIndex, isLeftHalf) {
            var holder = container.querySelector('.ac-face-body');
            if (!holder) return;
            holder.replaceChildren();
            if (colIndex < 0 || colIndex >= state.totalCols) return;
            var chIdx = chapterForCol(colIndex);
            var sec = state.chapters[chIdx];
            if (!sec) return;
            var localCol = Math.max(0, colIndex - state.chStartCol[chIdx]);

            var clip = document.createElement('div');
            clip.style.position = 'absolute';
            clip.style.top = state.topY + 'px';
            clip.style.height = state.frameH + 'px';
            clip.style.width = state.colW + 'px';
            clip.style.overflow = 'hidden';
            if (state.isSpread) {
              clip.style.left = (isLeftHalf ? state.padX : (state.gap / 2)) + 'px';
            } else {
              clip.style.left = state.padX + 'px';
            }

            var flow = document.createElement('div');
            flow.className = 'ac-flow';
            flow.style.width = state.colW + 'px';
            flow.style.height = state.frameH + 'px';
            flow.style.columnWidth = state.colW + 'px';
            flow.style.columnGap = state.gap + 'px';
            flow.style.columnFill = 'auto';
            flow.style.transform = 'translate3d(' + (-localCol * state.colStep) + 'px, 0, 0)';
            var clone = sec.cloneNode(true);
            clone.style.breakBefore = 'auto';
            clone.style.webkitColumnBreakBefore = 'auto';
            flow.appendChild(clone);
            clip.appendChild(flow);
            holder.appendChild(clip);

            var num = document.createElement('div');
            num.className = 'ac-face-num';
            num.textContent = String(colIndex + 1);
            if (state.isSpread) {
              num.style.left = (isLeftHalf ? (state.padX + state.colW / 2) : ((state.gap / 2) + state.colW / 2)) + 'px';
            } else {
              num.style.left = (state.vw / 2) + 'px';
            }
            holder.appendChild(num);
          }

          function setupFlipRig(fromSpread, toSpread) {
            var forward = toSpread > fromSpread;
            var halfW = state.vw / 2;
            if (state.isSpread) {
              els.underLeft.style.display = 'block';
              els.underLeft.style.left = '0px';
              els.underLeft.style.width = halfW + 'px';
              els.underRight.style.left = halfW + 'px';
              els.underRight.style.width = halfW + 'px';
              els.leaf.style.left = halfW + 'px';
              els.leaf.style.width = halfW + 'px';
              els.leafBack.style.display = 'block';

              if (forward) {
                var oL = fromSpread * 2, oR = oL + 1;
                var nL = toSpread * 2, nR = nL + 1;
                populateFace(els.underLeft, oL, true);
                populateFace(els.underRight, nR, false);
                populateFace(els.leafFront, oR, false);
                populateFace(els.leafBack, nL, true);
              } else {
                var curL = fromSpread * 2, curR = curL + 1;
                var prvL = toSpread * 2, prvR = prvL + 1;
                populateFace(els.underLeft, prvL, true);
                populateFace(els.underRight, curR, false);
                populateFace(els.leafFront, prvR, false);
                populateFace(els.leafBack, curL, true);
              }
            } else {
              els.underLeft.style.display = 'none';
              els.underRight.style.left = '0px';
              els.underRight.style.width = state.vw + 'px';
              els.leaf.style.left = '0px';
              els.leaf.style.width = state.vw + 'px';
              els.leafBack.style.display = 'none';

              if (forward) {
                populateFace(els.underRight, toSpread, false);
                populateFace(els.leafFront, fromSpread, false);
              } else {
                populateFace(els.underRight, fromSpread, false);
                populateFace(els.leafFront, toSpread, false);
              }
            }
            els.rig.style.display = 'block';
          }

          function renderFlipAngle(angleDeg) {
            var dark = !!state.prefs.dark;
            if (state.isSpread) {
              els.leaf.style.transform = 'rotateY(' + angleDeg.toFixed(2) + 'deg)';
              els.leaf.style.opacity = '1';
              var rad = Math.abs(angleDeg) * Math.PI / 180;
              var lift = Math.sin(rad);
              var cosV = Math.cos(rad);
              if (cosV >= 0) {
                var shAlpha = (lift * (dark ? 0.42 : 0.16)).toFixed(3);
                var reach = Math.round(18 + cosV * 82);
                els.shRight.style.opacity = '1';
                els.shRight.style.background = 'linear-gradient(90deg, rgba(0,0,0,' + shAlpha + ') 0%, rgba(0,0,0,0) ' + reach + '%)';
                els.shLeft.style.opacity = '0';
              } else {
                var lAlpha = (lift * (dark ? 0.42 : 0.16)).toFixed(3);
                var lReach = Math.round(18 + (-cosV) * 82);
                els.shLeft.style.opacity = '1';
                els.shLeft.style.background = 'linear-gradient(270deg, rgba(0,0,0,' + lAlpha + ') 0%, rgba(0,0,0,0) ' + lReach + '%)';
                els.shRight.style.opacity = '0';
              }
              var curlShade = (lift * (dark ? 0.28 : 0.11)).toFixed(3);
              var curlHi = (lift * (dark ? 0.08 : 0.22)).toFixed(3);
              els.shFront.style.opacity = '1';
              els.shFront.style.background = 'linear-gradient(90deg, rgba(0,0,0,' + curlShade + ') 0%, rgba(255,255,255,' + curlHi + ') 18%, rgba(0,0,0,0) 55%)';
              els.shBack.style.opacity = '1';
              els.shBack.style.background = 'linear-gradient(270deg, rgba(0,0,0,' + curlShade + ') 0%, rgba(255,255,255,' + curlHi + ') 18%, rgba(0,0,0,0) 55%)';
            } else {
              var clamped = Math.max(-112, Math.min(0, angleDeg));
              els.leaf.style.transform = 'rotateY(' + clamped.toFixed(2) + 'deg)';
              var t = Math.abs(clamped) / 112;
              els.leaf.style.opacity = String(t > 0.78 ? Math.max(0, 1 - (t - 0.78) / 0.22) : 1);
              var sAlpha = (Math.sin(t * Math.PI) * (dark ? 0.40 : 0.16)).toFixed(3);
              els.shRight.style.opacity = '1';
              els.shRight.style.background = 'linear-gradient(90deg, rgba(0,0,0,' + sAlpha + ') 0%, rgba(0,0,0,0) ' + Math.round(25 + (1 - t) * 70) + '%)';
            }
          }

          function cancelFlip() {
            if (state.animFrame) { cancelAnimationFrame(state.animFrame); state.animFrame = 0; }
            state.flipping = false;
            if (els.rig) els.rig.style.display = 'none';
          }

          function animateFlipAngle(fromDeg, toDeg, durationMs, onDone) {
            if (state.animFrame) cancelAnimationFrame(state.animFrame);
            state.flipping = true;
            var start = performance.now();
            function ease(t) {
              return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
            }
            function step(now) {
              var p = Math.min(1, Math.max(0, (now - start) / durationMs));
              var cur = fromDeg + (toDeg - fromDeg) * ease(p);
              renderFlipAngle(cur);
              if (p < 1) {
                state.animFrame = requestAnimationFrame(step);
              } else {
                state.animFrame = 0;
                state.flipping = false;
                onDone();
              }
            }
            state.animFrame = requestAnimationFrame(step);
          }

          function turnPage(delta, instant) {
            if (state.prefs.layout === 'scroll') {
              window.scrollBy({ top: Math.round(state.vh * 0.86) * (delta > 0 ? 1 : -1), behavior: instant ? 'auto' : 'smooth' });
              return;
            }
            var target = state.spreadIndex + (delta > 0 ? 1 : -1);
            if (target < 0 || target >= state.spreadCount) return;

            if (instant || state.flipping) {
              hideHighlightPopover();
              clearSelOverlay();
              window.getSelection()?.removeAllRanges();
              if (state.flipping) {
                state.flipping = false;
                post({ type: 'curlCancel' });
              }
              state.spreadIndex = target;
              syncStaticSpread();
              reportMetrics();
              return;
            }

            var anim = state.prefs.animation;
            if (anim === 'none') {
              state.spreadIndex = target;
              syncStaticSpread();
              reportMetrics();
              return;
            }
            if (anim === 'slide') {
              state.spreadIndex = target;
              var leftCol = state.isSpread ? target * 2 : target;
              els.content.style.transition = 'transform 240ms cubic-bezier(0.22, 1, 0.36, 1)';
              els.content.style.transform = 'translate3d(' + (-leftCol * state.colStep) + 'px, 0, 0)';
              updatePageNumbers(leftCol);
              reportMetrics();
              return;
            }

            var fromSpread = state.spreadIndex;
            hideHighlightPopover();
            clearSelOverlay();
            window.getSelection()?.removeAllRanges();
            state.flipping = true;
            post({
              type: 'curlTurn',
              forward: delta > 0,
              originSpread: fromSpread,
              targetSpread: target,
              isSpread: state.isSpread,
              isDark: !!state.prefs.dark
            });
          }

          window.acdianEpubPreviewSpread = function(target) {
            state.spreadIndex = Math.max(0, Math.min(state.spreadCount - 1, target));
            syncStaticSpread();
          };

          window.acdianEpubFinishCurl = function(target, report) {
            state.flipping = false;
            state.spreadIndex = Math.max(0, Math.min(state.spreadCount - 1, target));
            syncStaticSpread();
            if (report) reportMetrics();
          };

          function clearSelOverlay() {
            if (els.selLayer) els.selLayer.replaceChildren();
          }

          function visibleOverlayBounds() {
            if (state.prefs.layout !== 'scroll' && els.frame) {
              return els.frame.getBoundingClientRect();
            }
            return { left: -10, top: -10, right: state.vw + 10, bottom: state.vh + 10 };
          }

          function buildUniformRects(rawRects, fontSize, bounds) {
            var filtered = [];
            for (var i = 0; i < rawRects.length; i++) {
              var r = rawRects[i];
              if (r.width < 1 || r.height < 1) continue;
              if (r.right <= bounds.left + 1 || r.left >= bounds.right - 1) continue;
              if (r.bottom <= bounds.top + 1 || r.top >= bounds.bottom - 1) continue;
              filtered.push({ left: r.left, right: r.right, top: r.top, bottom: r.bottom });
            }
            var merged = [];
            for (var j = 0; j < filtered.length; j++) {
              var cur = filtered[j];
              var prev = merged.length ? merged[merged.length - 1] : null;
              if (prev && Math.abs(prev.top - cur.top) < 4 && Math.abs((prev.bottom - prev.top) - (cur.bottom - cur.top)) < 6 && cur.left <= prev.right + 3 && cur.left >= prev.left - 2) {
                prev.left = Math.min(prev.left, cur.left);
                prev.right = Math.max(prev.right, cur.right);
                prev.top = Math.min(prev.top, cur.top);
                prev.bottom = Math.max(prev.bottom, cur.bottom);
              } else {
                merged.push(cur);
              }
            }
            var fs = fontSize || state.prefs.fontSize || 18;
            var pad = 2.5;
            var out = [];
            for (var k = 0; k < merged.length; k++) {
              var m = merged[k];
              var mh = m.bottom - m.top;
              var gh = Math.min(mh, fs * 1.04);
              var midY = mh > fs * 1.06 ? (m.top + mh * 0.52) : ((m.top + m.bottom) * 0.5);
              out.push({
                left: m.left - pad,
                top: midY - gh * 0.5 - pad,
                width: (m.right - m.left) + pad * 2,
                height: gh + pad * 2
              });
            }
            return out;
          }

          function renderHighlightOverlay() {
            if (!els.hlLayer || !els.content) return;
            var marks = els.content.querySelectorAll('mark.ac-hl');
            if (!marks.length) {
              els.hlLayer.replaceChildren();
              return;
            }
            var bounds = visibleOverlayBounds();
            var groups = {};
            var order = [];
            for (var i = 0; i < marks.length; i++) {
              var mk = marks[i];
              var hid = mk.getAttribute('data-hl-id') || ('_' + i);
              if (!groups[hid]) {
                var fs = parseFloat(getComputedStyle(mk).fontSize) || state.prefs.fontSize || 18;
                groups[hid] = { id: hid, fs: fs, rects: [] };
                order.push(groups[hid]);
              }
              var rects = mk.getClientRects();
              for (var j = 0; j < rects.length; j++) groups[hid].rects.push(rects[j]);
            }
            var frag = document.createDocumentFragment();
            for (var g = 0; g < order.length; g++) {
              var grp = order[g];
              var boxes = buildUniformRects(grp.rects, grp.fs, bounds);
              var isFlash = state.flashHlId && state.flashHlId === grp.id;
              for (var b = 0; b < boxes.length; b++) {
                var bx = boxes[b];
                var div = document.createElement('div');
                div.className = isFlash ? 'ac-hl-rect ac-hl-flash' : 'ac-hl-rect';
                div.style.left = bx.left.toFixed(1) + 'px';
                div.style.top = bx.top.toFixed(1) + 'px';
                div.style.width = bx.width.toFixed(1) + 'px';
                div.style.height = bx.height.toFixed(1) + 'px';
                frag.appendChild(div);
              }
            }
            els.hlLayer.replaceChildren(frag);
          }

          var touchSelTimer = null;
          function renderSelOverlay() {
            if (!els.selLayer) return;
            var sel = window.getSelection && window.getSelection();
            if (!sel || sel.isCollapsed || sel.rangeCount === 0) {
              els.selLayer.replaceChildren();
              if (touchSelTimer) { clearTimeout(touchSelTimer); touchSelTimer = null; }
              if (state.pendingSel) hideHighlightPopover();
              return;
            }
            var range = sel.getRangeAt(0);
            var startEl = range.startContainer.nodeType === 1 ? range.startContainer : range.startContainer.parentElement;
            if (!startEl || !startEl.closest || !startEl.closest('#ac-epub-content')) {
              els.selLayer.replaceChildren();
              return;
            }
            if (state.prefs.layout !== 'scroll' && els.frame) {
              var rr = range.getBoundingClientRect();
              var fb = els.frame.getBoundingClientRect();
              if (rr.width > 0 && rr.height > 0 && (rr.right < fb.left + 2 || rr.left > fb.right - 2)) {
                var curLeftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
                var deltaCols = Math.floor((rr.left - fb.left + 6) / state.colStep);
                var targetCol = Math.max(0, Math.min(state.totalCols - 1, curLeftCol + deltaCols));
                var targetSpread = state.isSpread ? Math.floor(targetCol / 2) : targetCol;
                if (targetSpread !== state.spreadIndex) {
                  state.spreadIndex = targetSpread;
                  var x = -(state.isSpread ? targetSpread * 2 : targetSpread) * state.colStep;
                  els.content.style.transition = 'none';
                  els.content.style.transform = 'translate3d(' + x + 'px, 0, 0)';
                  updatePageNumbers(state.isSpread ? targetSpread * 2 : targetSpread);
                  renderHighlightOverlay();
                  reportMetrics();
                }
              }
            }
            var fs = parseFloat(getComputedStyle(startEl).fontSize) || state.prefs.fontSize || 18;
            var boxes = buildUniformRects(range.getClientRects(), fs, visibleOverlayBounds());
            var frag = document.createDocumentFragment();
            for (var i = 0; i < boxes.length; i++) {
              var bx = boxes[i];
              var box = document.createElement('div');
              box.className = 'ac-sel-rect';
              box.style.left = bx.left.toFixed(1) + 'px';
              box.style.top = bx.top.toFixed(1) + 'px';
              box.style.width = bx.width.toFixed(1) + 'px';
              box.style.height = bx.height.toFixed(1) + 'px';
              frag.appendChild(box);
            }
            els.selLayer.replaceChildren(frag);
          }

          window.acdianEpubHighlightSelection = function() {
            var s = window.getSelection && window.getSelection();
            if (!s || s.isCollapsed || s.rangeCount === 0) return false;
            var info = chapterOffsetsForRange(s.getRangeAt(0));
            if (!info || !info.text.trim().length) return false;
            s.removeAllRanges();
            clearSelOverlay();
            hideHighlightPopover();
            post({
              type: 'highlightAdd',
              chapterIndex: info.chapterIndex,
              startOffset: info.startOffset,
              endOffset: info.endOffset,
              contextPrefix: info.contextPrefix || '',
              pageNumber: info.pageNumber,
              text: info.text,
              color: 'pink',
              note: ''
            });
            return true;
          };

          document.addEventListener('selectionchange', renderSelOverlay);

          function hideHighlightPopover() {
            state.pendingSel = null;
            state.activeHlId = null;
            if (els.hlPop) els.hlPop.style.display = 'none';
          }

          function positionPopover(rect) {
            if (!els.hlPop || !rect) return;
            els.hlPop.style.display = 'flex';
            var pw = els.hlPop.offsetWidth || 220;
            var ph = els.hlPop.offsetHeight || 38;
            var left = Math.max(14, Math.min(state.vw - pw - 14, rect.left + rect.width / 2 - pw / 2));
            var top = rect.top - ph - 10;
            if (top < 14) top = Math.min(state.vh - ph - 14, rect.bottom + 10);
            els.hlPop.style.left = Math.round(left) + 'px';
            els.hlPop.style.top = Math.round(top) + 'px';
          }

          function chapterOffsetsForRange(range) {
            var startNode = range.startContainer;
            var el = startNode.nodeType === 1 ? startNode : startNode.parentElement;
            var sec = el && el.closest ? el.closest('section.ac-chapter') : null;
            if (!sec) return null;
            var endEl = range.endContainer.nodeType === 1 ? range.endContainer : range.endContainer.parentElement;
            var endSec = endEl && endEl.closest ? endEl.closest('section.ac-chapter') : null;
            if (endSec !== sec) return null;
            var chIdx = parseInt(sec.getAttribute('data-chapter') || '0', 10);
            var pre = document.createRange();
            pre.selectNodeContents(sec);
            pre.setEnd(range.startContainer, range.startOffset);
            var preText = pre.toString();
            var startOff = preText.length;
            var text = range.toString();
            var endOff = startOff + text.length;
            var block = el && el.closest ? el.closest('p, li, blockquote, div') : sec;
            var prefixRaw = '';
            if (block && sec.contains(block)) {
              var pRange = document.createRange();
              pRange.selectNodeContents(block);
              pRange.setEnd(range.startContainer, range.startOffset);
              prefixRaw = pRange.toString();
            } else {
              prefixRaw = preText.slice(-16);
            }
            prefixRaw = prefixRaw.replace(/[\\r\\n]+/g, ' ').replace(/^\\s+/, '');
            var lastStop = Math.max(prefixRaw.lastIndexOf('。'), prefixRaw.lastIndexOf('！'), prefixRaw.lastIndexOf('？'), prefixRaw.lastIndexOf('. '), prefixRaw.lastIndexOf('! '), prefixRaw.lastIndexOf('? '));
            if (lastStop >= 0) prefixRaw = prefixRaw.slice(lastStop + 1).replace(/^\\s+/, '');
            if (prefixRaw.length > 10) prefixRaw = prefixRaw.slice(-10);
            var rect = range.getBoundingClientRect();
            var colIdx = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
            if (state.isSpread && rect && rect.left + rect.width / 2 >= state.vw / 2) {
              colIdx = Math.min(state.totalCols - 1, colIdx + 1);
            }
            return {
              chapterIndex: chIdx,
              startOffset: startOff,
              endOffset: endOff,
              contextPrefix: prefixRaw,
              text: text,
              pageNumber: colIdx + 1,
              rect: rect
            };
          }

          function unwrapAllHighlights() {
            if (!els.content) return;
            var marks = els.content.querySelectorAll('mark.ac-hl');
            for (var i = 0; i < marks.length; i++) {
              var m = marks[i];
              var parent = m.parentNode;
              if (!parent) continue;
              while (m.firstChild) parent.insertBefore(m.firstChild, m);
              parent.removeChild(m);
              parent.normalize();
            }
          }

          function wrapRangeInSection(sec, startOff, endOff, hlId, color) {
            var walker = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT, null);
            var pos = 0;
            var segments = [];
            var node;
            while ((node = walker.nextNode())) {
              var len = node.nodeValue ? node.nodeValue.length : 0;
              var nextPos = pos + len;
              if (nextPos > startOff && pos < endOff) {
                segments.push({
                  node: node,
                  s: Math.max(0, startOff - pos),
                  e: Math.min(len, endOff - pos)
                });
              }
              pos = nextPos;
              if (pos >= endOff) break;
            }
            for (var i = segments.length - 1; i >= 0; i--) {
              var seg = segments[i];
              var target = seg.node;
              if (seg.e < target.nodeValue.length) target.splitText(seg.e);
              if (seg.s > 0) target = target.splitText(seg.s);
              if (!target.nodeValue) continue;
              var mark = document.createElement('mark');
              mark.className = 'ac-hl';
              mark.setAttribute('data-hl-id', hlId);
              mark.setAttribute('data-color', 'pink');
              target.parentNode.insertBefore(mark, target);
              mark.appendChild(target);
            }
          }

          function renderAllHighlights() {
            unwrapAllHighlights();
            for (var i = 0; i < state.highlights.length; i++) {
              var h = state.highlights[i];
              var sec = document.getElementById('ac-ch-' + h.chapterIndex);
              if (!sec) continue;
              wrapRangeInSection(sec, h.startOffset, h.endOffset, h.id, 'pink');
            }
            renderHighlightOverlay();
          }

          window.acdianEpubSetHighlights = function(list) {
            ensureShell();
            state.highlights = Array.isArray(list) ? list : [];
            renderAllHighlights();
          };

          window.acdianEpubJumpHighlight = function(hlId) {
            ensureShell();
            var mark = els.content && els.content.querySelector('mark.ac-hl[data-hl-id="' + hlId + '"]');
            if (!mark) return;
            if (state.prefs.layout === 'scroll') {
              mark.scrollIntoView({ behavior: 'smooth', block: 'center' });
            } else {
              els.content.style.transition = 'none';
              els.content.style.transform = 'translate3d(0, 0, 0)';
              var frameLeft = els.frame.getBoundingClientRect().left;
              var col = Math.max(0, Math.min(state.totalCols - 1, Math.floor((mark.getBoundingClientRect().left - frameLeft + 6) / state.colStep)));
              state.spreadIndex = state.isSpread ? Math.floor(col / 2) : col;
              syncStaticSpread();
              reportMetrics();
            }
            state.flashHlId = hlId;
            renderHighlightOverlay();
            setTimeout(function(){
              if (state.flashHlId === hlId) {
                state.flashHlId = null;
                renderHighlightOverlay();
              }
            }, 1500);
          };

          function uiLabel(key, fallback) {
            return (state.prefs.ui && state.prefs.ui[key]) || fallback;
          }

          function showSelectionPopover(selInfo) {
            if ('ontouchstart' in window) return;
            state.pendingSel = selInfo;
            state.activeHlId = null;
            var pop = els.hlPop;
            if (!pop) return;
            pop.innerHTML =
              '<div class="ac-hl-row">' +
                '<button class="ac-hl-btn" data-act="highlight">' + uiLabel('highlight', 'Highlight') + '</button>' +
                '<span class="ac-hl-sep"></span>' +
                '<button class="ac-hl-btn" data-act="copy">' + uiLabel('copy', 'Copy') + '</button>' +
              '</div>';
            positionPopover(selInfo.rect);
          }

          function showExistingHighlightPopover(hlId, rect) {
            var exists = false;
            for (var i = 0; i < state.highlights.length; i++) {
              if (state.highlights[i].id === hlId) { exists = true; break; }
            }
            if (!exists) return;
            state.pendingSel = null;
            state.activeHlId = hlId;
            var pop = els.hlPop;
            if (!pop) return;
            pop.innerHTML =
              '<div class="ac-hl-row">' +
                '<button class="ac-hl-btn" data-act="copy">' + uiLabel('copy', 'Copy') + '</button>' +
                '<span class="ac-hl-sep"></span>' +
                '<button class="ac-hl-btn danger" data-act="delete">' + uiLabel('delete', 'Delete') + '</button>' +
              '</div>';
            positionPopover(rect);
          }

          function dismissPopoverOutside(e) {
            if (els.hlPop && els.hlPop.contains(e.target)) {
              e.stopPropagation();
              return;
            }
            if (els.hlPop && els.hlPop.style.display !== 'none') {
              hideHighlightPopover();
            }
          }
          document.addEventListener('mousedown', dismissPopoverOutside, true);
          document.addEventListener('touchstart', dismissPopoverOutside, { capture: true, passive: true });

          document.addEventListener('click', function(e){
            if (els.hlPop && els.hlPop.contains(e.target)) {
              var dot = e.target.closest && e.target.closest('.ac-hl-dot');
              if (dot) {
                var color = 'pink';
                if (state.pendingSel) {
                  var info = state.pendingSel;
                  window.getSelection()?.removeAllRanges();
                  hideHighlightPopover();
                  post({
                    type: 'highlightAdd',
                    chapterIndex: info.chapterIndex,
                    startOffset: info.startOffset,
                    endOffset: info.endOffset,
                    contextPrefix: info.contextPrefix || '',
                    pageNumber: info.pageNumber,
                    text: info.text,
                    color: color,
                    note: ''
                  });
                } else if (state.activeHlId) {
                  var curId = state.activeHlId;
                  var inp = els.hlPop.querySelector('.ac-hl-note-input');
                  post({ type: 'highlightUpdate', id: curId, color: color, note: inp ? inp.value : '' });
                  hideHighlightPopover();
                }
                return;
              }
              var btn = e.target.closest && e.target.closest('.ac-hl-btn');
              if (btn) {
                var act = btn.getAttribute('data-act');
                if (act === 'highlight' && state.pendingSel) {
                  var infoH = state.pendingSel;
                  window.getSelection()?.removeAllRanges();
                  hideHighlightPopover();
                  post({
                    type: 'highlightAdd',
                    chapterIndex: infoH.chapterIndex,
                    startOffset: infoH.startOffset,
                    endOffset: infoH.endOffset,
                    contextPrefix: infoH.contextPrefix || '',
                    pageNumber: infoH.pageNumber,
                    text: infoH.text,
                    color: 'pink',
                    note: ''
                  });
                } else if (act === 'copy' && state.pendingSel) {
                  post({ type: 'copyText', text: state.pendingSel.text });
                  window.getSelection()?.removeAllRanges();
                  hideHighlightPopover();
                } else if (act === 'lookup' && state.pendingSel) {
                  post({ type: 'lookupText', text: state.pendingSel.text });
                  window.getSelection()?.removeAllRanges();
                  hideHighlightPopover();
                } else if (act === 'share' && state.pendingSel) {
                  post({ type: 'shareText', text: state.pendingSel.text });
                  window.getSelection()?.removeAllRanges();
                  hideHighlightPopover();
                } else if (act === 'copy' && state.activeHlId) {
                  var foundText = '';
                  for (var hi = 0; hi < state.highlights.length; hi++) {
                    if (state.highlights[hi].id === state.activeHlId) { foundText = state.highlights[hi].text || ''; break; }
                  }
                  if (foundText) post({ type: 'copyText', text: foundText });
                  hideHighlightPopover();
                } else if (act === 'delete' && state.activeHlId) {
                  post({ type: 'highlightDelete', id: state.activeHlId });
                  hideHighlightPopover();
                }
                return;
              }
              return;
            }
            var mark = e.target && e.target.closest ? e.target.closest('mark.ac-hl') : null;
            if (mark) {
              var sel = window.getSelection && window.getSelection();
              if (!sel || sel.isCollapsed) {
                var hid = mark.getAttribute('data-hl-id');
                if (hid) {
                  e.stopPropagation();
                  if ('ontouchstart' in window) {
                    var hlText = '';
                    for (var k = 0; k < state.highlights.length; k++) {
                      if (state.highlights[k].id === hid) { hlText = state.highlights[k].text || ''; break; }
                    }
                    post({ type: 'highlightTap', id: hid, text: hlText });
                  } else {
                    showExistingHighlightPopover(hid, mark.getBoundingClientRect(), false);
                  }
                  return;
                }
              }
            }
          });

          function currentFraction() {
            if (state.prefs.layout === 'scroll') {
              var maxY = Math.max(1, document.documentElement.scrollHeight - state.vh);
              return Math.min(1, Math.max(0, window.scrollY / maxY));
            }
            if (state.totalCols <= 1) return 0;
            var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
            return Math.min(1, Math.max(0, leftCol / Math.max(1, state.totalCols - 1)));
          }

          function currentChapterIndex() {
            if (state.prefs.layout === 'scroll') {
              var y = window.scrollY + 120;
              var ans = 0;
              for (var i = 0; i < state.chapters.length; i++) {
                if (state.chapters[i].offsetTop <= y) ans = i;
                else break;
              }
              return ans;
            }
            var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
            return chapterForCol(leftCol);
          }

          function reportMetrics() {
            var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
            post({
              type: 'metrics',
              pageIndex: leftCol,
              pageCount: state.totalCols,
              chapterIndex: currentChapterIndex(),
              fraction: currentFraction()
            });
          }

          window.acdianEpubTurn = function(delta, instant) { turnPage(delta, !!instant); };

          window.acdianEpubSetTitleCenterY = function(centerY) {
            if (!els.topTitle || typeof centerY !== 'number' || centerY <= 0) return;
            els.topTitle.style.top = Math.round(centerY - 7) + 'px';
          };

          window.acdianEpubSetSafeArea = function(topPx, botPx) {
            var r = document.documentElement.style;
            var nt = Math.round(topPx || 0);
            var nb = Math.round(botPx || 0);
            var ct = parseInt(r.getPropertyValue('--ac-safe-top') || '0', 10) || 0;
            var cb = parseInt(r.getPropertyValue('--ac-safe-bottom') || '0', 10) || 0;
            if (Math.abs(nt - ct) <= 1 && Math.abs(nb - cb) <= 1) return;
            r.setProperty('--ac-safe-top', nt + 'px');
            r.setProperty('--ac-safe-bottom', nb + 'px');
            if (resizeTimer) clearTimeout(resizeTimer);
            resizeTimer = setTimeout(function(){ resizeTimer = null; layoutContent(currentFraction()); }, 90);
          };

          window.acdianEpubSetChromeVisible = function(visible) {
            state.chromeVisible = !!visible;
            document.documentElement.classList.toggle('ac-chrome-shown', state.chromeVisible);
          };

          window.acdianEpubHandleTap = function(xRatio, yRatio) {
            var sel = window.getSelection && window.getSelection();
            if (sel && !sel.isCollapsed) return;
            if (typeof yRatio === 'number') {
              var hit = document.elementFromPoint(xRatio * state.vw, yRatio * state.vh);
              if (hit && hit.closest && hit.closest('#ac-hl-pop, mark.ac-hl, a[href]')) return;
            }
            if (els.hlPop && els.hlPop.style.display !== 'none') {
              hideHighlightPopover();
              return;
            }
            if (state.chromeVisible) {
              post({ type: 'toggleChrome' });
              return;
            }
            if (state.prefs.layout !== 'scroll') {
              if (xRatio >= 0.72) { turnPage(1); return; }
              if (xRatio <= 0.28) { turnPage(-1); return; }
            }
            post({ type: 'toggleChrome' });
          };

          window.acdianEpubCanPanTurn = function() {
            if (state.prefs.layout === 'scroll' || state.flipping) return false;
            var sel = window.getSelection && window.getSelection();
            if (sel && !sel.isCollapsed) return false;
            return true;
          };

          window.acdianEpubBeginPan = function(forward) {
            if (state.prefs.layout === 'scroll' || state.flipping) return null;
            var sel = window.getSelection && window.getSelection();
            if (sel && !sel.isCollapsed) return null;
            var target = state.spreadIndex + (forward ? 1 : -1);
            if (target < 0 || target >= state.spreadCount) return null;
            hideHighlightPopover();
            clearSelOverlay();
            state.flipping = true;
            return {
              originSpread: state.spreadIndex,
              targetSpread: target,
              isSpread: state.isSpread,
              isDark: !!state.prefs.dark
            };
          };

          window.acdianEpubApplyPrefs = function(nextPrefs) {
            var frac = currentFraction();
            state.prefs = Object.assign({}, state.prefs, nextPrefs || {});
            applyCSSVars();
            if (state.prefsRaf) cancelAnimationFrame(state.prefsRaf);
            state.prefsRaf = requestAnimationFrame(function(){
              state.prefsRaf = 0;
              layoutContent(frac);
            });
          };

          window.acdianEpubRefreshFonts = function(fontCSS) {
            var styleEl = document.getElementById('acdian-epub-fonts');
            if (styleEl && typeof fontCSS === 'string') styleEl.textContent = fontCSS;
            var frac = currentFraction();
            applyCSSVars();
            if (els.content) {
              els.content.style.fontFamily = '';
              void els.content.offsetHeight;
            }
            layoutContent(frac);
          };

          window.acdianEpubJumpElement = function(elId) {
            ensureShell();
            cancelFlip();
            var el = document.getElementById(elId);
            if (!el) return;
            if (state.prefs.layout === 'scroll') {
              el.scrollIntoView({ behavior: 'auto', block: 'start' });
              reportMetrics();
              return;
            }
            els.content.style.transition = 'none';
            els.content.style.transform = 'translate3d(0, 0, 0)';
            var frameLeft = els.frame.getBoundingClientRect().left;
            var target = el.classList.contains('ac-chapter') ? (el.firstElementChild || el) : el;
            var col = Math.max(0, Math.min(state.totalCols - 1, Math.floor((target.getBoundingClientRect().left - frameLeft + 6) / state.colStep)));
            state.spreadIndex = state.isSpread ? Math.floor(col / 2) : col;
            syncStaticSpread();
            reportMetrics();
          };

          window.acdianEpubJumpFraction = function(fraction) {
            ensureShell();
            cancelFlip();
            layoutContent(Math.min(1, Math.max(0, fraction)));
          };

          function init() {
            ensureShell();
            var p = state.prefs || {};
            var r = document.documentElement.style;
            if (typeof p.safeTop === 'number' && p.safeTop > 0) r.setProperty('--ac-safe-top', Math.round(p.safeTop) + 'px');
            if (typeof p.safeBot === 'number' && p.safeBot > 0) r.setProperty('--ac-safe-bottom', Math.round(p.safeBot) + 'px');
            state.chromeVisible = !!p.chromeVisible;
            document.documentElement.classList.toggle('ac-chrome-shown', state.chromeVisible);
            applyCSSVars();
            var startFrac = (typeof p.initialFraction === 'number' && p.initialFraction > 0) ? Math.min(1, p.initialFraction) : 0;
            layoutContent(startFrac);
            var imgs = els.content ? els.content.querySelectorAll('img') : [];
            var imgTimer = null;
            var onImgLoad = function(){
              if (imgTimer) clearTimeout(imgTimer);
              imgTimer = setTimeout(function(){
                imgTimer = null;
                if (!els.content) return;
                if (state.prefs.layout === 'scroll' || Math.abs(els.content.scrollWidth - (state.lastScrollW || 0)) >= 2) {
                  layoutContent(currentFraction());
                }
              }, 350);
            };
            for (var i = 0; i < imgs.length; i++) {
              if (!imgs[i].complete) {
                imgs[i].addEventListener('load', onImgLoad, { once: true });
              }
            }
            requestAnimationFrame(function(){ post({ type: 'ready' }); });
          }

          if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
          else init();

          var resizeTimer = null;
          window.addEventListener('resize', function(){
            if (resizeTimer) clearTimeout(resizeTimer);
            resizeTimer = setTimeout(function(){ layoutContent(currentFraction()); }, 90);
          });

          var scrollTimer = null;
          window.addEventListener('scroll', function(){
            if (state.prefs.layout !== 'scroll') return;
            renderSelOverlay();
            renderHighlightOverlay();
            if (scrollTimer) clearTimeout(scrollTimer);
            scrollTimer = setTimeout(reportMetrics, 160);
          }, { passive: true });

          window.addEventListener('mousemove', function(e){
            var nearTop = e.clientY <= 52;
            if (nearTop !== state.chromeShown) {
              state.chromeShown = nearTop;
              post({ type: 'chromeHover', show: nearTop });
            }
          }, { passive: true });

          window.addEventListener('wheel', function(e){
            if (state.prefs.layout === 'scroll') return;
            e.preventDefault();
            var now = performance.now();
            if (now < state.wheelLockUntil || state.flipping) return;
            var primary = Math.abs(e.deltaX) >= Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
            state.wheelAccum += primary;
            if (Math.abs(state.wheelAccum) >= 32) {
              var dir = state.wheelAccum > 0 ? 1 : -1;
              state.wheelAccum = 0;
              state.wheelLockUntil = now + 440;
              turnPage(dir);
            }
          }, { passive: false });

          var drag = null;
          document.addEventListener('mousedown', function(e){
            if (els.hlPop && els.hlPop.contains(e.target)) return;
            if (e.button !== 0 || state.prefs.layout === 'scroll' || state.flipping) return;
            if (e.target && e.target.closest && e.target.closest('a[href], mark.ac-hl')) return;
            var ratio = e.clientX / Math.max(1, state.vw);
            if (ratio < 0.78 && ratio > 0.22) return;
            var forward = ratio >= 0.78;
            var target = state.spreadIndex + (forward ? 1 : -1);
            if (target < 0 || target >= state.spreadCount) return;
            drag = {
              startX: e.clientX,
              startY: e.clientY,
              origin: state.spreadIndex,
              forward: forward,
              target: target,
              startedRig: false,
              progress: forward ? 0 : 1
            };
          });

          window.addEventListener('mousemove', function(e){
            if (!drag) return;
            var dx = e.clientX - drag.startX;
            if (!drag.startedRig) {
              if (Math.hypot(dx, e.clientY - drag.startY) < 6) return;
              if (state.prefs.animation !== 'curl') return;
              drag.startedRig = true;
              state.flipping = true;
              hideHighlightPopover();
              window.getSelection()?.removeAllRanges();
              post({
                type: 'curlDragStart',
                forward: drag.forward,
                originSpread: drag.origin,
                targetSpread: drag.target,
                isSpread: state.isSpread,
                isDark: !!state.prefs.dark
              });
            }
            var span = Math.max(220, state.vw * 0.64);
            var p = drag.forward ? Math.min(1, Math.max(0, -dx / span)) : Math.min(1, Math.max(0, dx / span));
            var yNorm = (e.clientY / Math.max(1, state.vh)) - 0.5;
            var angle = Math.max(-0.24, Math.min(0.24, -yNorm * 0.42));
            drag.progress = drag.forward ? p : (1 - p);
            post({ type: 'curlDragMove', progress: drag.progress, angle: angle });
          });

          window.addEventListener('mouseup', function(e){
            if (drag) {
              var d = drag;
              drag = null;
              if (!d.startedRig) {
                var sel = window.getSelection && window.getSelection();
                if (sel && !sel.isCollapsed) {
                  var info0 = chapterOffsetsForRange(sel.getRangeAt(0));
                  if (info0 && info0.text.trim().length > 0) showSelectionPopover(info0);
                  return;
                }
                if (Math.hypot(e.clientX - d.startX, e.clientY - d.startY) < 6) {
                  turnPage(d.forward ? 1 : -1);
                }
                return;
              }
              var moved = d.forward ? d.progress : (1 - d.progress);
              var commit = moved >= 0.22;
              post({
                type: 'curlDragEnd',
                commit: commit,
                forward: d.forward,
                originSpread: d.origin,
                targetSpread: d.target
              });
              return;
            }
            if (els.hlPop && els.hlPop.contains(e.target)) return;
            setTimeout(function(){
              var sel2 = window.getSelection && window.getSelection();
              if (!sel2 || sel2.isCollapsed || sel2.rangeCount === 0) return;
              var range = sel2.getRangeAt(0);
              var info = chapterOffsetsForRange(range);
              if (info && info.text.trim().length > 0) {
                showSelectionPopover(info);
              }
            }, 10);
          });

          document.addEventListener('click', function(e){
            var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
            if (!a) return;
            var href = a.getAttribute('href');
            if (!href) return;
            if (/^https?:\\/\\//i.test(href) || /^mailto:/i.test(href)) {
              e.preventDefault();
              post({ type: 'external', href: href });
              return;
            }
            if (href.startsWith('#')) {
              e.preventDefault();
              var fromCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
              post({ type: 'internalJump', fromPage: fromCol + 1, fromFraction: currentFraction() });
              window.acdianEpubJumpElement(href.slice(1));
              return;
            }
          }, true);

          document.addEventListener('keydown', function(e){
            if (e.metaKey || e.ctrlKey || e.altKey) return;
            var sel = window.getSelection && window.getSelection();
            if (sel && !sel.isCollapsed) return;
            var fast = !!e.repeat || state.flipping;
            if (e.key === 'ArrowRight' || e.key === 'PageDown' || (e.key === ' ' && !e.shiftKey)) {
              if (state.prefs.layout !== 'scroll' || e.key === 'ArrowRight') { e.preventDefault(); turnPage(1, fast); }
            } else if (e.key === 'ArrowLeft' || e.key === 'PageUp' || (e.key === ' ' && e.shiftKey)) {
              if (state.prefs.layout !== 'scroll' || e.key === 'ArrowLeft') { e.preventDefault(); turnPage(-1, fast); }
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
        case "ttc": return "font/collection"
        case "otf": return "font/otf"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        default: return "application/octet-stream"
        }
    }
}

struct EPUBRibbonSwallowtail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = min(2.2, rect.width * 0.25)
        p.move(to:CGPoint(x:rect.minX + r,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.maxX - r,y:rect.minY))
        p.addQuadCurve(to:CGPoint(x:rect.maxX,y:rect.minY + r),control:CGPoint(x:rect.maxX,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.maxX,y:rect.maxY))
        p.addLine(to:CGPoint(x:rect.midX,y:rect.maxY - rect.height * 0.28))
        p.addLine(to:CGPoint(x:rect.minX,y:rect.maxY))
        p.addLine(to:CGPoint(x:rect.minX,y:rect.minY + r))
        p.addQuadCurve(to:CGPoint(x:rect.minX + r,y:rect.minY),control:CGPoint(x:rect.minX,y:rect.minY))
        p.closeSubpath()
        return p
    }
}

struct EPUBBookmarkRibbonScrubber: View {
    @Binding var value: Double
    let pageNumber: Int
    let pageCount: Int
    let accent: Color
    let inkColor: Color
    let isDark: Bool
    var trackWidth: CGFloat = 104
    var showPercentage: Bool = true
    @State private var dragging = false
    @State private var hovering = false

    var body: some View {
        let clamped = min(1,max(0,value))
        let active = dragging || hovering
        return HStack(spacing:9) {
            GeometryReader { geo in
                let w = max(1,geo.size.width)
                let thumbW: CGFloat = 9
                let travel = max(1,w - thumbW)
                let x = travel * CGFloat(clamped)
                ZStack(alignment:.leading) {
                    Capsule()
                        .fill(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10))
                        .frame(height:2.2)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors:[accent.opacity(0.62),accent],
                                startPoint:.leading,
                                endPoint:.trailing
                            )
                        )
                        .frame(width:max(2,x + thumbW * 0.5),height:2.2)

                    EPUBRibbonSwallowtail()
                        .fill(
                            LinearGradient(
                                colors:[accent,accent.opacity(0.84)],
                                startPoint:.top,
                                endPoint:.bottom
                            )
                        )
                        .overlay(
                            EPUBRibbonSwallowtail()
                                .stroke(Color.white.opacity(isDark ? 0.22 : 0.35),lineWidth:0.5)
                        )
                        .frame(width:thumbW,height:active ? 15 : 13)
                        .shadow(color:accent.opacity(active ? 0.42 : 0.24),radius:active ? 4 : 2,y:1.5)
                        .offset(x:x,y:0)
                        .animation(.easeOut(duration:0.14),value:active)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance:0)
                        .onChanged { g in
                            dragging = true
                            let next = min(1,max(0,Double((g.location.x - thumbW * 0.5) / travel)))
                            value = next
                        }
                        .onEnded { _ in
                            dragging = false
                        }
                )
            }
            .frame(width:trackWidth,height:24)
            .onHover { hovering = $0 }
            .overlay(alignment:.bottom) {
                if dragging && pageCount > 1 {
                    Text("\(pageNumber) / \(pageCount)")
                        .font(.system(size:10,weight:.medium).monospacedDigit())
                        .foregroundStyle(isDark ? Color(white:0.92) : Color(red:0.22,green:0.18,blue:0.15))
                        .padding(.horizontal,7)
                        .padding(.vertical,3)
                        .background(
                            (isDark ? Color(red:0.18,green:0.18,blue:0.17) : Color(red:0.98,green:0.95,blue:0.90)).opacity(0.96),
                            in:Capsule()
                        )
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10),lineWidth:0.5))
                        .shadow(color:.black.opacity(0.14),radius:6,y:2)
                        .offset(y:24)
                        .transition(.opacity)
                }
            }

            if showPercentage {
                Text("\(Int((clamped * 100).rounded()))%")
                    .font(.system(size:11.5,weight:.medium,design:.serif).italic().monospacedDigit())
                    .foregroundStyle(inkColor)
                    .frame(minWidth:30,alignment:.trailing)
            }
        }
    }
}

#if os(macOS)
final class EPUBHostView: NSView {
    let webView: WKWebView
    let curlView: EPUBPageCurlView
    var onKeyTurn: ((Int, Bool) -> Void)?
    private var keyMonitor: Any?

    init(configuration: WKWebViewConfiguration) {
        self.webView = WKWebView(frame:.zero,configuration:configuration)
        self.curlView = EPUBPageCurlView(frame:.zero)
        super.init(frame:.zero)
        webView.setValue(false,forKey:"drawsBackground")
        webView.autoresizingMask = [.width,.height]
        curlView.autoresizingMask = [.width,.height]
        addSubview(webView)
        addSubview(curlView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        guard window != nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, let win = self.window, win.isKeyWindow, win.attachedSheet == nil else { return event }
            if event.modifierFlags.intersection([.command,.control,.option]).isEmpty == false { return event }
            if win.firstResponder is NSTextView { return event }
            let code = event.keyCode
            let shift = event.modifierFlags.contains(.shift)
            if code == 124 || code == 121 || (code == 49 && !shift) {
                self.onKeyTurn?(1,event.isARepeat)
                return nil
            }
            if code == 123 || code == 116 || (code == 49 && shift) {
                self.onKeyTurn?(-1,event.isARepeat)
                return nil
            }
            return event
        }
    }

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    override func layout() {
        super.layout()
        webView.frame = bounds
        curlView.frame = bounds
    }
}

struct EPUBWebView: NSViewRepresentable {
    let book: EPUBBook
    let jumpSignal: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)
    let turnSignal: (id: Int, delta: Int)
    let highlightsJSON: String
    let uiLabels: [String:String]
    let titleCenterY: CGFloat
    let prefs: EPUBPreferences
    let systemDark: Bool
    let accentHex: String
    let onMetrics: (Int, Int, Int, Double) -> Void
    let onChromeHover: (Bool) -> Void
    let onHighlightAdd: (String?, Int, Int, Int, String, Int, String, EPUBHighlightColor, String) -> Void
    let onHighlightUpdate: (String, EPUBHighlightColor, String) -> Void
    let onHighlightDelete: (String) -> Void
    let onHighlightCopyLink: (String) -> Void
    let onOpenNotes: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent:self) }

    func makeNSView(context: Context) -> EPUBHostView {
        let config = WKWebViewConfiguration()
        let handler = EPUBSchemeHandler()
        handler.bookRoot = book.extractedRoot
        handler.prefs = prefs
        handler.systemDark = systemDark
        handler.accentHex = accentHex
        handler.bookTitle = book.title
        handler.uiLabels = uiLabels
        context.coordinator.schemeHandler = handler
        config.setURLSchemeHandler(handler,forURLScheme:"acdian-epub")
        config.userContentController.add(context.coordinator,name:"acdianEpub")
        let host = EPUBHostView(configuration:config)
        host.webView.navigationDelegate = context.coordinator
        host.onKeyTurn = { [weak coord = context.coordinator] delta, isRepeat in
            coord?.handleKeyTurn(delta:delta,isRepeat:isRepeat)
        }
        context.coordinator.webView = host.webView
        context.coordinator.curlView = host.curlView
        context.coordinator.loadBookIfNeeded(book:book,initialJump:jumpSignal)
        return host
    }

    func updateNSView(_ host: EPUBHostView, context: Context) {
        let c = context.coordinator
        c.parent = self
        c.schemeHandler?.bookRoot = book.extractedRoot
        c.schemeHandler?.prefs = prefs
        c.schemeHandler?.systemDark = systemDark
        c.schemeHandler?.accentHex = accentHex
        c.schemeHandler?.bookTitle = book.title
        c.schemeHandler?.uiLabels = uiLabels
        let loaded = c.loadBookIfNeeded(book:book,initialJump:jumpSignal)
        if !loaded {
            if c.lastPrefs != prefs || c.lastSystemDark != systemDark || c.lastAccent != accentHex || c.lastUILabels != uiLabels {
                c.lastPrefs = prefs
                c.lastSystemDark = systemDark
                c.lastAccent = accentHex
                c.lastUILabels = uiLabels
                if let json = c.schemeHandler?.prefsJSON() {
                    host.webView.evaluateJavaScript("window.acdianEpubApplyPrefs && window.acdianEpubApplyPrefs(\(json))")
                }
            }
            if c.lastHighlightsJSON != highlightsJSON {
                c.lastHighlightsJSON = highlightsJSON
                c.pushHighlights(highlightsJSON)
            }
            if abs(c.lastTitleCenterY - titleCenterY) > 0.5 {
                c.lastTitleCenterY = titleCenterY
                c.pushTitleCenterY(titleCenterY)
            }
            if c.lastJumpID != jumpSignal.id {
                c.lastJumpID = jumpSignal.id
                c.applyJump(jumpSignal)
            }
            if c.lastTurnID != turnSignal.id {
                c.lastTurnID = turnSignal.id
                if turnSignal.delta != 0 {
                    host.webView.evaluateJavaScript("window.acdianEpubTurn && window.acdianEpubTurn(\(turnSignal.delta))")
                }
            }
        }
    }

    static func dismantleNSView(_ host: EPUBHostView, coordinator: Coordinator) {
        host.curlView.hideAndRelease()
        host.webView.configuration.userContentController.removeScriptMessageHandler(forName:"acdianEpub")
        host.webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: EPUBWebView
        weak var webView: WKWebView?
        weak var curlView: EPUBPageCurlView?
        var schemeHandler: EPUBSchemeHandler?
        var loadedBookRoot: URL?
        var pendingJumpAfterReady: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)?
        var lastPrefs: EPUBPreferences
        var lastSystemDark: Bool
        var lastAccent: String
        var lastUILabels: [String:String]
        var lastHighlightsJSON: String
        var lastTitleCenterY: CGFloat
        var lastJumpID: Int
        var lastTurnID: Int

        private var curlSessionID = 0
        private var dragReady = false
        private var dragLatestProgress: Float?
        private var dragLatestAngle: Float = -0.10
        private var dragPendingEnd: (commit: Bool, forward: Bool, origin: Int, target: Int)?

        init(parent: EPUBWebView) {
            self.parent = parent
            self.lastPrefs = parent.prefs
            self.lastSystemDark = parent.systemDark
            self.lastAccent = parent.accentHex
            self.lastUILabels = parent.uiLabels
            self.lastHighlightsJSON = parent.highlightsJSON
            self.lastTitleCenterY = parent.titleCenterY
            self.lastJumpID = parent.jumpSignal.id
            self.lastTurnID = parent.turnSignal.id
        }

        @discardableResult
        func loadBookIfNeeded(book: EPUBBook, initialJump: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)) -> Bool {
            if loadedBookRoot == book.extractedRoot { return false }
            loadedBookRoot = book.extractedRoot
            pendingJumpAfterReady = initialJump
            lastPrefs = parent.prefs
            lastSystemDark = parent.systemDark
            lastAccent = parent.accentHex
            lastUILabels = parent.uiLabels
            lastHighlightsJSON = parent.highlightsJSON
            lastTitleCenterY = parent.titleCenterY
            lastJumpID = initialJump.id
            lastTurnID = parent.turnSignal.id
            curlView?.hideAndRelease()
            if let url = URL(string:"acdian-epub://book/\(book.unifiedHTMLPath)") {
                webView?.load(URLRequest(url:url))
            }
            return true
        }

        func pushHighlights(_ json: String) {
            webView?.evaluateJavaScript("window.acdianEpubSetHighlights && window.acdianEpubSetHighlights(\(json))")
        }

        func pushTitleCenterY(_ y: CGFloat) {
            webView?.evaluateJavaScript("window.acdianEpubSetTitleCenterY && window.acdianEpubSetTitleCenterY(\(Double(y)))")
        }

        func applyJump(_ jump: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)) {
            if let hlID = jump.highlightID, !hlID.isEmpty {
                let escaped = hlID.replacingOccurrences(of:"'",with:"\\'")
                webView?.evaluateJavaScript("window.acdianEpubJumpHighlight && window.acdianEpubJumpHighlight('\(escaped)')")
            } else if let elID = jump.elementID, !elID.isEmpty {
                let escaped = elID.replacingOccurrences(of:"'",with:"\\'")
                webView?.evaluateJavaScript("window.acdianEpubJumpElement && window.acdianEpubJumpElement('\(escaped)')")
            } else if let frac = jump.fraction {
                webView?.evaluateJavaScript("window.acdianEpubJumpFraction && window.acdianEpubJumpFraction(\(frac))")
            }
        }

        func handleKeyTurn(delta: Int, isRepeat: Bool) {
            let curlActive = !(curlView?.isHidden ?? true)
            let instant = isRepeat || curlActive
            if instant {
                curlSessionID += 1
                curlView?.hideAndRelease()
            }
            webView?.evaluateJavaScript("window.acdianEpubTurn && window.acdianEpubTurn(\(delta), \(instant ? "true" : "false"))")
        }

        private func handleCurlTurn(forward: Bool, target: Int, isSpread: Bool, isDark: Bool) {
            guard let webView, let curlView, curlView.isReady else {
                webView?.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                return
            }
            curlSessionID += 1
            let sid = curlSessionID
            webView.takeSnapshot(with:nil) { [weak self] curImg, _ in
                guard let self, self.curlSessionID == sid, let curImg, let curTex = curlView.makeTexture(from:curImg) else {
                    webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                    return
                }
                curlView.prepare(front:curTex,back:curTex,initialProgress:0,angle:0,isSpread:isSpread,isDark:isDark)
                webView.evaluateJavaScript("window.acdianEpubPreviewSpread && window.acdianEpubPreviewSpread(\(target))") { [weak self] _, _ in
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.018) { [weak self] in
                        guard let self, self.curlSessionID == sid else { return }
                        webView.takeSnapshot(with:nil) { [weak self] destImg, _ in
                            guard let self, self.curlSessionID == sid, let destImg, let destTex = curlView.makeTexture(from:destImg) else {
                                curlView.hideAndRelease()
                                webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                                return
                            }
                            let front = forward ? curTex : destTex
                            let back = forward ? destTex : curTex
                            let startP: Float = forward ? 0.0 : 1.0
                            let endP: Float = forward ? 1.0 : 0.0
                            let angle: Float = forward ? -0.11 : 0.09
                            curlView.prepare(front:front,back:back,initialProgress:startP,angle:angle,isSpread:isSpread,isDark:isDark)
                            curlView.animate(to:endP,duration:0.48) { [weak self] in
                                guard let self, self.curlSessionID == sid else { return }
                                curlView.hideAndRelease()
                                webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                            }
                        }
                    }
                }
            }
        }

        private func handleCurlDragStart(forward: Bool, origin: Int, target: Int, isSpread: Bool, isDark: Bool) {
            guard let webView, let curlView, curlView.isReady else { return }
            curlSessionID += 1
            let sid = curlSessionID
            dragReady = false
            dragLatestProgress = forward ? 0.0 : 1.0
            dragLatestAngle = forward ? -0.10 : 0.08
            dragPendingEnd = nil
            webView.takeSnapshot(with:nil) { [weak self] curImg, _ in
                guard let self, self.curlSessionID == sid, let curImg, let curTex = curlView.makeTexture(from:curImg) else { return }
                curlView.prepare(front:curTex,back:curTex,initialProgress:0,angle:0,isSpread:isSpread,isDark:isDark)
                webView.evaluateJavaScript("window.acdianEpubPreviewSpread && window.acdianEpubPreviewSpread(\(target))") { [weak self] _, _ in
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.018) { [weak self] in
                        guard let self, self.curlSessionID == sid else { return }
                        webView.takeSnapshot(with:nil) { [weak self] destImg, _ in
                            guard let self, self.curlSessionID == sid, let destImg, let destTex = curlView.makeTexture(from:destImg) else {
                                curlView.hideAndRelease()
                                webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(origin), false)")
                                return
                            }
                            let front = forward ? curTex : destTex
                            let back = forward ? destTex : curTex
                            let initP = self.dragLatestProgress ?? (forward ? 0.0 : 1.0)
                            curlView.prepare(front:front,back:back,initialProgress:initP,angle:self.dragLatestAngle,isSpread:isSpread,isDark:isDark)
                            self.dragReady = true
                            if let pending = self.dragPendingEnd {
                                self.dragPendingEnd = nil
                                self.finishCurlDrag(commit:pending.commit,forward:pending.forward,origin:pending.origin,target:pending.target,sid:sid)
                            }
                        }
                    }
                }
            }
        }

        private func finishCurlDrag(commit: Bool, forward: Bool, origin: Int, target: Int, sid: Int) {
            guard let webView, let curlView else { return }
            let endP: Float = commit ? (forward ? 1.0 : 0.0) : (forward ? 0.0 : 1.0)
            let curP = dragLatestProgress ?? (forward ? 0.0 : 1.0)
            let dur = max(0.16, Double(abs(endP - curP)) * 0.42)
            curlView.animate(to:endP,duration:dur) { [weak self] in
                guard let self, self.curlSessionID == sid else { return }
                if commit {
                    curlView.hideAndRelease()
                    webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                } else {
                    webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(origin), false)") { [weak self] _, _ in
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.016) { [weak self] in
                            guard let self, self.curlSessionID == sid else { return }
                            curlView.hideAndRelease()
                        }
                    }
                }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String:Any], let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                pushHighlights(lastHighlightsJSON)
                pushTitleCenterY(lastTitleCenterY)
                if let jump = pendingJumpAfterReady {
                    pendingJumpAfterReady = nil
                    applyJump(jump)
                }
            case "metrics":
                let pIdx = body["pageIndex"] as? Int ?? 0
                let pCnt = max(1,body["pageCount"] as? Int ?? 1)
                let chIdx = body["chapterIndex"] as? Int ?? 0
                let frac = body["fraction"] as? Double ?? 0
                parent.onMetrics(pIdx,pCnt,chIdx,frac)
            case "chromeHover":
                if let show = body["show"] as? Bool {
                    parent.onChromeHover(show)
                }
            case "curlCancel":
                curlSessionID += 1
                curlView?.hideAndRelease()
            case "curlTurn":
                let forward = body["forward"] as? Bool ?? true
                let target = body["targetSpread"] as? Int ?? 0
                let isSpread = body["isSpread"] as? Bool ?? true
                let isDark = body["isDark"] as? Bool ?? false
                handleCurlTurn(forward:forward,target:target,isSpread:isSpread,isDark:isDark)
            case "curlDragStart":
                let forward = body["forward"] as? Bool ?? true
                let origin = body["originSpread"] as? Int ?? 0
                let target = body["targetSpread"] as? Int ?? 0
                let isSpread = body["isSpread"] as? Bool ?? true
                let isDark = body["isDark"] as? Bool ?? false
                handleCurlDragStart(forward:forward,origin:origin,target:target,isSpread:isSpread,isDark:isDark)
            case "curlDragMove":
                let p = Float(body["progress"] as? Double ?? 0)
                let angle = Float(body["angle"] as? Double ?? -0.10)
                dragLatestProgress = p
                dragLatestAngle = angle
                if dragReady {
                    curlView?.updateInteractive(progress:p,angle:angle)
                }
            case "curlDragEnd":
                let commit = body["commit"] as? Bool ?? false
                let forward = body["forward"] as? Bool ?? true
                let origin = body["originSpread"] as? Int ?? 0
                let target = body["targetSpread"] as? Int ?? 0
                if dragReady {
                    finishCurlDrag(commit:commit,forward:forward,origin:origin,target:target,sid:curlSessionID)
                } else {
                    dragPendingEnd = (commit,forward,origin,target)
                }
            case "highlightAdd":
                let customID = body["id"] as? String
                let chIdx = body["chapterIndex"] as? Int ?? 0
                let startOff = body["startOffset"] as? Int ?? 0
                let endOff = body["endOffset"] as? Int ?? 0
                let ctxPrefix = body["contextPrefix"] as? String ?? ""
                let pageNum = body["pageNumber"] as? Int ?? 1
                let text = body["text"] as? String ?? ""
                let colorRaw = body["color"] as? String ?? "pink"
                let color = EPUBHighlightColor(rawValue:colorRaw) ?? .pink
                let note = body["note"] as? String ?? ""
                parent.onHighlightAdd(customID,chIdx,startOff,endOff,ctxPrefix,pageNum,text,color,note)
            case "highlightUpdate":
                if let id = body["id"] as? String {
                    let color = EPUBHighlightColor(rawValue:body["color"] as? String ?? "pink") ?? .pink
                    let note = body["note"] as? String ?? ""
                    parent.onHighlightUpdate(id,color,note)
                }
            case "highlightDelete":
                if let id = body["id"] as? String {
                    parent.onHighlightDelete(id)
                }
            case "highlightCopyLink":
                if let id = body["id"] as? String {
                    parent.onHighlightCopyLink(id)
                }
            case "copyText":
                if let text = body["text"] as? String {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text,forType:.string)
                }
            case "openNotes":
                parent.onOpenNotes()
            case "external":
                if let href = body["href"] as? String, let url = URL(string:href) {
                    NSWorkspace.shared.open(url)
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
    @State private var overallFraction: Double = 0
    @State private var jumpSignal: (id: Int, elementID: String?, fraction: Double?, highlightID: String?) = (0, nil, nil, nil)
    @State private var turnSignal: (id: Int, delta: Int) = (0, 0)
    @State private var highlights: [EPUBHighlight] = []
    enum SidePanel { case toc, highlights }
    @State private var activePanel: SidePanel? = nil
    @State private var showAppearance = false
    @State private var showCustomizeTheme = false
    @State private var topBarHovered = false
    @State private var webNearTop = false
    @State private var hideChromeTask: DispatchWorkItem?
    @State private var trafficCenterY: CGFloat = 20
    @State private var trafficRightX: CGFloat = 68
    @State private var trafficLeftX: CGFloat = 14
    @State private var tocFilter = ""
    @State private var prefs = EPUBPreferences.load()

    private var accentHex: String {
        let ns = NSColor(model.accentColor).usingColorSpace(.sRGB) ?? NSColor(red:0.85,green:0.23,blue:0.53,alpha:1)
        return String(format:"#%02x%02x%02x",Int(ns.redComponent * 255),Int(ns.greenComponent * 255),Int(ns.blueComponent * 255))
    }

    private var readerBackground: Color {
        switch prefs.theme {
        case .paper: return Color(red:0.937,green:0.890,blue:0.808)
        case .auto: return Color.canvas
        case .white: return .white
        case .night: return Color(red:0.078,green:0.078,blue:0.075)
        }
    }

    private var showTopControls: Bool {
        !model.focusMode && (topBarHovered || webNearTop || activePanel != nil || showAppearance || showCustomizeTheme)
    }

    private var localeID: String { model.language.rawValue }

    var body: some View {
        ZStack {
            if let book {
                ZStack(alignment:.topLeading) {
                    EPUBWebView(
                        book:book,
                        jumpSignal:jumpSignal,
                        turnSignal:turnSignal,
                        highlightsJSON:EPUBHighlightStore.jsonString(for:highlights),
                        uiLabels:[
                            "note": model.localized("批注"),
                            "copy": model.localized("复制"),
                            "copyLink": model.localized("复制链接"),
                            "notes": model.localized("书摘"),
                            "delete": model.localized("删除"),
                            "notePlaceholder": model.localized("添加批注（回车保存）")
                        ],
                        titleCenterY:trafficCenterY,
                        prefs:prefs,
                        systemDark:scheme == .dark,
                        accentHex:accentHex,
                        onMetrics:{ pIdx, pCnt, chIdx, frac in
                            pageIndex = pIdx
                            pageCount = pCnt
                            chapterIndex = chIdx
                            overallFraction = frac
                            persistProgress(book:book,fraction:frac)
                        },
                        onChromeHover:{ near in
                            hideChromeTask?.cancel()
                            if near {
                                if !webNearTop {
                                    withAnimation(.easeOut(duration:0.20)) { webNearTop = true }
                                }
                            } else {
                                let work = DispatchWorkItem {
                                    withAnimation(.easeOut(duration:0.24)) { webNearTop = false }
                                }
                                hideChromeTask = work
                                DispatchQueue.main.asyncAfter(deadline:.now() + 0.42,execute:work)
                            }
                        },
                        onHighlightAdd:{ customID, chIdx, startOff, endOff, ctxPrefix, pageNum, text, color, note in
                            guard let root = model.index?.root else { return }
                            let chTitle = (chIdx >= 0 && chIdx < book.chapters.count) ? book.chapters[chIdx].title : ""
                            let hlID = customID ?? ("hl_" + String(UUID().uuidString.prefix(8)).lowercased())
                            let item = EPUBHighlight(
                                id:hlID,
                                bookRelativePath:relativePath,
                                chapterIndex:chIdx,
                                chapterTitle:chTitle,
                                pageNumber:pageNum,
                                startOffset:startOff,
                                endOffset:endOff,
                                contextPrefix:ctxPrefix,
                                text:text,
                                note:note,
                                color:color,
                                createdAt:Date()
                            )
                            let res = EPUBHighlightStore.upsert(item,bookTitle:book.title,author:book.author,root:root)
                            highlights = res.highlights
                            model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                        },
                        onHighlightUpdate:{ id, color, note in
                            guard let root = model.index?.root, var existing = highlights.first(where: { $0.id == id }) else { return }
                            existing.color = color
                            existing.note = note
                            let res = EPUBHighlightStore.upsert(existing,bookTitle:book.title,author:book.author,root:root)
                            highlights = res.highlights
                            model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                        },
                        onHighlightDelete:{ id in
                            guard let root = model.index?.root else { return }
                            let res = EPUBHighlightStore.delete(id:id,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root)
                            highlights = res.highlights
                            model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                        },
                        onHighlightCopyLink:{ id in
                            let label = "《\(book.title)》"
                            let link = EPUBHighlightStore.deepLink(bookRelativePath:relativePath,highlightID:id,label:label)
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(link,forType:.string)
                        },
                        onOpenNotes:{
                            model.openBookNotes(bookTitle:book.title,bookRelativePath:relativePath,author:book.author)
                        }
                    )
                    .frame(maxWidth:.infinity,maxHeight:.infinity)

                    topAutoHideBar(book:book)
                        .opacity(showTopControls ? 1 : 0)
                        .allowsHitTesting(showTopControls)
                        .animation(.easeOut(duration:0.18),value:showTopControls)

                    if let panel = activePanel {
                        floatingPanel(panel:panel,book:book)
                            .padding(.leading,20)
                            .padding(.top,56)
                            .padding(.bottom,20)
                            .transition(.opacity.combined(with:.move(edge:.leading)))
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
        .onAppear {
            measureTrafficLights()
            setWindowTrafficLights(visible:showTopControls,animated:false)
            DispatchQueue.main.async { measureTrafficLights() }
        }
        .onDisappear {
            hideChromeTask?.cancel()
            setWindowTrafficLights(visible:true,animated:false)
        }
        .onChange(of:model.fullScreen) { _, _ in
            DispatchQueue.main.async { measureTrafficLights() }
        }
        .onChange(of:showTopControls) { _, visible in
            measureTrafficLights()
            setWindowTrafficLights(visible:visible,animated:true)
        }
        .onChange(of:prefs) { _, updated in updated.save() }
        .sheet(isPresented:$showCustomizeTheme) {
            customizeThemeSheet
        }
        .onChange(of:model.anchor) { _, next in
            if next.hasPrefix("hl=") {
                let hlID = String(next.dropFirst(3))
                jumpSignal = (jumpSignal.id + 1, nil, nil, hlID)
                model.anchor = ""
            }
        }
        .task(id:url) {
            loadError = nil
            do {
                let root = model.index?.root
                let relPath = relativePath
                let (loaded, loadedHighlights) = try await Task.detached(priority:.userInitiated) {
                    let parsed = try EPUBParser.openBook(at:url)
                    var hl: [EPUBHighlight] = []
                    if let root {
                        BookStore.syncProgressFromVault(root:root)
                        hl = EPUBHighlightStore.load(bookRelativePath:relPath,root:root)
                    }
                    return (parsed, hl)
                }.value
                highlights = loadedHighlights
                let anchorHL: String? = model.anchor.hasPrefix("hl=") ? String(model.anchor.dropFirst(3)) : nil
                if anchorHL != nil { model.anchor = "" }
                let saved = BookStore.progress(for:relativePath)
                let startFrac: Double
                if let saved {
                    if saved.chapterCount == 1000 {
                        startFrac = saved.scrollFraction
                    } else {
                        startFrac = saved.overallFraction
                    }
                } else {
                    startFrac = 0
                }
                overallFraction = startFrac
                if let anchorHL {
                    jumpSignal = (jumpSignal.id + 1, nil, nil, anchorHL)
                } else {
                    jumpSignal = (jumpSignal.id + 1, nil, startFrac > 0.001 ? startFrac : nil, nil)
                }
                book = loaded
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    private func measureTrafficLights() {
        guard !model.fullScreen,
              let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }),
              let contentView = window.contentView,
              let close = window.standardWindowButton(.closeButton),
              let zoom = window.standardWindowButton(.zoomButton) else {
            trafficCenterY = 22
            trafficLeftX = 16
            trafficRightX = 68
            return
        }
        let closeRect = close.convert(close.bounds,to:contentView)
        let zoomRect = zoom.convert(zoom.bounds,to:contentView)
        let topDist = contentView.isFlipped ? closeRect.midY : (contentView.bounds.height - closeRect.midY)
        if topDist > 6 && topDist < 48 {
            trafficCenterY = topDist.rounded()
        }
        if closeRect.minX > 2 && closeRect.minX < 40 {
            trafficLeftX = closeRect.minX.rounded()
        }
        if zoomRect.maxX > 40 && zoomRect.maxX < 120 {
            trafficRightX = zoomRect.maxX.rounded()
        }
    }

    private func setWindowTrafficLights(visible: Bool, animated: Bool) {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
        let alpha: CGFloat = visible ? 1 : 0
        let types: [NSWindow.ButtonType] = [.closeButton,.miniaturizeButton,.zoomButton]
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                for t in types { window.standardWindowButton(t)?.animator().alphaValue = alpha }
            }
        } else {
            for t in types { window.standardWindowButton(t)?.alphaValue = alpha }
        }
    }

    private func topAutoHideBar(book: EPUBBook) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        let fg: Color = isDarkTheme ? Color(white:0.88) : Color(red:0.22,green:0.18,blue:0.15)
        let subFg: Color = isDarkTheme ? Color(white:0.62) : Color(red:0.46,green:0.40,blue:0.34)
        let pillBg: Color = isDarkTheme
            ? Color(red:0.18,green:0.18,blue:0.17).opacity(0.88)
            : Color(red:0.975,green:0.945,blue:0.895).opacity(0.90)
        let pillBorder: Color = isDarkTheme ? Color.white.opacity(0.12) : Color.black.opacity(0.10)

        let pillHeight: CGFloat = 30
        let topPad = max(4, trafficCenterY - pillHeight / 2)
        let leftPad = model.fullScreen ? max(16, trafficLeftX) : (trafficRightX + 16)
        let rightPad = max(16, trafficLeftX + 2)

        return HStack(spacing:10) {
            HStack(spacing:2) {
                Button {
                    model.openBookLibrary()
                } label: {
                    Image(systemName:"chevron.left")
                        .font(.system(size:12.5,weight:.semibold))
                        .foregroundStyle(fg)
                        .frame(width:30,height:26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.localized("书库"))

                Button {
                    withAnimation(.easeOut(duration:0.18)) {
                        activePanel = activePanel == .toc ? nil : .toc
                    }
                } label: {
                    Image(systemName:"list.bullet")
                        .font(.system(size:13,weight:.medium))
                        .foregroundStyle(activePanel == .toc ? model.accentColor : fg)
                        .frame(width:30,height:26)
                        .background(activePanel == .toc ? Color.primary.opacity(0.09) : Color.clear,in:Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.localized("目录"))

                Button {
                    withAnimation(.easeOut(duration:0.18)) {
                        activePanel = activePanel == .highlights ? nil : .highlights
                    }
                } label: {
                    Image(systemName:"text.badge.star")
                        .font(.system(size:13,weight:.medium))
                        .foregroundStyle(activePanel == .highlights ? model.accentColor : fg)
                        .frame(width:30,height:26)
                        .background(activePanel == .highlights ? Color.primary.opacity(0.09) : Color.clear,in:Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.localized("高亮与笔记"))
            }
            .padding(.horizontal,4)
            .frame(height:pillHeight)
            .background(pillBg,in:Capsule())
            .overlay(Capsule().strokeBorder(pillBorder,lineWidth:0.6))
            .shadow(color:.black.opacity(isDarkTheme ? 0.32 : 0.08),radius:8,y:2)

            Spacer()

            HStack(spacing:10) {
                if pageCount > 1 {
                    EPUBBookmarkRibbonScrubber(
                        value:Binding(
                            get:{ overallFraction },
                            set:{ next in
                                overallFraction = next
                                jumpSignal = (jumpSignal.id + 1, nil, next, nil)
                            }
                        ),
                        pageNumber:pageIndex + 1,
                        pageCount:pageCount,
                        accent:model.accentColor,
                        inkColor:subFg,
                        isDark:isDarkTheme,
                        trackWidth:104
                    )
                    .padding(.leading,10)

                    Rectangle().fill(pillBorder).frame(width:0.6,height:14)
                }

                Button { showAppearance.toggle() } label: {
                    Text("Aa")
                        .font(.editorial(13,weight:.semibold))
                        .foregroundStyle(showAppearance ? model.accentColor : fg)
                        .frame(width:32,height:26)
                        .background(showAppearance ? Color.primary.opacity(0.09) : Color.clear,in:Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.localized("字体与排版"))
                .popover(isPresented:$showAppearance,arrowEdge:.bottom) {
                    appearancePopover
                }
            }
            .padding(.horizontal,4)
            .frame(height:pillHeight)
            .background(pillBg,in:Capsule())
            .overlay(Capsule().strokeBorder(pillBorder,lineWidth:0.6))
            .shadow(color:.black.opacity(isDarkTheme ? 0.32 : 0.08),radius:8,y:2)
        }
        .padding(.leading,leftPad)
        .padding(.trailing,rightPad)
        .padding(.top,topPad)
        .padding(.bottom,8)
        .onHover { inside in
            hideChromeTask?.cancel()
            topBarHovered = inside
        }
    }

    private func themeCardColors(_ mode: EPUBThemeMode) -> (bg: Color, fg: Color) {
        switch mode {
        case .paper: return (Color(red:0.937,green:0.890,blue:0.808),Color(red:0.21,green:0.18,blue:0.16))
        case .auto: return scheme == .dark ? (Color(red:0.14,green:0.14,blue:0.13),Color(white:0.90)) : (Color(red:0.98,green:0.97,blue:0.95),Color(red:0.15,green:0.14,blue:0.13))
        case .white: return (.white,Color(red:0.11,green:0.11,blue:0.12))
        case .night: return (Color(red:0.12,green:0.12,blue:0.115),Color(white:0.88))
        }
    }

    private var appearancePopover: some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        let pillBg: Color = isDarkTheme ? Color.white.opacity(0.08) : Color.black.opacity(0.055)
        let cardBorder: Color = isDarkTheme ? Color.white.opacity(0.14) : Color.black.opacity(0.12)

        return VStack(spacing:14) {
            Text(model.localized("主题与设置"))
                .font(.system(size:12,weight:.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing:8) {
                HStack(spacing:0) {
                    Button { prefs.fontSize = max(13,prefs.fontSize - 1) } label: {
                        Text("A")
                            .font(.system(size:12.5,weight:.medium))
                            .frame(maxWidth:.infinity,minHeight:34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Rectangle().fill(Color.primary.opacity(0.10)).frame(width:0.8,height:16)

                    Button { prefs.fontSize = min(28,prefs.fontSize + 1) } label: {
                        Text("A")
                            .font(.system(size:17,weight:.medium))
                            .frame(maxWidth:.infinity,minHeight:34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .background(pillBg,in:Capsule())

                Button {
                    let all = EPUBLayoutMode.allCases
                    if let idx = all.firstIndex(of:prefs.layout) {
                        prefs.layout = all[(idx + 1) % all.count]
                    }
                } label: {
                    Image(systemName:prefs.layout.icon)
                        .font(.system(size:14,weight:.medium))
                        .frame(width:46,height:34)
                        .background(pillBg,in:Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.localized(prefs.layout.label))
            }

            LazyVGrid(columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible(),spacing:10)],spacing:10) {
                ForEach(EPUBThemeMode.allCases) { mode in
                    let on = prefs.theme == mode
                    let pal = themeCardColors(mode)
                    Button { prefs.theme = mode } label: {
                        VStack(spacing:3) {
                            HStack(alignment:.firstTextBaseline,spacing:1) {
                                Text("大").font(.system(size:19,weight:prefs.boldText ? .semibold : .medium,design:.serif))
                                Text("小").font(.system(size:12,weight:prefs.boldText ? .semibold : .regular,design:.serif))
                            }
                            .foregroundStyle(pal.fg)
                            Text(model.localized(mode.label))
                                .font(.system(size:10.5,weight:on ? .semibold : .regular))
                                .foregroundStyle(pal.fg.opacity(0.76))
                        }
                        .frame(maxWidth:.infinity)
                        .frame(height:64)
                        .background(pal.bg,in:RoundedRectangle(cornerRadius:12,style:.continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                .strokeBorder(on ? Color.primary.opacity(0.78) : cardBorder,lineWidth:on ? 1.8 : 0.8)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                showAppearance = false
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.08) {
                    showCustomizeTheme = true
                }
            } label: {
                HStack(spacing:6) {
                    Image(systemName:"slider.horizontal.3").font(.system(size:12,weight:.medium))
                    Text(model.localized("自定义")).font(.system(size:12.5,weight:.medium))
                }
                .frame(maxWidth:.infinity)
                .frame(height:34)
                .background(pillBg,in:Capsule())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(width:264)
    }

    private var customizeThemeSheet: some View {
        let accent = model.accentColor
        let pal = themeCardColors(prefs.theme)
        let cardBg = scheme == .dark ? Color.white.opacity(0.06) : Color.white
        let sheetBg = scheme == .dark ? Color(red:0.10,green:0.10,blue:0.10) : Color(red:0.945,green:0.945,blue:0.953)

        return VStack(spacing:0) {
            ZStack(alignment:.top) {
                pal.bg
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Button { showCustomizeTheme = false } label: {
                            Image(systemName:"xmark")
                                .font(.system(size:12,weight:.semibold))
                                .foregroundStyle(pal.fg.opacity(0.8))
                                .frame(width:28,height:28)
                                .background(pal.fg.opacity(0.08),in:Circle())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Text(model.localized("自定义主题"))
                            .font(.system(size:13,weight:.semibold))
                            .foregroundStyle(pal.fg)

                        Spacer()

                        Button { showCustomizeTheme = false } label: {
                            Image(systemName:"checkmark")
                                .font(.system(size:12,weight:.bold))
                                .foregroundStyle(.white)
                                .frame(width:28,height:28)
                                .background(accent,in:Circle())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(alignment:.firstTextBaseline,spacing:2) {
                        Text("大").font(.system(size:26,weight:prefs.boldText ? .bold : .medium,design:.serif))
                        Text("小").font(.system(size:14,weight:prefs.boldText ? .semibold : .regular,design:.serif))
                    }
                    .foregroundStyle(pal.fg)
                    .padding(.top,4)

                    Text("历史总是表现为细节的，而对历史细节的考证，也为我们理解更宏大的时代脉络提供了坚实的基础。")
                        .font(.system(size:min(22,max(14,prefs.fontSize * 0.92)),weight:prefs.boldText ? .semibold : .regular,design:.serif))
                        .tracking(prefs.letterSpacing * 10)
                        .lineSpacing(max(2,(prefs.lineHeight - 1.2) * 10))
                        .foregroundStyle(pal.fg)
                        .lineLimit(3)
                        .mask(
                            LinearGradient(
                                stops:[.init(color:.black,location:0),.init(color:.black,location:0.65),.init(color:.black.opacity(0.35),location:1)],
                                startPoint:.top,
                                endPoint:.bottom
                            )
                        )
                }
                .padding(.horizontal,20)
                .padding(.vertical,16)
            }
            .frame(height:186)

            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    VStack(alignment:.leading,spacing:6) {
                        Text(model.localized("文字"))
                            .font(.system(size:11.5,weight:.medium))
                            .foregroundStyle(.secondary)
                            .padding(.leading,6)

                        VStack(spacing:0) {
                            HStack {
                                Label(model.localized("字体"),systemImage:"textformat")
                                    .font(.system(size:13))
                                    .foregroundStyle(Color.primary)
                                Spacer()
                                Picker("",selection:$prefs.font) {
                                    ForEach(EPUBFontFamily.allCases) { fam in
                                        Text(model.localized(fam.label)).tag(fam)
                                    }
                                }
                                .labelsHidden()
                                .frame(width:120)
                            }
                            .padding(.horizontal,14)
                            .padding(.vertical,10)

                            Divider().padding(.leading,14)

                            Toggle(isOn:$prefs.boldText) {
                                Label(model.localized("粗体文字"),systemImage:"bold")
                                    .font(.system(size:13))
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(accent)
                            .padding(.horizontal,14)
                            .padding(.vertical,10)
                        }
                        .background(cardBg,in:RoundedRectangle(cornerRadius:11,style:.continuous))
                    }

                    VStack(alignment:.leading,spacing:6) {
                        Text(model.localized("排版与间距"))
                            .font(.system(size:11.5,weight:.medium))
                            .foregroundStyle(.secondary)
                            .padding(.leading,6)

                        VStack(spacing:12) {
                            customizeSliderRow(title:"行距",icon:"arrow.up.and.down.text.horizontal",value:$prefs.lineHeight,range:1.20...2.40,step:0.05,display:String(format:"%.2f",prefs.lineHeight),accent:accent)
                            customizeSliderRow(title:"字距",icon:"character.textbox",value:$prefs.letterSpacing,range:0.0...0.12,step:0.01,display:"\(Int((prefs.letterSpacing * 100).rounded()))%",accent:accent)
                            customizeSliderRow(title:"段距",icon:"paragraphsign",value:$prefs.paragraphSpacing,range:0.35...1.6,step:0.05,display:String(format:"%.2f",prefs.paragraphSpacing),accent:accent)

                            Divider()

                            HStack {
                                Text(model.localized("页边距")).font(.system(size:13))
                                Spacer()
                                Picker("",selection:$prefs.margin) {
                                    ForEach(EPUBMarginSize.allCases) { m in
                                        Text(model.localized(m.label)).tag(m)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width:186)
                            }
                        }
                        .padding(14)
                        .background(cardBg,in:RoundedRectangle(cornerRadius:11,style:.continuous))
                    }

                    VStack(spacing:0) {
                        HStack {
                            Text(model.localized("渲染模式")).font(.system(size:13))
                            Spacer()
                            Picker("",selection:$prefs.layout) {
                                ForEach(EPUBLayoutMode.allCases) { mode in
                                    Text(model.localized(mode.label)).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .frame(width:120)
                        }
                        .padding(.horizontal,14)
                        .padding(.vertical,10)

                        if prefs.layout != .scroll {
                            Divider().padding(.leading,14)
                            HStack {
                                Text(model.localized("翻页动画")).font(.system(size:13))
                                Spacer()
                                Picker("",selection:Binding(get:{ prefs.animation },set:{ prefs.animation = $0 })) {
                                    ForEach(EPUBPageAnimation.allCases) { anim in
                                        Text(model.localized(anim.label)).tag(anim)
                                    }
                                }
                                .labelsHidden()
                                .frame(width:120)
                            }
                            .padding(.horizontal,14)
                            .padding(.vertical,10)
                        }

                        Divider().padding(.leading,14)

                        Toggle(model.localized("首行缩进"),isOn:$prefs.firstLineIndent)
                            .font(.system(size:13))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(accent)
                            .padding(.horizontal,14)
                            .padding(.vertical,10)

                        Divider().padding(.leading,14)

                        Toggle(model.localized("两端对齐"),isOn:$prefs.justify)
                            .font(.system(size:13))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(accent)
                            .padding(.horizontal,14)
                            .padding(.vertical,10)
                    }
                    .background(cardBg,in:RoundedRectangle(cornerRadius:11,style:.continuous))

                    Button {
                        prefs = EPUBPreferences()
                    } label: {
                        Text(model.localized("重置主题"))
                            .font(.system(size:13,weight:.medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth:.infinity)
                            .padding(.vertical,11)
                            .background(cardBg,in:RoundedRectangle(cornerRadius:11,style:.continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(18)
            }
            .background(sheetBg)
        }
        .frame(width:440,height:620)
    }

    private func customizeSliderRow(title: String, icon: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, display: String, accent: Color) -> some View {
        let snapped = Binding<Double>(
            get:{ value.wrappedValue },
            set:{ raw in
                let q = (raw / step).rounded() * step
                value.wrappedValue = min(range.upperBound,max(range.lowerBound,q))
            }
        )
        return VStack(alignment:.leading,spacing:5) {
            Text(model.localized(title).uppercased())
                .font(.system(size:10.5,weight:.medium))
                .foregroundStyle(.secondary)
            HStack(spacing:10) {
                Image(systemName:icon)
                    .font(.system(size:12))
                    .foregroundStyle(.secondary)
                    .frame(width:18)
                Slider(value:snapped,in:range)
                    .tint(accent)
                    .controlSize(.small)
                Text(display)
                    .font(.system(size:11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width:38,alignment:.trailing)
            }
        }
    }

    private func floatingPanel(panel: SidePanel, book: EPUBBook) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        let panelBg: Color = isDarkTheme
            ? Color(red:0.14,green:0.14,blue:0.13).opacity(0.95)
            : Color(red:0.965,green:0.925,blue:0.855).opacity(0.95)
        let borderCol: Color = isDarkTheme ? Color.white.opacity(0.10) : Color.black.opacity(0.10)

        return Group {
            switch panel {
            case .toc:
                tocSidebar(book:book)
            case .highlights:
                highlightsPanel(book:book,isDarkTheme:isDarkTheme)
            }
        }
        .frame(width:320)
        .frame(maxHeight:.infinity)
        .background(panelBg,in:RoundedRectangle(cornerRadius:14,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:14,style:.continuous).strokeBorder(borderCol,lineWidth:0.8))
        .shadow(color:.black.opacity(isDarkTheme ? 0.45 : 0.16),radius:18,y:8)
    }

    private func highlightsPanel(book: EPUBBook, isDarkTheme: Bool) -> some View {
        VStack(spacing:0) {
            ZStack {
                Text(model.localized("高亮与笔记"))
                    .font(.system(size:12.5,weight:.semibold))
                    .foregroundStyle(isDarkTheme ? Color(white:0.78) : Color(red:0.42,green:0.37,blue:0.32))
                HStack {
                    Spacer()
                    Button {
                        model.openBookNotes(bookTitle:book.title,bookRelativePath:relativePath,author:book.author)
                    } label: {
                        Image(systemName:"doc.text")
                            .font(.system(size:12))
                            .foregroundStyle(.secondary)
                            .frame(width:26,height:26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(model.localized("打开书摘笔记"))
                }
            }
            .padding(.horizontal,12)
            .padding(.vertical,10)

            Rectangle().fill(Color.primary.opacity(0.08)).frame(height:0.5)

            if highlights.isEmpty {
                VStack(spacing:10) {
                    Image(systemName:"highlighter")
                        .font(.system(size:26,weight:.ultraLight))
                        .foregroundStyle(.secondary)
                    Text(model.localized("暂无高亮"))
                        .font(.system(size:12.5))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                BookScrollView(accent:model.accentColor,inset:6,trailing:4) {
                    LazyVStack(alignment:.leading,spacing:0) {
                        ForEach(highlights) { item in
                            Button {
                                jumpSignal = (jumpSignal.id + 1, nil, nil, item.id)
                            } label: {
                                EPUBHighlightRow(item:item,isDark:isDarkTheme,localeIdentifier:localeID)
                                    .padding(.horizontal,14)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    model.openBookNotes(bookTitle:book.title,bookRelativePath:relativePath,author:book.author)
                                } label: {
                                    Label(model.localized("打开书摘笔记"),systemImage:"doc.text")
                                }
                                Button(role:.destructive) {
                                    guard let root = model.index?.root else { return }
                                    let res = EPUBHighlightStore.delete(id:item.id,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root)
                                    highlights = res.highlights
                                    model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                                } label: {
                                    Label(model.localized("删除"),systemImage:"trash")
                                }
                            }
                            Rectangle()
                                .fill(Color.primary.opacity(0.08))
                                .frame(height:0.5)
                                .padding(.horizontal,14)
                        }
                    }
                    .padding(.vertical,4)
                }
            }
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
                .padding(.horizontal,10).padding(.vertical,7)
                .background(Color.wash,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                .padding(.top,8)
            }
            .padding(.horizontal,18)
            .padding(.top,18)
            .padding(.bottom,14)

            Rectangle().fill(Color.faint).frame(height:1)

            BookScrollView(accent:model.accentColor,inset:10,trailing:4) {
                LazyVStack(alignment:.leading,spacing:5) {
                    ForEach(Array(filtered.enumerated()),id:\.element.id) { idx, item in
                        let isCurrent = item.chapterIndex == chapterIndex
                        if idx > 0 && item.depth == 0 {
                            Rectangle()
                                .fill(Color.primary.opacity(0.07))
                                .frame(height:0.5)
                                .padding(.horizontal,12)
                                .padding(.top,8)
                                .padding(.bottom,4)
                        }
                        Button {
                            let targetID = item.fragment.map { "ac-c\(item.chapterIndex)-\($0)" } ?? "ac-ch-\(item.chapterIndex)"
                            chapterIndex = item.chapterIndex
                            jumpSignal = (jumpSignal.id + 1, targetID, nil, nil)
                        } label: {
                            Text(item.title)
                                .font(item.depth == 0 ? .editorial(13,weight:isCurrent ? .semibold : .medium) : .editorial(12.5,weight:isCurrent ? .semibold : .regular))
                                .foregroundStyle(isCurrent ? model.accentColor : Color.ink.opacity(item.depth == 0 ? 0.90 : 0.74))
                                .lineSpacing(3.5)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth:.infinity,alignment:.leading)
                                .padding(.leading,CGFloat(min(3,item.depth)) * 16 + 12)
                                .padding(.trailing,12)
                                .padding(.vertical,8.5)
                                .background(isCurrent ? model.accentColor.opacity(0.09) : Color.clear,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal,8)
                .padding(.vertical,12)
            }
        }
    }

    private func persistProgress(book: EPUBBook, fraction: Double) {
        BookStore.saveProgress(
            BookReadingProgress(chapterIndex:0,scrollFraction:fraction,chapterCount:1000,lastReadAt:Date()),
            for:relativePath,
            root:model.index?.root
        )
    }
}

#endif
