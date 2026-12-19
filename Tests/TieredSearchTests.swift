import Foundation

@main
struct TieredSearchTests {
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var value = 0
        func increment() {
            lock.lock()
            value += 1
            lock.unlock()
        }
        func reset() {
            lock.lock()
            value = 0
            lock.unlock()
        }
    }

    static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("acdian-tiered-search-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        var checks = 0
        func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
            if try !condition() {
                throw NSError(domain: "TieredSearchTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
            }
            checks += 1
        }

        let dbURL = base.appendingPathComponent("search-test.sqlite")
        let engine = TieredSearchEngine(databaseURL: dbURL)

        let ch0HTML = Data("<html><body><h1>Intro</h1><p>Welcome to distributed consensus systems and Raft logs.</p></body></html>".utf8)
        let ch1HTML = Data("<html><body><h1>Architecture</h1><p>分布式系统需要高可用与低延迟的存储引擎，支持 B 树与网络同步。</p></body></html>".utf8)
        let ch2HTML = Data("<html><body><h1>Benchmarks</h1><p>Async IO throughput &amp; latency stay under 2ms with zero DOM overhead.</p></body></html>".utf8)
        let chaptersMap: [Int: Data] = [0: ch0HTML, 1: ch1HTML, 2: ch2HTML]

        let loadCounter = Counter()
        let book1Input = TieredBookInput(
            bookID: "b1:searchbook1",
            stamp: "stamp-v1",
            chapters: [
                TieredChapterInput(index: 0, href: "ch0.xhtml", title: "Intro"),
                TieredChapterInput(index: 1, href: "ch1.xhtml", title: "Architecture"),
                TieredChapterInput(index: 2, href: "ch2.xhtml", title: "Benchmarks")
            ],
            loadChapterHTML: { idx in
                loadCounter.increment()
                return chaptersMap[idx]
            }
        )

        let onDemandHits = await engine.searchBook(book1Input, query: "consensus", limit: 20)
        try check(onDemandHits.count == 1 && onDemandHits[0].chapterIndex == 0 && onDemandHits[0].chapterHref == "ch0.xhtml", "On-demand searchBook indexes and returns Latin hit without DOM")
        try check(!onDemandHits[0].matchQuote.isEmpty && onDemandHits[0].textOffset >= 0, "Search hit provides matchQuote and valid textOffset")

        loadCounter.reset()
        engine.indexBookIfNeeded(book1Input)
        try check(loadCounter.value == 0, "indexBookIfNeeded skips already-indexed book with matching stamp")

        let coldEngine = TieredSearchEngine(databaseURL: dbURL)
        let coldLatin = coldEngine.searchBooks(query: "consensus", limit: 20)
        try check(coldLatin.count == 1 && coldLatin[0].bookID == "b1:searchbook1" && coldLatin[0].chapterIndex == 0, "Cold SQLite FTS5 trigram matches Latin >=3 char query across fresh engine instance")

        let coldCJK = coldEngine.searchBooks(query: "分布式系统", limit: 20)
        try check(coldCJK.count == 1 && coldCJK[0].chapterIndex == 1 && coldCJK[0].chapterTitle == "Architecture", "Cold SQLite FTS5 trigram matches CJK >=3 char query")

        let shortCJK2 = await coldEngine.searchBook(book1Input, query: "网络", limit: 20)
        try check(shortCJK2.count == 1 && shortCJK2[0].chapterIndex == 1, "Short 2-char CJK query uses LIKE fallback cleanly")

        let shortCJK1 = coldEngine.searchBooks(query: "树", limit: 20)
        try check(shortCJK1.count == 1 && shortCJK1[0].chapterIndex == 1, "Single-char CJK query matches via LIKE fallback")

        let shortLatin2 = coldEngine.searchBooks(query: "IO", limit: 20)
        try check(shortLatin2.count == 1 && shortLatin2[0].chapterIndex == 2, "Short 2-char Latin query matches via LIKE fallback")

        let escapedLike = coldEngine.searchBooks(query: "%_", limit: 20)
        try check(escapedLike.isEmpty, "LIKE wildcard characters in query are escaped rather than matching everything")

        coldEngine.updateHotChapter(
            bookID: "b1:searchbook1",
            chapterIndex: 1,
            chapterHref: "ch1.xhtml",
            chapterTitle: "Architecture Live",
            plainText: "Live hot tier content about zephyr scheduling without legacy words."
        )

        let hotHit = coldEngine.searchBooks(query: "zephyr", limit: 20)
        try check(hotHit.count == 1 && hotHit[0].chapterIndex == 1 && hotHit[0].chapterTitle == "Architecture Live", "Hot tier returns newly updated chapter hit immediately")

        let shadowedColdHit = coldEngine.searchBooks(query: "分布式系统", limit: 20)
        try check(shadowedColdHit.isEmpty, "Hot tier shadows cold SQLite FTS5 row for updated chapterIndex")

        let shadowedOnDemand = await coldEngine.searchBook(book1Input, query: "zephyr", limit: 20)
        try check(shadowedOnDemand.count == 1 && shadowedOnDemand[0].chapterIndex == 1, "searchBook merges hot tier hits cleanly")

        coldEngine.evictHotChapters(bookID: "b1:searchbook1", keeping: [0])
        let afterEvict = coldEngine.searchBooks(query: "分布式系统", limit: 20)
        try check(afterEvict.count == 1 && afterEvict[0].chapterIndex == 1, "Evicting hot chapter restores cold SQLite visibility")

        let book2Input = TieredBookInput(
            bookID: "b1:searchbook2",
            stamp: "book2-v1",
            chapters: [
                TieredChapterInput(index: 0, href: "b2c0.xhtml", title: "Book 2 Intro")
            ],
            loadChapterHTML: { _ in
                Data("<html><body><p>Another book discussing consensus protocols and Paxos.</p></body></html>".utf8)
            }
        )
        _ = await coldEngine.searchBook(book2Input, query: "consensus", limit: 20)
        let crossBook = coldEngine.searchBooks(query: "consensus", limit: 10)
        try check(crossBook.count == 2 && Set(crossBook.map(\.bookID)) == ["b1:searchbook1", "b1:searchbook2"], "searchBooks returns hits across multiple indexed books")

        let limitedCrossBook = coldEngine.searchBooks(query: "consensus", limit: 1)
        try check(limitedCrossBook.count == 1, "searchBooks respects result limit")

        let book1V2 = TieredBookInput(
            bookID: "b1:searchbook1",
            stamp: "stamp-v2",
            chapters: [
                TieredChapterInput(index: 0, href: "ch0.xhtml", title: "Intro V2")
            ],
            loadChapterHTML: { _ in
                Data("<html><body><p>Updated v2 replaces old text with quantum routing.</p></body></html>".utf8)
            }
        )
        _ = await coldEngine.searchBook(book1V2, query: "quantum", limit: 20)
        let afterUpdateOld = coldEngine.searchBooks(query: "consensus", limit: 20)
        let afterUpdateNew = coldEngine.searchBooks(query: "quantum", limit: 20)
        try check(afterUpdateOld.map(\.bookID) == ["b1:searchbook2"] && afterUpdateNew.map(\.bookID) == ["b1:searchbook1"], "New stamp incrementally replaces prior chapters for bookID")

        coldEngine.removeBook(bookID: "b1:searchbook1")
        try check(coldEngine.searchBooks(query: "quantum", limit: 20).isEmpty, "removeBook deletes all cold and hot hits for removed book")
        try check(coldEngine.searchBooks(query: "Paxos", limit: 20).map(\.bookID) == ["b1:searchbook2"], "removeBook leaves other indexed books intact")

        _ = engine
        print("TieredSearch: \(checks) checks passed")
    }
}
