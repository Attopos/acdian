import SwiftUI
import PDFKit
import WebKit

struct PDFScreen: UIViewRepresentable {
    let data: Data
    var fragment = ""
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = UIColor(red:0.090,green:0.082,blue:0.075,alpha:1)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        guard context.coordinator.shown != data else { return }
        context.coordinator.shown = data
        view.document = PDFDocument(data:data)
        if fragment.hasPrefix("page="), let n = Int(fragment.dropFirst(5).prefix(while:{ $0.isNumber })), let page = view.document?.page(at:max(0,n-1)) {
            view.go(to:page)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var shown: Data? }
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
        view.load(data,mimeType:"image/svg+xml",characterEncodingName:"utf-8",baseURL:URL(string:"about:blank")!)
    }
}
