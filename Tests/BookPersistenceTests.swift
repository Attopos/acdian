import Foundation

@main
struct BookPersistenceTests {
    @MainActor static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("acdian-book-persistence-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        let root = base.standardizedFileURL.resolvingSymlinksInPath()
        let booksDir = root.appendingPathComponent(BookStore.folderPath, isDirectory: true)
        try fm.createDirectory(at: booksDir, withIntermediateDirectories: true)

        var trackedDefaultsKeys: Set<String> = []
        defer {
            BookStore.flushPendingProgress(sync: true)
            for key in trackedDefaultsKeys {
                UserDefaults.standard.removeObject(forKey: key)
            }
            try? fm.removeItem(at: base)
        }

        var checks = 0
        func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
            if try !condition() {
                throw NSError(domain: "BookPersistenceTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
            }
            checks += 1
        }

        func pause(_ seconds: Double) async {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }

        func eventually(_ message: String, timeoutSeconds: Double = 3.5, _ condition: () -> Bool) async throws {
            let steps = Int(timeoutSeconds / 0.02)
            for _ in 0..<max(1, steps) {
                if condition() {
                    checks += 1
                    return
                }
                await pause(0.02)
            }
            throw NSError(domain: "BookPersistenceTest", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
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

        func makeEPUBData(title: String, author: String, chapterBody: String) -> Data {
            let container = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"
            let opf = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>\(title)</dc:title><dc:creator>\(author)</dc:creator></metadata><manifest><item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"c1\"/></spine></package>"
            let ch1 = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>\(title)</title></head><body><h1>\(title)</h1><p>\(chapterBody)</p></body></html>"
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

        func writeBook(_ filename: String, title: String, author: String = "Tester", body: String) throws -> (rel: String, url: URL) {
            let rel = "\(BookStore.folderPath)/\(filename)"
            let url = root.appendingPathComponent(rel)
            try makeEPUBData(title: title, author: author, chapterBody: body).write(to: url, options: .atomic)
            return (rel, url)
        }

        func readProgressJSON() -> [String: BookReadingProgress] {
            let url = booksDir.appendingPathComponent(".acdian-reading-progress.json")
            guard let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode([String: BookReadingProgress].self, from: data) else {
                return [:]
            }
            return decoded
        }

        func writeProgressJSON(_ map: [String: BookReadingProgress]) throws {
            let url = booksDir.appendingPathComponent(".acdian-reading-progress.json")
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try enc.encode(map)
            try data.write(to: url, options: .atomic)
        }

        func readTitlesJSON() -> [String: String] {
            let url = booksDir.appendingPathComponent(".acdian-book-titles.json")
            guard let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
                return [:]
            }
            return decoded
        }

        func writeTitlesJSON(_ map: [String: String]) throws {
            let url = booksDir.appendingPathComponent(".acdian-book-titles.json")
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try enc.encode(map)
            try data.write(to: url, options: .atomic)
        }

        func readHighlightsJSON() -> [String: [EPUBHighlight]] {
            let url = booksDir.appendingPathComponent(".acdian-highlights.json")
            guard let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode([String: [EPUBHighlight]].self, from: data) else {
                return [:]
            }
            return decoded
        }

        func writeHighlightsJSON(_ map: [String: [EPUBHighlight]]) throws {
            let url = booksDir.appendingPathComponent(".acdian-highlights.json")
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try enc.encode(map)
            try data.write(to: url, options: .atomic)
        }

        func trackKeys(_ keys: [String]) {
            for k in keys {
                trackedDefaultsKeys.insert("acdian.bookProgress.\(k)")
            }
        }

        let bookA = try writeBook("Alpha.epub", title: "Alpha Book", body: String(repeating: "Alpha content ", count: 40))
        let bookB = try writeBook("Beta.epub", title: "Beta Book", body: String(repeating: "Beta distinct text ", count: 55))

        let idA = BookStore.resolvedBookID(for: bookA.rel, root: root)
        let idB = BookStore.resolvedBookID(for: bookB.rel, root: root)
        trackKeys([idA, idB, bookA.rel, bookB.rel])

        try check(idA.hasPrefix("b1:") && idA.count == 35, "Resolved bookID for local EPUB uses b1: 32-hex-char fingerprint")
        try check(idB.hasPrefix("b1:") && idB != idA, "Distinct EPUB files produce distinct b1: bookIDs")

        let legacyJSONData = Data("{\"chapterIndex\":0,\"scrollFraction\":0.42,\"chapterCount\":1000,\"lastReadAt\":100}".utf8)
        let legacyDecoded = try JSONDecoder().decode(BookReadingProgress.self, from: legacyJSONData)
        try check(legacyDecoded.chapterIndex == 0 && abs(legacyDecoded.scrollFraction - 0.42) < 0.0001, "Legacy BookReadingProgress JSON decodes chapterIndex and scrollFraction")
        try check(legacyDecoded.chapterCount == 1000 && legacyDecoded.bookID == nil && legacyDecoded.semanticAnchor == nil, "Legacy decode leaves new optional fields nil")
        try check(abs(legacyDecoded.overallFraction - 0.42) < 0.0001, "Legacy chapterCount == 1000 computes overallFraction directly without dividing by 1000")

        var zeroCountProgress = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.65, chapterCount: 0, lastReadAt: Date(timeIntervalSince1970: 1_700_000_000))
        zeroCountProgress.fractionFallback = 0.67
        try check(abs(zeroCountProgress.overallFraction - 0.67) < 0.0001, "Zero chapterCount uses clamped fractionFallback")

        let t1 = Date(timeIntervalSince1970: 1_700_001_000)
        let t2 = Date(timeIntervalSince1970: 1_700_002_000)
        var pA1 = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.15, chapterCount: 1000, lastReadAt: t1)
        pA1.fractionFallback = 0.15
        var pA2 = BookReadingProgress(chapterIndex: 1, scrollFraction: 0.35, chapterCount: 5, lastReadAt: t1.addingTimeInterval(10))
        pA2.chapterHref = "OEBPS/ch2.xhtml"
        pA2.fractionFallback = 0.35
        var pB1 = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.80, chapterCount: 1000, lastReadAt: t2)
        pB1.fractionFallback = 0.80

