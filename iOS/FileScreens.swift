import SwiftUI
import PDFKit
import WebKit
import QuickLook

struct PDFScreen: UIViewRepresentable {
    var url: URL? = nil
    var data: Data? = nil
    var fragment = ""
    var findSignal = 0
    var relativePath: String? = nil
    var vaultRoot: URL? = nil
    @Environment(\.colorScheme) private var colorScheme

    private static func backgroundColor(for scheme: ColorScheme) -> UIColor {
        scheme == .light
            ? UIColor(red:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2,alpha:1)
            : UIColor(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2,alpha:1)
    }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.isFindInteractionEnabled = true
        view.backgroundColor = Self.backgroundColor(for:colorScheme)
        context.coordinator.observe(view)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        let c = context.coordinator
        view.backgroundColor = Self.backgroundColor(for:colorScheme)
        if c.lastFindSignal != findSignal {
            c.lastFindSignal = findSignal
            view.findInteraction.presentFindNavigator(showingReplace:false)
        }
        let fp: String
        if let fileURL = url {
            fp = Self.urlFingerprint(fileURL)
        } else if let raw = data {
            fp = Self.fingerprint(raw)
        } else {
            fp = ""
        }
        guard !fp.isEmpty, c.shownFingerprint != fp else { return }
        c.shownFingerprint = fp
        c.generation &+= 1
        let gen = c.generation, fileURL = url, raw = data, frag = fragment
        let rel = relativePath, root = vaultRoot
        let isLibraryBook = rel.map(BookStore.isLibraryBookPath) == true && root != nil
        c.view = view
        c.restoring = true
        c.bookID = nil
        c.relativePath = rel
        c.vaultRoot = root
        c.lastSavedPage = nil
        c.lastPersistedAt = .distantPast
        DispatchQueue.global(qos:.userInitiated).async {
            let doc: PDFDocument?
            if let fileURL {
                doc = PDFDocument(url:fileURL)
            } else if let raw {
                doc = PDFDocument(data:raw)
            } else {
                doc = nil
            }
            var resolvedBookID: String?
            var savedProgress: BookReadingProgress?
            if isLibraryBook, let rel, let root {
                BookStore.syncProgressFromVault(root:root)
                let bid = BookStore.resolvedBookID(for:rel,root:root)
                resolvedBookID = bid
                savedProgress = BookStore.progress(for:bid,legacyRelativePath:rel,root:root)
            }
            DispatchQueue.main.async {
                guard c.generation == gen, let pdfView = c.view else { return }
                c.bookID = resolvedBookID
                c.lastPersistedAt = savedProgress?.lastReadAt ?? .distantPast
                c.restoring = true
                pdfView.document = doc
                var targetPageIndex: Int?
                if frag.hasPrefix("page="), let n = Int(frag.dropFirst(5).prefix(while:{ $0.isNumber })) {
                    targetPageIndex = max(0,n - 1)
                } else if let saved = savedProgress, let doc, doc.pageCount > 0 {
                    let rawIdx = saved.chapterIndex > 0
                        ? saved.chapterIndex
                        : (saved.overallFraction > 0 && doc.pageCount > 1 ? Int((saved.overallFraction * Double(doc.pageCount - 1)).rounded()) : 0)
                    if rawIdx > 0 {
                        targetPageIndex = min(rawIdx,doc.pageCount - 1)
                    }
                }
                if let idx = targetPageIndex, let page = doc?.page(at:idx) {
                    pdfView.go(to:page)
                    DispatchQueue.main.async {
                        guard c.generation == gen, let pdfView = c.view, let page = pdfView.document?.page(at:idx) else { return }
                        if pdfView.currentPage.flatMap({ pdfView.document?.index(for:$0) }) != idx {
                            pdfView.go(to:page)
                        }
                        c.lastSavedPage = idx
                        c.restoring = false
                    }
                } else {
                    DispatchQueue.main.async {
                        guard c.generation == gen else { return }
                        c.restoring = false
                    }
                }
            }
        }
    }
    static func dismantleUIView(_ uiView: PDFView, coordinator: Coordinator) {
        coordinator.flush()
    }
    private static func urlFingerprint(_ url: URL) -> String {
        var st = stat()
        if lstat(url.path,&st) == 0 {
            return "url|\(url.path)|\(st.st_size)|\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)"
        }
        return "url|\(url.path)"
    }
    private static func fingerprint(_ data: Data) -> String {
        let head = data.prefix(32).base64EncodedString()
        let tail = data.suffix(32).base64EncodedString()
        return "data|\(data.count)|\(head)|\(tail)"
    }
    func makeCoordinator() -> Coordinator { Coordinator(findSignal:findSignal) }
    final class Coordinator: NSObject {
        var shownFingerprint = ""
        var lastFindSignal: Int
        var generation = 0
        weak var view: PDFView?
        var bookID: String?
        var relativePath: String?
        var vaultRoot: URL?
        var restoring = false
        var lastSavedPage: Int?
        var lastPersistedAt: Date = .distantPast
        init(findSignal: Int) {
            self.lastFindSignal = findSignal
        }
        deinit {
            NotificationCenter.default.removeObserver(self)
            flush()
        }
        func observe(_ pdfView: PDFView) {
            NotificationCenter.default.addObserver(
                self,
                selector:#selector(pageChanged(_:)),
                name:.PDFViewPageChanged,
                object:pdfView
            )
            NotificationCenter.default.addObserver(
                self,
                selector:#selector(remoteProgressChanged(_:)),
                name:.acdianBookProgressDidChange,
                object:nil
            )
        }
        func flush() {
            if let bid = bookID {
                BookStore.flushPendingProgress(for:bid,sync:false)
            }
        }
        @objc func remoteProgressChanged(_ notification: Notification) {
            guard !restoring,
                  let bookID,
                  let pdfView = view,
                  let doc = pdfView.document,
                  doc.pageCount > 0 else { return }
            if let source = notification.userInfo?["source"] as? String, source == "local" { return }
            guard let latest = BookStore.progress(for:bookID,legacyRelativePath:relativePath,root:vaultRoot),
                  latest.lastReadAt > lastPersistedAt.addingTimeInterval(1.0) else { return }
            lastPersistedAt = latest.lastReadAt
            let rawIdx = latest.chapterIndex > 0
                ? latest.chapterIndex
                : (latest.overallFraction > 0 && doc.pageCount > 1 ? Int((latest.overallFraction * Double(doc.pageCount - 1)).rounded()) : 0)
            let clamped = min(max(0,rawIdx),doc.pageCount - 1)
            guard clamped != lastSavedPage, let page = doc.page(at:clamped) else { return }
            restoring = true
            lastSavedPage = clamped
            pdfView.go(to:page)
            DispatchQueue.main.async { [weak self] in
                self?.restoring = false
            }
        }
        @objc func pageChanged(_ notification: Notification) {
            guard !restoring,
                  let pdfView = view,
                  let doc = pdfView.document,
                  doc.pageCount > 0,
                  let page = pdfView.currentPage,
                  let bookID,
                  let relativePath,
                  let vaultRoot else { return }
            let pageIdx = doc.index(for:page)
            guard pageIdx != NSNotFound, pageIdx != lastSavedPage else { return }
            lastSavedPage = pageIdx
            let total = doc.pageCount
            let fraction = Double(pageIdx) / Double(max(1,total - 1))
            let now = Date()
            lastPersistedAt = now
            let prog = BookReadingProgress(
                bookID:bookID,
                chapterIndex:pageIdx,
                scrollFraction:0,
                chapterCount:total,
                lastReadAt:now,
                fractionFallback:fraction
            )
            BookStore.saveProgress(prog,for:bookID,legacyRelativePath:relativePath,root:vaultRoot)
        }
    }
}

