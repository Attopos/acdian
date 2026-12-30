import CryptoKit
import Foundation
import ImageIO

enum ShareClipConstants {
    static let appGroupID = "group.com.acdian.reader"
    static let cloudContainerID = "iCloud.com.acdian.reader"
    static let backgroundSessionID = "com.acdian.reader.share-clip"
    static let bgTaskID = "com.acdian.reader.clip-queue"
    static let inboxFolder = "wandering-wondering"
    static let ledgerFileName = "share-clip-tasks.json"
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"
    static let vaultUpdatedNotification = Notification.Name("acdianShareClipUpdated")
}

struct ShareClipPendingTask: Codable, Equatable, Sendable {
    let id: String
    let relativePath: String
    let urlString: String
    let createdAt: Date
}

enum ShareClipTaskLedger {
    private static let lock = NSLock()

    private static var ledgerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ShareClipConstants.appGroupID)?
            .appendingPathComponent(ShareClipConstants.ledgerFileName)
    }

    static func save(_ task: ShareClipPendingTask) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = ledgerURL else { return }
        var coordErr: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forMerging, error: &coordErr) { target in
            var map = loadLocked(from: target)
            map[task.id] = task
            pruneLocked(&map)
            writeLocked(map, to: target)
        }
    }

    static func pop(id: String) -> ShareClipPendingTask? {
        lock.lock()
        defer { lock.unlock() }
        guard let url = ledgerURL else { return nil }
        var hit: ShareClipPendingTask?
        var coordErr: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forMerging, error: &coordErr) { target in
            var map = loadLocked(from: target)
            hit = map.removeValue(forKey: id)
            writeLocked(map, to: target)
        }
        return hit
    }

    static func peek(id: String) -> ShareClipPendingTask? {
        lock.lock()
        defer { lock.unlock() }
        guard let url = ledgerURL else { return nil }
        var hit: ShareClipPendingTask?
        var coordErr: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordErr) { target in
            hit = loadLocked(from: target)[id]
        }
        return hit
    }

    private static func loadLocked(from url: URL) -> [String:ShareClipPendingTask] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String:ShareClipPendingTask].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func pruneLocked(_ map: inout [String:ShareClipPendingTask]) {
        let cutoff = Date().addingTimeInterval(-86400 * 3)
        map = map.filter { $0.value.createdAt >= cutoff }
    }

    private static func writeLocked(_ map: [String:ShareClipPendingTask], to url: URL) {
        if let data = try? JSONEncoder().encode(map) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

struct ShareFrontmatter {
    enum LineEntry {
        case keyValue(String)
        case raw(String)
    }

    var entries: [LineEntry]
    var values: [String:String]
    var body: String
    var hadFrontmatter: Bool

    static func parse(_ raw: String) -> ShareFrontmatter {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n") else {
            return ShareFrontmatter(entries: [], values: [:], body: normalized, hadFrontmatter: false)
        }
        let lines = normalized.components(separatedBy: "\n")
        var closeIndex: Int?
        for i in 1..<min(lines.count, 80) {
            if lines[i].trimmingCharacters(in: .whitespaces) == "---" {
                closeIndex = i
                break
            }
        }
        guard let close = closeIndex else {
            return ShareFrontmatter(entries: [], values: [:], body: normalized, hadFrontmatter: false)
        }
        var entries: [LineEntry] = []
        var values: [String:String] = [:]
        var i = 1
        while i < close {
            let line = lines[i]
            let isIndented = line.hasPrefix(" ") || line.hasPrefix("\t")
            if !isIndented, let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces)
                let afterColon = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                let nextIsIndented = (i + 1 < close) && (lines[i + 1].hasPrefix(" ") || lines[i + 1].hasPrefix("\t"))
                if !key.isEmpty && !afterColon.isEmpty && !nextIsIndented {
                    let val = yamlUnescape(afterColon)
                    if values[key] == nil { entries.append(.keyValue(key)) }
                    values[key] = val
                    i += 1
                    continue
                }
            }
            entries.append(.raw(line))
            i += 1
        }
        let remainder = lines.dropFirst(close + 1).joined(separator: "\n")
        let trimmedBody = remainder.replacingOccurrences(of: #"^\n+"#, with: "", options: .regularExpression)
        return ShareFrontmatter(entries: entries, values: values, body: trimmedBody, hadFrontmatter: true)
    }

    mutating func set(_ key: String, _ value: String?) {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            values.removeValue(forKey: key)
            entries.removeAll {
                if case .keyValue(let k) = $0 { return k == key }
                return false
            }
            return
        }
        if values[key] == nil { entries.append(.keyValue(key)) }
        values[key] = value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func render() -> String {
        let cleanBody = body.trimmingCharacters(in: .newlines)
        var headerLines: [String] = []
        for entry in entries {
            switch entry {
            case .keyValue(let key):
                if let val = values[key], !val.isEmpty {
                    headerLines.append("\(key): \(yamlEscape(val))")
                }
            case .raw(let rawLine):
                headerLines.append(rawLine)
            }
        }
        guard !headerLines.isEmpty else {
            return cleanBody.isEmpty ? "" : cleanBody + "\n"
        }
        let header = "---\n" + headerLines.joined(separator: "\n") + "\n---"
        if cleanBody.isEmpty { return header + "\n" }
        return header + "\n\n" + cleanBody + "\n"
    }

    private static func yamlUnescape(_ raw: String) -> String {
        if raw.hasPrefix("\"") && raw.hasSuffix("\"") && raw.count >= 2 {
            let inner = String(raw.dropFirst().dropLast())
            return inner
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
        }
        if raw.hasPrefix("'") && raw.hasSuffix("'") && raw.count >= 2 {
            return String(raw.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return raw
    }

    private func yamlEscape(_ value: String) -> String {
        let singleLine = value
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        let first = singleLine.first
        let specialStart = first.map { "#'\"-@!*&|>[{?".contains($0) } ?? false
        let needsQuote = specialStart
            || singleLine.contains(": ")
            || singleLine.contains(" #")
            || singleLine.hasSuffix(":")
            || singleLine.contains("\"")
        if needsQuote {
            let escaped = singleLine.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }
        return singleLine
    }
}

struct WebClipResult {
    let title: String
    let author: String
    let published: String
    let url: String
    let markdownBody: String
    let imageCount: Int
}

enum WebClipError: Error {
    case blocked(String)
    case emptyContent
    case invalidURL
    case httpStatus(Int)
}

enum WebArticleClipper {
    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"
    ]
    private static let dropTags: Set<String> = [
        "script", "style", "noscript", "template", "svg", "iframe", "button", "form", "input", "select", "textarea", "canvas", "audio", "video", "nav", "footer", "aside"
    ]
    private static let negativePattern = try! NSRegularExpression(
        pattern: #"(^|[-_\s])(comment|comments|sidebar|side-bar|related|recommend|share|social|footer|header|nav|navbar|menu|banner|popup|modal|cookie|subscribe|newsletter|advert|ads|ad-|promo|breadcrumb|pagination|pager|copyright|toolbar|floating|widget|code-snippet__line-index|qr_code|qrcode|reward|appreciate|original_area_primary|rich_media_tool|profile_container)($|[-_\s])"#,
        options: [.caseInsensitive]
    )
    private static let positivePattern = try! NSRegularExpression(
        pattern: #"(^|[-_\s])(article|content|entry|post|body|prose|markdown|story|main|rich_media_content|richtext|available-content|detail)($|[-_\s])"#,
        options: [.caseInsensitive]
    )
    private static let wechatNoiseLine = try! NSRegularExpression(
        pattern: #"^(点击蓝字|关注我们|设为星标|往期推荐|往期回顾|推荐阅读|延伸阅读|阅读原文|点赞|在看|点个在看|转发|分享|收藏|长按识别|扫码关注|扫描二维码|商务合作|投稿邮箱|版权声明|免责声明|本文来自|未经授权|转载须知|END|—\s*END\s*—|-\s*END\s*-)\s*[:：]?$"#,
        options: [.caseInsensitive]
    )

    static func fetchHTML(urlString: String, timeout: TimeInterval = 22) async throws -> (html: String, finalURL: URL) {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw WebClipError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue(ShareClipConstants.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 200
        guard (200..<400).contains(status) else {
            throw WebClipError.httpStatus(status)
        }
        let contentType = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
        let decoded = decodeHTML(data: data, contentType: contentType)
        return (decoded, http?.url ?? url)
    }

    static func decodeHTML(data: Data, contentType: String = "") -> String {
        var charset = ""
        if let m = firstCapture(pattern: #"charset=([^\s;"']+)"#, in: contentType) {
            charset = m.lowercased()
        } else if let head = String(data: data.prefix(4096), encoding: .isoLatin1),
                  let m = firstCapture(pattern: #"<meta[^>]+charset=["']?\s*([a-zA-Z0-9_-]+)"#, in: head) {
            charset = m.lowercased()
        }
        if charset == "gb2312" || charset == "gbk" || charset == "gb18030" {
            let cfEnc = CFStringEncodings.GB_18030_2000
            let nsEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEnc.rawValue))
            if let s = String(data: data, encoding: String.Encoding(rawValue: nsEnc)) {
                return s
            }
        }
        if let s = String(data: data, encoding: .utf8) {
            return s
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func detectBlockReason(html: String, url: URL) -> String? {
        let low = html.lowercased()
        if (url.host ?? "").lowercased().contains("mp.weixin.qq.com") {
            if html.contains("环境异常") || html.contains("完成验证后即可继续访问") || low.contains("wappoc_appmsgcaptcha") {
                return "WeChat anti-bot verification"
            }
            if html.contains("该内容已被发布者删除") || html.contains("此内容因违规无法查看") {
                return "WeChat article unavailable"
            }
        }
        if (low.contains("just a moment...") && low.contains("cloudflare")) || low.contains("cf-browser-verification") {
            return "Cloudflare challenge"
        }
        if low.contains("enable javascript and cookies to continue") {
            return "JavaScript challenge"
        }
        return nil
    }

    static func clip(html rawHTML: String, url: URL, attachmentsDir: URL) async throws -> WebClipResult {
        if let reason = detectBlockReason(html: rawHTML, url: url) {
            throw WebClipError.blocked(reason)
        }
        let meta = extractMeta(html: rawHTML, url: url)
        let isWeChat = (url.host ?? "").lowercased().contains("mp.weixin.qq.com")
        let root = parseDOM(rawHTML)
        pruneNoise(root, isWeChat: isWeChat)
        let mainNode = selectMainNode(root, url: url)

        var orderedImageURLs: [URL] = []
        var seenImageURLs: Set<String> = []
        let imgNodes = mainNode.findAll { $0.tag == "img" }
        for node in imgNodes {
            guard orderedImageURLs.count < 40 else { break }
            if let imgURL = pickImageURL(node: node, baseURL: url), !seenImageURLs.contains(imgURL.absoluteString) {
                seenImageURLs.insert(imgURL.absoluteString)
                orderedImageURLs.append(imgURL)
            }
        }

        let downloaded = await downloadImages(urls: orderedImageURLs, referer: url.absoluteString, attachmentsDir: attachmentsDir)
        var markdown = renderMarkdown(node: mainNode, baseURL: url, imageMap: downloaded, isWeChat: isWeChat)
        markdown = cleanMarkdown(markdown, isWeChat: isWeChat)
        if let lead = MarkdownKnowledge.leadingHeadingTitle(markdown, allowSecondLevel: true),
           !meta.title.isEmpty,
           MarkdownKnowledge.headingRepeatsName(h1: lead, name: meta.title) {
            markdown = MarkdownKnowledge.droppingLeadingHeading(markdown)
        }

        if !meta.cover.isEmpty,
           let coverURL = URL(string: meta.cover),
           !markdown.prefix(320).contains("![[") {
            let coverMap = await downloadImages(urls: [coverURL], referer: url.absoluteString, attachmentsDir: attachmentsDir)
            if let coverName = coverMap[coverURL.absoluteString] {
                markdown = "![[\(coverName)]]\n\n" + markdown
            }
        }

        let plainLen = markdown.replacingOccurrences(of: #"!\[\[[^\]]+\]\]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines).count
        guard plainLen >= 30 || !downloaded.isEmpty else {
            throw WebClipError.emptyContent
        }

        return WebClipResult(
            title: meta.title,
            author: meta.author,
            published: meta.published,
            url: url.absoluteString,
            markdownBody: markdown,
            imageCount: downloaded.count
        )
    }

    private struct PageMeta {
        let title: String
        let author: String
        let published: String
        let cover: String
    }

    private static func extractMeta(html: String, url: URL) -> PageMeta {
        let title = firstNonEmpty([
            firstCapture(pattern: #"<meta[^>]+property=(["'])og:title\1[^>]+content=(["'])((?:(?!\2).)+)\2"#, in: html, group: 3),
            firstCapture(pattern: #"<meta[^>]+content=(["'])((?:(?!\1).)+)\1[^>]+property=(["'])og:title\3"#, in: html, group: 2),
            firstCapture(pattern: #"<meta[^>]+name=(["'])twitter:title\1[^>]+content=(["'])((?:(?!\2).)+)\2"#, in: html, group: 3),
            firstCapture(pattern: #"var\s+msg_title\s*=\s*(?:htmlDecode\()?\s*(["'])((?:(?!\1).)+)\1"#, in: html, group: 2),
            cleanPageTitle(firstCapture(pattern: #"<title[^>]*>([\s\S]*?)</title>"#, in: html) ?? "")
        ])

        let rawAuthor = firstNonEmpty([
            firstCapture(pattern: #"var\s+nickname\s*=\s*htmlDecode\(\s*(["'])((?:(?!\1).)+)\1\s*\)"#, in: html, group: 2),
            firstCapture(pattern: #"<meta[^>]+name=(["'])author\1[^>]+content=(["'])((?:(?!\2).)+)\2"#, in: html, group: 3),
            firstCapture(pattern: #"<meta[^>]+content=(["'])((?:(?!\1).)+)\1[^>]+name=(["'])author\3"#, in: html, group: 2),
            firstCapture(pattern: #"<a[^>]*id=(["'])js_name\1[^>]*>([\s\S]*?)</a>"#, in: html, group: 2)
        ])
        let author = stripTags(unescapeHTML(rawAuthor)).trimmingCharacters(in: .whitespacesAndNewlines)

        var published = ""
        if let ct = firstCapture(pattern: #"var\s+ct\s*=\s*["'](\d{10})["']"#, in: html),
           let ts = TimeInterval(ct) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            published = f.string(from: Date(timeIntervalSince1970: ts))
        } else {
            published = firstNonEmpty([
                firstCapture(pattern: #"<meta[^>]+property=["']article:published_time["'][^>]+content=["'](\d{4}-\d{2}-\d{2})"#, in: html),
                firstCapture(pattern: #"<meta[^>]+name=["']publishdate["'][^>]+content=["'](\d{4}-\d{2}-\d{2})"#, in: html),
                firstCapture(pattern: #"<time[^>]+datetime=["'](\d{4}-\d{2}-\d{2})"#, in: html)
            ])
        }

        let rawCover = firstNonEmpty([
            firstCapture(pattern: #"<meta[^>]+property=(["'])og:image\1[^>]+content=(["'])((?:(?!\2).)+)\2"#, in: html, group: 3),
            firstCapture(pattern: #"<meta[^>]+content=(["'])((?:(?!\1).)+)\1[^>]+property=(["'])og:image\3"#, in: html, group: 2),
            firstCapture(pattern: #"<meta[^>]+name=(["'])twitter:image\1[^>]+content=(["'])((?:(?!\2).)+)\2"#, in: html, group: 3),
            firstCapture(pattern: #"var\s+msg_cdn_url\s*=\s*(["'])((?:(?!\1).)+)\1"#, in: html, group: 2)
        ])
        let cover = rawCover.isEmpty ? "" : (URL(string: unescapeHTML(rawCover), relativeTo: url)?.absoluteString ?? "")

        return PageMeta(
            title: unescapeHTML(title).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines),
            author: author,
            published: published,
            cover: cover
        )
    }

    private static func cleanPageTitle(_ raw: String) -> String {
        var t = unescapeHTML(raw).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [" | ", " - ", " — ", " – ", " _ "] {
            let parts = t.components(separatedBy: sep)
            if parts.count == 2, parts[0].count >= 6, parts[1].count <= 32 {
                t = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        return t
    }

    private final class HTMLNode {
        let tag: String
        let attrs: [String:String]
        var text: String
        var children: [HTMLNode] = []

        init(tag: String, attrs: [String:String] = [:], text: String = "") {
            self.tag = tag
            self.attrs = attrs
            self.text = text
        }

        func attr(_ key: String) -> String { attrs[key] ?? "" }

        func classes() -> Set<String> {
            Set(attr("class").split(whereSeparator: { $0.isWhitespace }).map(String.init))
        }

        func fullText() -> String {
            if tag == "#text" { return text }
            var out = ""
            var stack: [HTMLNode] = [self]
            while let cur = stack.popLast() {
                if cur.tag == "#text" {
                    out.append(cur.text)
                } else {
                    for c in cur.children.reversed() { stack.append(c) }
                }
            }
            return out
        }

        func linkTextLen() -> Int {
            var total = 0
            var stack: [(HTMLNode, Bool)] = [(self, false)]
            while let (cur, inLink) = stack.popLast() {
                if cur.tag == "#text" {
                    if inLink { total += cur.text.trimmingCharacters(in: .whitespacesAndNewlines).count }
                } else {
                    let nextInLink = inLink || cur.tag == "a"
                    for c in cur.children.reversed() { stack.append((c, nextInLink)) }
                }
            }
            return total
        }

        func findFirst(_ pred: (HTMLNode) -> Bool) -> HTMLNode? {
            var stack: [HTMLNode] = [self]
            while let cur = stack.popLast() {
                if pred(cur) { return cur }
                for c in cur.children.reversed() where c.tag != "#text" { stack.append(c) }
            }
            return nil
        }

        func findAll(_ pred: (HTMLNode) -> Bool) -> [HTMLNode] {
            var res: [HTMLNode] = []
            var stack: [HTMLNode] = [self]
            while let cur = stack.popLast() {
                if pred(cur) { res.append(cur) }
                for c in cur.children.reversed() where c.tag != "#text" { stack.append(c) }
            }
            return res
        }
    }

    private static func parseDOM(_ html: String) -> HTMLNode {
        let root = HTMLNode(tag: "document")
        var stack: [HTMLNode] = [root]
        var dropDepth = 0
        var dropTag: String? = nil

        let utf16 = html.utf16
        var idx = html.startIndex
        let end = html.endIndex

        while idx < end {
            if let lt = html[idx...].firstIndex(of: "<") {
                if lt > idx && dropDepth == 0 {
                    let rawText = String(html[idx..<lt])
                    if !rawText.isEmpty {
                        stack.last?.children.append(HTMLNode(tag: "#text", text: unescapeHTML(rawText)))
                    }
                }
                if html[lt...].hasPrefix("<!--") {
                    if let closeRange = html[lt...].range(of: "-->") {
                        idx = closeRange.upperBound
                        continue
                    }
                    break
                }
                if html[lt...].hasPrefix("<!") || html[lt...].hasPrefix("<?") {
                    if let gt = html[lt...].firstIndex(of: ">") {
                        idx = html.index(after: gt)
                        continue
                    }
                    break
                }
                guard let gt = findTagEnd(in: html, from: lt) else {
                    if dropDepth == 0 {
                        stack.last?.children.append(HTMLNode(tag: "#text", text: unescapeHTML(String(html[lt...]))))
                    }
                    break
                }
                let inner = String(html[html.index(after: lt)..<gt]).trimmingCharacters(in: .whitespacesAndNewlines)
                idx = html.index(after: gt)
                guard !inner.isEmpty else { continue }

                if inner.hasPrefix("/") {
                    let closingName = inner.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if dropDepth > 0 {
                        if let dt = dropTag {
                            if closingName == dt {
                                dropDepth = 0
                                dropTag = nil
                            }
                        } else if !voidTags.contains(closingName) {
                            dropDepth -= 1
                        }
                        continue
                    }
                    if voidTags.contains(closingName) { continue }
                    for i in stride(from: stack.count - 1, through: 1, by: -1) {
                        if stack[i].tag == closingName {
                            stack.removeSubrange(i..<stack.count)
                            break
                        }
                    }
                } else {
                    let selfClosing = inner.hasSuffix("/")
                    let trimmedInner = selfClosing ? String(inner.dropLast()) : inner
                    let (tagName, attrs) = parseStartTag(trimmedInner)
                    guard !tagName.isEmpty else { continue }

                    if dropDepth > 0 {
                        if dropTag == nil && !selfClosing && !voidTags.contains(tagName) {
                            dropDepth += 1
                        }
                        continue
                    }
                    if dropTags.contains(tagName) {
                        if !selfClosing && !voidTags.contains(tagName) {
                            if tagName == "script" || tagName == "style" || tagName == "noscript" || tagName == "textarea" || tagName == "svg" {
                                if let closeStart = html[idx...].range(of: "</\(tagName)", options: [.caseInsensitive]),
                                   let closeEnd = html[closeStart.upperBound...].firstIndex(of: ">") {
                                    idx = html.index(after: closeEnd)
                                } else {
                                    idx = end
                                }
                            } else {
                                dropDepth = 1
                            }
                        }
                        continue
                    }
                    let style = (attrs["style"] ?? "").replacingOccurrences(of: " ", with: "").lowercased()
                    if style.contains("display:none") && attrs["id"] != "js_content" {
                        if !selfClosing && !voidTags.contains(tagName) {
                            dropDepth = 1
                        }
                        continue
                    }
                    let node = HTMLNode(tag: tagName, attrs: attrs)
                    stack.last?.children.append(node)
                    if !selfClosing && !voidTags.contains(tagName) {
                        stack.append(node)
                    }
                }
            } else {
                if dropDepth == 0 {
                    let rawText = String(html[idx...])
                    if !rawText.isEmpty {
                        stack.last?.children.append(HTMLNode(tag: "#text", text: unescapeHTML(rawText)))
                    }
                }
                break
            }
        }
        _ = utf16
        return root
    }

    private static func findTagEnd(in html: String, from start: String.Index) -> String.Index? {
        var i = html.index(after: start)
        var quote: Character? = nil
        while i < html.endIndex {
            let ch = html[i]
            if let q = quote {
                if ch == q { quote = nil }
            } else {
                if ch == "\"" || ch == "'" {
                    quote = ch
                } else if ch == ">" {
                    return i
                }
            }
            i = html.index(after: i)
        }
        return nil
    }

    private static func parseStartTag(_ raw: String) -> (String, [String:String]) {
        var i = raw.startIndex
        while i < raw.endIndex && raw[i].isWhitespace { i = raw.index(after: i) }
        let nameStart = i
        while i < raw.endIndex && !raw[i].isWhitespace && raw[i] != "/" { i = raw.index(after: i) }
        let tagName = String(raw[nameStart..<i]).lowercased()
        var attrs: [String:String] = [:]
        while i < raw.endIndex {
            while i < raw.endIndex && (raw[i].isWhitespace || raw[i] == "/") { i = raw.index(after: i) }
            guard i < raw.endIndex else { break }
            let keyStart = i
            while i < raw.endIndex && !raw[i].isWhitespace && raw[i] != "=" && raw[i] != "/" { i = raw.index(after: i) }
            let key = String(raw[keyStart..<i]).lowercased()
            while i < raw.endIndex && raw[i].isWhitespace { i = raw.index(after: i) }
            var value = ""
            if i < raw.endIndex && raw[i] == "=" {
                i = raw.index(after: i)
                while i < raw.endIndex && raw[i].isWhitespace { i = raw.index(after: i) }
                if i < raw.endIndex {
                    let ch = raw[i]
                    if ch == "\"" || ch == "'" {
                        i = raw.index(after: i)
                        let valStart = i
                        while i < raw.endIndex && raw[i] != ch { i = raw.index(after: i) }
                        value = unescapeHTML(String(raw[valStart..<i]))
                        if i < raw.endIndex { i = raw.index(after: i) }
                    } else {
                        let valStart = i
                        while i < raw.endIndex && !raw[i].isWhitespace { i = raw.index(after: i) }
                        value = unescapeHTML(String(raw[valStart..<i]))
                    }
                }
            }
            if !key.isEmpty { attrs[key] = value }
        }
        return (tagName, attrs)
    }

    private static func pruneNoise(_ root: HTMLNode, isWeChat: Bool) {
        var stack: [HTMLNode] = [root]
        while let node = stack.popLast() {
            var kept: [HTMLNode] = []
            for child in node.children {
                if child.tag == "#text" {
                    kept.append(child)
                    continue
                }
                let cid = "\(child.attr("id")) \(child.attr("class"))"
                if cid.contains("code-snippet__line-index") { continue }
                if !isWeChat && ["div", "section", "ul", "ol", "aside"].contains(child.tag)
                    && matches(negativePattern, in: cid) && !matches(positivePattern, in: cid) {
                    if child.fullText().trimmingCharacters(in: .whitespacesAndNewlines).count < 600 {
                        continue
                    }
                }
                kept.append(child)
                stack.append(child)
            }
            node.children = kept
        }
    }

    private static func selectMainNode(_ root: HTMLNode, url: URL) -> HTMLNode {
        let host = (url.host ?? "").lowercased()
        if host.contains("mp.weixin.qq.com"),
           let n = root.findFirst({ $0.attr("id") == "js_content" }) {
            return n
        }
        let siteClasses: [(String, Set<String>)] = [
            ("zhihu.com", ["Post-RichTextContainer", "RichContent-inner", "RichText"]),
            ("substack.com", ["available-content", "markup"]),
            ("juejin.cn", ["markdown-body", "article-viewer"]),
            ("github.com", ["markdown-body"]),
            ("36kr.com", ["articleDetailContent"]),
            ("sspai.com", ["wangEditor-txt", "content"]),
            ("infoq.cn", ["article-preview"]),
            ("huxiu.com", ["article__content"]),
            ("toutiao.com", ["article-content"])
        ]
        for (domain, classSet) in siteClasses where host.contains(domain) {
            if let n = root.findFirst({ !$0.classes().isDisjoint(with: classSet) }),
               n.fullText().trimmingCharacters(in: .whitespacesAndNewlines).count > 100 {
                return n
            }
        }

        var bestNode: HTMLNode?
        var bestScore = -1.0
        let candidates = root.findAll { ["article", "main", "section", "div"].contains($0.tag) }
        for cand in candidates {
            let txt = cand.fullText().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            let txtLen = txt.count
            guard txtLen >= 120 else { continue }
            let linkDensity = Double(cand.linkTextLen()) / Double(max(1, txtLen))
            guard linkDensity <= 0.45 else { continue }
            let pCount = cand.children.filter { ["p", "h2", "h3", "blockquote", "pre", "li"].contains($0.tag) }.count
            let deepP = cand.findAll { $0.tag == "p" && $0.fullText().trimmingCharacters(in: .whitespacesAndNewlines).count > 30 }.count
            let punct = txt.filter { "，。！？,.!?；;".contains($0) }.count
            var score = Double(txtLen) * (1.0 - linkDensity) + Double(pCount * 40 + deepP * 35 + punct * 8)
            let cid = "\(cand.attr("id")) \(cand.attr("class"))"
            if cand.tag == "article" { score *= 1.35 }
            else if cand.tag == "main" { score *= 1.15 }
            if matches(positivePattern, in: cid) { score *= 1.3 }
            if matches(negativePattern, in: cid) { score *= 0.25 }
            if score > bestScore {
                bestScore = score
                bestNode = cand
            }
        }
        return bestNode ?? root.findFirst({ $0.tag == "body" }) ?? root
    }

    private static func pickImageURL(node: HTMLNode, baseURL: URL) -> URL? {
        for key in ["data-src", "data-original", "data-actualsrc", "data-lazy-src", "data-echo"] {
            let val = node.attr(key).trimmingCharacters(in: .whitespacesAndNewlines)
            if !val.isEmpty && !val.hasPrefix("data:"), let u = URL(string: val, relativeTo: baseURL)?.absoluteURL {
                return u
            }
        }
        let srcset = node.attr("srcset").trimmingCharacters(in: .whitespacesAndNewlines)
        if !srcset.isEmpty {
            var bestURL = ""
            var bestWeight = -1
            for part in srcset.split(separator: ",") {
                let toks = part.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { $0.isWhitespace })
                guard let first = toks.first, !first.hasPrefix("data:") else { continue }
                var weight = 0
                if toks.count > 1 {
                    let desc = String(toks[1])
                    if desc.hasSuffix("w"), let w = Int(desc.dropLast()) { weight = w }
                    else if desc.hasSuffix("x"), let x = Double(desc.dropLast()) { weight = Int(x * 1000) }
                }
                if weight >= bestWeight {
                    bestWeight = weight
                    bestURL = String(first)
                }
            }
            if !bestURL.isEmpty, let u = URL(string: bestURL, relativeTo: baseURL)?.absoluteURL {
                return u
            }
        }
        let src = node.attr("src").trimmingCharacters(in: .whitespacesAndNewlines)
        if !src.isEmpty && !src.hasPrefix("data:"), let u = URL(string: src, relativeTo: baseURL)?.absoluteURL {
            return u
        }
        return nil
    }

    private static func downloadImages(urls: [URL], referer: String, attachmentsDir: URL) async -> [String:String] {
        guard !urls.isEmpty else { return [:] }
        try? FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
        var result: [String:String] = [:]
        let batchSize = 6
        var offset = 0
        while offset < urls.count {
            let slice = Array(urls[offset..<min(urls.count, offset + batchSize)])
            offset += batchSize
            await withTaskGroup(of: (String, String?).self) { group in
                for imgURL in slice {
                    group.addTask {
                        let saved = await downloadSingleImage(url: imgURL, referer: referer, attachmentsDir: attachmentsDir)
                        return (imgURL.absoluteString, saved)
                    }
                }
                for await (key, name) in group {
                    if let name { result[key] = name }
                }
            }
        }
        return result
    }

    private static func downloadSingleImage(url: URL, referer: String, attachmentsDir: URL) async -> String? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(ShareClipConstants.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              data.count >= 1500,
              data.count <= 16 * 1024 * 1024 else {
            return nil
        }
        let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if ct.contains("text/html") || ct.contains("application/json") || ct.contains("text/plain") {
            return nil
        }
        let ext = detectImageExtension(data: data, url: url)
        if ext == "svg" { return nil }
        guard let dims = imagePixelDimensions(data: data), dims.width > 0, dims.height > 0 else {
            return nil
        }
        if dims.width < 48 && dims.height < 48 { return nil }
        if dims.height <= 16 && dims.width > 60 { return nil }
        if ext == "gif" && Double(dims.width) / Double(dims.height) > 6.5 && dims.height < 160 {
            return nil
        }
        let digest = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
        let filename = "clip-\(digest).\(ext)"
        let destURL = attachmentsDir.appendingPathComponent(filename)
        let fm = FileManager.default
        if !fm.fileExists(atPath: destURL.path) {
            var coordErr: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destURL, options: [], error: &coordErr) { target in
                if !fm.fileExists(atPath: target.path) {
                    try? data.write(to: target, options: .atomic)
                }
            }
        }
        return fm.fileExists(atPath: destURL.path) ? filename : nil
    }

    private static func detectImageExtension(data: Data, url: URL) -> String {
        let bytes = [UInt8](data.prefix(16))
        if bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF { return "jpg" }
        if bytes.count >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 { return "png" }
        if bytes.count >= 4 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38 { return "gif" }
        if bytes.count >= 12 && bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46
            && bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50 { return "webp" }
        if bytes.count >= 12 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70 { return "heic" }
        if let head = String(data: data.prefix(256), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           head.hasPrefix("<svg") || (head.hasPrefix("<?xml") && head.contains("<svg")) {
            return "svg"
        }
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let wxFmt = comps.queryItems?.first(where: { $0.name == "wx_fmt" })?.value?.lowercased() {
            if wxFmt == "jpeg" || wxFmt == "jpg" { return "jpg" }
            if ["png", "gif", "webp", "svg"].contains(wxFmt) { return wxFmt }
        }
        let pathExt = url.pathExtension.lowercased()
        if ["jpg", "jpeg", "png", "gif", "webp", "heic"].contains(pathExt) {
            return pathExt == "jpeg" ? "jpg" : pathExt
        }
        return "jpg"
    }

    private static func imagePixelDimensions(data: Data) -> (width: Int, height: Int)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (w, h)
    }

    private static func renderMarkdown(node: HTMLNode, baseURL: URL, imageMap: [String:String], isWeChat: Bool) -> String {
        func renderInline(_ n: HTMLNode) -> String {
            if n.tag == "#text" {
                return n.text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            }
            switch n.tag {
            case "br":
                return "\n"
            case "img":
                if let u = pickImageURL(node: n, baseURL: baseURL), let local = imageMap[u.absoluteString] {
                    return "\n\n![[\(local)]]\n\n"
                }
                return ""
            case "code":
                let t = n.fullText().trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? "" : "`\(t.replacingOccurrences(of: "`", with: "'"))`"
            case "strong", "b":
                let inner = n.children.map(renderInline).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                return inner.isEmpty ? "" : "**\(inner)**"
            case "em", "i":
                let inner = n.children.map(renderInline).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                return inner.isEmpty ? "" : "*\(inner)*"
            case "a":
                let inner = n.children.map(renderInline).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !inner.isEmpty else { return "" }
                let href = n.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
                if !href.isEmpty, !href.hasPrefix("javascript:"), !href.hasPrefix("#"),
                   let full = URL(string: href, relativeTo: baseURL)?.absoluteString,
                   !inner.contains("![[") {
                    return "[\(inner)](\(full))"
                }
                return inner
            default:
                return n.children.map(renderInline).joined()
            }
        }

        func renderBlock(_ n: HTMLNode) -> String {
            if n.tag == "#text" {
                return n.text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            }
            switch n.tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = min(6, max(2, Int(String(n.tag.dropFirst())) ?? 2))
                let inner = n.children.map(renderInline).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !inner.isEmpty else { return "" }
                return "\n\n\(String(repeating: "#", count: level)) \(inner)\n\n"
            case "pre":
                let code = n.fullText().trimmingCharacters(in: .newlines)
                guard !code.isEmpty else { return "" }
                return "\n\n```\n\(code)\n```\n\n"
            case "blockquote":
                let inner = n.children.map(renderBlock).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !inner.isEmpty else { return "" }
                let quoted = inner.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator: "\n")
                return "\n\n\(quoted)\n\n"
            case "ul", "ol":
                let ordered = n.tag == "ol"
                var items: [String] = []
                var num = 1
                for c in n.children where c.tag == "li" {
                    let txt = c.children.map(renderBlock).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: #"\n{2,}"#, with: "\n  ", options: .regularExpression)
                    if !txt.isEmpty {
                        items.append(ordered ? "\(num). \(txt)" : "- \(txt)")
                        num += 1
                    }
                }
                return items.isEmpty ? "" : "\n\n" + items.joined(separator: "\n") + "\n\n"
            case "hr":
                return "\n\n---\n\n"
            case "img":
                if let u = pickImageURL(node: n, baseURL: baseURL), let local = imageMap[u.absoluteString] {
                    return "\n\n![[\(local)]]\n\n"
                }
                return ""
            case "p", "div", "section", "article", "figure", "figcaption", "tr":
                let hasBlockChildren = n.children.contains { ["p", "div", "section", "ul", "ol", "blockquote", "pre", "h1", "h2", "h3", "h4", "table"].contains($0.tag) }
                let inner = hasBlockChildren
                    ? n.children.map(renderBlock).joined()
                    : n.children.map(renderInline).joined()
                let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { return "" }
                return "\n\n\(trimmed)\n\n"
            default:
                return renderInline(n)
            }
        }
        return renderBlock(node)
    }

    private static func cleanMarkdown(_ raw: String, isWeChat: Bool) -> String {
        var lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        if isWeChat {
            while let first = lines.first {
                if first.isEmpty || matches(wechatNoiseLine, in: first) {
                    lines.removeFirst()
                } else {
                    break
                }
            }
            while let last = lines.last {
                if last.isEmpty || matches(wechatNoiseLine, in: last) {
                    lines.removeLast()
                } else {
                    break
                }
            }
            lines = lines.filter { !matches(wechatNoiseLine, in: $0) }
        }
        var out: [String] = []
        var blankRun = 0
        for line in lines {
            if line.isEmpty {
                blankRun += 1
                if blankRun <= 1 { out.append("") }
            } else {
                blankRun = 0
                out.append(line)
            }
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func firstCapture(pattern: String, in text: String, group: Int = 1) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > group,
              let range = Range(match.range(at: group), in: text) else {
            return nil
        }
        return String(text[range])
    }

    private static func firstNonEmpty(_ items: [String?]) -> String {
        for item in items {
            if let s = item?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                return s
            }
        }
        return ""
    }

    private static func stripTags(_ s: String) -> String {
        s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    }

    private static func unescapeHTML(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&lsquo;", with: "‘")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&hellip;", with: "…")
        if let decRegex = try? NSRegularExpression(pattern: #"&#(\d+);"#) {
            let matches = decRegex.matches(in: out, range: NSRange(out.startIndex..., in: out)).reversed()
            for m in matches {
                if let r = Range(m.range(at: 1), in: out),
                   let full = Range(m.range, in: out),
                   let code = UInt32(out[r]),
                   let scalar = UnicodeScalar(code) {
                    out.replaceSubrange(full, with: String(scalar))
                }
            }
        }
        if let hexRegex = try? NSRegularExpression(pattern: #"&#x([0-9a-fA-F]+);"#) {
            let matches = hexRegex.matches(in: out, range: NSRange(out.startIndex..., in: out)).reversed()
            for m in matches {
                if let r = Range(m.range(at: 1), in: out),
                   let full = Range(m.range, in: out),
                   let code = UInt32(out[r], radix: 16),
                   let scalar = UnicodeScalar(code) {
                    out.replaceSubrange(full, with: String(scalar))
                }
            }
        }
        return out
    }
}

actor ShareClipQueue {
    static let shared = ShareClipQueue()
    private var activePaths: Set<String> = []

    static func resolveDefaultVaultRoot() -> URL? {
        if let cloud = FileManager.default.url(forUbiquityContainerIdentifier: ShareClipConstants.cloudContainerID) {
            return cloud.appendingPathComponent("Documents", isDirectory: true)
        }
        if let saved = UserDefaults.standard.string(forKey: "pagesPath"), !saved.isEmpty {
            return URL(fileURLWithPath: saved, isDirectory: true)
        }
        return nil
    }

    static func resolveSafeFolder(_ raw: String, vaultRoot: URL) -> String {
        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ ").union(.whitespacesAndNewlines))
        guard !cleaned.isEmpty, !cleaned.contains("\\") else { return ShareClipConstants.inboxFolder }
        let parts = cleaned.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return ShareClipConstants.inboxFolder }
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "." || trimmed == ".." || trimmed.hasPrefix(".") {
                return ShareClipConstants.inboxFolder
            }
            if trimmed.caseInsensitiveCompare("Attachments") == .orderedSame {
                return ShareClipConstants.inboxFolder
            }
        }
        let candidate = parts.joined(separator: "/")
        let rootStd = vaultRoot.standardizedFileURL.resolvingSymlinksInPath().path
        let targetStd = vaultRoot.appendingPathComponent(candidate, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath().path
        guard targetStd.hasPrefix(rootStd + "/") else { return ShareClipConstants.inboxFolder }
        return candidate
    }

    static func collectPendingFiles(in vaultRoot: URL) -> [(url: URL, relPath: String)] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: vaultRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var results: [(url: URL, relPath: String)] = []
        let rootPrefix = vaultRoot.standardizedFileURL.path + "/"
        for case let item as URL in enumerator {
            let name = item.lastPathComponent
            if name == "Attachments" || name == ".Trash" || name.hasPrefix(".") {
                enumerator.skipDescendants()
                continue
            }
            if item.pathExtension.lowercased() == "md" {
                let stdPath = item.standardizedFileURL.path
                if stdPath.hasPrefix(rootPrefix),
                   let head = readPrefix(at: item, maxBytes: 1024),
                   (head.contains("clip_status: pending") || head.contains("tldr_status: pending")) {
                    results.append((item, String(stdPath.dropFirst(rootPrefix.count))))
                }
            }
        }
        return results
    }

    static func hasPendingItems(in vaultRoot: URL) -> Bool {
        !collectPendingFiles(in: vaultRoot).isEmpty
    }

    private static func readPrefix(at url: URL, maxBytes: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    @discardableResult
    func enqueueURL(
        _ rawURL: String,
        folder: String = ShareClipConstants.inboxFolder,
        vaultRoot: URL
    ) -> String? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        let resolvedFolder = Self.resolveSafeFolder(folder, vaultRoot: vaultRoot)
        let dir = vaultRoot.appendingPathComponent(resolvedFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var front = ShareFrontmatter(entries: [], values: [:], body: trimmed, hadFrontmatter: true)
        front.set("source", trimmed)
        front.set("date", Self.todayString())
        front.set("clip_status", "pending")
        front.set("tldr_status", "pending")
        let hostStem = (url.host ?? "Web").replacingOccurrences(of: "www.", with: "")
        let stem = Self.sanitizedTitle(hostStem).isEmpty ? "Web" : Self.sanitizedTitle(hostStem)
        guard let dest = writeUnique(content: front.render(), in: dir, stem: stem) else { return nil }
        return "\(resolvedFolder)/\(dest.lastPathComponent)"
    }

    @discardableResult
    func enqueueText(
        _ rawText: String,
        title: String? = nil,
        folder: String = ShareClipConstants.inboxFolder,
        vaultRoot: URL
    ) -> String? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let resolvedFolder = Self.resolveSafeFolder(folder, vaultRoot: vaultRoot)
        let dir = vaultRoot.appendingPathComponent(resolvedFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var front = ShareFrontmatter.parse(trimmed)
        if front.values["date"] == nil {
            front.set("date", Self.todayString())
        }
        let leadingHeading = MarkdownKnowledge.leadingHeadingTitle(front.body)
        if let leadingHeading {
            let providedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if providedTitle.isEmpty || MarkdownKnowledge.headingRepeatsName(h1: leadingHeading, name: providedTitle) {
                let stripped = MarkdownKnowledge.droppingLeadingHeading(front.body)
                if !stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    front.body = stripped
                }
            }
        }
        let cleanBody = front.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanBody.lowercased().contains("> [!tldr]") && AIService.compactTextForTLDR(cleanBody).count >= 40 {
            front.set("tldr_status", "pending")
        }
        let derivedTitle: String = {
            if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return Self.sanitizedTitle(title)
            }
            if let leadingHeading, !Self.sanitizedTitle(String(leadingHeading.prefix(80))).isEmpty {
                return Self.sanitizedTitle(String(leadingHeading.prefix(80)))
            }
            let first = cleanBody.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#>* -").union(.whitespaces)) }
                .first(where: { !$0.isEmpty }) ?? "Shared"
            let candidate = Self.sanitizedTitle(String(first.prefix(48)))
            return candidate.isEmpty ? "Shared" : candidate
        }()
        guard let dest = writeUnique(content: front.render(), in: dir, stem: derivedTitle) else { return nil }
        return "\(resolvedFolder)/\(dest.lastPathComponent)"
    }

    private func writeUnique(content: String, in directory: URL, stem: String) -> URL? {
        guard let data = content.data(using: .utf8) else { return nil }
        let fm = FileManager.default
        let cleanStem = stem.isEmpty ? "Shared" : stem
        for idx in 0..<200 {
            let name = idx == 0 ? "\(cleanStem).md" : "\(cleanStem) \(idx + 1).md"
            let candidate = directory.appendingPathComponent(name)
            let placeholder = directory.appendingPathComponent(".\(name).icloud")
            if fm.fileExists(atPath: candidate.path) || fm.fileExists(atPath: placeholder.path) { continue }
            var coordErr: NSError?
            var wrote = false
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: candidate, options: [], error: &coordErr) { target in
                if !fm.fileExists(atPath: target.path) {
                    do {
                        try data.write(to: target, options: .withoutOverwriting)
                        wrote = true
                    } catch {
                    }
                }
            }
            if wrote { return candidate }
        }
        return nil
    }

    func processDownloadedHTML(
        stagedHTMLURL: URL,
        response: URLResponse?,
        task: ShareClipPendingTask,
        vaultRoot: URL? = nil
    ) async -> (oldPath: String, newPath: String)? {
        defer { try? FileManager.default.removeItem(at: stagedHTMLURL) }
        guard let root = vaultRoot ?? Self.resolveDefaultVaultRoot() else { return nil }
        guard !activePaths.contains(task.relativePath) else { return nil }
        activePaths.insert(task.relativePath)
        defer { activePaths.remove(task.relativePath) }

        let fileURL = root.appendingPathComponent(task.relativePath)
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let rawNote = readCoordinated(at: fileURL),
              ShareFrontmatter.parse(rawNote).values["clip_status"] == "pending",
              let htmlData = try? Data(contentsOf: stagedHTMLURL) else {
            return nil
        }

        let http = response as? HTTPURLResponse
        let statusCode = http?.statusCode ?? 200
        guard (200..<400).contains(statusCode) else {
            return nil
        }
        let contentType = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
        let decodedHTML = WebArticleClipper.decodeHTML(data: htmlData, contentType: contentType)
        let finalURL = http?.url ?? URL(string: task.urlString) ?? URL(string: "https://example.com")!
        return await finalizeClippedNote(
            html: decodedHTML,
            finalURL: finalURL,
            fileURL: fileURL,
            relativePath: task.relativePath,
            rawNote: rawNote,
            vaultRoot: root
        )
    }

    func drainPending(
        in vaultRoot: URL,
        onUpdated: (@Sendable (String, String) -> Void)? = nil
    ) async {
        let candidateURLs = Self.collectPendingFiles(in: vaultRoot)
        for pair in candidateURLs {
            let fileURL = pair.url
            let relPath = pair.relPath
            guard !activePaths.contains(relPath) else { continue }
            guard let raw = readCoordinated(at: fileURL) else { continue }
            let front = ShareFrontmatter.parse(raw)
            let needsClip = front.values["clip_status"] == "pending"
            let needsTLDR = front.values["tldr_status"] == "pending"
            guard needsClip || needsTLDR else { continue }

            activePaths.insert(relPath)
            defer { activePaths.remove(relPath) }

            if needsClip, let urlStr = front.values["source"], !urlStr.isEmpty {
                if let res = await fetchAndClip(urlString: urlStr, fileURL: fileURL, relativePath: relPath, rawNote: raw, vaultRoot: vaultRoot) {
                    if let onUpdated { onUpdated(res.oldPath, res.newPath) }
                    else { notifyVaultUpdated(oldPath: res.oldPath, newPath: res.newPath) }
                }
            } else if needsTLDR {
                if let updatedPath = await summarizeExistingNote(fileURL: fileURL, relativePath: relPath, rawNote: raw, vaultRoot: vaultRoot) {
                    if let onUpdated { onUpdated(relPath, updatedPath) }
                    else { notifyVaultUpdated(oldPath: relPath, newPath: updatedPath) }
                }
            }
        }
    }

    private func fetchAndClip(
        urlString: String,
        fileURL: URL,
        relativePath: String,
        rawNote: String,
        vaultRoot: URL
    ) async -> (oldPath: String, newPath: String)? {
        do {
            let (html, finalURL) = try await WebArticleClipper.fetchHTML(urlString: urlString)
            return await finalizeClippedNote(
                html: html,
                finalURL: finalURL,
                fileURL: fileURL,
                relativePath: relativePath,
                rawNote: rawNote,
                vaultRoot: vaultRoot
            )
        } catch WebClipError.blocked {
            var front = ShareFrontmatter.parse(rawNote)
            front.set("clip_status", "blocked")
            front.set("tldr_status", nil)
            _ = writeCoordinated(front.render(), to: fileURL)
            return (relativePath, relativePath)
        } catch {
            var front = ShareFrontmatter.parse(rawNote)
            let attempts = (Int(front.values["clip_attempts"] ?? "") ?? 0) + 1
            if attempts >= 3 {
                front.set("clip_status", "failed")
                front.set("clip_attempts", nil)
                front.set("tldr_status", nil)
            } else {
                front.set("clip_attempts", "\(attempts)")
            }
            _ = writeCoordinated(front.render(), to: fileURL)
            return nil
        }
    }

    private func finalizeClippedNote(
        html: String,
        finalURL: URL,
        fileURL: URL,
        relativePath: String,
        rawNote: String,
        vaultRoot: URL
    ) async -> (oldPath: String, newPath: String)? {
        let attachmentsDir = vaultRoot.appendingPathComponent("Attachments", isDirectory: true)
        do {
            let clip = try await WebArticleClipper.clip(html: html, url: finalURL, attachmentsDir: attachmentsDir)
            var front = ShareFrontmatter.parse(rawNote)
            front.set("source", clip.url)
            if !clip.author.isEmpty { front.set("author", clip.author) }
            if !clip.published.isEmpty { front.set("date", clip.published) }
            else if front.values["date"] == nil { front.set("date", Self.todayString()) }
            front.set("clip_status", nil)
            front.set("clip_attempts", nil)

            var body = clip.markdownBody
            let existingImages = extractPreservedMedia(from: front.body)
            if !existingImages.isEmpty {
                body = existingImages + "\n\n" + body
            }

            if front.values["tldr_status"] == "pending" {
                do {
                    if let tldr = try await AIService.lightweightTLDR(vaultRoot: vaultRoot, title: clip.title, body: body) {
                        body = formatTLDRBlock(tldr) + "\n\n" + body
                    }
                    front.set("tldr_status", nil)
                    front.set("tldr_attempts", nil)
                } catch {
                    let attempts = (Int(front.values["tldr_attempts"] ?? "") ?? 0) + 1
                    if attempts >= 3 {
                        front.set("tldr_status", nil)
                        front.set("tldr_attempts", nil)
                    } else {
                        front.set("tldr_attempts", "\(attempts)")
                    }
                }
            }
            front.body = body
            let finalMarkdown = front.render()
            guard writeCoordinated(finalMarkdown, to: fileURL) else { return nil }

            let renamedPath = renameIfNeeded(fileURL: fileURL, relativePath: relativePath, desiredTitle: clip.title)
            return (relativePath, renamedPath)
        } catch WebClipError.blocked {
            var front = ShareFrontmatter.parse(rawNote)
            front.set("clip_status", "blocked")
            front.set("tldr_status", nil)
            _ = writeCoordinated(front.render(), to: fileURL)
            return (relativePath, relativePath)
        } catch {
            var front = ShareFrontmatter.parse(rawNote)
            let attempts = (Int(front.values["clip_attempts"] ?? "") ?? 0) + 1
            if attempts >= 3 {
                front.set("clip_status", "failed")
                front.set("clip_attempts", nil)
                front.set("tldr_status", nil)
            } else {
                front.set("clip_attempts", "\(attempts)")
            }
            _ = writeCoordinated(front.render(), to: fileURL)
            return nil
        }
    }

    private func summarizeExistingNote(
        fileURL: URL,
        relativePath: String,
        rawNote: String,
        vaultRoot: URL
    ) async -> String? {
        let initialFront = ShareFrontmatter.parse(rawNote)
        let title = fileURL.deletingPathExtension().lastPathComponent
        let body = initialFront.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.lowercased().contains("> [!tldr]") || AIService.compactTextForTLDR(body).count < 40 {
            var latest = ShareFrontmatter.parse(readCoordinated(at: fileURL) ?? rawNote)
            latest.set("tldr_status", nil)
            latest.set("tldr_attempts", nil)
            _ = writeCoordinated(latest.render(), to: fileURL)
            return relativePath
        }
        do {
            let tldr = try await AIService.lightweightTLDR(vaultRoot: vaultRoot, title: title, body: body)
            guard let freshRaw = readCoordinated(at: fileURL) else { return nil }
            var latest = ShareFrontmatter.parse(freshRaw)
            guard latest.values["tldr_status"] == "pending" else { return nil }
            if let tldr, !latest.body.lowercased().contains("> [!tldr]") {
                latest.body = formatTLDRBlock(tldr) + "\n\n" + latest.body
            }
            latest.set("tldr_status", nil)
            latest.set("tldr_attempts", nil)
            _ = writeCoordinated(latest.render(), to: fileURL)
            return relativePath
        } catch {
            guard let freshRaw = readCoordinated(at: fileURL) else { return nil }
            var latest = ShareFrontmatter.parse(freshRaw)
            let attempts = (Int(latest.values["tldr_attempts"] ?? "") ?? 0) + 1
            if attempts >= 3 {
                latest.set("tldr_status", nil)
                latest.set("tldr_attempts", nil)
            } else {
                latest.set("tldr_attempts", "\(attempts)")
            }
            _ = writeCoordinated(latest.render(), to: fileURL)
            return nil
        }
    }

    private func extractPreservedMedia(from oldBody: String) -> String {
        let lines = oldBody.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("![[") && $0.hasSuffix("]]") }
        return lines.joined(separator: "\n\n")
    }

    private func formatTLDRBlock(_ tldr: String) -> String {
        let quoted = tldr.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { "> \($0)" }
            .joined(separator: "\n")
        return "> [!tldr] TL;DR\n" + quoted
    }

    private func renameIfNeeded(fileURL: URL, relativePath: String, desiredTitle: String) -> String {
        let cleanTitle = Self.sanitizedTitle(desiredTitle)
        guard !cleanTitle.isEmpty else { return relativePath }
        let currentStem = fileURL.deletingPathExtension().lastPathComponent
        if currentStem == cleanTitle { return relativePath }
        let dir = fileURL.deletingLastPathComponent()
        let fm = FileManager.default
        for idx in 0..<200 {
            let stem = idx == 0 ? cleanTitle : "\(cleanTitle) \(idx + 1)"
            let candidate = dir.appendingPathComponent("\(stem).md")
            let placeholder = dir.appendingPathComponent(".\(stem).md.icloud")
            if candidate.path == fileURL.path { return relativePath }
            if fm.fileExists(atPath: candidate.path) || fm.fileExists(atPath: placeholder.path) { continue }
            var coordErr: NSError?
            var moved = false
            NSFileCoordinator(filePresenter: nil).coordinate(
                writingItemAt: fileURL,
                options: .forMoving,
                writingItemAt: candidate,
                options: .forReplacing,
                error: &coordErr
            ) { src, dst in
                do {
                    try fm.moveItem(at: src, to: dst)
                    moved = true
                } catch {
                }
            }
            if moved {
                let folder = (relativePath as NSString).deletingLastPathComponent
                return folder.isEmpty ? candidate.lastPathComponent : "\(folder)/\(candidate.lastPathComponent)"
            }
        }
        return relativePath
    }

    private func readCoordinated(at url: URL) -> String? {
        var coordErr: NSError?
        var text: String?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordErr) { readable in
            text = try? String(contentsOf: readable, encoding: .utf8)
        }
        return text
    }

    private func writeCoordinated(_ content: String, to url: URL) -> Bool {
        guard let data = content.data(using: .utf8) else { return false }
        var coordErr: NSError?
        var ok = false
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordErr) { target in
            do {
                try data.write(to: target, options: .atomic)
                ok = true
            } catch {
            }
        }
        return ok
    }

    private func notifyVaultUpdated(oldPath: String, newPath: String) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: ShareClipConstants.vaultUpdatedNotification,
                object: nil,
                userInfo: ["oldPath": oldPath, "newPath": newPath]
            )
        }
    }

    static func sanitizedTitle(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|[]#^\t").union(.newlines)
        let collapsed = raw.components(separatedBy: forbidden)
            .joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
        var out = ""
        var bytes = 0
        for ch in collapsed {
            let n = ch.utf8.count
            if bytes + n > 140 { break }
            out.append(ch)
            bytes += n
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
    }

    static func todayString() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