        BookStore.saveProgress(pA1, for: idA, legacyRelativePath: bookA.rel, root: root)
        BookStore.saveProgress(pB1, for: idB, legacyRelativePath: bookB.rel, root: root)
        BookStore.saveProgress(pA2, for: idA, legacyRelativePath: bookA.rel, root: root)

        try await eventually("Concurrent per-bookID debounced writes persist both books without cancelling each other") {
            let disk = readProgressJSON()
            guard let diskA = disk[idA], let diskB = disk[idB] else { return false }
            return abs((diskA.fractionFallback ?? diskA.scrollFraction) - 0.35) < 0.0001
                && abs((diskB.fractionFallback ?? diskB.scrollFraction) - 0.80) < 0.0001
        }

        let t3 = Date(timeIntervalSince1970: 1_700_003_000)
        let anchor = SemanticAnchor(
            chapterHref: "OEBPS/ch1.xhtml",
            chapterIndex: 0,
            cfi: "/4/2/6[p1]/1:24",
            textOffset: 24,
            quotePrefix: "Alpha ",
            quoteExact: "content Alpha",
            chapterFraction: 0.52
        )
        var pA3 = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.52, chapterCount: 3, lastReadAt: t3)
        pA3.chapterHref = "OEBPS/ch1.xhtml"
        pA3.textAnchor = "ch:OEBPS/ch1.xhtml|cfi:/4/2/6[p1]/1:24|off:24"
        pA3.semanticAnchor = anchor
        pA3.fractionFallback = 0.52

        var pB2 = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.91, chapterCount: 1000, lastReadAt: t3)
        pB2.fractionFallback = 0.91

        BookStore.saveProgress(pA3, for: idA, legacyRelativePath: bookA.rel, root: root)
        BookStore.flushPendingProgress(for: idA, sync: true)
        let afterPerBookFlush = readProgressJSON()
        try check(afterPerBookFlush[idA]?.semanticAnchor == anchor && afterPerBookFlush[idA]?.textAnchor == pA3.textAnchor, "flushPendingProgress(for:sync: true) immediately writes targeted book with SemanticAnchor")

        BookStore.saveProgress(pB2, for: idB, legacyRelativePath: bookB.rel, root: root)
        BookStore.flushPendingProgress(sync: true)
        let afterAllFlush = readProgressJSON()
        try check(abs((afterAllFlush[idB]?.fractionFallback ?? 0) - 0.91) < 0.0001, "flushPendingProgress(sync: true) immediately writes all pending books")

        let tRemoteNewer = Date(timeIntervalSince1970: 1_700_005_000)
        var remoteNewer = BookReadingProgress(chapterIndex: 2, scrollFraction: 0.77, chapterCount: 4, lastReadAt: tRemoteNewer)
        remoteNewer.bookID = idA
        remoteNewer.chapterHref = "OEBPS/ch3.xhtml"
        remoteNewer.fractionFallback = 0.77
        var diskMap = readProgressJSON()
        diskMap[idA] = remoteNewer
        try writeProgressJSON(diskMap)

        BookStore.syncProgressFromVault(root: root)
        let resolvedAfterSync = BookStore.progress(for: idA, legacyRelativePath: bookA.rel, root: root)
        try check(resolvedAfterSync?.lastReadAt == tRemoteNewer && abs((resolvedAfterSync?.fractionFallback ?? 0) - 0.77) < 0.0001, "syncProgressFromVault adopts newer iCloud progress over older local UserDefaults")

        var staleLocal = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.11, chapterCount: 4, lastReadAt: tRemoteNewer.addingTimeInterval(-600))
        staleLocal.fractionFallback = 0.11
        BookStore.saveProgress(staleLocal, for: idA, legacyRelativePath: bookA.rel, root: root)
        BookStore.flushPendingProgress(sync: true)
        let afterStaleSave = BookStore.progress(for: idA, legacyRelativePath: bookA.rel, root: root)
        let diskAfterStaleSave = readProgressJSON()[idA]
        try check(afterStaleSave?.lastReadAt == tRemoteNewer && abs((afterStaleSave?.fractionFallback ?? 0) - 0.77) < 0.0001, "Stale local save cannot overwrite newer iCloud progress in memory or UserDefaults")
        try check(diskAfterStaleSave?.lastReadAt == tRemoteNewer && abs((diskAfterStaleSave?.fractionFallback ?? 0) - 0.77) < 0.0001, "Stale local save cannot overwrite newer iCloud progress on disk")

        let tLocalNewer = tRemoteNewer.addingTimeInterval(300)
        var newerLocal = BookReadingProgress(chapterIndex: 3, scrollFraction: 0.88, chapterCount: 4, lastReadAt: tLocalNewer)
        newerLocal.chapterHref = "OEBPS/ch4.xhtml"
        newerLocal.semanticAnchor = anchor
        newerLocal.fractionFallback = 0.88
        BookStore.saveProgress(newerLocal, for: idA, legacyRelativePath: bookA.rel, root: root)
        BookStore.flushPendingProgress(sync: true)
        let diskAfterNewerSave = readProgressJSON()[idA]
        try check(diskAfterNewerSave?.lastReadAt == tLocalNewer && diskAfterNewerSave?.semanticAnchor == anchor && abs((diskAfterNewerSave?.fractionFallback ?? 0) - 0.88) < 0.0001, "Newer local progress wins and updates iCloud progress JSON")

        BookStore.setCustomTitle("Alpha Renamed Title", for: bookA.rel, root: root)
        try check(BookStore.customTitle(for: idA, root: root) == "Alpha Renamed Title", "Custom title resolves by stable bookID")

        let hlDate = Date(timeIntervalSince1970: 1_700_004_000)
        let hl1 = EPUBHighlight(
            id: "hl-1",
            bookID: idA,
            bookRelativePath: bookA.rel,
            chapterIndex: 0,
            chapterTitle: "Chapter 1",
            chapterHref: "OEBPS/ch1.xhtml",
            textAnchor: "ch:OEBPS/ch1.xhtml|off:5",
            pageNumber: 2,
            startOffset: 5,
            endOffset: 18,
            contextPrefix: "Alpha ",
            text: "content Alpha",
            note: "Important note",
            color: .pink,
            createdAt: hlDate
        )
        _ = EPUBHighlightStore.upsert(hl1, bookTitle: "Alpha Renamed Title", author: "Tester", root: root)

        let movedRelA = "\(BookStore.folderPath)/AlphaMoved.epub"
        let movedURLA = root.appendingPathComponent(movedRelA)
        try fm.moveItem(at: bookA.url, to: movedURLA)
        trackKeys([movedRelA])

        let libraryAfterMove = BookStore.libraryBooks(root: root)
        let movedItemA = libraryAfterMove.first { $0.relativePath == movedRelA }
        try check(movedItemA?.bookID == idA && movedItemA?.id == movedRelA, "Moving/renaming EPUB preserves stable bookID and unique BookItem.id")
        try check(movedItemA?.title == "Alpha Renamed Title", "Moving/renaming EPUB preserves custom title")
        let movedProgressA = BookStore.progress(for: idA, legacyRelativePath: movedRelA, root: root)
        try check(movedProgressA?.lastReadAt == tLocalNewer && movedProgressA?.semanticAnchor == anchor, "Moving/renaming EPUB preserves reading progress and semantic anchor")

        let movedHighlightsByID = EPUBHighlightStore.load(bookID: idA, bookRelativePath: movedRelA, root: root)
        let movedHighlightsByPath = EPUBHighlightStore.load(bookRelativePath: movedRelA, root: root)
        try check(movedHighlightsByID.count == 1 && movedHighlightsByID[0].id == "hl-1" && movedHighlightsByID[0].chapterHref == "OEBPS/ch1.xhtml", "Moving/renaming EPUB preserves highlights via bookID")
        try check(movedHighlightsByPath.count == 1 && movedHighlightsByPath[0].id == "hl-1", "EPUBHighlightStore.load(bookRelativePath:root:) resolves migrated bookID highlights")

        let slotRel = "\(BookStore.folderPath)/LegacySlot.epub"
        trackKeys([slotRel])
        let tLegacy = Date(timeIntervalSince1970: 1_700_006_000)
        var legacyProgress = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.61, chapterCount: 1000, lastReadAt: tLegacy)
        legacyProgress.bookID = nil
        var preLegacyMap = readProgressJSON()
        preLegacyMap[slotRel] = legacyProgress
        try writeProgressJSON(preLegacyMap)
        if let legacyData = try? JSONEncoder().encode(legacyProgress) {
            UserDefaults.standard.set(legacyData, forKey: "acdian.bookProgress.\(slotRel)")
        }

        var preTitles = readTitlesJSON()
        preTitles[slotRel] = "Legacy Slot Title"
        try writeTitlesJSON(preTitles)

        let legacyHighlight = EPUBHighlight(
            id: "hl-legacy",
            bookRelativePath: slotRel,
            chapterIndex: 0,
            chapterTitle: "Legacy Ch",
            pageNumber: 1,
            startOffset: 0,
            endOffset: 10,
            contextPrefix: "",
            text: "Legacy text",
            note: "",
            color: .yellow,
            createdAt: tLegacy
        )
        var preHighlights = readHighlightsJSON()
        preHighlights[slotRel] = [legacyHighlight]
        try writeHighlightsJSON(preHighlights)

        let legacyBook = try writeBook("LegacySlot.epub", title: "Original Legacy EPUB", body: String(repeating: "Unique legacy body ", count: 48))
        let legacyBookID = BookStore.resolvedBookID(for: legacyBook.rel, root: root)
        trackKeys([legacyBookID])
        try check(legacyBookID.hasPrefix("b1:") && legacyBookID != idA && legacyBookID != idB, "Legacy book receives its own b1: bookID")

        let booksWithLegacy = BookStore.libraryBooks(root: root)
        let migratedBook = booksWithLegacy.first { $0.relativePath == slotRel }
        try check(migratedBook?.bookID == legacyBookID && migratedBook?.title == "Legacy Slot Title", "libraryBooks migrates legacy relativePath custom title to bookID")

        let migratedProgress = BookStore.progress(for: legacyBookID, legacyRelativePath: slotRel, root: root)
        try check(migratedProgress?.lastReadAt == tLegacy && abs((migratedProgress?.overallFraction ?? 0) - 0.61) < 0.0001, "Legacy relativePath progress migrates to bookID")

        let loadedLegacyHighlights = EPUBHighlightStore.load(bookRelativePath: slotRel, root: root)
        try check(loadedLegacyHighlights.count == 1 && loadedLegacyHighlights[0].id == "hl-legacy" && loadedLegacyHighlights[0].bookID == legacyBookID, "EPUBHighlightStore.load(bookRelativePath:root:) atomically migrates legacy relativePath highlights to bookID")

        let progressAfterMigration = readProgressJSON()
        let titlesAfterMigration = readTitlesJSON()
        let highlightsAfterMigration = readHighlightsJSON()
        try check(progressAfterMigration[slotRel] == nil && progressAfterMigration[legacyBookID] != nil, "Atomic progress migration removes legacy relativePath key")
        try check(titlesAfterMigration[slotRel] == nil && titlesAfterMigration[legacyBookID] == "Legacy Slot Title", "Atomic title migration removes legacy relativePath key")
        try check(highlightsAfterMigration[slotRel] == nil && highlightsAfterMigration[legacyBookID]?.count == 1, "Atomic highlight migration removes legacy relativePath key")

        let relocatedLegacyRel = "\(BookStore.folderPath)/LegacyBookMoved.epub"
        let relocatedLegacyURL = root.appendingPathComponent(relocatedLegacyRel)
        try fm.moveItem(at: legacyBook.url, to: relocatedLegacyURL)
        trackKeys([relocatedLegacyRel])

        let replacementBook = try writeBook("LegacySlot.epub", title: "Brand New Book", body: String(repeating: "Completely different new book text ", count: 70))
        let replacementID = BookStore.resolvedBookID(for: replacementBook.rel, root: root)
        trackKeys([replacementID])
        try check(replacementID != legacyBookID, "Replacement book placed at old relativePath has a different bookID")

        let shelfAfterReplacement = BookStore.libraryBooks(root: root)
        let movedLegacyItem = shelfAfterReplacement.first { $0.relativePath == relocatedLegacyRel }
        let replacementItem = shelfAfterReplacement.first { $0.relativePath == slotRel }
        try check(movedLegacyItem?.title == "Legacy Slot Title", "Original book retains migrated custom title after move")
        try check(replacementItem?.title == "Brand New Book", "New book placed at old relativePath does not inherit old custom title")
        try check(BookStore.progress(for: replacementID, legacyRelativePath: slotRel, root: root) == nil, "New book placed at old relativePath does not inherit old progress")
        try check(EPUBHighlightStore.load(bookRelativePath: slotRel, root: root).isEmpty, "New book placed at old relativePath does not inherit old highlights")

        BookStore.deleteFromLibrary(relativePath: movedRelA, root: root)
        try check(!fm.fileExists(atPath: movedURLA.path), "BookStore.deleteFromLibrary removes the book file")
        try check(BookStore.progress(for: idA, legacyRelativePath: movedRelA, root: root) == nil && BookStore.progress(for: movedRelA) == nil, "deleteFromLibrary clears progress lookups for both bookID and relativePath")
        try check(UserDefaults.standard.data(forKey: "acdian.bookProgress.\(idA)") == nil && UserDefaults.standard.data(forKey: "acdian.bookProgress.\(movedRelA)") == nil, "deleteFromLibrary removes UserDefaults entries for both bookID and relativePath")
        let diskAfterDelete = readProgressJSON()
        let titlesAfterDelete = readTitlesJSON()
        try check(diskAfterDelete[idA] == nil && diskAfterDelete[movedRelA] == nil, "deleteFromLibrary removes both bookID and relativePath from progress JSON")
        try check(titlesAfterDelete[idA] == nil && titlesAfterDelete[movedRelA] == nil, "deleteFromLibrary removes both bookID and relativePath from titles JSON")

        let stubURL = booksDir.appendingPathComponent(".CloudOnly.epub.icloud")
        try Data("icloud-stub-not-a-zip".utf8).write(to: stubURL)
        let logicalCloudRel = "\(BookStore.folderPath)/CloudOnly.epub"
        let logicalCloudURL = root.appendingPathComponent(logicalCloudRel)
        trackKeys([logicalCloudRel])

        try check(CloudFiles.isNotDownloaded(logicalCloudURL), "CloudFiles.isNotDownloaded recognizes unmaterialized .icloud placeholder")
        let cloudFallbackID = BookStore.resolvedBookID(for: logicalCloudRel, root: root)
        try check(!cloudFallbackID.hasPrefix("b1:"), "Unmaterialized iCloud placeholder never gets hashed into a b1: bookID")

        var preExistingB1 = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.44, chapterCount: 1000, lastReadAt: Date(timeIntervalSince1970: 1_700_007_000))
        preExistingB1.bookID = legacyBookID
        let pathFallbackKey = "path:\(logicalCloudRel)"
        trackKeys([pathFallbackKey])
        var pathFallbackProgress = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.12, chapterCount: 1000, lastReadAt: Date(timeIntervalSince1970: 1_700_008_000))
        pathFallbackProgress.bookID = pathFallbackKey
        BookStore.saveProgress(pathFallbackProgress, for: pathFallbackKey, legacyRelativePath: logicalCloudRel, root: root)
        BookStore.flushPendingProgress(sync: true)

        let diskAfterPlaceholder = readProgressJSON()
        try check(diskAfterPlaceholder[legacyBookID]?.lastReadAt == tLegacy, "Saving path: fallback progress for placeholder never overwrites existing b1: records")
        _ = preExistingB1

        let shelfWithPlaceholder = BookStore.libraryBooks(root: root)
        try check(!shelfWithPlaceholder.contains { $0.relativePath == logicalCloudRel && $0.bookID.hasPrefix("b1:") }, "libraryBooks never assigns a b1: bookID to an unmaterialized iCloud placeholder")

        let unreadProg = BookReadingProgress(chapterIndex: 0, scrollFraction: 0, chapterCount: 20, lastReadAt: Date(timeIntervalSince1970: 1_700_009_000))
        try check(unreadProg.displayPercent == 0, "Unread book at chapter 0 fraction 0 displays 0%")
        let tinyStartedProg = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.0034, chapterCount: 1000, lastReadAt: Date(timeIntervalSince1970: 1_700_009_010), fractionFallback: 0.0034)
        try check(tinyStartedProg.displayPercent == 1, "Started book below 0.5% rounds up to 1% so shelf never hides started progress")
        let normalStartedProg = BookReadingProgress(chapterIndex: 0, scrollFraction: 0.7834, chapterCount: 1, lastReadAt: Date(timeIntervalSince1970: 1_700_009_020), fractionFallback: 0.7834)
        try check(normalStartedProg.displayPercent == 78, "78.34% book displays 78%")

        try check(BookStore.isLibraryBookPath("Attachments/books/Sample.epub"), "isLibraryBookPath recognizes library EPUB")
        try check(BookStore.isLibraryBookPath("Attachments/books/Paper.PDF"), "isLibraryBookPath recognizes library PDF case-insensitively")
        try check(!BookStore.isLibraryBookPath("Attachments/diagram.pdf"), "isLibraryBookPath excludes non-library attachments")

        let stampBeforeRemote = BookStore.progressFileStamp(root: root)
        var observedVaultSyncIDs: Set<String> = []
        let obs = NotificationCenter.default.addObserver(forName: .acdianBookProgressDidChange, object: nil, queue: nil) { note in
            if (note.userInfo?["source"] as? String) == "vault",
               let ids = note.userInfo?["bookIDs"] as? Set<String> {
                observedVaultSyncIDs.formUnion(ids)
            }
        }
        defer { NotificationCenter.default.removeObserver(obs) }

        await pause(0.05)
        var remoteDiskMap = readProgressJSON()
        let newerRemoteDate = Date(timeIntervalSince1970: 1_800_000_000)
        remoteDiskMap[idB] = BookReadingProgress(
            bookID: idB,
            chapterIndex: 0,
            scrollFraction: 0.94,
            chapterCount: 1,
            lastReadAt: newerRemoteDate,
            chapterHref: "OEBPS/ch1.xhtml",
            semanticAnchor: SemanticAnchor(chapterHref: "OEBPS/ch1.xhtml", chapterIndex: 0, cfi: "/2/2/0:4", textOffset: 12, quotePrefix: "Beta ", quoteExact: "distinct text", chapterFraction: 0.94),
            fractionFallback: 0.94
        )
        try writeProgressJSON(remoteDiskMap)
        let stampAfterRemote = BookStore.progressFileStamp(root: root)
        try check(stampAfterRemote != stampBeforeRemote, "progressFileStamp detects external/iCloud update to .acdian-reading-progress.json")

        BookStore.syncProgressFromVault(root: root)
        try await eventually("syncProgressFromVault adopts newer remote progress into UserDefaults and posts vault change notification") {
            let synced = BookStore.progress(for: idB, root: root)
            return observedVaultSyncIDs.contains(idB)
                && abs((synced?.overallFraction ?? 0) - 0.94) < 0.0001
                && synced?.semanticAnchor?.quoteExact == "distinct text"
        }

        print("BookPersistence: \(checks) checks passed")
    }
}
