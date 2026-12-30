import Foundation

enum MarkdownKnowledge {
    struct LinkOccurrence {
        let isWiki: Bool
        let isEmbed: Bool
        let target: String
        let fragment: String
        let alias: String?
    }

    static func splitWikiInner(_ inner: String) -> (target: String, fragment: String, alias: String?, usedCaretWithoutHash: Bool) {
        let pipeParts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let beforePipe = String(pipeParts[0])
        let alias = pipeParts.count > 1 ? String(pipeParts[1]) : nil
        if let hash = beforePipe.firstIndex(of: "#") {
            let page = String(beforePipe[..<hash]).trimmingCharacters(in: .whitespaces)
            let frag = String(beforePipe[beforePipe.index(after: hash)...]).trimmingCharacters(in: .whitespaces)
            return (page, frag, alias, false)
        }
        if let caret = beforePipe.firstIndex(of: "^") {
            let page = String(beforePipe[..<caret]).trimmingCharacters(in: .whitespaces)
            let frag = String(beforePipe[caret...]).trimmingCharacters(in: .whitespaces)
            return (page, frag, alias, true)
        }
        return (beforePipe.trimmingCharacters(in: .whitespaces), "", alias, false)
    }

    static func fragment(in raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let inner = trimmed.hasPrefix("[[") && trimmed.hasSuffix("]]") ? String(trimmed.dropFirst(2).dropLast(2)) : trimmed
        let parsed = splitWikiInner(inner)
        let frag = parsed.fragment.isEmpty ? trimmed.components(separatedBy: "#").dropFirst().joined(separator: "#") : parsed.fragment
        return frag.removingPercentEncoding ?? frag
    }

    static func hasURIScheme(_ text: String) -> Bool {
        var it = text.utf8.makeIterator()
        guard let first = it.next(), (first >= 65 && first <= 90) || (first >= 97 && first <= 122) else { return false }
        while let b = it.next() {
            if b == 58 { return true }
            let ok = (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 43 || b == 45 || b == 46
            if !ok { return false }
        }
        return false
    }

    static func frontmatterAuthor(at url: URL) -> String? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        guard let data = try? fh.read(upToCount: 512), !data.isEmpty else { return nil }
        let head = String(decoding: data, as: UTF8.self)
        let start = head.hasPrefix("\u{FEFF}") ? head.index(after: head.startIndex) : head.startIndex
        guard head[start...].hasPrefix("---") else { return nil }
        let lines = head[start...].components(separatedBy: .newlines)
        guard lines.count > 1, lines[0].trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." { break }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard key == "author" || key == "by" else { continue }
            var val = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if (val.hasPrefix("\"") && val.hasSuffix("\"")) || (val.hasPrefix("'") && val.hasSuffix("'")), val.count >= 2 {
                val = String(val.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            }
            return val.isEmpty ? nil : val
        }
        return nil
    }

    static func splitLeadingFrontmatter(_ text: String, maxChars: Int = 2400) -> (prefix: String, remainder: Substring, hadFrontmatter: Bool) {
        let start = text.hasPrefix("\u{FEFF}") ? text.index(after: text.startIndex) : text.startIndex
        let sub = text[start...]
        if sub.hasPrefix("---") {
            var cursor = sub.index(sub.startIndex, offsetBy: 3)
            while cursor < sub.endIndex, sub[cursor] == " " || sub[cursor] == "\t" {
                cursor = sub.index(after: cursor)
            }
            if cursor < sub.endIndex, sub[cursor].isNewline {
                cursor = sub.index(after: cursor)
                let limit = sub.index(sub.startIndex, offsetBy: min(maxChars, sub.count))
                while cursor < limit {
                    let lineStart = cursor
                    while cursor < sub.endIndex, !sub[cursor].isNewline {
                        cursor = sub.index(after: cursor)
                    }
                    let trimmed = sub[lineStart..<cursor].trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
                    var afterLine = cursor
                    if afterLine < sub.endIndex, sub[afterLine].isNewline {
                        afterLine = sub.index(after: afterLine)
                    }
                    if trimmed == "---" || trimmed == "..." {
                        return (String(text[..<afterLine]), text[afterLine...], true)
                    }
                    cursor = afterLine
                }
            }
        }
        return ("", sub, false)
    }

    static func stripFrontmatter(_ text: String) -> String {
        let (_, remainder, hadFrontmatter) = splitLeadingFrontmatter(text, maxChars: max(2400, text.count))
        guard hadFrontmatter else { return text }
        var scan = remainder
        while !scan.isEmpty {
            let lineEnd = scan.firstIndex(where: \.isNewline) ?? scan.endIndex
            guard scan[..<lineEnd].allSatisfy({ $0 == " " || $0 == "\t" }) else { break }
            guard lineEnd < scan.endIndex else { return "" }
            scan = scan[scan.index(after: lineEnd)...]
        }
        return String(scan)
    }

