import Foundation
import SwiftUI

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
    func uiBackground(dark: Bool) -> Color {
        switch self {
        case .yellow: return dark ? Color(red:0.89,green:0.72,blue:0.23).opacity(0.36) : Color(red:0.96,green:0.82,blue:0.29).opacity(0.62)
        case .green: return dark ? Color(red:0.41,green:0.73,blue:0.46).opacity(0.34) : Color(red:0.50,green:0.82,blue:0.53).opacity(0.46)
        case .blue: return dark ? Color(red:0.38,green:0.65,blue:0.88).opacity(0.34) : Color(red:0.45,green:0.73,blue:0.94).opacity(0.44)
        case .pink: return dark ? Color(red:0.88,green:0.46,blue:0.62).opacity(0.34) : Color(red:0.94,green:0.55,blue:0.69).opacity(0.44)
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
    let contextPrefix: String
    let text: String
    var note: String
    var color: EPUBHighlightColor
    let createdAt: Date

    init(
        id: String,
        bookRelativePath: String,
        chapterIndex: Int,
        chapterTitle: String,
        pageNumber: Int,
        startOffset: Int,
        endOffset: Int,
        contextPrefix: String = "",
        text: String,
        note: String,
        color: EPUBHighlightColor,
        createdAt: Date
    ) {
        self.id = id
        self.bookRelativePath = bookRelativePath
        self.chapterIndex = chapterIndex
        self.chapterTitle = chapterTitle
        self.pageNumber = pageNumber
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.contextPrefix = contextPrefix
        self.text = text
        self.note = note
        self.color = color
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        id = try c.decode(String.self,forKey:.id)
        bookRelativePath = try c.decode(String.self,forKey:.bookRelativePath)
        chapterIndex = try c.decode(Int.self,forKey:.chapterIndex)
        chapterTitle = try c.decode(String.self,forKey:.chapterTitle)
        pageNumber = try c.decode(Int.self,forKey:.pageNumber)
        startOffset = try c.decode(Int.self,forKey:.startOffset)
        endOffset = try c.decode(Int.self,forKey:.endOffset)
        contextPrefix = try c.decodeIfPresent(String.self,forKey:.contextPrefix) ?? ""
        text = try c.decode(String.self,forKey:.text)
        note = try c.decode(String.self,forKey:.note)
        color = try c.decode(EPUBHighlightColor.self,forKey:.color)
        createdAt = try c.decode(Date.self,forKey:.createdAt)
    }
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

struct EPUBHighlightRow: View {
    let item: EPUBHighlight
    let isDark: Bool
    let localeIdentifier: String

    private static func formatDate(_ date: Date, localeID: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier:localeID)
        f.dateStyle = .full
        f.timeStyle = .none
        return f.string(from:date)
    }

    private var excerpt: AttributedString {
        var out = AttributedString()
        if !item.contextPrefix.isEmpty {
            out += AttributedString(item.contextPrefix)
        }
        let body = item.text.replacingOccurrences(of:"\r\n",with:" ").replacingOccurrences(of:"\n",with:" ")
        var hl = AttributedString(body)
        hl.backgroundColor = item.color.uiBackground(dark:isDark)
        out += hl
        return out
    }

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(alignment:.top,spacing:10) {
                Text(excerpt)
                    .font(.system(size:12.5))
                    .foregroundStyle(isDark ? Color(white:0.90) : Color(red:0.20,green:0.17,blue:0.14))
                    .lineSpacing(4.5)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth:.infinity,alignment:.leading)

                if item.pageNumber > 0 {
                    Text("\(item.pageNumber)")
                        .font(.system(size:11.5).monospacedDigit())
                        .foregroundStyle(isDark ? Color(white:0.58) : Color(red:0.46,green:0.41,blue:0.35))
                        .padding(.top,1)
                }
            }

            Text(Self.formatDate(item.createdAt,localeID:localeIdentifier))
                .font(.system(size:11))
                .foregroundStyle(isDark ? Color(white:0.55) : Color(red:0.48,green:0.43,blue:0.37))
                .lineLimit(1)
        }
        .padding(.vertical,13)
        .contentShape(Rectangle())
    }
}
