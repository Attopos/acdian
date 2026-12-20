import Foundation
import SwiftUI

enum EPUBHighlightColor: String, CaseIterable, Codable, Identifiable {
    case yellow, green, blue, pink
    var id: String { rawValue }
    var badge: String { "🩷" }
    func uiBackground(dark: Bool) -> Color {
        dark
            ? Color(red:0.85,green:0.42,blue:0.55).opacity(0.32)
            : Color(red:0.88,green:0.45,blue:0.57).opacity(0.32)
    }
}

struct EPUBHighlight: Identifiable, Codable, Equatable {
    let id: String
    let bookID: String?
    let bookRelativePath: String
    let chapterIndex: Int
    let chapterTitle: String
    let chapterHref: String?
    let textAnchor: String?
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
        bookID: String? = nil,
        bookRelativePath: String,
        chapterIndex: Int,
        chapterTitle: String,
        chapterHref: String? = nil,
        textAnchor: String? = nil,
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
        self.bookID = bookID
        self.bookRelativePath = bookRelativePath
        self.chapterIndex = chapterIndex
        self.chapterTitle = chapterTitle
        self.chapterHref = chapterHref
        self.textAnchor = textAnchor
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
        bookID = try c.decodeIfPresent(String.self,forKey:.bookID)
        bookRelativePath = try c.decode(String.self,forKey:.bookRelativePath)
        chapterIndex = try c.decode(Int.self,forKey:.chapterIndex)
        chapterTitle = try c.decode(String.self,forKey:.chapterTitle)
        chapterHref = try c.decodeIfPresent(String.self,forKey:.chapterHref)
        textAnchor = try c.decodeIfPresent(String.self,forKey:.textAnchor)
        pageNumber = try c.decode(Int.self,forKey:.pageNumber)
        startOffset = try c.decode(Int.self,forKey:.startOffset)
        endOffset = try c.decode(Int.self,forKey:.endOffset)
        contextPrefix = try c.decodeIfPresent(String.self,forKey:.contextPrefix) ?? ""
        text = try c.decode(String.self,forKey:.text)
        note = try c.decode(String.self,forKey:.note)
        color = try c.decode(EPUBHighlightColor.self,forKey:.color)
        createdAt = try c.decode(Date.self,forKey:.createdAt)
    }

    fileprivate func withBookID(_ newBookID: String?) -> EPUBHighlight {
        EPUBHighlight(
            id:id,
            bookID:newBookID,
            bookRelativePath:bookRelativePath,
            chapterIndex:chapterIndex,
            chapterTitle:chapterTitle,
            chapterHref:chapterHref,
            textAnchor:textAnchor,
            pageNumber:pageNumber,
            startOffset:startOffset,
            endOffset:endOffset,
            contextPrefix:contextPrefix,
            text:text,
            note:note,
            color:color,
            createdAt:createdAt
        )
    }
}

enum EPUBHighlightStore {
    private static let sidecarName = ".acdian-highlights.json"
    private static let ioLock = NSLock()

    private static func sidecarURL(root: URL) -> URL {
        root.appendingPathComponent(BookStore.folderPath,isDirectory:true).appendingPathComponent(sidecarName)
    }

    static let notesFolder = "wandering-wondering/Reader"

    static func notesRelativePath(bookTitle: String) -> String {
        let cleaned = bookTitle
            .replacingOccurrences(of:"/",with:"-")
            .replacingOccurrences(of:":",with:"-")
            .replacingOccurrences(of:"\\",with:"-")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        let safe = cleaned.isEmpty ? "Book" : cleaned
        return "\(notesFolder)/\(safe).md"
    }

    static func deepLink(bookRelativePath: String, highlightID: String, label: String) -> String {
        "[[\(bookRelativePath)#hl=\(highlightID)|\(label)]]"
    }

    private static func sortHighlights(_ list: [EPUBHighlight]) -> [EPUBHighlight] {
        list.sorted { a, b in
            if a.chapterIndex != b.chapterIndex { return a.chapterIndex < b.chapterIndex }
            if a.startOffset != b.startOffset { return a.startOffset < b.startOffset }
            return a.createdAt < b.createdAt
        }
    }

    private static func loadAll(root: URL) -> [String:[EPUBHighlight]] {
        let url = sidecarURL(root:root)
        if CloudFiles.isNotDownloaded(url) {
            try? FileManager.default.startDownloadingUbiquitousItem(at:url)
            return [:]
        }
        guard let data = try? Data(contentsOf:url),
              let decoded = try? JSONDecoder().decode([String:[EPUBHighlight]].self,from:data) else {
            return [:]
        }
        return decoded
    }

