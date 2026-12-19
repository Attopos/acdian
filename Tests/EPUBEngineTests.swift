import Foundation
import WebKit

@main
struct EPUBEngineTests {
    final class MockSchemeTask: NSObject, WKURLSchemeTask {
        let request: URLRequest
        private let lock = NSLock()
        private(set) var response: URLResponse?
        private(set) var data = Data()
        private(set) var finished = false
        private(set) var error: Error?
        private let sem = DispatchSemaphore(value: 0)

        init(url: URL) {
            self.request = URLRequest(url: url)
        }

        func didReceive(_ response: URLResponse) {
            lock.lock()
            self.response = response
            lock.unlock()
        }

        func didReceive(_ data: Data) {
            lock.lock()
            self.data.append(data)
            lock.unlock()
        }

        func didFinish() {
            lock.lock()
            finished = true
            lock.unlock()
            sem.signal()
        }

        func didFailWithError(_ error: Error) {
            lock.lock()
            self.error = error
            lock.unlock()
            sem.signal()
        }

        func wait(timeout: TimeInterval = 5.0) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if sem.wait(timeout: .now() + 0.01) == .success {
                    return true
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            return false
        }
    }

    @MainActor static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("acdian-epub-engine-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        var checks = 0
        func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
            if try !condition() {
                throw NSError(domain: "EPUBEngineTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
            }
            checks += 1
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

        func buildZip(_ files: [(String, Data)]) -> Data {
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

        let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D])
        let cssBytes = Data("body { width: 100vw; } p.intro { color: red; font-style: italic; }".utf8)
        let containerXML = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"

        var manifestItems = [
            "<item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>",
            "<item id=\"css\" href=\"styles/book.css\" media-type=\"text/css\"/>",
            "<item id=\"img1\" href=\"images/cover.png\" media-type=\"image/png\"/>"
        ]
        var spineRefs: [String] = []
        var navPoints: [String] = []
        var zipFiles: [(String, Data)] = [
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", Data(containerXML.utf8)),
            ("OEBPS/styles/book.css", cssBytes),
            ("OEBPS/images/cover.png", pngBytes)
        ]

        for i in 0..<6 {
            let file = "ch\(i).xhtml"
            let id = "ch\(i)"
            manifestItems.append("<item id=\"\(id)\" href=\"\(file)\" media-type=\"application/xhtml+xml\"/>")
            spineRefs.append("<itemref idref=\"\(id)\"/>")
            navPoints.append("<navPoint id=\"np-\(i)\" playOrder=\"\(i + 1)\"><navLabel><text>Chapter \(i)</text></navLabel><content src=\"\(file)\"/></navPoint>")
            let body: String
            if i == 3 {
                body = "<p id=\"lead\" class=\"intro\">Chapter 3 unique phrase deltaThree.</p><img src=\"images/cover.png\"/><a href=\"ch5.xhtml#target\">Jump5</a>"
            } else if i == 5 {
                body = "<p id=\"target\">Chapter 5 search needle epubTokenFive and 中文检索目标.</p>"
            } else {
                body = "<p id=\"p\(i)\">Standard chapter \(i) body paragraph.</p>"
            }
            let xhtml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>Chapter \(i)</title><link rel=\"stylesheet\" href=\"styles/book.css\"/><style>body { margin: 0; } .note { font-size: 14px; }</style></head><body><h1>Chapter \(i)</h1>\(body)</body></html>"
            zipFiles.append(("OEBPS/\(file)", Data(xhtml.utf8)))
        }

        let opfXML = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>Engine Test Book</dc:title><dc:creator>ACdian QA</dc:creator><dc:publisher>ACdian Press</dc:publisher></metadata><manifest>\(manifestItems.joined())</manifest><spine toc=\"ncx\">\(spineRefs.joined())</spine></package>"
        let ncxXML = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\"><navMap>\(navPoints.joined())</navMap></ncx>"
        zipFiles.append(("OEBPS/content.opf", Data(opfXML.utf8)))
        zipFiles.append(("OEBPS/toc.ncx", Data(ncxXML.utf8)))

        let epubURL = base.appendingPathComponent("engine-test.epub")
        try buildZip(zipFiles).write(to: epubURL, options: .atomic)

        let cachesDir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let epubCachesRoot = cachesDir.appendingPathComponent("ACdian/epub", isDirectory: true)
        let preCacheEntries = Set((try? fm.contentsOfDirectory(atPath: epubCachesRoot.path)) ?? [])

        let book = try EPUBParser.openBook(at: epubURL)
        try check(book.bookID.hasPrefix("b1:"), "EPUBBook computes b1: bookID")
        try check(book.sourceURL == epubURL, "EPUBBook keeps sourceURL")
        try check(book.chapters.count == 6, "EPUBBook loads 6 chapters metadata")
        try check(book.chapters.allSatisfy { $0.byteSize > 0 }, "Each EPUBChapter records positive byteSize")
        try check(book.totalByteWeight > 0 && book.spineWeights.count == 6, "EPUBBook computes spineWeights")
        try check(book.unifiedHTMLPath == EPUBBook.readerEntryPath && EPUBBook.readerEntryPath == "__acdian_reader__.html", "EPUBBook points to __acdian_reader__.html")

        let postCacheEntries = Set((try? fm.contentsOfDirectory(atPath: epubCachesRoot.path)) ?? [])
        let newCacheDirs = postCacheEntries.subtracting(preCacheEntries)
        for dirName in newCacheDirs {
            let unifiedPath = epubCachesRoot.appendingPathComponent(dirName).appendingPathComponent("__acdian_book__.html").path
            try check(!fm.fileExists(atPath: unifiedPath), "openBook never creates __acdian_book__.html")
        }
        try check(!fm.fileExists(atPath: book.extractedRoot.appendingPathComponent("__acdian_book__.html").path), "No __acdian_book__.html on disk")

        let dummyWebView = WKWebView(frame: .zero)
        let handler = EPUBSchemeHandler()
        handler.book = book
        handler.bookTitle = book.title

        let readerTask = MockSchemeTask(url: URL(string: "acdian-epub://book/__acdian_reader__.html")!)
        handler.webView(dummyWebView, start: readerTask)
        try check(readerTask.wait(), "Reader shell task completes")
        let readerHTTP = readerTask.response as? HTTPURLResponse
        let readerHTML = String(decoding: readerTask.data, as: UTF8.self)
        try check(readerHTTP?.statusCode == 200, "__acdian_reader__.html returns HTTP 200")
        try check(readerHTML.contains("ac-epub-viewport") && readerHTML.contains("__ACDIAN_EPUB_INITIAL__"), "Reader HTML includes viewport shell and initial payload")
        try check(readerHTML.contains("initialWindow") && readerHTML.contains("spine"), "Reader initial payload includes spine and initialWindow")

        let chapterTask = MockSchemeTask(url: URL(string: "acdian-epub://book/__acdian_chapter__/3")!)
        handler.webView(dummyWebView, start: chapterTask)
        try check(chapterTask.wait(), "Chapter 3 task completes")
        let chHTTP = chapterTask.response as? HTTPURLResponse
        try check(chHTTP?.statusCode == 200, "__acdian_chapter__/3 returns HTTP 200")
        let chJSON = try JSONSerialization.jsonObject(with: chapterTask.data) as? [String: Any]
        let chHTML = chJSON?["html"] as? String ?? ""
        let scopedCSS = chJSON?["scopedCSS"] as? String ?? ""
        try check((chJSON?["chapterIndex"] as? Int) == 3, "Chapter JSON reports chapterIndex 3")
        try check(chHTML.contains("ac-c3-lead") && chHTML.contains("acdian-epub://book/OEBPS/images/cover.png"), "Chapter HTML prefixes IDs and rewrites asset URLs")
        try check(chHTML.contains("data-ac-chapter=\"5\""), "Chapter HTML rewrites cross-chapter links")
        try check(scopedCSS.contains(".ac-chapter[data-chapter=\"3\"]") && !scopedCSS.contains("100vw"), "Chapter CSS is scoped and strips vw declarations")

        let assetTask = MockSchemeTask(url: URL(string: "acdian-epub://book/OEBPS/images/cover.png")!)
        handler.webView(dummyWebView, start: assetTask)
        try check(assetTask.wait(), "Asset task completes")
        let assetHTTP = assetTask.response as? HTTPURLResponse
        try check(assetHTTP?.statusCode == 200 && assetTask.data == pngBytes, "On-demand asset serving returns exact PNG bytes with status 200")

        let traversalTask = MockSchemeTask(url: URL(string: "acdian-epub://book/../../etc/passwd")!)
        handler.webView(dummyWebView, start: traversalTask)
        try check(traversalTask.wait() && traversalTask.error != nil, "Path traversal outside EPUB archive is rejected")

        let outOfRangeTask = MockSchemeTask(url: URL(string: "acdian-epub://book/__acdian_chapter__/99")!)
        handler.webView(dummyWebView, start: outOfRangeTask)
        try check(outOfRangeTask.wait() && outOfRangeTask.error != nil, "Out-of-range chapter index fails cleanly")

        let dbURL = base.appendingPathComponent("epub-engine-search.sqlite")
        let searchEngine = TieredSearchEngine(databaseURL: dbURL)
        let searchInput = book.tieredSearchInput()
        let hits = await searchEngine.searchBook(searchInput, query: "epubTokenFive", limit: 10)
        try check(hits.count == 1 && hits[0].chapterIndex == 5 && !hits[0].matchQuote.isEmpty, "EPUBBook.tieredSearchInput indexes and searches chapter 5 without DOM")

        let cjkHits = await searchEngine.searchBook(searchInput, query: "中文检索目标", limit: 10)
        try check(cjkHits.count == 1 && cjkHits[0].chapterIndex == 5, "EPUBBook.tieredSearchInput searches CJK content accurately")

        print("EPUBEngine: \(checks) checks passed")
    }
}
