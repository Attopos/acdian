import Foundation
import SwiftUI

@main
struct Shard1RegressionTests {
    @MainActor final class WildcardPlugin: DocumentFormatPlugin {
        let id = "test.wildcard"
        let supportedExtensions: Set<String> = []
        let role: DocumentRole = .reader
        let capabilities: DocumentCapabilities = [.persistsReadingSession]
        var willOpenCount = 0
        var didCloseCount = 0

        func canHandle(entry: VaultEntry) -> Bool {
            entry.name.hasSuffix(".wild")
        }

        func willOpen(entry: VaultEntry, fragment: String, model: AppModel) {
            willOpenCount += 1
        }

        func didClose(relativePath: String, root: URL?, model: AppModel) {
            didCloseCount += 1
        }

        func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
            AnyView(Text("Wild"))
        }
    }

    @MainActor static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("acdian-shard1-reg-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        let root = base.standardizedFileURL.resolvingSymlinksInPath()
        let booksDir = root.appendingPathComponent(BookStore.folderPath, isDirectory: true)
        try fm.createDirectory(at: booksDir, withIntermediateDirectories: true)

        let suiteName = "acdian-shard1-reg-\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suiteName)!
        var trackedKeys: [String] = []
        defer {
            BookStore.flushPendingProgress(sync: true)
            for k in trackedKeys {
                UserDefaults.standard.removeObject(forKey: "acdian.bookProgress.\(k)")
            }
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
            try? fm.removeItem(at: base)
        }

        var failures: [String] = []
        func expect(_ condition: Bool, _ message: String) {
            if !condition {
                failures.append(message)
            }
        }

        func appendUInt16(_ out: inout Data, _ v: UInt16) {
            out.append(UInt8(v & 0xff))
            out.append(UInt8((v >> 8) & 0xff))
        }

        func appendUInt32(_ out: inout Data, _ v: UInt32) {
            out.append(UInt8(v & 0xff))
            out.append(UInt8((v >> 8) & 0xff))
            out.append(UInt8((v >> 16) & 0xff))
            out.append(UInt8((v >> 24) & 0xff))
        }

        func makeEPUBData(title: String, body: String) -> Data {
            let container = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"
            let opf = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>\(title)</dc:title><dc:creator>Reg</dc:creator></metadata><manifest><item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"c1\"/></spine></package>"
            let ch1 = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>\(title)</title></head><body><p>\(body)</p></body></html>"
            let files: [(String, Data)] = [
                ("mimetype", Data("application/epub+zip".utf8)),
                ("META-INF/container.xml", Data(container.utf8)),
                ("OEBPS/content.opf", Data(opf.utf8)),
                ("OEBPS/ch1.xhtml", Data(ch1.utf8))
            ]
            var zip = Data()
            var central = Data()
            for (path, payload) in files {
                let nameData = Data(path.utf8)
                let localOffset = UInt32(zip.count)
                let size = UInt32(payload.count)
                appendUInt32(&zip, 0x04034b50)
                appendUInt16(&zip, 20)
                appendUInt16(&zip, 0)
                appendUInt16(&zip, 0)
                appendUInt16(&zip, 0)
                appendUInt16(&zip, 0)
                appendUInt32(&zip, 0)
                appendUInt32(&zip, size)
                appendUInt32(&zip, size)
                appendUInt16(&zip, UInt16(nameData.count))
                appendUInt16(&zip, 0)
                zip.append(nameData)
                zip.append(payload)
                appendUInt32(&central, 0x02014b50)
                appendUInt16(&central, 20)
                appendUInt16(&central, 20)
                appendUInt16(&central, 0)
                appendUInt16(&central, 0)
                appendUInt16(&central, 0)
                appendUInt16(&central, 0)
                appendUInt32(&central, 0)
                appendUInt32(&central, size)
                appendUInt32(&central, size)
                appendUInt16(&central, UInt16(nameData.count))
                appendUInt16(&central, 0)
                appendUInt16(&central, 0)
                appendUInt16(&central, 0)
                appendUInt16(&central, 0)
                appendUInt32(&central, 0)
                appendUInt32(&central, localOffset)
                central.append(nameData)
            }
            let cdOffset = UInt32(zip.count)
            let cdSize = UInt32(central.count)
            zip.append(central)
            appendUInt32(&zip, 0x06054b50)
            appendUInt16(&zip, 0)
            appendUInt16(&zip, 0)
            appendUInt16(&zip, UInt16(files.count))
            appendUInt16(&zip, UInt16(files.count))
            appendUInt32(&zip, cdSize)
            appendUInt32(&zip, cdOffset)
            appendUInt16(&zip, 0)
            return zip
        }

        let legRel = "\(BookStore.folderPath)/LegacyBeforeRename.epub"
        let legURL = root.appendingPathComponent(legRel)
        try makeEPUBData(title: "Original Book", body: "Original content alpha beta gamma").write(to: legURL)
        let origID = BookStore.resolvedBookID(for: legRel, root: root)
        trackedKeys.append(origID)
        trackedKeys.append(legRel)

        let hl = EPUBHighlight(
            id: "hl-orig-1",
            bookRelativePath: legRel,
            chapterIndex: 0,
            chapterTitle: "Ch 1",
            pageNumber: 1,
            startOffset: 0,
            endOffset: 8,
            text: "Original",
            note: "Keep on rename",
            color: .pink,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        try JSONEncoder().encode([legRel: [hl]]).write(to: booksDir.appendingPathComponent(".acdian-highlights.json"))

        _ = BookStore.libraryBooks(root: root)

        let renamedRel = "\(BookStore.folderPath)/LegacyAfterRename.epub"
        try fm.moveItem(at: legURL, to: root.appendingPathComponent(renamedRel))
        trackedKeys.append(renamedRel)
        try makeEPUBData(title: "Replacement Book", body: "Completely different replacement content 123456").write(to: legURL)
        let replacementID = BookStore.resolvedBookID(for: legRel, root: root)
        trackedKeys.append(replacementID)

        let origHighlightsAfterRename = EPUBHighlightStore.load(bookID: origID, bookRelativePath: renamedRel, root: root)
        let replacementHighlights = EPUBHighlightStore.load(bookID: replacementID, bookRelativePath: legRel, root: root)
        expect(origHighlightsAfterRename.count == 1, "R1: libraryBooks migration must migrate legacy highlights so renaming an EPUB preserves highlights (got \(origHighlightsAfterRename.count))")
        expect(replacementHighlights.isEmpty, "R1: replacement EPUB at old path must not inherit previous book highlights (got \(replacementHighlights.count))")

        let searchDB = base.appendingPathComponent("search-reg.sqlite")
        let searchEngine = TieredSearchEngine(databaseURL: searchDB)

        let startedGate = DispatchSemaphore(value: 0)
        let finishGate = DispatchSemaphore(value: 0)
        let raceBook = TieredBookInput(
            bookID: "b1:race-delete",
            stamp: "s1",
            chapters: [TieredChapterInput(index: 0, href: "c0.xhtml", title: "Race")],
            loadChapterHTML: { _ in
                startedGate.signal()
                _ = finishGate.wait(timeout: .now() + 2)
                return Data("<html><body><p>Zombie text should not survive removeBook.</p></body></html>".utf8)
            }
        )
        let indexTask = Task.detached {
            searchEngine.indexBookIfNeeded(raceBook)
        }
        _ = await Task.detached {
            startedGate.wait(timeout: .now() + 2)
        }.value
        searchEngine.removeBook(bookID: "b1:race-delete")
        finishGate.signal()
        await indexTask.value
        let zombieHits = searchEngine.searchBooks(query: "Zombie", limit: 10)
        expect(zombieHits.isEmpty, "R5: removeBook during in-flight indexBookIfNeeded must not resurrect deleted book rows (got \(zombieHits.count))")

        let diacriticBook = TieredBookInput(
            bookID: "b1:diacritic",
            stamp: "d1",
            chapters: [TieredChapterInput(index: 0, href: "d0.xhtml", title: "Café")],
            loadChapterHTML: { _ in
                Data("<html><body><p>café naïve résumé lower élan</p></body></html>".utf8)
            }
        )
        searchEngine.indexBookIfNeeded(diacriticBook)
        expect(searchEngine.searchBooks(query: "cafe", limit: 10).count == 1, "R5: cold FTS5 query 'cafe' should match 'café' consistently with hot tier")
        expect(searchEngine.searchBooks(query: "cafe\u{0301}", limit: 10).count == 1, "R5: cold FTS5 NFD query should match NFC text consistently with hot tier")
        expect(searchEngine.searchBooks(query: "e\u{0301}", limit: 10).count == 1, "R5: cold <3-scalar NFD query should match NFC text consistently with hot tier")
        expect(searchEngine.searchBooks(query: "É", limit: 10).count == 1, "R5: cold 1-char non-ASCII uppercase query 'É' should match 'élan' consistently with hot tier")

        let orderedChapters = (0..<10).map { TieredChapterInput(index: $0, href: "o\($0).xhtml", title: "Ch \($0)") }
        let orderedBook = TieredBookInput(
            bookID: "b1:ordered",
            stamp: "o1",
            chapters: orderedChapters,
            loadChapterHTML: { idx in
                Data("<html><body><p>Chapter \(idx) contains commonword marker.</p></body></html>".utf8)
            }
        )
        searchEngine.indexBookIfNeeded(orderedBook)
        searchEngine.updateHotChapter(bookID: "b1:ordered", chapterIndex: 8, chapterHref: "o8.xhtml", chapterTitle: "Ch 8", plainText: "Chapter 8 contains commonword marker.")
        searchEngine.updateHotChapter(bookID: "b1:ordered", chapterIndex: 9, chapterHref: "o9.xhtml", chapterTitle: "Ch 9", plainText: "Chapter 9 contains commonword marker.")
        let orderedHits = await searchEngine.searchBook(orderedBook, query: "commonword", limit: 2)
        expect(orderedHits.map(\.chapterIndex) == [0, 1], "R5: searchBook(limit: 2) with hot chapters [8, 9] should still return earliest matching chapters [0, 1] (got \(orderedHits.map(\.chapterIndex)))")

        let model = AppModel(loadInitialVault: false, preferences: prefs, pagesRoot: root)
        let kernel = DocumentKernel()
        let wildPlugin = WildcardPlugin()
        kernel.register(wildPlugin, priority: 10)
        let wildURL = root.appendingPathComponent("note.wild")
        try Data("x".utf8).write(to: wildURL)
        let wildEntry = VaultEntry(relativePath: "note.wild", url: wildURL, name: "note.wild", isDirectory: false, children: nil, modified: Date(), size: 1)
        kernel.notifyWillOpen(entry: wildEntry, fragment: "", model: model)
        kernel.notifyDidClose(relativePath: wildEntry.relativePath, root: root, model: model)
        expect(wildPlugin.willOpenCount == 1 && wildPlugin.didCloseCount == 1, "R4: wildcard plugin (supportedExtensions.isEmpty) matched by notifyWillOpen must also receive notifyDidClose (got opens=\(wildPlugin.willOpenCount), closes=\(wildPlugin.didCloseCount))")

        if failures.isEmpty {
            print("Shard1Regression: all checks passed")
        } else {
            for f in failures {
                print("FAILURE: \(f)")
            }
            exit(1)
        }
    }
}
