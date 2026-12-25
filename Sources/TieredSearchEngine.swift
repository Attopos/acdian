import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum HTMLTextExtractor {
    private static let scriptRegex = try? NSRegularExpression(pattern: "<script\\b[^>]*>[\\s\\S]*?</script>", options: [.caseInsensitive])
    private static let styleRegex = try? NSRegularExpression(pattern: "<style\\b[^>]*>[\\s\\S]*?</style>", options: [.caseInsensitive])
    private static let headRegex = try? NSRegularExpression(pattern: "<head\\b[^>]*>[\\s\\S]*?</head>", options: [.caseInsensitive])
    private static let blockBreakRegex = try? NSRegularExpression(pattern: "</?(?:p|div|section|article|header|footer|aside|main|nav|h[1-6]|li|tr|td|th|blockquote|pre|br|hr)\\b[^>]*>", options: [.caseInsensitive])
    private static let tagRegex = try? NSRegularExpression(pattern: "<[^>]+>", options: [])
    private static let numericEntityRegex = try? NSRegularExpression(pattern: "&#(x?[0-9a-fA-F]+);", options: [])
    private static let whitespaceRegex = try? NSRegularExpression(pattern: "\\s+", options: [])

    private static let namedEntities: [(String, String)] = [
        ("&nbsp;", " "),
        ("&amp;", "&"),
        ("&lt;", "<"),
        ("&gt;", ">"),
        ("&quot;", "\""),
        ("&#39;", "'"),
        ("&apos;", "'"),
        ("&mdash;", "—"),
        ("&ndash;", "–"),
        ("&hellip;", "…"),
        ("&ldquo;", "“"),
        ("&rdquo;", "”"),
        ("&lsquo;", "‘"),
        ("&rsquo;", "’")
    ]

    static func plainText(from data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return plainText(fromHTML: utf8)
        }
        if let utf16 = String(data: data, encoding: .utf16) {
            return plainText(fromHTML: utf16)
        }
        return plainText(fromHTML: String(decoding: data, as: UTF8.self))
    }

    static func plainText(fromHTML html: String) -> String {
        guard !html.isEmpty else { return "" }
        var s = html
        if let scriptRegex {
            s = scriptRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
        }
        if let styleRegex {
            s = styleRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
        }
        if let headRegex {
            s = headRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
        }
        if let blockBreakRegex {
            s = blockBreakRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
        }
        if let tagRegex {
            s = tagRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        if s.contains("&") {
            s = decodeEntities(s)
        }
        if let whitespaceRegex {
            s = whitespaceRegex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ input: String) -> String {
        var s = input
        if let numericEntityRegex {
            let matches = numericEntityRegex.matches(in: s, range: NSRange(s.startIndex..., in: s))
            if !matches.isEmpty {
                let ns = s as NSString
                let mutable = NSMutableString(string: s)
                for match in matches.reversed() {
                    let token = ns.substring(with: match.range(at: 1))
                    let value: UInt32?
                    if token.hasPrefix("x") || token.hasPrefix("X") {
                        value = UInt32(token.dropFirst(), radix: 16)
                    } else {
                        value = UInt32(token, radix: 10)
                    }
                    if let code = value, let scalar = UnicodeScalar(code) {
                        mutable.replaceCharacters(in: match.range, with: String(scalar))
                    }
                }
                s = mutable as String
            }
        }
        for (entity, replacement) in namedEntities where s.contains(entity) {
            s = s.replacingOccurrences(of: entity, with: replacement)
        }
        return s
    }
}

struct TieredChapterInput: Sendable {
    let index: Int
    let href: String
    let title: String

    init(index: Int, href: String, title: String) {
        self.index = index
        self.href = href
        self.title = title
    }
}

struct TieredBookInput: Sendable {
    let bookID: String
    let stamp: String
    let chapters: [TieredChapterInput]
    let loadChapterHTML: @Sendable (Int) -> Data?

    init(bookID: String, stamp: String, chapters: [TieredChapterInput], loadChapterHTML: @escaping @Sendable (Int) -> Data?) {
        self.bookID = bookID
        self.stamp = stamp
        self.chapters = chapters
        self.loadChapterHTML = loadChapterHTML
    }
}

struct EPUBSearchHit: Identifiable, Equatable {
    let id: String
    let bookID: String
    let chapterIndex: Int
    let chapterHref: String
    let chapterTitle: String
    let textOffset: Int
    let matchPrefix: String
    let matchQuote: String
    let snippet: String

    init(
        id: String,
        bookID: String,
        chapterIndex: Int,
        chapterHref: String,
        chapterTitle: String,
        textOffset: Int,
        matchPrefix: String,
        matchQuote: String,
        snippet: String
    ) {
        self.id = id
        self.bookID = bookID
        self.chapterIndex = chapterIndex
        self.chapterHref = chapterHref
        self.chapterTitle = chapterTitle
        self.textOffset = textOffset
        self.matchPrefix = matchPrefix
        self.matchQuote = matchQuote
        self.snippet = snippet
    }
}

final class TieredSearchEngine: @unchecked Sendable {
    static let shared = TieredSearchEngine()

    private struct HotChapterKey: Hashable {
        let bookID: String
        let chapterIndex: Int
    }

    private struct HotChapterEntry {
        let key: HotChapterKey
        let chapterHref: String
        let chapterTitle: String
        let plainText: String
        let foldedText: String
        let foldedTitle: String
        var accessSequence: UInt64
    }

    private struct HotVaultEntry {
        let docID: String
        let title: String
        let body: String
        let foldedBody: String
        var accessSequence: UInt64
    }

    private let maxHotChapters: Int
    private let maxHotVaultDocs: Int
    private let vaultFTSActive = false
    private let hotLock = NSLock()
    private let epochLock = NSLock()
    private let dbLock = NSRecursiveLock()
    private let indexQueue = DispatchQueue(label: "acdian.tiered.search.index", qos: .utility)

    private var hotChapters: [HotChapterKey: HotChapterEntry] = [:]
    private var hotVaultDocs: [String: HotVaultEntry] = [:]
    private var bookEpochs: [String: UInt64] = [:]
    private var accessCounter: UInt64 = 0
    private var db: OpaquePointer?

    init(databaseURL: URL? = nil, maxHotChapters: Int = 32, maxHotVaultDocs: Int = 64) {
        self.maxHotChapters = max(1, maxHotChapters)
        self.maxHotVaultDocs = max(1, maxHotVaultDocs)
        let url = databaseURL ?? Self.defaultDatabaseURL()
        openDatabase(at: url)
    }

    deinit {
        dbLock.lock()
        if let db {
            sqlite3_close_v2(db)
            self.db = nil
        }
        dbLock.unlock()
    }

    private static func defaultDatabaseURL() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches
            .appendingPathComponent("ACdian", isDirectory: true)
            .appendingPathComponent("search", isDirectory: true)
            .appendingPathComponent("search-v1.sqlite")
    }

    private func openDatabase(at url: URL) {
        dbLock.lock()
        defer { dbLock.unlock() }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close_v2(handle) }
            return
        }
        db = handle
        execSQL("PRAGMA journal_mode=WAL;")
        execSQL("PRAGMA synchronous=NORMAL;")
        execSQL("PRAGMA temp_store=MEMORY;")
        execSQL("PRAGMA busy_timeout=5000;")
        if (tableExistsLocked("chapter_fts") && !tableHasColumnLocked(table: "chapter_fts", column: "folded_body"))
            || (tableExistsLocked("chapter_meta") && !tableHasColumnLocked(table: "chapter_meta", column: "folded_body")) {
            execSQL("DROP TABLE IF EXISTS chapter_fts;")
            execSQL("DROP TABLE IF EXISTS chapter_meta;")
            execSQL("DROP TABLE IF EXISTS indexed_books;")
        }
        if tableExistsLocked("vault_fts") && !tableHasColumnLocked(table: "vault_fts", column: "folded_body") {
            execSQL("DROP TABLE IF EXISTS vault_fts;")
        }
        execSQL("""
            CREATE TABLE IF NOT EXISTS indexed_books (
              book_id TEXT PRIMARY KEY,
              stamp TEXT NOT NULL,
              chapter_count INTEGER NOT NULL,
              updated_at REAL NOT NULL
            );
            """)
        execSQL("""
            CREATE TABLE IF NOT EXISTS chapter_meta (
              book_id TEXT NOT NULL,
              chapter_index INTEGER NOT NULL,
              chapter_href TEXT NOT NULL,
              chapter_title TEXT NOT NULL,
              raw_body TEXT NOT NULL,
              folded_title TEXT NOT NULL,
              folded_body TEXT NOT NULL,
              PRIMARY KEY (book_id, chapter_index)
            );
            """)
        execSQL("""
            CREATE VIRTUAL TABLE IF NOT EXISTS chapter_fts USING fts5(
              book_id UNINDEXED,
              chapter_index UNINDEXED,
              chapter_href UNINDEXED,
              chapter_title UNINDEXED,
              raw_body UNINDEXED,
              folded_title,
              folded_body,
              tokenize = 'trigram'
            );
            """)
        execSQL("""
            CREATE VIRTUAL TABLE IF NOT EXISTS vault_fts USING fts5(
              doc_id UNINDEXED,
              raw_title UNINDEXED,
              raw_body UNINDEXED,
              folded_title,
              folded_body,
              tokenize = 'trigram'
            );
            """)
    }

    private func tableExistsLocked(_ name: String) -> Bool {
        guard let db else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ? LIMIT 1;", -1, &stmt, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, name, -1, sqliteTransient)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    private func tableHasColumnLocked(table: String, column: String) -> Bool {
        guard let db else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table));", -1, &stmt, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let ptr = sqlite3_column_text(stmt, 1), String(cString: ptr) == column {
                return true
            }
        }
        return false
    }

    @discardableResult private func execSQL(_ sql: String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    private static func fold(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func escapeLike(_ query: String) -> String {
        query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private static func escapeFTS5Phrase(_ query: String) -> String {
        "\"\(query.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    func updateHotChapter(bookID: String, chapterIndex: Int, chapterHref: String, chapterTitle: String, plainText: String) {
        guard !bookID.isEmpty else { return }
        let key = HotChapterKey(bookID: bookID, chapterIndex: chapterIndex)
        let foldedText = Self.fold(plainText)
        let foldedTitle = Self.fold(chapterTitle)

        hotLock.lock()
        accessCounter &+= 1
        hotChapters[key] = HotChapterEntry(
            key: key,
            chapterHref: chapterHref,
            chapterTitle: chapterTitle,
            plainText: plainText,
            foldedText: foldedText,
            foldedTitle: foldedTitle,
            accessSequence: accessCounter
        )
        while hotChapters.count > maxHotChapters {
            if let oldest = hotChapters.min(by: { $0.value.accessSequence < $1.value.accessSequence })?.key {
                hotChapters.removeValue(forKey: oldest)
            } else {
                break
            }
        }
        hotLock.unlock()
    }

    func evictHotChapters(bookID: String, keeping indices: Set<Int>) {
        hotLock.lock()
        let doomed = hotChapters.keys.filter { $0.bookID == bookID && !indices.contains($0.chapterIndex) }
        for key in doomed {
            hotChapters.removeValue(forKey: key)
        }
        hotLock.unlock()
    }

    func indexBookIfNeeded(_ input: TieredBookInput) {
        guard !input.bookID.isEmpty else { return }
        indexQueue.sync {
            performIndexBookIfNeeded(input)
        }
    }

    func searchBook(_ input: TieredBookInput, query: String, limit: Int = 50) async -> [EPUBSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0, !input.bookID.isEmpty else { return [] }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            indexQueue.async {
                self.performIndexBookIfNeeded(input)
                continuation.resume()
            }
        }

        return queryChapters(bookID: input.bookID, query: trimmed, limit: limit)
    }

    func searchBooks(query: String, limit: Int = 50) -> [EPUBSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }
        return queryChapters(bookID: nil, query: trimmed, limit: limit)
    }

    private func currentBookEpoch(for bookID: String) -> UInt64 {
        epochLock.lock()
        let epoch = bookEpochs[bookID, default: 0]
        epochLock.unlock()
        return epoch
    }

    func removeBook(bookID: String) {
        guard !bookID.isEmpty else { return }
        epochLock.lock()
        bookEpochs[bookID, default: 0] &+= 1
        epochLock.unlock()

        hotLock.lock()
        let keys = hotChapters.keys.filter { $0.bookID == bookID }
        for key in keys {
            hotChapters.removeValue(forKey: key)
        }
        hotLock.unlock()

        dbLock.lock()
        defer { dbLock.unlock() }
        guard db != nil else { return }
        guard execSQL("BEGIN IMMEDIATE TRANSACTION;") else { return }
        if deleteBookRowsLocked(bookID: bookID) {
            if !execSQL("COMMIT;") { _ = execSQL("ROLLBACK;") }
        } else {
            _ = execSQL("ROLLBACK;")
        }
    }

    func updateVaultDocument(docID: String, title: String, body: String) {
        guard !docID.isEmpty else { return }
        indexQueue.async { [weak self] in
            guard let self else { return }
            let foldedTitle = Self.fold(title)
            let folded = Self.fold(body)
            self.hotLock.lock()
            self.accessCounter &+= 1
            self.hotVaultDocs[docID] = HotVaultEntry(
                docID: docID,
                title: title,
                body: body,
                foldedBody: folded,
                accessSequence: self.accessCounter
            )
            while self.hotVaultDocs.count > self.maxHotVaultDocs {
                if let oldest = self.hotVaultDocs.min(by: { $0.value.accessSequence < $1.value.accessSequence })?.key {
                    self.hotVaultDocs.removeValue(forKey: oldest)
                } else {
                    break
                }
            }
            self.hotLock.unlock()

            guard self.vaultFTSActive else { return }
            self.dbLock.lock()
            defer { self.dbLock.unlock() }
            guard let db = self.db else { return }
            guard self.execSQL("BEGIN IMMEDIATE TRANSACTION;") else { return }
            var ok = true
            var delStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM vault_fts WHERE doc_id = ?;", -1, &delStmt, nil) == SQLITE_OK {
                sqlite3_bind_text(delStmt, 1, docID, -1, sqliteTransient)
                if sqlite3_step(delStmt) != SQLITE_DONE { ok = false }
            } else {
                ok = false
            }
            sqlite3_finalize(delStmt)

            if ok {
                var insStmt: OpaquePointer?
                if sqlite3_prepare_v2(db, "INSERT INTO vault_fts(doc_id, raw_title, raw_body, folded_title, folded_body) VALUES (?, ?, ?, ?, ?);", -1, &insStmt, nil) == SQLITE_OK {
                    sqlite3_bind_text(insStmt, 1, docID, -1, sqliteTransient)
                    sqlite3_bind_text(insStmt, 2, title, -1, sqliteTransient)
                    sqlite3_bind_text(insStmt, 3, body, -1, sqliteTransient)
                    sqlite3_bind_text(insStmt, 4, foldedTitle, -1, sqliteTransient)
                    sqlite3_bind_text(insStmt, 5, folded, -1, sqliteTransient)
                    if sqlite3_step(insStmt) != SQLITE_DONE { ok = false }
                } else {
                    ok = false
                }
                sqlite3_finalize(insStmt)
            }
            if ok {
                if !self.execSQL("COMMIT;") { _ = self.execSQL("ROLLBACK;") }
            } else {
                _ = self.execSQL("ROLLBACK;")
            }
        }
    }

    func removeVaultDocument(docID: String) {
        guard !docID.isEmpty else { return }
        indexQueue.async { [weak self] in
            guard let self else { return }
            self.hotLock.lock()
            self.hotVaultDocs.removeValue(forKey: docID)
            self.hotLock.unlock()

            guard self.vaultFTSActive else { return }
            self.dbLock.lock()
            defer { self.dbLock.unlock() }
            guard let db = self.db else { return }
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM vault_fts WHERE doc_id = ?;", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, docID, -1, sqliteTransient)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    func renameVaultDocument(from oldID: String, to newID: String) {
        guard !oldID.isEmpty, !newID.isEmpty, oldID != newID else { return }
        indexQueue.async { [weak self] in
            guard let self else { return }
            self.hotLock.lock()
            if let existing = self.hotVaultDocs.removeValue(forKey: oldID) {
                self.accessCounter &+= 1
                self.hotVaultDocs[newID] = HotVaultEntry(
                    docID: newID,
                    title: existing.title,
                    body: existing.body,
                    foldedBody: existing.foldedBody,
                    accessSequence: self.accessCounter
                )
            }
            self.hotLock.unlock()

            guard self.vaultFTSActive else { return }
            self.dbLock.lock()
            defer { self.dbLock.unlock() }
            guard let db = self.db else { return }
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "UPDATE vault_fts SET doc_id = ? WHERE doc_id = ?;", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, newID, -1, sqliteTransient)
                sqlite3_bind_text(stmt, 2, oldID, -1, sqliteTransient)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    private func performIndexBookIfNeeded(_ input: TieredBookInput) {
        let startEpoch = currentBookEpoch(for: input.bookID)

        dbLock.lock()
        let hasDB = db != nil
        let upToDate = hasDB && storedStampLocked(for: input.bookID) == input.stamp
        dbLock.unlock()
        guard hasDB, !upToDate else { return }

        struct PreparedChapter {
            let index: Int
            let href: String
            let title: String
            let plain: String
            let foldedTitle: String
            let foldedBody: String
        }

        var prepared: [PreparedChapter] = []
        prepared.reserveCapacity(input.chapters.count)
        for ch in input.chapters {
            guard currentBookEpoch(for: input.bookID) == startEpoch else { return }
            let chapter: PreparedChapter = autoreleasepool {
                let plain: String
                if let data = input.loadChapterHTML(ch.index) {
                    plain = HTMLTextExtractor.plainText(from: data)
                } else {
                    plain = ""
                }
                return PreparedChapter(
                    index: ch.index,
                    href: ch.href,
                    title: ch.title,
                    plain: plain,
                    foldedTitle: Self.fold(ch.title),
                    foldedBody: Self.fold(plain)
                )
            }
            guard currentBookEpoch(for: input.bookID) == startEpoch else { return }
            prepared.append(chapter)
        }

        guard currentBookEpoch(for: input.bookID) == startEpoch else { return }

        dbLock.lock()
        defer { dbLock.unlock() }
        guard let db else { return }
        guard currentBookEpoch(for: input.bookID) == startEpoch else { return }
        if storedStampLocked(for: input.bookID) == input.stamp {
            return
        }

        guard execSQL("BEGIN IMMEDIATE TRANSACTION;") else { return }
        guard deleteBookRowsLocked(bookID: input.bookID) else {
            _ = execSQL("ROLLBACK;")
            return
        }

        var metaStmt: OpaquePointer?
        var ftsStmt: OpaquePointer?
        let metaSQL = "INSERT INTO chapter_meta(book_id, chapter_index, chapter_href, chapter_title, raw_body, folded_title, folded_body) VALUES (?, ?, ?, ?, ?, ?, ?);"
        let ftsSQL = "INSERT INTO chapter_fts(book_id, chapter_index, chapter_href, chapter_title, raw_body, folded_title, folded_body) VALUES (?, ?, ?, ?, ?, ?, ?);"
        guard sqlite3_prepare_v2(db, metaSQL, -1, &metaStmt, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, ftsSQL, -1, &ftsStmt, nil) == SQLITE_OK else {
            sqlite3_finalize(metaStmt)
            sqlite3_finalize(ftsStmt)
            _ = execSQL("ROLLBACK;")
            return
        }

        var ok = true
        for ch in prepared {
            if currentBookEpoch(for: input.bookID) != startEpoch {
                ok = false
                break
            }
            sqlite3_reset(metaStmt)
            sqlite3_clear_bindings(metaStmt)
            sqlite3_bind_text(metaStmt, 1, input.bookID, -1, sqliteTransient)
            sqlite3_bind_int(metaStmt, 2, Int32(ch.index))
            sqlite3_bind_text(metaStmt, 3, ch.href, -1, sqliteTransient)
            sqlite3_bind_text(metaStmt, 4, ch.title, -1, sqliteTransient)
            sqlite3_bind_text(metaStmt, 5, ch.plain, -1, sqliteTransient)
            sqlite3_bind_text(metaStmt, 6, ch.foldedTitle, -1, sqliteTransient)
            sqlite3_bind_text(metaStmt, 7, ch.foldedBody, -1, sqliteTransient)
            if sqlite3_step(metaStmt) != SQLITE_DONE {
                ok = false
                break
            }

            sqlite3_reset(ftsStmt)
            sqlite3_clear_bindings(ftsStmt)
            sqlite3_bind_text(ftsStmt, 1, input.bookID, -1, sqliteTransient)
            sqlite3_bind_int(ftsStmt, 2, Int32(ch.index))
            sqlite3_bind_text(ftsStmt, 3, ch.href, -1, sqliteTransient)
            sqlite3_bind_text(ftsStmt, 4, ch.title, -1, sqliteTransient)
            sqlite3_bind_text(ftsStmt, 5, ch.plain, -1, sqliteTransient)
            sqlite3_bind_text(ftsStmt, 6, ch.foldedTitle, -1, sqliteTransient)
            sqlite3_bind_text(ftsStmt, 7, ch.foldedBody, -1, sqliteTransient)
            if sqlite3_step(ftsStmt) != SQLITE_DONE {
                ok = false
                break
            }
        }
        sqlite3_finalize(metaStmt)
        sqlite3_finalize(ftsStmt)

        guard ok, currentBookEpoch(for: input.bookID) == startEpoch else {
            _ = execSQL("ROLLBACK;")
            return
        }

        var bookStmt: OpaquePointer?
        let bookSQL = "INSERT OR REPLACE INTO indexed_books(book_id, stamp, chapter_count, updated_at) VALUES (?, ?, ?, ?);"
        if sqlite3_prepare_v2(db, bookSQL, -1, &bookStmt, nil) == SQLITE_OK {
            sqlite3_bind_text(bookStmt, 1, input.bookID, -1, sqliteTransient)
            sqlite3_bind_text(bookStmt, 2, input.stamp, -1, sqliteTransient)
            sqlite3_bind_int(bookStmt, 3, Int32(input.chapters.count))
            sqlite3_bind_double(bookStmt, 4, Date().timeIntervalSince1970)
            if sqlite3_step(bookStmt) != SQLITE_DONE {
                ok = false
            }
        } else {
            ok = false
        }
        sqlite3_finalize(bookStmt)

        if ok, currentBookEpoch(for: input.bookID) == startEpoch {
            if !execSQL("COMMIT;") { _ = execSQL("ROLLBACK;") }
        } else {
            _ = execSQL("ROLLBACK;")
        }
    }

    private func storedStamp(for bookID: String) -> String? {
        dbLock.lock()
        defer { dbLock.unlock() }
        return storedStampLocked(for: bookID)
    }

    private func storedStampLocked(for bookID: String) -> String? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT stamp FROM indexed_books WHERE book_id = ? LIMIT 1;", -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, bookID, -1, sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) else {
            return nil
        }
        return String(cString: ptr)
    }

    @discardableResult private func deleteBookRowsLocked(bookID: String) -> Bool {
        guard let db else { return false }
        let statements = [
            "DELETE FROM indexed_books WHERE book_id = ?;",
            "DELETE FROM chapter_meta WHERE book_id = ?;",
            "DELETE FROM chapter_fts WHERE book_id = ?;"
        ]
        for sql in statements {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                sqlite3_finalize(stmt)
                return false
            }
            sqlite3_bind_text(stmt, 1, bookID, -1, sqliteTransient)
            let stepResult = sqlite3_step(stmt)
            sqlite3_finalize(stmt)
            if stepResult != SQLITE_DONE { return false }
        }
        return true
    }

    private func queryChapters(bookID: String?, query: String, limit: Int) -> [EPUBSearchHit] {
        let foldedQuery = Self.fold(query)
        guard !foldedQuery.isEmpty else { return [] }

        hotLock.lock()
        let hotSnapshot = Array(hotChapters.values.filter { bookID == nil || $0.key.bookID == bookID })
        hotLock.unlock()

        var shadowed = Set<HotChapterKey>()
        for entry in hotSnapshot {
            shadowed.insert(entry.key)
        }

        var hits: [EPUBSearchHit] = []
        let sortedHot = hotSnapshot.sorted {
            if $0.key.bookID != $1.key.bookID { return $0.accessSequence > $1.accessSequence }
            return $0.key.chapterIndex < $1.key.chapterIndex
        }
        let maxPerChapter = bookID == nil ? 1 : 20
        for entry in sortedHot {
            if bookID == nil && hits.count >= limit { break }
            let chapterLimit = bookID == nil ? min(maxPerChapter, limit - hits.count) : min(maxPerChapter, limit)
            let matched = buildHits(
                bookID: entry.key.bookID,
                chapterIndex: entry.key.chapterIndex,
                chapterHref: entry.chapterHref,
                chapterTitle: entry.chapterTitle,
                body: entry.plainText,
                foldedBody: entry.foldedText,
                foldedTitle: entry.foldedTitle,
                rawQuery: query,
                foldedQuery: foldedQuery,
                maxPerChapter: chapterLimit
            )
            hits.append(contentsOf: matched)
        }

        if bookID != nil {
            let coldHits = queryColdChapters(
                bookID: bookID,
                query: query,
                foldedQuery: foldedQuery,
                shadowed: shadowed,
                limit: limit
            )
            hits.append(contentsOf: coldHits)
            hits.sort {
                if $0.chapterIndex != $1.chapterIndex { return $0.chapterIndex < $1.chapterIndex }
                return $0.textOffset < $1.textOffset
            }
        } else if hits.count < limit {
            let coldHits = queryColdChapters(
                bookID: nil,
                query: query,
                foldedQuery: foldedQuery,
                shadowed: shadowed,
                limit: limit - hits.count
            )
            hits.append(contentsOf: coldHits)
        }

        return Array(hits.prefix(limit))
    }

    private func queryColdChapters(
        bookID: String?,
        query: String,
        foldedQuery: String,
        shadowed: Set<HotChapterKey>,
        limit: Int
    ) -> [EPUBSearchHit] {
        guard limit > 0 else { return [] }
        dbLock.lock()
        defer { dbLock.unlock() }
        guard let db else { return [] }

        let scalarCount = foldedQuery.unicodeScalars.count
        let fetchLimit = Int32(min(5000, max(limit + shadowed.count + 32, limit * 2)))
        var stmt: OpaquePointer?

        if scalarCount >= 3 {
            let phrase = Self.escapeFTS5Phrase(foldedQuery)
            let sql: String
            if bookID != nil {
                sql = "SELECT book_id, chapter_index, chapter_href, chapter_title, raw_body, folded_title, folded_body FROM chapter_fts WHERE book_id = ? AND chapter_fts MATCH ? ORDER BY chapter_index ASC LIMIT ?;"
            } else {
                sql = "SELECT book_id, chapter_index, chapter_href, chapter_title, raw_body, folded_title, folded_body FROM chapter_fts WHERE chapter_fts MATCH ? LIMIT ?;"
            }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            if let bookID {
                sqlite3_bind_text(stmt, 1, bookID, -1, sqliteTransient)
                sqlite3_bind_text(stmt, 2, phrase, -1, sqliteTransient)
                sqlite3_bind_int(stmt, 3, fetchLimit)
            } else {
                sqlite3_bind_text(stmt, 1, phrase, -1, sqliteTransient)
                sqlite3_bind_int(stmt, 2, fetchLimit)
            }
        } else {
            let pattern = "%\(Self.escapeLike(foldedQuery))%"
            let sql: String
            if bookID != nil {
                sql = "SELECT book_id, chapter_index, chapter_href, chapter_title, raw_body, folded_title, folded_body FROM chapter_meta WHERE book_id = ? AND (folded_body LIKE ? ESCAPE '\\' OR folded_title LIKE ? ESCAPE '\\') ORDER BY chapter_index ASC LIMIT ?;"
            } else {
                sql = "SELECT book_id, chapter_index, chapter_href, chapter_title, raw_body, folded_title, folded_body FROM chapter_meta WHERE (folded_body LIKE ? ESCAPE '\\' OR folded_title LIKE ? ESCAPE '\\') LIMIT ?;"
            }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            if let bookID {
                sqlite3_bind_text(stmt, 1, bookID, -1, sqliteTransient)
                sqlite3_bind_text(stmt, 2, pattern, -1, sqliteTransient)
                sqlite3_bind_text(stmt, 3, pattern, -1, sqliteTransient)
                sqlite3_bind_int(stmt, 4, fetchLimit)
            } else {
                sqlite3_bind_text(stmt, 1, pattern, -1, sqliteTransient)
                sqlite3_bind_text(stmt, 2, pattern, -1, sqliteTransient)
                sqlite3_bind_int(stmt, 3, fetchLimit)
            }
        }

        defer { sqlite3_finalize(stmt) }
        var results: [EPUBSearchHit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let bidPtr = sqlite3_column_text(stmt, 0),
                  let hrefPtr = sqlite3_column_text(stmt, 2),
                  let titlePtr = sqlite3_column_text(stmt, 3),
                  let bodyPtr = sqlite3_column_text(stmt, 4),
                  let fTitlePtr = sqlite3_column_text(stmt, 5),
                  let fBodyPtr = sqlite3_column_text(stmt, 6) else {
                continue
            }
            let rowBookID = String(cString: bidPtr)
            let chIndex = Int(sqlite3_column_int(stmt, 1))
            if shadowed.contains(HotChapterKey(bookID: rowBookID, chapterIndex: chIndex)) {
                continue
            }
            let chHref = String(cString: hrefPtr)
            let chTitle = String(cString: titlePtr)
            let body = String(cString: bodyPtr)
            let foldedTitle = String(cString: fTitlePtr)
            let foldedBody = String(cString: fBodyPtr)
            let remaining = limit - results.count
            if remaining <= 0 { break }
            let maxPerChapter = bookID == nil ? 1 : 20
            let chapterHits = buildHits(
                bookID: rowBookID,
                chapterIndex: chIndex,
                chapterHref: chHref,
                chapterTitle: chTitle,
                body: body,
                foldedBody: foldedBody,
                foldedTitle: foldedTitle,
                rawQuery: query,
                foldedQuery: foldedQuery,
                maxPerChapter: min(maxPerChapter, remaining)
            )
            if !chapterHits.isEmpty {
                results.append(contentsOf: chapterHits)
                if results.count >= limit {
                    break
                }
            }
        }
        return results
    }

    private func buildHits(
        bookID: String,
        chapterIndex: Int,
        chapterHref: String,
        chapterTitle: String,
        body: String,
        foldedBody: String?,
        foldedTitle: String?,
        rawQuery: String,
        foldedQuery: String,
        maxPerChapter: Int = 20
    ) -> [EPUBSearchHit] {
        guard maxPerChapter > 0 else { return [] }
        var hits: [EPUBSearchHit] = []
        var searchStart = body.startIndex
        while searchStart < body.endIndex && hits.count < maxPerChapter {
            let searchRange = searchStart..<body.endIndex
            let found = body.range(of: rawQuery, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
                ?? body.range(of: foldedQuery, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
            guard let range = found else { break }
            hits.append(makeHit(
                bookID: bookID,
                chapterIndex: chapterIndex,
                chapterHref: chapterHref,
                chapterTitle: chapterTitle,
                body: body,
                matchRange: range
            ))
            if range.upperBound > searchStart {
                searchStart = range.upperBound
            } else {
                searchStart = body.index(after: searchStart)
            }
        }
        if !hits.isEmpty {
            return hits
        }
        if let foldedBody, foldedBody.contains(foldedQuery) {
            var fallbackStart = body.startIndex
            while fallbackStart < body.endIndex && hits.count < maxPerChapter {
                guard let fallbackRange = body.range(of: rawQuery, options: [.caseInsensitive], range: fallbackStart..<body.endIndex) else { break }
                hits.append(makeHit(
                    bookID: bookID,
                    chapterIndex: chapterIndex,
                    chapterHref: chapterHref,
                    chapterTitle: chapterTitle,
                    body: body,
                    matchRange: fallbackRange
                ))
                if fallbackRange.upperBound > fallbackStart {
                    fallbackStart = fallbackRange.upperBound
                } else {
                    fallbackStart = body.index(after: fallbackStart)
                }
            }
            if !hits.isEmpty {
                return hits
            }
            let titleOrPrefix = String(body.prefix(rawQuery.count))
            return [EPUBSearchHit(
                id: "\(bookID)#\(chapterIndex):0",
                bookID: bookID,
                chapterIndex: chapterIndex,
                chapterHref: chapterHref,
                chapterTitle: chapterTitle,
                textOffset: 0,
                matchPrefix: "",
                matchQuote: titleOrPrefix.isEmpty ? rawQuery : titleOrPrefix,
                snippet: String(body.prefix(96))
            )]
        }
        let titleMatched = foldedTitle?.contains(foldedQuery) ?? (chapterTitle.range(of: rawQuery, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
        if titleMatched {
            let preview = body.isEmpty ? chapterTitle : String(body.prefix(96))
            return [EPUBSearchHit(
                id: "\(bookID)#\(chapterIndex):0",
                bookID: bookID,
                chapterIndex: chapterIndex,
                chapterHref: chapterHref,
                chapterTitle: chapterTitle,
                textOffset: 0,
                matchPrefix: "",
                matchQuote: chapterTitle.isEmpty ? rawQuery : chapterTitle,
                snippet: preview
            )]
        }
        return []
    }

    private func makeHit(
        bookID: String,
        chapterIndex: Int,
        chapterHref: String,
        chapterTitle: String,
        body: String,
        matchRange: Range<String.Index>
    ) -> EPUBSearchHit {
        let offset = body.utf16.distance(from: body.startIndex, to: matchRange.lowerBound)
        let prefixStart = body.index(matchRange.lowerBound, offsetBy: -24, limitedBy: body.startIndex) ?? body.startIndex
        let matchPrefix = String(body[prefixStart..<matchRange.lowerBound])
        let matchQuote = String(body[matchRange])
        let snippetStart = body.index(matchRange.lowerBound, offsetBy: -28, limitedBy: body.startIndex) ?? body.startIndex
        let snippetEnd = body.index(matchRange.upperBound, offsetBy: 68, limitedBy: body.endIndex) ?? body.endIndex
        let head = snippetStart > body.startIndex ? "…" : ""
        let tail = snippetEnd < body.endIndex ? "…" : ""
        let snippet = head + String(body[snippetStart..<snippetEnd]).trimmingCharacters(in: .whitespacesAndNewlines) + tail

        return EPUBSearchHit(
            id: "\(bookID)#\(chapterIndex):\(offset)",
            bookID: bookID,
            chapterIndex: chapterIndex,
            chapterHref: chapterHref,
            chapterTitle: chapterTitle,
            textOffset: offset,
            matchPrefix: matchPrefix,
            matchQuote: matchQuote,
            snippet: snippet
        )
    }
}