    static func normalizeHeadingToken(_ raw: String, dropParenthetical: Bool) -> String {
        var s = raw.replacingOccurrences(of: "\\", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "`", with: "")
        s = s.replacingOccurrences(of: #"^\s*(?:(?:【[^】]*】|\[[^\]]*\])\s*)+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"^\s*(?:ref\s*(?:[:：\-—–]\s*)|岗位\s*)+"#, with: "", options: [.regularExpression, .caseInsensitive])
        if dropParenthetical {
            while let range = s.range(of: #"（[^）]*）|\([^)]*\)"#, options: .regularExpression) {
                s.removeSubrange(range)
            }
        }
        s = s.replacingOccurrences(of: #"(?:19|20)\d{2}[-./年](?:1[0-2]|0?[1-9])(?:[-./月](?:3[01]|[12]\d|0?[1-9])日?)?"#, with: "", options: .regularExpression)
        return s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func sanitizedHeadingBase(_ title: String) -> String {
        let reserved = CharacterSet(charactersIn: "/\\:?*\"<>|").union(.controlCharacters)
        var base = title.components(separatedBy: reserved).joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        base = base.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if base.lowercased().hasSuffix(".md") {
            base = String(base.dropLast(3)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        }
        while base.utf8.count > 220 { base.removeLast() }
        base = base.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return base.isEmpty ? "New Page" : base
    }

    static func headingRepeatsName(h1: String, name: String) -> Bool {
        let cleanH1 = h1.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanH1.isEmpty, !cleanName.isEmpty else { return false }
        if cleanH1 == cleanName || cleanH1.caseInsensitiveCompare(cleanName) == .orderedSame {
            return true
        }
        let base = sanitizedHeadingBase(cleanH1)
        if base.caseInsensitiveCompare(cleanName) == .orderedSame {
            return true
        }
        let lowerName = cleanName.lowercased()
        let numberedPrefix = base.lowercased() + " "
        if !base.isEmpty, lowerName.hasPrefix(numberedPrefix) {
            let suffix = lowerName.dropFirst(numberedPrefix.count)
            if !suffix.isEmpty, suffix.allSatisfy({ $0.isASCII && $0.isNumber }) {
                return true
            }
        }
        let hc = normalizeHeadingToken(cleanH1, dropParenthetical: false)
        let nc = normalizeHeadingToken(cleanName, dropParenthetical: false)
        let hs = normalizeHeadingToken(cleanH1, dropParenthetical: true)
        let ns = normalizeHeadingToken(cleanName, dropParenthetical: true)
        if !nc.isEmpty && hc == nc { return true }
        if nc.count >= 4 && hc.count >= 4 && (hc.hasPrefix(nc) || nc.hasPrefix(hc)) { return true }
        if ns.count >= 4 && hs.count >= 4 && (hs == ns || hs.hasPrefix(ns) || ns.hasPrefix(hs)) { return true }
        if hs.count >= 5 && ns.count >= 5 && (ns.contains(hs) || hs.contains(ns)) { return true }
        if hc.commonPrefix(with: nc).count >= 6 { return true }
        if (nc == "jd" || nc == "hrcall") && hc.contains(nc) { return true }
        return false
    }

    static func leadingHeadingTitle(_ text: String, allowSecondLevel: Bool = false) -> String? {
        let body = stripFrontmatter(text)
        for line in body.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("# ") || trimmed.hasPrefix("#\t") {
                let title = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                return title.isEmpty ? nil : title
            }
            if allowSecondLevel, trimmed.hasPrefix("## ") {
                let title = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                return title.isEmpty ? nil : title
            }
            return nil
        }
        return nil
    }

    static func droppingLeadingHeading(_ text: String) -> String {
        let (prefix, remainder, _) = splitLeadingFrontmatter(text, maxChars: max(2400, text.count))
        var lines = String(remainder).components(separatedBy: "\n")
        guard let idx = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
              lines[idx].trimmingCharacters(in: .whitespaces).hasPrefix("#") else { return text }
        lines.removeSubrange(0...idx)
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        let rest = lines.joined(separator: "\n")
        return prefix.isEmpty ? rest : prefix + (rest.isEmpty ? "" : "\n" + rest)
    }

    struct FenceToken {
        let char: Character
        let count: Int
        let infoHasBacktick: Bool
        let trailingIsBlank: Bool
    }

    static func parseFenceLine(_ line: String) -> FenceToken? {
        var spaces = 0
        var i = line.startIndex
        while i < line.endIndex, line[i] == " ", spaces < 4 { spaces += 1; i = line.index(after: i) }
        guard spaces < 4, i < line.endIndex else { return nil }
        let ch = line[i]
        guard ch == "`" || ch == "~" else { return nil }
        var count = 0
        while i < line.endIndex, line[i] == ch { count += 1; i = line.index(after: i) }
        guard count >= 3 else { return nil }
        let rest = line[i...]
        let hasTick = ch == "`" && rest.contains("`")
        let blank = rest.allSatisfy { $0 == " " || $0 == "\t" }
        return FenceToken(char: ch, count: count, infoHasBacktick: hasTick, trailingIsBlank: blank)
    }

    struct FenceState {
        private(set) var open: (char: Character, count: Int)? = nil
        var isInside: Bool { open != nil }
        mutating func step(_ line: String) -> Bool {
            guard let tok = parseFenceLine(line) else { return false }
            if let current = open {
                if tok.char == current.char, tok.count >= current.count, tok.trailingIsBlank {
                    open = nil
                    return true
                }
                return false
            } else {
                guard !tok.infoHasBacktick else { return false }
                open = (tok.char, tok.count)
                return true
            }
        }
    }

    static func headings(in text: String) -> [(level: Int, title: String)] {
        let body = stripFrontmatter(text)
        var fence = FenceState()
        var result: [(level: Int, title: String)] = []
        for rawLine in body.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if fence.step(line) { continue }
            guard !fence.isInside else { continue }
            let trimmed = line.drop(while: { $0 == " " })
            let level = trimmed.prefix(while: { $0 == "#" }).count
            guard (1...6).contains(level), trimmed.count > level else { continue }
            let after = trimmed[trimmed.index(trimmed.startIndex, offsetBy: level)]
            guard after == " " || after == "\t" else { continue }
            var title = String(trimmed.dropFirst(level + 1)).trimmingCharacters(in: .whitespaces)
            while title.hasSuffix("#") { title.removeLast() }
            title = title.trimmingCharacters(in: .whitespaces)
            if !title.isEmpty { result.append((level, title)) }
        }
        return result
    }

    static func headingSlug(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: #"[*_`~]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return stripped.replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression)
    }

    private static func headingMatches(_ heading: String, _ fragment: String) -> Bool {
        let cleanFrag = (fragment.removingPercentEncoding ?? fragment).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanFrag.isEmpty else { return false }
        if heading.compare(cleanFrag, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { return true }
        let plain = heading.replacingOccurrences(of: #"[*_`~]+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if plain.compare(cleanFrag, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { return true }
        return headingSlug(heading) == headingSlug(cleanFrag)
    }

    static func extractEmbed(from text: String, fragment: String, pageName: String) -> String {
        var body = stripFrontmatter(text)
        let clean = (fragment.removingPercentEncoding ?? fragment).trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
            let firstLine = trimmedBody.prefix { !$0.isNewline }
            if firstLine.hasPrefix("#"), let space = firstLine.dropFirst().first, space == " " || space == "\t" {
                let headingTitle = String(firstLine.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if headingRepeatsName(h1: headingTitle, name: pageName) {
                    var rest = Substring(trimmedBody).drop { !$0.isNewline }
                    while rest.first?.isNewline == true { rest = rest.dropFirst() }
                    body = String(rest)
                } else {
                    body = trimmedBody
                }
            } else {
                body = trimmedBody
            }
            return body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let lines = body.components(separatedBy: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }
        if clean.hasPrefix("^") {
            let id = String(clean.dropFirst()).trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty else { return "" }
            let suffix = "^" + id
            var fence = FenceState()
            for i in lines.indices {
                let line = lines[i]
                _ = fence.step(line)
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed == suffix, i > 0 {
                    if let closeTok = parseFenceLine(lines[i - 1]), closeTok.trailingIsBlank {
                        var start = i - 1
                        while start > 0 {
                            start -= 1
                            if let openTok = parseFenceLine(lines[start]), !openTok.infoHasBacktick, openTok.char == closeTok.char, closeTok.count >= openTok.count { break }
                        }
                        return lines[start..<i].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    var start = i - 1
                    while start > 0 && !lines[start - 1].trimmingCharacters(in: .whitespaces).isEmpty { start -= 1 }
                    return lines[start..<i].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if !fence.isInside, (trimmed.hasSuffix(" " + suffix) || trimmed.hasSuffix("\t" + suffix)) {
                    var start = i
                    while start > 0 {
                        let prev = lines[start - 1].trimmingCharacters(in: .whitespaces)
                        if prev.isEmpty || prev.hasPrefix("#") || (parseFenceLine(prev).map { !$0.infoHasBacktick } ?? false) { break }
                        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") { break }
                        start -= 1
                    }
                    var block = Array(lines[start...i])
                    if let last = block.last, let range = last.range(of: #"\s+\^\#(NSRegularExpression.escapedPattern(for: id))\s*$"#, options: .regularExpression) {
                        block[block.count - 1] = String(last[..<range.lowerBound])
                    }
                    return block.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return ""
        }
        var fence = FenceState()
        var captureLevel: Int? = nil
        var captured: [String] = []
        for line in lines {
            if fence.step(line) {
                if captureLevel != nil { captured.append(line) }
                continue
            }
            if !fence.isInside {
                let trimmed = line.drop(while: { $0 == " " })
                let level = trimmed.prefix(while: { $0 == "#" }).count
                if (1...6).contains(level), trimmed.count > level {
                    let after = trimmed[trimmed.index(trimmed.startIndex, offsetBy: level)]
                    if after == " " || after == "\t" {
                        var title = String(trimmed.dropFirst(level + 1)).trimmingCharacters(in: .whitespaces)
                        while title.hasSuffix("#") { title.removeLast() }
                        title = title.trimmingCharacters(in: .whitespaces)
                        if let active = captureLevel {
                            if level <= active { break }
                        } else if headingMatches(title, clean) {
                            captureLevel = level
                            continue
                        }
                    }
                }
            }
            if captureLevel != nil { captured.append(line) }
        }
        return captured.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let inlineTagRegex = try! NSRegularExpression(pattern: #"(?:^|(?<=[\s(\[>，「『【（：；，。]))#([\p{L}\p{N}_\-/]+)"#)
    private static let pureDigitsRegex = try! NSRegularExpression(pattern: #"^\d+$"#)
    private static let hexColorRegex = try! NSRegularExpression(pattern: #"^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"#)

    private static func isValidTagName(_ raw: String) -> Bool {
        let tag = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !tag.isEmpty, tag.count <= 80 else { return false }
        let range = NSRange(tag.startIndex..., in: tag)
        if pureDigitsRegex.firstMatch(in: tag, range: range) != nil { return false }
        if hexColorRegex.firstMatch(in: tag, range: range) != nil {
            if tag.contains(where: \.isNumber) { return false }
            let lower = tag.lowercased()
            if Set(lower).count == 1 { return false }
        }
        return tag.unicodeScalars.contains { CharacterSet.letters.contains($0) }
    }

    private static func cleanFrontmatterTag(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")) {
            value = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while value.hasPrefix("#") { value.removeFirst() }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return isValidTagName(value) ? value : nil
    }

    static func tags(in text: String) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        func add(_ raw: String) {
            guard let clean = cleanFrontmatterTag(raw) else { return }
            let key = clean.lowercased()
            if seen.insert(key).inserted { ordered.append(clean) }
        }
        let lines = text.components(separatedBy: "\n")
        var bodyStart = 0
        if let first = lines.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\r")), first == "---" {
            var fmEnd: Int? = nil
            for i in 1..<lines.count {
                let t = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if t == "---" || t == "..." { fmEnd = i; break }
            }
            if let fmEnd {
                bodyStart = fmEnd + 1
                var inTagsList = false
                for i in 1..<fmEnd {
                    let line = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty { continue }
                    if inTagsList {
                        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                            add(String(trimmed.dropFirst(2)))
                            continue
                        } else if !line.hasPrefix(" ") && !line.hasPrefix("\t") {
                            inTagsList = false
                        }
                    }
                    let lower = trimmed.lowercased()
                    if lower.hasPrefix("tags:") || lower.hasPrefix("tag:") {
                        let colon = trimmed.firstIndex(of: ":")!
                        var value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        if value.isEmpty {
                            inTagsList = true
                        } else {
                            if value.hasPrefix("[") && value.hasSuffix("]") {
                                value = String(value.dropFirst().dropLast())
                            }
                            for item in value.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
                                add(String(item))
                            }
                        }
                    }
                }
            }
        }
        var fence = FenceState()
        for i in bodyStart..<lines.count {
            let line = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if fence.step(line) { continue }
            guard !fence.isInside, line.contains("#") else { continue }
            let scrubbed = scrubCodeAndLinks(in: line, scrubWikiLinks: true, scrubMarkdownLinks: true)
            let range = NSRange(scrubbed.startIndex..., in: scrubbed)
            for match in inlineTagRegex.matches(in: scrubbed, range: range) {
                if let r = Range(match.range(at: 1), in: scrubbed) {
                    let candidate = String(scrubbed[r])
                    if isValidTagName(candidate) { add(candidate) }
                }
            }
        }
        return ordered
    }

    private static func scrubCodeAndLinks(in line: String, scrubWikiLinks: Bool, scrubMarkdownLinks: Bool) -> String {
        var chars = Array(line.utf16)
        let n = chars.count
        var i = 0
        func blank(_ from: Int, _ to: Int) {
            for k in from..<min(to, n) { chars[k] = 32 }
        }
        func isSpace(_ c: UInt16) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 }
        while i < n {
            if chars[i] == 96 {
                var ticks = 1
                while i + ticks < n && chars[i + ticks] == 96 { ticks += 1 }
                var j = i + ticks
                var closed = false
                while j < n {
                    if chars[j] == 96 {
                        var closeTicks = 1
                        while j + closeTicks < n && chars[j + closeTicks] == 96 { closeTicks += 1 }
                        if closeTicks == ticks {
                            blank(i, j + closeTicks)
                            i = j + closeTicks
                            closed = true
                            break
                        }
                        j += closeTicks
                    } else { j += 1 }
                }
                if !closed { i += ticks }
                continue
            }
            if scrubWikiLinks, i + 1 < n, (chars[i] == 91 && chars[i + 1] == 91) || (chars[i] == 33 && i + 2 < n && chars[i + 1] == 91 && chars[i + 2] == 91) {
                let start = i
                var j = chars[i] == 33 ? i + 3 : i + 2
                var found = false
                while j + 1 < n {
                    if chars[j] == 91 { break }
                    if chars[j] == 93 {
                        if chars[j + 1] == 93 {
                            blank(start, j + 2)
                            i = j + 2
                            found = true
                        }
                        break
                    }
                    j += 1
                }
                if found { continue }
            }
            if scrubMarkdownLinks, (chars[i] == 91 || (chars[i] == 33 && i + 1 < n && chars[i + 1] == 91)) {
                let start = i
                var j = chars[i] == 33 ? i + 2 : i + 1
                var bracketDepth = 1
                while j < n && bracketDepth > 0 {
                    if chars[j] == 92, j + 1 < n { j += 2; continue }
                    if chars[j] == 91 { bracketDepth += 1 }
                    else if chars[j] == 93 { bracketDepth -= 1; if bracketDepth == 0 { break } }
                    j += 1
                }
                if bracketDepth == 0 && j + 1 < n && chars[j] == 93 && chars[j + 1] == 40 {
                    var k = j + 2
                    var depth = 1
                    while k < n && depth > 0 {
                        if chars[k] == 40 { depth += 1 }
                        else if chars[k] == 41 { depth -= 1 }
                        k += 1
                    }
                    if depth == 0 {
                        blank(start, k)
                        i = k
                        continue
                    }
                }
            }
            if i + 7 < n, chars[i] == 104, chars[i + 1] == 116, chars[i + 2] == 116, chars[i + 3] == 112 {
                let isHTTP = chars[i + 4] == 58
                let isHTTPS = chars[i + 4] == 115 && chars[i + 5] == 58
                if isHTTP || isHTTPS {
                    var j = i + (isHTTPS ? 6 : 5)
                    while j < n && !isSpace(chars[j]) && chars[j] != 41 && chars[j] != 93 && chars[j] != 62 { j += 1 }
                    blank(i, j)
                    i = j
                    continue
                }
            }
            i += 1
        }
        return String(decoding: chars, as: UTF16.self)
    }

    static func links(in text: String) -> [LinkOccurrence] {
        guard text.contains("[") else { return [] }
        let body = stripFrontmatter(text)
        var fence = FenceState()
        var result: [LinkOccurrence] = []
        for rawLine in body.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if fence.step(line) { continue }
            guard !fence.isInside, line.contains("[") else { continue }
            let codeFree = scrubCodeAndLinks(in: line, scrubWikiLinks: false, scrubMarkdownLinks: false)
            let ns = codeFree as NSString
            let len = ns.length
            var idx = 0
            while idx < len {
                let ch = ns.character(at: idx)
                let bang = ch == 33
                if (bang && idx + 2 < len && ns.character(at: idx + 1) == 91 && ns.character(at: idx + 2) == 91) || (!bang && ch == 91 && idx + 1 < len && ns.character(at: idx + 1) == 91) {
                    let openEnd = bang ? idx + 3 : idx + 2
                    var w = openEnd
                    var closeLoc: Int? = nil
                    while w + 1 < len {
                        let cw = ns.character(at: w)
                        if cw == 91 { break }
                        if cw == 93 {
                            if ns.character(at: w + 1) == 93 { closeLoc = w }
                            break
                        }
                        w += 1
                    }
                    if let closeLoc {
                        let inner = ns.substring(with: NSRange(location: openEnd, length: closeLoc - openEnd))
                        let parsed = splitWikiInner(inner)
                        result.append(LinkOccurrence(isWiki: true, isEmbed: bang, target: parsed.target, fragment: parsed.fragment, alias: parsed.alias))
                        idx = closeLoc + 2
                        continue
                    }
                }
                if (bang && idx + 1 < len && ns.character(at: idx + 1) == 91) || (!bang && ch == 91) {
                    let labelStart = bang ? idx + 2 : idx + 1
                    var j = labelStart
                    var bracketDepth = 1
                    while j < len && bracketDepth > 0 {
                        let c = ns.character(at: j)
                        if c == 92, j + 1 < len { j += 2; continue }
                        if c == 91 { bracketDepth += 1 }
                        else if c == 93 { bracketDepth -= 1; if bracketDepth == 0 { break } }
                        j += 1
                    }
                    if bracketDepth == 0 && j + 1 < len && ns.character(at: j) == 93 && ns.character(at: j + 1) == 40 {
                        var k = j + 2
                        var depth = 1
                        while k < len && depth > 0 {
                            let c = ns.character(at: k)
                            if c == 40 { depth += 1 } else if c == 41 { depth -= 1 }
                            k += 1
                        }
                        if depth == 0 {
                            let label = ns.substring(with: NSRange(location: labelStart, length: j - labelStart))
                            var dest = ns.substring(with: NSRange(location: j + 2, length: (k - 1) - (j + 2))).trimmingCharacters(in: .whitespaces)
                            if dest.hasPrefix("<"), let gt = dest.firstIndex(of: ">") {
                                dest = String(dest[dest.index(after: dest.startIndex)..<gt])
                            } else if let sp = dest.firstIndex(where: \.isWhitespace) {
                                dest = String(dest[..<sp])
                            }
                            let parts = dest.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                            let page = String(parts[0])
                            let frag = parts.count > 1 ? String(parts[1]) : ""
                            result.append(LinkOccurrence(isWiki: false, isEmbed: bang, target: page, fragment: frag, alias: label))
                            idx = k
                            continue
                        }
                    }
                }
                idx += 1
            }
        }
        return result
    }

    static func shortestWikiTarget(to targetPath: String, from sourcePath: String, in index: VaultIndex) -> String {
        let ext = (targetPath as NSString).pathExtension.lowercased()
        let isMarkdown = ext == "md" || ext == "markdown"
        let withoutExt = isMarkdown ? (targetPath as NSString).deletingPathExtension : targetPath
        let stem = (withoutExt as NSString).lastPathComponent
        if index.resolvedEntry(stem, from: sourcePath)?.relativePath == targetPath { return stem }
        let sourceFolder = (sourcePath as NSString).deletingLastPathComponent
        let targetFolder = (targetPath as NSString).deletingLastPathComponent
        if !sourceFolder.isEmpty, sourceFolder == targetFolder {
            let local = isMarkdown ? stem : (targetPath as NSString).lastPathComponent
            if index.resolvedEntry(local, from: sourcePath)?.relativePath == targetPath { return local }
        }
        return withoutExt
    }

    static func relativeMarkdownTarget(to targetPath: String, from sourcePath: String) -> String {
        let sourceParts = sourcePath.split(separator: "/").dropLast().map(String.init)
        let targetParts = targetPath.split(separator: "/").map(String.init)
        var common = 0
        while common < sourceParts.count && common < targetParts.count - 1 && sourceParts[common] == targetParts[common] { common += 1 }
        let ups = Array(repeating: "..", count: sourceParts.count - common)
        let downs = Array(targetParts[common...])
        return (ups + downs).joined(separator: "/")
    }

    static func rewriteLinks(in text: String, oldSourcePath: String, newSourcePath: String, before: VaultIndex, after: VaultIndex, moved: [String: String]) -> String {
        guard (!moved.isEmpty || oldSourcePath != newSourcePath), text.contains("[") else { return text }
        let lines = text.components(separatedBy: "\n")
        var fence = FenceState()
        var changed = false
        var outLines: [String] = []
        outLines.reserveCapacity(lines.count)

        for rawLine in lines {
            let hasCR = rawLine.hasSuffix("\r")
            let line = hasCR ? String(rawLine.dropLast()) : rawLine
            if fence.step(line) {
                outLines.append(rawLine)
                continue
            }
            guard !fence.isInside, line.contains("[") else {
                outLines.append(rawLine)
                continue
            }
            let rewritten = rewriteLine(line, oldSourcePath: oldSourcePath, newSourcePath: newSourcePath, before: before, after: after, moved: moved)
            if rewritten != line { changed = true }
            outLines.append(hasCR ? rewritten + "\r" : rewritten)
        }
        return changed ? outLines.joined(separator: "\n") : text
    }

    private static func encodeMarkdownLinkPath(_ path: String) -> String {
        var result = ""
        result.reserveCapacity(path.count)
        for ch in path {
            switch ch {
            case "%": result += "%25"
            case "#": result += "%23"
            case ")": result += "%29"
            case "(": result += "%28"
            case " ": result += "%20"
            case "<": result += "%3C"
            case ">": result += "%3E"
            default: result.append(ch)
            }
        }
        return result
    }

    private static func rewriteLine(_ line: String, oldSourcePath: String, newSourcePath: String, before: VaultIndex, after: VaultIndex, moved: [String: String]) -> String {
        let ns = line as NSString
        let len = ns.length
        var idx = 0
        var out = ""
        while idx < len {
            let ch = ns.character(at: idx)
            if ch == 96 {
                var ticks = 1
                while idx + ticks < len && ns.character(at: idx + ticks) == 96 { ticks += 1 }
                var j = idx + ticks
                var closedEnd: Int? = nil
                while j < len {
                    if ns.character(at: j) == 96 {
                        var closeTicks = 1
                        while j + closeTicks < len && ns.character(at: j + closeTicks) == 96 { closeTicks += 1 }
                        if closeTicks == ticks {
                            closedEnd = j + closeTicks
                            break
                        }
                        j += closeTicks
                    } else {
                        j += 1
                    }
                }
                if let end = closedEnd {
                    out += ns.substring(with: NSRange(location: idx, length: end - idx))
                    idx = end
                } else {
                    out += ns.substring(with: NSRange(location: idx, length: ticks))
                    idx += ticks
                }
                continue
            }
            let bang = ch == 33
            if (bang && idx + 2 < len && ns.character(at: idx + 1) == 91 && ns.character(at: idx + 2) == 91) || (!bang && ch == 91 && idx + 1 < len && ns.character(at: idx + 1) == 91) {
                let openEnd = bang ? idx + 3 : idx + 2
                var w = openEnd
                var closeLoc: Int? = nil
                while w + 1 < len {
                    let cw = ns.character(at: w)
                    if cw == 91 { break }
                    if cw == 93 {
                        if ns.character(at: w + 1) == 93 { closeLoc = w }
                        break
                    }
                    w += 1
                }
                if let closeLoc {
                    let fullRange = NSRange(location: idx, length: closeLoc + 2 - idx)
                    let inner = ns.substring(with: NSRange(location: openEnd, length: closeLoc - openEnd))
                    let parsed = splitWikiInner(inner)
                    if !parsed.target.isEmpty, let oldEntry = before.resolvedEntry(parsed.target, from: oldSourcePath) {
                        let desired = moved[oldEntry.relativePath] ?? oldEntry.relativePath
                        let targetMoved = moved[oldEntry.relativePath] != nil
                        let stillValid = !targetMoved && after.resolvedEntry(parsed.target, from: newSourcePath)?.relativePath == desired
                        if !stillValid {
                            let nextTarget = shortestWikiTarget(to: desired, from: newSourcePath, in: after)
                            let fragPart = parsed.fragment.isEmpty ? "" : (parsed.usedCaretWithoutHash ? parsed.fragment : "#" + parsed.fragment)
                            let aliasPart = parsed.alias.map { "|" + $0 } ?? ""
                            out += (bang ? "![[" : "[[") + nextTarget + fragPart + aliasPart + "]]"
                            idx = closeLoc + 2
                            continue
                        }
                    }
                    out += ns.substring(with: fullRange)
                    idx = closeLoc + 2
                    continue
                }
            }
            if (bang && idx + 1 < len && ns.character(at: idx + 1) == 91) || (!bang && ch == 91) {
                let labelStart = bang ? idx + 2 : idx + 1
                var j = labelStart
                var bracketDepth = 1
                while j < len && bracketDepth > 0 {
                    let c = ns.character(at: j)
                    if c == 92, j + 1 < len { j += 2; continue }
                    if c == 91 { bracketDepth += 1 }
                    else if c == 93 { bracketDepth -= 1; if bracketDepth == 0 { break } }
                    j += 1
                }
                if bracketDepth == 0 && j + 1 < len && ns.character(at: j) == 93 && ns.character(at: j + 1) == 40 {
                    var k = j + 2
                    var depth = 1
                    while k < len && depth > 0 {
                        let c = ns.character(at: k)
                        if c == 40 { depth += 1 } else if c == 41 { depth -= 1 }
                        k += 1
                    }
                    if depth == 0 {
                        let fullRange = NSRange(location: idx, length: k - idx)
                        let label = ns.substring(with: NSRange(location: labelStart, length: j - labelStart))
                        let rawDest = ns.substring(with: NSRange(location: j + 2, length: (k - 1) - (j + 2)))
                        let trimmedDest = rawDest.trimmingCharacters(in: .whitespaces)
                        var urlPart = trimmedDest
                        var titleSuffix = ""
                        var angled = false
                        if trimmedDest.hasPrefix("<"), let gt = trimmedDest.firstIndex(of: ">") {
                            angled = true
                            urlPart = String(trimmedDest[trimmedDest.index(after: trimmedDest.startIndex)..<gt])
                            titleSuffix = String(trimmedDest[trimmedDest.index(after: gt)...])
                        } else if let sp = trimmedDest.firstIndex(where: \.isWhitespace) {
                            urlPart = String(trimmedDest[..<sp])
                            titleSuffix = String(trimmedDest[sp...])
                        }
                        if !urlPart.hasPrefix("#"), !urlPart.isEmpty,
                           !hasURIScheme(urlPart) {
                            let oldEntry: VaultEntry?
                            let pathPart: String
                            let fragSuffix: String
                            if let direct = before.resolvedEntry(urlPart, from: oldSourcePath) {
                                oldEntry = direct
                                pathPart = urlPart
                                fragSuffix = ""
                            } else {
                                let parts = urlPart.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                                pathPart = String(parts[0])
                                fragSuffix = parts.count > 1 ? "#" + String(parts[1]) : ""
                                oldEntry = pathPart.isEmpty ? nil : before.resolvedEntry(pathPart, from: oldSourcePath)
                            }
                            if let oldEntry {
                                let desired = moved[oldEntry.relativePath] ?? oldEntry.relativePath
                                let targetMoved = moved[oldEntry.relativePath] != nil
                                let stillValid = !targetMoved && after.resolvedEntry(pathPart, from: newSourcePath)?.relativePath == desired
                                if !stillValid {
                                    let rel = relativeMarkdownTarget(to: desired, from: newSourcePath)
                                    let encodedRel = encodeMarkdownLinkPath(rel)
                                    let formatted = angled ? "<" + encodedRel + fragSuffix + ">" : encodedRel + fragSuffix
                                    out += (bang ? "![" : "[") + label + "](" + formatted + titleSuffix + ")"
                                    idx = k
                                    continue
                                }
                            }
                        }
                        out += ns.substring(with: fullRange)
                        idx = k
                        continue
                    }
                }
            }
            out += ns.substring(with: NSRange(location: idx, length: 1))
            idx += 1
        }
        return out
    }

    private static func isASCIIWordUnit(_ u: unichar) -> Bool {
        (u >= 48 && u <= 57) || (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || u == 95
    }

    static func findUnlinkedMentions(of names: [String], in text: String, limit: Int = 3) -> [(match: String, snippet: String, location: Int, length: Int)] {
        let candidates = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
            .sorted { $0.count > $1.count }
        guard !candidates.isEmpty else { return [] }
        let nsFull = text as NSString
        let lines = text.components(separatedBy: "\n")
        var bodyStartLine = 0
        if let first = lines.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\r")), first == "---" {
            for i in 1..<lines.count {
                let t = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if t == "---" || t == "..." { bodyStartLine = i + 1; break }
            }
        }
        var fence = FenceState()
        var offset = 0
        var results: [(match: String, snippet: String, location: Int, length: Int)] = []

        for i in lines.indices {
            let rawLine = lines[i]
            let lineLen = (rawLine as NSString).length
            defer { offset += lineLen + 1 }
            guard i >= bodyStartLine else { continue }
            let cleanLine = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if fence.step(cleanLine) { continue }
            guard !fence.isInside else { continue }
            if i == bodyStartLine && (cleanLine.hasPrefix("# ") || cleanLine.hasPrefix("#\t")) { continue }
            let scrubbed = scrubCodeAndLinks(in: rawLine, scrubWikiLinks: true, scrubMarkdownLinks: true)
            let nsLine = scrubbed as NSString
            guard nsLine.length == lineLen else { continue }
            var usedRanges: [NSRange] = []
            for name in candidates {
                var searchRange = NSRange(location: 0, length: lineLen)
                while searchRange.length > 0 && results.count < limit {
                    let hit = nsLine.range(of: name, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
                    guard hit.location != NSNotFound else { break }
                    let nextLoc = hit.location + max(1, hit.length)
                    searchRange = NSRange(location: nextLoc, length: max(0, lineLen - nextLoc))
                    if usedRanges.contains(where: { NSIntersectionRange($0, hit).length > 0 }) { continue }
                    let firstChar = nsLine.character(at: hit.location)
                    let lastChar = nsLine.character(at: hit.location + hit.length - 1)
                    if isASCIIWordUnit(firstChar), hit.location > 0 {
                        let prev = nsLine.character(at: hit.location - 1)
                        if isASCIIWordUnit(prev) || prev == 47 || prev == 46 { continue }
                    }
                    if isASCIIWordUnit(lastChar), hit.location + hit.length < lineLen {
                        let next = nsLine.character(at: hit.location + hit.length)
                        if isASCIIWordUnit(next) || next == 47 || next == 46 { continue }
                    }
                    usedRanges.append(hit)
                    let globalLoc = offset + hit.location
                    guard globalLoc + hit.length <= nsFull.length else { continue }
                    let matched = nsFull.substring(with: NSRange(location: globalLoc, length: hit.length))
                    let snipStart = max(0, hit.location - 26)
                    let snipLen = min(lineLen - snipStart, hit.length + 72)
                    let rawOriginalLine = rawLine as NSString
                    let snip = (snipStart > 0 ? "…" : "") + rawOriginalLine.substring(with: NSRange(location: snipStart, length: snipLen)).trimmingCharacters(in: .whitespacesAndNewlines)
                    results.append((matched, snip, globalLoc, hit.length))
                }
                if results.count >= limit { return results }
            }
        }
        return results
    }

    static func substituteTemplate(_ text: String, title: String, moduleName: String, now: Date = Date()) -> String {
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let dateStr = df.string(from: now)
        df.dateFormat = "HH:mm"
        let timeStr = df.string(from: now)
        let dateTimeStr = "\(dateStr) \(timeStr)"
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "New Page" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = stripLeadingMatchingHeading(text, fallbackTitle: cleanTitle)
        for (token, value) in [
            ("{{date}}", dateStr), ("{{DATE}}", dateStr),
            ("{{time}}", timeStr), ("{{TIME}}", timeStr),
            ("{{datetime}}", dateTimeStr), ("{{DATETIME}}", dateTimeStr),
            ("{{title}}", cleanTitle), ("{{TITLE}}", cleanTitle),
            ("{{module}}", moduleName), ("{{MODULE}}", moduleName)
        ] {
            out = out.replacingOccurrences(of: token, with: value)
        }
        return out
    }

    private static func stripLeadingMatchingHeading(_ text: String, fallbackTitle: String) -> String {
        let (fmPrefix, remainder, hadFM) = splitLeadingFrontmatter(text)
        var scan = remainder
        var blankSeparator = Substring()
        while !scan.isEmpty {
            let lineEnd = scan.firstIndex(where: \.isNewline) ?? scan.endIndex
            guard scan[..<lineEnd].allSatisfy({ $0 == " " || $0 == "\t" }) else { break }
            guard lineEnd < scan.endIndex else { return text }
            let next = scan.index(after: lineEnd)
            if blankSeparator.isEmpty {
                blankSeparator = scan[lineEnd..<next]
            }
            scan = scan[next...]
        }
        let firstLine = scan.prefix { !$0.isNewline }
        guard firstLine.hasPrefix("#"), let space = firstLine.dropFirst().first, space == " " || space == "\t" else { return text }
        let heading = String(firstLine.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        let expandedHeading = heading
            .replacingOccurrences(of: "{{title}}", with: fallbackTitle)
            .replacingOccurrences(of: "{{TITLE}}", with: fallbackTitle)
        if heading == "{{title}}" || heading == "{{TITLE}}"
            || headingRepeatsName(h1: heading, name: fallbackTitle)
            || headingRepeatsName(h1: expandedHeading, name: fallbackTitle) {
            var rest = scan.drop { !$0.isNewline }
            for _ in 0..<2 where rest.first?.isNewline == true { rest = rest.dropFirst() }
            if hadFM {
                let sep = (!rest.isEmpty && !blankSeparator.isEmpty) ? String(blankSeparator) : ""
                return fmPrefix + sep + String(rest)
            }
            return String(rest)
        }
        return text
    }
}