    private static func saveAll(_ map: [String:[EPUBHighlight]], root: URL) {
        let url = sidecarURL(root:root)
        if CloudFiles.isNotDownloaded(url) {
            try? FileManager.default.startDownloadingUbiquitousItem(at:url)
            return
        }
        let dir = root.appendingPathComponent(BookStore.folderPath,isDirectory:true)
        try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted,.sortedKeys]
        if let data = try? enc.encode(map) {
            try? FileCoordination.write(data,to:url)
        }
    }

    private static func mergeHighlights(_ primary: [EPUBHighlight], _ secondary: [EPUBHighlight], bookID: String?) -> [EPUBHighlight] {
        var byID: [String:EPUBHighlight] = [:]
        var order: [String] = []
        for item in primary {
            let normalized = (bookID != nil && item.bookID != bookID) ? item.withBookID(bookID) : item
            if byID[normalized.id] == nil { order.append(normalized.id) }
            byID[normalized.id] = normalized
        }
        for item in secondary {
            if byID[item.id] == nil {
                let normalized = (bookID != nil && item.bookID != bookID) ? item.withBookID(bookID) : item
                order.append(normalized.id)
                byID[normalized.id] = normalized
            }
        }
        return sortHighlights(order.compactMap { byID[$0] })
    }

    static func load(bookID: String, bookRelativePath: String, root: URL) -> [EPUBHighlight] {
        let resolvedID = bookID.hasPrefix("b1:") ? bookID : BookStore.resolvedBookID(for:bookRelativePath,root:root)
        ioLock.lock()
        var all = loadAll(root:root)
        let primary = all[resolvedID] ?? []
        let pathKey = "path:" + bookRelativePath
        let legacy = all[bookRelativePath] ?? []
        let pathLegacy = all[pathKey] ?? []
        let altLegacy = (bookID != resolvedID && bookID != bookRelativePath && bookID != pathKey) ? (all[bookID] ?? []) : []

        if resolvedID.hasPrefix("b1:") {
            let hasLegacyKeys = (resolvedID != bookRelativePath && all[bookRelativePath] != nil)
                || (resolvedID != pathKey && all[pathKey] != nil)
                || (bookID != resolvedID && all[bookID] != nil)
            let merged = mergeHighlights(primary,legacy + pathLegacy + altLegacy,bookID:resolvedID)
            let needsBookIDPatch = primary.contains { $0.bookID != resolvedID }
            if hasLegacyKeys || needsBookIDPatch {
                all[resolvedID] = merged
                if resolvedID != bookRelativePath { all.removeValue(forKey:bookRelativePath) }
                if resolvedID != pathKey { all.removeValue(forKey:pathKey) }
                if bookID != resolvedID { all.removeValue(forKey:bookID) }
                saveAll(all,root:root)
            }
            ioLock.unlock()
            return merged
        }
        ioLock.unlock()
        return mergeHighlights(primary,legacy + pathLegacy + altLegacy,bookID:nil)
    }

    static func load(bookRelativePath: String, root: URL) -> [EPUBHighlight] {
        let id = BookStore.resolvedBookID(for:bookRelativePath,root:root)
        return load(bookID:id,bookRelativePath:bookRelativePath,root:root)
    }

    static func migrateLegacyRecords(books: [BookItem], root: URL) {
        let downloaded = books.filter { $0.bookID.hasPrefix("b1:") }
        guard !downloaded.isEmpty else { return }
        let url = sidecarURL(root:root)
        guard FileManager.default.fileExists(atPath:url.path), !CloudFiles.isNotDownloaded(url) else { return }

        ioLock.lock()
        defer { ioLock.unlock() }
        var all = loadAll(root:root)
        guard !all.isEmpty else { return }
        var changed = false
        for book in downloaded {
            let pathKey = "path:" + book.relativePath
            let relEntry = all[book.relativePath]
            let pathEntry = all[pathKey]
            let existing = all[book.bookID] ?? []
            let needsBookIDPatch = existing.contains { $0.bookID != book.bookID }
            if relEntry != nil || pathEntry != nil || needsBookIDPatch {
                let legacy = (relEntry ?? []) + (pathEntry ?? [])
                all[book.bookID] = mergeHighlights(existing,legacy,bookID:book.bookID)
                all.removeValue(forKey:book.relativePath)
                all.removeValue(forKey:pathKey)
                changed = true
            }
        }
        if changed {
            saveAll(all,root:root)
        }
    }

    @discardableResult
    static func upsert(_ highlight: EPUBHighlight, bookID: String? = nil, bookTitle: String, author: String, root: URL) -> (highlights: [EPUBHighlight], notesPath: String, markdown: String) {
        let rawKey = bookID ?? highlight.bookID ?? highlight.bookRelativePath
        let key = rawKey.hasPrefix("b1:") ? rawKey : BookStore.resolvedBookID(for:highlight.bookRelativePath,root:root)
        let targetBookID: String? = key.hasPrefix("b1:") ? key : highlight.bookID
        let stored = highlight.withBookID(targetBookID)

        ioLock.lock()
        let url = sidecarURL(root:root)
        if CloudFiles.isNotDownloaded(url) {
            try? FileManager.default.startDownloadingUbiquitousItem(at:url)
            ioLock.unlock()
            return ([],notesRelativePath(bookTitle:bookTitle),"")
        }
        var all = loadAll(root:root)
        var list = all[key] ?? []
        let pathKey = "path:" + highlight.bookRelativePath
        if key.hasPrefix("b1:") {
            var legacyPool: [EPUBHighlight] = []
            if key != highlight.bookRelativePath, let leg = all.removeValue(forKey:highlight.bookRelativePath) {
                legacyPool.append(contentsOf:leg)
            }
            if key != pathKey, let pLeg = all.removeValue(forKey:pathKey) {
                legacyPool.append(contentsOf:pLeg)
            }
            if !legacyPool.isEmpty {
                list = mergeHighlights(list,legacyPool,bookID:key)
            }
        }
        if let idx = list.firstIndex(where: { $0.id == stored.id }) {
            list[idx] = stored
        } else {
            list.append(stored)
        }
        list = sortHighlights(list)
        all[key] = list
        saveAll(all,root:root)
        ioLock.unlock()

        let (path, md) = writeMarkdown(highlights:list,bookRelativePath:highlight.bookRelativePath,bookTitle:bookTitle,author:author,root:root)
        return (list,path,md)
    }

    @discardableResult
    static func delete(id: String, bookID: String? = nil, bookRelativePath: String, bookTitle: String, author: String, root: URL) -> (highlights: [EPUBHighlight], notesPath: String, markdown: String) {
        let rawKey = bookID ?? bookRelativePath
        let key = rawKey.hasPrefix("b1:") ? rawKey : BookStore.resolvedBookID(for:bookRelativePath,root:root)

        ioLock.lock()
        let url = sidecarURL(root:root)
        if CloudFiles.isNotDownloaded(url) {
            try? FileManager.default.startDownloadingUbiquitousItem(at:url)
            ioLock.unlock()
            return ([],notesRelativePath(bookTitle:bookTitle),"")
        }
        var all = loadAll(root:root)
        var list = all[key] ?? []
        let pathKey = "path:" + bookRelativePath
        if key.hasPrefix("b1:") {
            var legacyPool: [EPUBHighlight] = []
            if key != bookRelativePath, let leg = all.removeValue(forKey:bookRelativePath) {
                legacyPool.append(contentsOf:leg)
            }
            if key != pathKey, let pLeg = all.removeValue(forKey:pathKey) {
                legacyPool.append(contentsOf:pLeg)
            }
            if !legacyPool.isEmpty {
                list = mergeHighlights(list,legacyPool,bookID:key)
            }
        }
        list.removeAll { $0.id == id }
        list = sortHighlights(list)
        all[key] = list
        saveAll(all,root:root)
        ioLock.unlock()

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
        lines.append("---")
        if !author.isEmpty {
            let escapedAuthor = author.replacingOccurrences(of:"\"",with:"\\\"")
            lines.append("author: \"\(escapedAuthor)\"")
        }
        lines.append("source: epub")
        lines.append("highlights: \(highlights.count)")
        lines.append("---")
        lines.append("")
        lines.append("[[\(bookRelativePath)|打开原书：\(bookTitle)]]")
        lines.append("")

        if highlights.isEmpty {
            lines.append("_暂无高亮摘录，在书中选中文字即可添加。_")
            lines.append("")
        } else {
            var lastChapter = -1
            for item in highlights {
                if item.chapterIndex != lastChapter {
                    lastChapter = item.chapterIndex
                    let heading = item.chapterTitle.trimmingCharacters(in:.whitespacesAndNewlines)
                    lines.append("## \(heading.isEmpty ? "正文" : heading)")
                    lines.append("")
                }
                let quoted = item.text
                    .replacingOccurrences(of:"\r\n",with:"\n")
                    .split(separator:"\n",omittingEmptySubsequences:false)
                    .map { "> \($0)" }
                    .joined(separator:"\n")
                let pageLabel = item.pageNumber > 0 ? "第 \(item.pageNumber) 页" : "跳转原文"
                let link = deepLink(bookRelativePath:bookRelativePath,highlightID:item.id,label:pageLabel)
                lines.append(quoted)
                lines.append(">")
                lines.append("> — \(link) · \(fmt.string(from:item.createdAt))")
                lines.append("")
                let trimmedNote = item.note.trimmingCharacters(in:.whitespacesAndNewlines)
                if !trimmedNote.isEmpty {
                    lines.append(trimmedNote)
                    lines.append("")
                }
            }
        }

        let markdown = lines.joined(separator:"\n")
        try? FileCoordination.write(Data(markdown.utf8),to:fileURL)
        return (relPath,markdown)
    }

    static func jsonString(for highlights: [EPUBHighlight]) -> String {
        let payload: [[String:Any]] = highlights.map { h in
            [
                "id": h.id,
                "chapterIndex": h.chapterIndex,
                "chapterTitle": h.chapterTitle,
                "chapterHref": h.chapterHref ?? "",
                "textAnchor": h.textAnchor ?? "",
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
