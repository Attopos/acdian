import Foundation

enum EPUBHighlightColor: String, CaseIterable, Codable, Identifiable {
    case yellow, green, blue, pink
    var id: String { rawValue }
    var badge: String {
        switch self {
        case .yellow: return "🟡"
        case .green: return "🟢"
        case .blue: return "🔵"
        case .pink: return "🩷"
        }
    }
}

struct EPUBHighlight: Identifiable, Codable, Equatable {
    let id: String
    let bookRelativePath: String
    let chapterIndex: Int
    let chapterTitle: String
    let pageNumber: Int
    let startOffset: Int
    let endOffset: Int
    let text: String
    var note: String
    var color: EPUBHighlightColor
    let createdAt: Date
}

enum EPUBHighlightStore {
    private static let sidecarName = ".acdian-highlights.json"

    private static func sidecarURL(root: URL) -> URL {
        root.appendingPathComponent(BookStore.folderPath,isDirectory:true).appendingPathComponent(sidecarName)
    }

    static func notesRelativePath(bookTitle: String) -> String {
        let cleaned = bookTitle
            .replacingOccurrences(of:"/",with:"-")
            .replacingOccurrences(of:":",with:"-")
            .replacingOccurrences(of:"\\",with:"-")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        let safe = cleaned.isEmpty ? "Book" : cleaned
        return "\(BookStore.folderPath)/\(safe) · 书摘.md"
    }

    static func deepLink(bookRelativePath: String, highlightID: String, label: String) -> String {
        "[[\(bookRelativePath)#hl=\(highlightID)|\(label)]]"
    }

    private static func loadAll(root: URL) -> [String:[EPUBHighlight]] {
        let url = sidecarURL(root:root)
        guard let data = try? Data(contentsOf:url),
              let decoded = try? JSONDecoder().decode([String:[EPUBHighlight]].self,from:data) else {
            return [:]
        }
        return decoded
    }

    private static func saveAll(_ map: [String:[EPUBHighlight]], root: URL) {
        let dir = root.appendingPathComponent(BookStore.folderPath,isDirectory:true)
        try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted,.sortedKeys]
        if let data = try? enc.encode(map) {
            try? data.write(to:sidecarURL(root:root),options:.atomic)
        }
    }

    static func load(bookRelativePath: String, root: URL) -> [EPUBHighlight] {
        let list = loadAll(root:root)[bookRelativePath] ?? []
        return list.sorted { a, b in
            if a.chapterIndex != b.chapterIndex { return a.chapterIndex < b.chapterIndex }
            if a.startOffset != b.startOffset { return a.startOffset < b.startOffset }
            return a.createdAt < b.createdAt
        }
    }

    @discardableResult
    static func upsert(_ highlight: EPUBHighlight, bookTitle: String, author: String, root: URL) -> (highlights: [EPUBHighlight], notesPath: String, markdown: String) {
        var all = loadAll(root:root)
        var list = all[highlight.bookRelativePath] ?? []
        if let idx = list.firstIndex(where: { $0.id == highlight.id }) {
            list[idx] = highlight
        } else {
            list.append(highlight)
        }
        list.sort { a, b in
            if a.chapterIndex != b.chapterIndex { return a.chapterIndex < b.chapterIndex }
            if a.startOffset != b.startOffset { return a.startOffset < b.startOffset }
            return a.createdAt < b.createdAt
        }
        all[highlight.bookRelativePath] = list
        saveAll(all,root:root)
        let (path, md) = writeMarkdown(highlights:list,bookRelativePath:highlight.bookRelativePath,bookTitle:bookTitle,author:author,root:root)
        return (list,path,md)
    }

    @discardableResult
    static func delete(id: String, bookRelativePath: String, bookTitle: String, author: String, root: URL) -> (highlights: [EPUBHighlight], notesPath: String, markdown: String) {
        var all = loadAll(root:root)
        var list = all[bookRelativePath] ?? []
        list.removeAll { $0.id == id }
        all[bookRelativePath] = list
        saveAll(all,root:root)
        let (path, md) = writeMarkdown(highlights:list,bookRelativePath:bookRelativePath,bookTitle:bookTitle,author:author,root:root)
        return (list,path,md)
    }

    static func writeMarkdown(highlights: [EPUBHighlight], bookRelativePath: String, bookTitle: String, author: String, root: URL) -> (String, String) {
        let relPath = notesRelativePath(bookTitle:bookTitle)
        let fileURL = root.appendingPathComponent(relPath)
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm"

        var lines: [String] = []
        lines.append("# \(bookTitle) · 书摘")
        lines.append("")
        lines.append("- **书籍**：[[\(bookRelativePath)|\(bookTitle)]]")
        if !author.isEmpty {
            lines.append("- **作者**：\(author)")
        }
        lines.append("- **高亮**：\(highlights.count)")
        lines.append("")

        if highlights.isEmpty {
            lines.append("_暂无高亮摘录，在书中选中文字即可添加。_")
            lines.append("")
        } else {
            var lastChapter = -1
            for item in highlights {
                if item.chapterIndex != lastChapter {
                    lastChapter = item.chapterIndex
                    lines.append("---")
                    lines.append("")
                    let heading = item.chapterTitle.trimmingCharacters(in:.whitespacesAndNewlines)
                    lines.append("## \(heading.isEmpty ? "正文" : heading)")
                    lines.append("")
                }
                let quoted = item.text
                    .replacingOccurrences(of:"\r\n",with:"\n")
                    .split(separator:"\n",omittingEmptySubsequences:false)
                    .map { "> \($0)" }
                    .joined(separator:"\n")
                lines.append(quoted)
                lines.append("")
                let trimmedNote = item.note.trimmingCharacters(in:.whitespacesAndNewlines)
                if !trimmedNote.isEmpty {
                    lines.append("**批注**：\(trimmedNote)")
                    lines.append("")
                }
                let pageLabel = item.pageNumber > 0 ? "第 \(item.pageNumber) 页 · 跳转原文" : "跳转原文"
                let link = deepLink(bookRelativePath:bookRelativePath,highlightID:item.id,label:pageLabel)
                lines.append("\(item.color.badge) \(link) · \(fmt.string(from:item.createdAt))")
                lines.append("")
            }
        }

        let markdown = lines.joined(separator:"\n")
        try? Data(markdown.utf8).write(to:fileURL,options:.atomic)
        return (relPath,markdown)
    }

    static func jsonString(for highlights: [EPUBHighlight]) -> String {
        let payload: [[String:Any]] = highlights.map { h in
            [
                "id": h.id,
                "chapterIndex": h.chapterIndex,
                "chapterTitle": h.chapterTitle,
                "pageNumber": h.pageNumber,
                "startOffset": h.startOffset,
                "endOffset": h.endOffset,
                "text": h.text,
                "note": h.note,
                "color": h.color.rawValue
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject:payload),
              let str = String(data:data,encoding:.utf8) else { return "[]" }
        return str
    }
}