struct QuickLookFileView: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator(url:url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let vc = QLPreviewController()
        vc.dataSource = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: QLPreviewController, context: Context) {
        if context.coordinator.url != url {
            context.coordinator.url = url
            vc.reloadData()
        }
    }
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { url as NSURL }
    }
}

struct ImageScreen: View {
    let data: Data
    @State private var barsHidden = false
    var body: some View {
        ZoomableImage(data:data) { withAnimation(.easeInOut(duration:0.18)) { barsHidden.toggle() } }
            .ignoresSafeArea()
            .background(Color.black.ignoresSafeArea())
            .toolbar(barsHidden ? .hidden : .visible,for:.navigationBar)
            .statusBarHidden(barsHidden)
    }
}

private struct ZoomableImage: UIViewRepresentable {
    let data: Data
    let tapped: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 6
        scroll.backgroundColor = .black
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        let image = UIImageView()
        image.contentMode = .scaleAspectFit
        image.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        image.frame = scroll.bounds
        scroll.addSubview(image)
        context.coordinator.image = image
        scroll.addGestureRecognizer(UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.tap)))
        return scroll
    }
    private static func dataStamp(_ data: Data) -> String {
        let head = data.prefix(32).base64EncodedString()
        let tail = data.suffix(32).base64EncodedString()
        return "\(data.count)|\(head)|\(tail)"
    }
    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.tapped = tapped
        let stamp = Self.dataStamp(data)
        if context.coordinator.shownStamp != stamp {
            context.coordinator.shownStamp = stamp
            context.coordinator.image?.image = UIImage(data:data)
        }
    }
    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var image: UIImageView?
        var shownStamp = ""
        var tapped: () -> Void = {}
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { image }
        @objc func tap() { tapped() }
    }
}

struct SVGScreen: UIViewRepresentable {
    let data: Data
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let view = MenuFreeWebView(frame:.zero,configuration:config)
        view.allowsLinkPreview = false
        view.isOpaque = false
        view.backgroundColor = .clear
        return view
    }
    private static func dataStamp(_ data: Data) -> String {
        let head = data.prefix(32).base64EncodedString()
        let tail = data.suffix(32).base64EncodedString()
        return "\(data.count)|\(head)|\(tail)"
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        let stamp = Self.dataStamp(data)
        guard context.coordinator.shownStamp != stamp else { return }
        context.coordinator.shownStamp = stamp
        view.load(data,mimeType:"image/svg+xml",characterEncodingName:"utf-8",baseURL:URL(string:"about:blank")!)
    }
    final class Coordinator { var shownStamp = "" }
}
