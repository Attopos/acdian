import SwiftUI
import PDFKit
import WebKit
import QuickLook

struct PDFScreen: UIViewRepresentable {
    let data: Data
    var fragment = ""
    var findSignal = 0
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.isFindInteractionEnabled = true
        view.backgroundColor = UIColor(red:0.090,green:0.082,blue:0.075,alpha:1)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        let c = context.coordinator
        if c.lastFindSignal != findSignal {
            c.lastFindSignal = findSignal
            view.findInteraction.presentFindNavigator(showingReplace:false)
        }
        let fp = Self.fingerprint(data)
        guard c.shownFingerprint != fp else { return }
        c.shownFingerprint = fp
        c.generation &+= 1
        let gen = c.generation, raw = data, frag = fragment
        c.view = view
        DispatchQueue.global(qos:.userInitiated).async {
            let doc = PDFDocument(data:raw)
            DispatchQueue.main.async {
                guard c.generation == gen, let pdfView = c.view else { return }
                pdfView.document = doc
                if frag.hasPrefix("page="), let n = Int(frag.dropFirst(5).prefix(while:{ $0.isNumber })), let page = doc?.page(at:max(0,n-1)) {
                    pdfView.go(to:page)
                }
            }
        }
    }
    private static func fingerprint(_ data: Data) -> String {
        let head = data.prefix(32).base64EncodedString()
        let tail = data.suffix(32).base64EncodedString()
        return "\(data.count)|\(head)|\(tail)"
    }
    func makeCoordinator() -> Coordinator { Coordinator(findSignal:findSignal) }
    final class Coordinator {
        var shownFingerprint = ""
        var lastFindSignal: Int
        var generation = 0
        weak var view: PDFView?
        init(findSignal: Int) {
            self.lastFindSignal = findSignal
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
    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.tapped = tapped
        if context.coordinator.shown != data {
            context.coordinator.shown = data
            context.coordinator.image?.image = UIImage(data:data)
        }
    }
    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var image: UIImageView?
        var shown: Data?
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
    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.shown != data else { return }
        context.coordinator.shown = data
        view.load(data,mimeType:"image/svg+xml",characterEncodingName:"utf-8",baseURL:URL(string:"about:blank")!)
    }
    final class Coordinator { var shown: Data? }
}
