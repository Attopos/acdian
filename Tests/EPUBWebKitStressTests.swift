import AppKit
import SwiftUI
import WebKit

@main
struct EPUBWebKitStressTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let runner = StressRunner()
        app.delegate = runner
        app.run()
    }
}

@MainActor final class StressRunner: NSObject, NSApplicationDelegate {
    var checks = 0
    var window: NSWindow?
    let fm = FileManager.default
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("acdian-epub-stress-\(UUID().uuidString)", isDirectory: true)
    var latestMetrics: (pageIndex: Int, pageCount: Int, chapterIndex: Int, fraction: Double, anchor: SemanticAnchor?) = (0, 1, 0, 0, nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            var failed: Error?
            do {
                try await run()
            } catch {
                failed = error
            }
            window?.close()
            try? fm.removeItem(at: base)
            if let failed {
                print("EPUBWebKitStress FAILED after \(checks) checks: \(failed.localizedDescription)")
                exit(1)
            }
            print("EPUBWebKitStress: \(checks) checks passed")
            exit(0)
        }
    }

    func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() {
            throw NSError(domain: "EPUBWebKitStress", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        checks += 1
    }

    func pause(_ seconds: Double = 0.01) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    func eventually(_ message: String, timeout: Double = 10, _ condition: () async throws -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if try await condition() {
                try check(true, message)
                return
            }
            await pause(0.02)
        }
        let ok = try await condition()
        try check(ok, message)
    }

    func findHostView(in root: NSView?) -> EPUBHostView? {
        guard let root else { return nil }
        if let host = root as? EPUBHostView { return host }
        for sub in root.subviews {
            if let found = findHostView(in: sub) { return found }
        }
        return nil
    }

    func js(_ webView: WKWebView, _ script: String) async throws -> Any? {
        try await webView.evaluateJavaScript(script)
    }

    func frames(_ webView: WKWebView, _ count: Int = 2) async throws {
        for _ in 0..<count {
            _ = try await webView.callAsyncJavaScript("await new Promise(r => requestAnimationFrame(() => r(1)))", contentWorld: .page)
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

    func makePNGData(width: Int, height: Int, color: NSColor) -> Data {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return Data() }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }

    func buildSyntheticEPUB(at epubURL: URL) throws {
        let widePNG = makePNGData(width: 2400, height: 1800, color: .systemPink)
        let tallPNG = makePNGData(width: 600, height: 520, color: .systemTeal)
        let css = Data("body { width: 100vw; margin: 0; } table.wide { width: 1800px; }".utf8)
        let container = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"

        var manifest = [
            "<item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>",
            "<item id=\"css\" href=\"styles/stress.css\" media-type=\"text/css\"/>",
            "<item id=\"wimg\" href=\"images/wide.png\" media-type=\"image/png\"/>",
            "<item id=\"timg\" href=\"images/tall.png\" media-type=\"image/png\"/>"
        ]
        var spine: [String] = []
        var nav: [String] = []
        var files: [(String, Data)] = [
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", Data(container.utf8)),
            ("OEBPS/styles/stress.css", css),
            ("OEBPS/images/wide.png", widePNG),
            ("OEBPS/images/tall.png", tallPNG)
        ]

        let paraChunk = "Distributed systems require careful synchronization across concurrent readers, durable checkpoints, and stable visual layout without reflow drift. "
        for i in 0..<12 {
            let file = "ch\(i).xhtml"
            let id = "ch\(i)"
            manifest.append("<item id=\"\(id)\" href=\"\(file)\" media-type=\"application/xhtml+xml\"/>")
            spine.append("<itemref idref=\"\(id)\"/>")
            nav.append("<navPoint id=\"np-\(i)\" playOrder=\"\(i + 1)\"><navLabel><text>Chapter \(i)</text></navLabel><content src=\"\(file)\"/></navPoint>")

            var body = "<h1>Chapter \(i)</h1>"
            if i == 1 {
                body += "<div id=\"vw-box\" style=\"width: 100vw; min-width: 100vw;\">Viewport wide block</div>"
                body += "<table id=\"wide-table\" class=\"wide\" style=\"width: 1800px;\"><tr><th>ColA</th><th>ColB</th><th>ColC</th><th>ColD</th></tr><tr><td>AlphaVeryLongCellValue</td><td>BravoVeryLongCellValue</td><td>CharlieVeryLongCellValue</td><td>DeltaVeryLongCellValue</td></tr></table>"
                body += "<img id=\"wide-img\" src=\"images/wide.png\" style=\"width: 2400px; height: 1800px;\" alt=\"Wide\" />"
                for p in 0..<8 {
                    body += "<p id=\"c1p\(p)\">Wide chapter paragraph \(p): \(paraChunk)</p>"
                }
            } else if i == 2 {
                body += "<p id=\"c2lead\">Chapter 2 opening text before async image insertion.</p>"
                for p in 0..<32 {
                    body += "<p id=\"c2p\(p)\">Anchor target section \(p): uniqueMarkerC2P\(p) \(paraChunk)</p>"
                }
            } else {
                for p in 0..<14 {
                    body += "<p id=\"c\(i)p\(p)\">Chapter \(i) paragraph \(p): \(paraChunk)</p>"
                }
            }
            let xhtml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>Chapter \(i)</title><link rel=\"stylesheet\" href=\"styles/stress.css\"/></head><body>\(body)</body></html>"
            files.append(("OEBPS/\(file)", Data(xhtml.utf8)))
        }

        let opf = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>Stress Test Book</dc:title><dc:creator>ACdian QA</dc:creator></metadata><manifest>\(manifest.joined())</manifest><spine toc=\"ncx\">\(spine.joined())</spine></package>"
        let ncx = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\"><navMap>\(nav.joined())</navMap></ncx>"
        files.append(("OEBPS/content.opf", Data(opf.utf8)))
        files.append(("OEBPS/toc.ncx", Data(ncx.utf8)))
        try buildZip(files).write(to: epubURL, options: .atomic)
    }

    func run() async throws {
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        let epubURL = base.appendingPathComponent("stress-12ch.epub")
        try buildSyntheticEPUB(at: epubURL)
        let book = try EPUBParser.openBook(at: epubURL)
        try check(book.chapters.count == 12, "Synthetic EPUB opens with 12 chapters")

        var prefs = EPUBPreferences()
        prefs.layout = .spread
        prefs.animation = .curl
        prefs.fontSize = 18

        let view = EPUBWebView(
            book: book,
            initialAnchor: nil,
            initialFraction: 0,
            jumpSignal: (0, nil, nil, nil),
            searchJumpSignal: (0, 0, "", "", 0),
            turnSignal: (0, 0),
            highlightsJSON: "[]",
            uiLabels: [:],
            titleCenterY: 20,
            prefs: prefs,
            systemDark: false,
            accentHex: "#d93b86",
            onMetrics: { [weak self] pageIdx, pageCnt, chIdx, frac, anchor in
                self?.latestMetrics = (pageIdx, pageCnt, chIdx, frac, anchor)
            },
            onChromeHover: { _ in },
            onHighlightAdd: { _, _, _, _, _, _, _, _, _, _, _ in },
            onHighlightUpdate: { _, _, _ in },
            onHighlightDelete: { _ in },
            onHighlightCopyLink: { _ in },
            onOpenNotes: {}
        )

        let win = NSWindow(
            contentRect: NSRect(x: -6000, y: -6000, width: 1200, height: 800),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: view)
        win.orderFrontRegardless()
        self.window = win

        var host: EPUBHostView?
        try await eventually("EPUBHostView mounts in offscreen NSWindow") {
            host = self.findHostView(in: win.contentView)
            return host != nil
        }
        let epubHost = host!
        let webView = epubHost.webView

        try await eventually("WebKit reader shell initializes and reports multi-page metrics") {
            let ok = (try? await self.js(webView, "typeof window.__ACDIAN_EPUB_TEST__ === 'object' && window.__ACDIAN_EPUB_TEST__.getState().totalCols >= 1")) as? Bool
            return ok == true && self.latestMetrics.pageCount > 4
        }
        try await frames(webView, 3)

        let initialMountedCount = (try? await js(webView, "document.querySelectorAll('section.ac-chapter').length")) as? Int ?? 0
        try check(initialMountedCount >= 1 && initialMountedCount <= 3, "Initial 3-chapter sliding window mounts at most 3 chapters on 12-chapter EPUB")

        _ = try await js(webView, "void(window.acdianEpubJumpElement('ac-ch-6'))")
        try await eventually("Jumping to chapter 6 updates sliding window to [5, 6, 7]") {
            let mounted = (try? await self.js(webView, "Array.from(document.querySelectorAll('section.ac-chapter')).map(e => Number(e.getAttribute('data-chapter')))")) as? [Int] ?? []
            return mounted == [5, 6, 7]
        }
        let ch6Count = (try? await js(webView, "document.querySelectorAll('section.ac-chapter').length")) as? Int ?? 0
        try check(ch6Count <= 3, "Chapter 6 window mounts <= 3 sections")

        _ = try await js(webView, "void(window.acdianEpubJumpElement('ac-ch-1'))")
        try await eventually("Chapter 1 mounts with wide elements") {
            let mounted = (try? await self.js(webView, "Array.from(document.querySelectorAll('section.ac-chapter')).map(e => Number(e.getAttribute('data-chapter')))")) as? [Int] ?? []
            return mounted == [0, 1, 2]
        }
        try await frames(webView, 3)

        let wideAudit = try await js(webView, """
        (() => {
          const st = window.__ACDIAN_EPUB_TEST__.getState();
          const vw = document.getElementById('ac-c1-vw-box') || document.getElementById('vw-box');
          const tbl = document.getElementById('ac-c1-wide-table') || document.getElementById('wide-table');
          const img = document.getElementById('ac-c1-wide-img') || document.getElementById('wide-img');
          const contentLeft = document.getElementById('ac-epub-content').getBoundingClientRect().left;
          const lastColLeft = contentLeft + (st.totalCols - 1) * st.colStep;
          const lastColRight = lastColLeft + st.colW;
          let hasLastColContent = false;
          const nodes = document.querySelectorAll('#ac-epub-content p, #ac-epub-content img, #ac-epub-content table, #ac-epub-content h1');
          for (const n of nodes) {
            for (const r of n.getClientRects()) {
              if (r.width > 0.5 && r.height > 0.5 && r.right > lastColLeft + 1 && r.left < lastColRight - 1) {
                hasLastColContent = true;
                break;
              }
            }
            if (hasLastColContent) break;
          }
          return {
            colW: st.colW,
            totalCols: st.totalCols,
            vwWidth: vw ? vw.getBoundingClientRect().width : -1,
            tblWidth: tbl ? tbl.getBoundingClientRect().width : -1,
            imgWidth: img ? img.getBoundingClientRect().width : -1,
            hasLastColContent: hasLastColContent
          };
        })()
        """) as? [String: Any] ?? [:]

        let colW = wideAudit["colW"] as? Double ?? 0
        let vwWidth = wideAudit["vwWidth"] as? Double ?? -1
        let tblWidth = wideAudit["tblWidth"] as? Double ?? -1
        let imgWidth = wideAudit["imgWidth"] as? Double ?? -1
        try check(colW > 100 && vwWidth > 0 && vwWidth <= colW + 2, "100vw block is clamped to column width in real WebKit")
        try check(tblWidth > 0 && tblWidth <= colW + 2, "1800px table is contained within column width in real WebKit")
        try check(imgWidth > 0 && imgWidth <= colW + 2, "2400px wide image is contained within column width in real WebKit")
        try check((wideAudit["hasLastColContent"] as? Bool) == true, "Final mounted column contains real content without trailing blank page")

        _ = try await js(webView, "void(window.acdianEpubJumpElement('ac-ch-11'))")
        try await eventually("Final chapter 11 mounts") {
            let mounted = (try? await self.js(webView, "Array.from(document.querySelectorAll('section.ac-chapter')).map(e => Number(e.getAttribute('data-chapter')))")) as? [Int] ?? []
            return mounted == [10, 11]
        }
        try await frames(webView, 2)
        _ = try await js(webView, "void(window.acdianEpubJumpFraction(1))")
        try await frames(webView, 3)
        let lastSpreadAudit = try await js(webView, """
        (() => {
          const st = window.__ACDIAN_EPUB_TEST__.getState();
          const contentLeft = document.getElementById('ac-epub-content').getBoundingClientRect().left;
          const lastColLeft = contentLeft + (st.totalCols - 1) * st.colStep;
          const lastColRight = lastColLeft + st.colW;
          let hasContent = false;
          for (const n of document.querySelectorAll('#ac-epub-content p, #ac-epub-content h1, #ac-epub-content img')) {
            for (const r of n.getClientRects()) {
              if (r.width > 0.5 && r.height > 0.5 && r.right > lastColLeft + 1 && r.left < lastColRight - 1) {
                hasContent = true;
                break;
              }
            }
            if (hasContent) break;
          }
          return { pageCount: window.__ACDIAN_EPUB_TEST__.bookMetrics().pageCount, hasContent: hasContent };
        })()
        """) as? [String: Any] ?? [:]
        try check((lastSpreadAudit["hasContent"] as? Bool) == true, "End of book last column is non-empty (zero trailing blank page)")
        let stableCount1 = lastSpreadAudit["pageCount"] as? Int ?? 0
        try await frames(webView, 3)
        let stableCount2 = (try? await js(webView, "window.__ACDIAN_EPUB_TEST__.bookMetrics().pageCount")) as? Int ?? 0
        try check(stableCount1 == stableCount2 && stableCount1 > 0, "Book pageCount stays stable without drift")

        _ = try await js(webView, "void(window.acdianEpubJumpElement('ac-ch-2'))")
        try await eventually("Chapter 2 mounts for async reflow anchor test") {
            let active = (try? await self.js(webView, "window.__ACDIAN_EPUB_TEST__.getState().activeChapterIndex")) as? Int
            return active == 2
        }
        _ = try await js(webView, "void(window.acdianEpubTurn(1, true))")
        try await frames(webView, 2)
        let preReflowAnchor = try await js(webView, "window.__ACDIAN_EPUB_TEST__.captureSemanticAnchor()") as? [String: Any] ?? [:]
        let preQuote = preReflowAnchor["quoteExact"] as? String ?? ""
        let preCh = preReflowAnchor["chapterIndex"] as? Int ?? -1
        let activeChNow = (try? await js(webView, "window.__ACDIAN_EPUB_TEST__.getState().activeChapterIndex")) as? Int ?? -1
        try check(preCh == 2 && !preQuote.isEmpty, "Captured semantic anchor in chapter 2 before async image and font reflow (preCh=\(preCh), activeCh=\(activeChNow), quote=\(preQuote), anchor=\(preReflowAnchor))")

        _ = try await js(webView, """
        (() => {
          const sec = document.querySelector('section.ac-chapter[data-chapter="2"]');
          const lead = sec.querySelector('p');
          const img = document.createElement('img');
          img.id = 'async-injected-tall';
          img.src = 'acdian-epub://book/OEBPS/images/tall.png';
          sec.insertBefore(img, lead.nextSibling);
        })()
        """)
        try await eventually("Injected async image finishes loading") {
            let done = (try? await self.js(webView, "document.getElementById('async-injected-tall')?.complete")) as? Bool
            return done == true
        }
        await pause(0.25)
        _ = try await js(webView, "void(window.acdianEpubRefreshFonts('body { font-family: Georgia, serif; }'))")
        try await frames(webView, 3)

        let postReflowAnchor = try await js(webView, "window.__ACDIAN_EPUB_TEST__.captureSemanticAnchor()") as? [String: Any] ?? [:]
        let postQuote = postReflowAnchor["quoteExact"] as? String ?? ""
        let quoteJSON = String(data: try JSONEncoder().encode([preQuote]), encoding: .utf8) ?? "[]"
        let quoteVisibleInSpread = (try? await js(webView, """
        (() => {
          const sec = document.querySelector('section.ac-chapter[data-chapter="2"]');
          const frame = document.getElementById('ac-epub-frame').getBoundingClientRect();
          const needle = (\(quoteJSON))[0] || '';
          if (!sec || !needle) return false;
          const w = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT, null);
          let n;
          while ((n = w.nextNode())) {
            const idx = (n.nodeValue || '').indexOf(needle);
            if (idx >= 0) {
              const r = document.createRange();
              r.setStart(n, idx);
              r.setEnd(n, idx + needle.length);
              const rect = r.getBoundingClientRect();
              return rect.right > frame.left + 1 && rect.left < frame.right - 1;
            }
          }
          return false;
        })()
        """)) as? Bool ?? false
        try check(
            postReflowAnchor["chapterIndex"] as? Int == 2 && (postQuote == preQuote || quoteVisibleInSpread),
            "Semantic anchor and quote remain preserved after async image and font reflow (preQuote=\(preQuote), postQuote=\(postQuote), visible=\(quoteVisibleInSpread))"
        )

        _ = try await js(webView, "void(window.acdianEpubJumpElement('ac-ch-0'))")
        try await eventually("Chapter 0 loads for rapid flip stress test") {
            let active = (try? await self.js(webView, "window.__ACDIAN_EPUB_TEST__.getState().activeChapterIndex")) as? Int
            return active == 0
        }
        try await frames(webView, 3)

        let startBookPage = (try? await js(webView, "window.__ACDIAN_EPUB_TEST__.bookMetrics().pageIndex")) as? Int ?? 0
        for step in 0..<35 {
            if step % 7 == 3 {
                _ = try await js(webView, "void(window.acdianEpubBeginPan(true))")
            } else if step % 5 == 0 {
                _ = try await js(webView, "void(window.acdianEpubHandleTap(0.9, 0.5))")
            } else {
                epubHost.onKeyTurn?(1, false)
            }
            await pause(0.008)
        }
        try await eventually("Rapid 35 consecutive flips settle with zero flipping deadlock") {
            let flipping = (try? await self.js(webView, "window.__ACDIAN_EPUB_TEST__.getState().flipping")) as? Bool
            let curPage = (try? await self.js(webView, "window.__ACDIAN_EPUB_TEST__.bookMetrics().pageIndex")) as? Int ?? 0
            return flipping == false && epubHost.curlView.isHidden && curPage > startBookPage + 10
        }

        _ = try await js(webView, "void(window.acdianEpubJumpElement('ac-ch-3'))")
        try await eventually("Chapter 3 loads before mid-curl interrupt checks") {
            let mounted = (try? await self.js(webView, "Array.from(document.querySelectorAll('section.ac-chapter')).map(e => Number(e.getAttribute('data-chapter')))")) as? [Int] ?? []
            return mounted == [2, 3, 4]
        }
        try await frames(webView, 2)

        await pause(0.35)
        _ = try await js(webView, "void(window.acdianEpubTurn(1, false))")
        let isFlippingAfterTurn = (try? await js(webView, "window.__ACDIAN_EPUB_TEST__.getState().flipping")) as? Bool
        try check(isFlippingAfterTurn == true, "Curl turn sets flipping state")
        NotificationCenter.default.post(name: NSApplication.willResignActiveNotification, object: nil)
        try await eventually("Backgrounding (willResignActive) cancels active curl cleanly") {
            let flipping = (try? await self.js(webView, "window.__ACDIAN_EPUB_TEST__.getState().flipping")) as? Bool
            return flipping == false && epubHost.curlView.isHidden
        }

        await pause(0.35)
        _ = try await js(webView, "void(window.acdianEpubTurn(1, false))")
        win.setFrame(NSRect(x: -6000, y: -6000, width: 1020, height: 740), display: true)
        try await eventually("Window resize mid-curl cancels active curl cleanly") {
            let flipping = (try? await self.js(webView, "window.__ACDIAN_EPUB_TEST__.getState().flipping")) as? Bool
            return flipping == false && epubHost.curlView.isHidden
        }

        await pause(0.35)
        let beforeFallbackPage = (try? await js(webView, "window.__ACDIAN_EPUB_TEST__.bookMetrics().pageIndex")) as? Int ?? 0
        epubHost.curlView.isHidden = false
        _ = try await js(webView, "void(window.acdianEpubTurn(1, false))")
        try await eventually("Forced curl busy/snapshot fallback advances page without deadlock") {
            let flipping = (try? await self.js(webView, "window.__ACDIAN_EPUB_TEST__.getState().flipping")) as? Bool
            let curPage = (try? await self.js(webView, "window.__ACDIAN_EPUB_TEST__.bookMetrics().pageIndex")) as? Int ?? 0
            return flipping == false && curPage > beforeFallbackPage
        }
        epubHost.curlView.isHidden = true

        try await frames(webView, 3)
        let finalMetrics = try await js(webView, "window.__ACDIAN_EPUB_TEST__.bookMetrics()") as? [String: Any] ?? [:]
        let jsFinalPage = finalMetrics["pageIndex"] as? Int ?? -1
        let jsFinalCount = finalMetrics["pageCount"] as? Int ?? -1
        let jsFinalCh = finalMetrics["chapterIndex"] as? Int ?? -1
        try check(
            latestMetrics.pageIndex == jsFinalPage && latestMetrics.pageCount == jsFinalCount && latestMetrics.chapterIndex == jsFinalCh,
            "Native onMetrics matches JS final bookMetrics state accurately"
        )
    }
}
