import SwiftUI
import UIKit
import PencilKit

enum TeachingDrawingStore {
    static func sidecarURL(for relativePath: String, root: URL) -> URL {
        let fileURL = root.appendingPathComponent(relativePath)
        let dir = fileURL.deletingLastPathComponent()
        let name = fileURL.lastPathComponent
        return dir.appendingPathComponent(".\(name).drawing")
    }

    static func load(page relativePath: String, root: URL) -> PKDrawing {
        let url = sidecarURL(for:relativePath,root:root)
        guard let data = try? Data(contentsOf:url), !data.isEmpty,
              let drawing = try? PKDrawing(data:data) else { return PKDrawing() }
        return drawing
    }

    static func save(_ drawing: PKDrawing, page relativePath: String, root: URL) {
        let url = sidecarURL(for:relativePath,root:root)
        if drawing.strokes.isEmpty {
            try? FileManager.default.removeItem(at:url)
            return
        }
        let data = drawing.dataRepresentation()
        try? data.write(to:url,options:.atomic)
    }
}

struct TeachingPencilOverlayView: UIViewRepresentable {
    let pagePath: String
    let vaultRoot: URL?
    let active: Bool
    let clearSignal: Int
    let scrollTop: CGFloat
    let scrollHeight: CGFloat
    let onCanvasScroll: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent:self) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.isOpaque = false
        canvas.backgroundColor = .clear
        canvas.drawingPolicy = .pencilOnly
        canvas.alwaysBounceVertical = true
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.delegate = context.coordinator
        context.coordinator.canvas = canvas
        context.coordinator.loadPage(pagePath,root:vaultRoot)
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if c.loadedPath != pagePath {
            c.flushSave()
            c.loadPage(pagePath,root:vaultRoot)
        }
        if c.lastClearSignal != clearSignal {
            c.lastClearSignal = clearSignal
            c.clearDrawing()
        }
        let w = max(canvas.bounds.width,1)
        let h = max(canvas.bounds.height,scrollHeight)
        if abs(canvas.contentSize.width - w) > 1 || abs(canvas.contentSize.height - h) > 1 {
            canvas.contentSize = CGSize(width:w,height:h)
        }
        if !active && !c.isSyncingFromCanvas {
            if abs(canvas.contentOffset.y - scrollTop) > 0.5 {
                c.isSyncingFromWeb = true
                canvas.contentOffset = CGPoint(x:0,y:scrollTop)
                c.isSyncingFromWeb = false
            }
        }
        canvas.isUserInteractionEnabled = active
        c.updateToolPicker(visible:active)
    }

    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        coordinator.updateToolPicker(visible:false)
        coordinator.flushSave()
    }

    @MainActor final class Coordinator: NSObject, PKCanvasViewDelegate, UIScrollViewDelegate {
        var parent: TeachingPencilOverlayView
        weak var canvas: PKCanvasView?
        private let toolPicker = PKToolPicker()
        var loadedPath = ""
        var lastClearSignal = 0
        var isSyncingFromWeb = false
        var isSyncingFromCanvas = false
        private var isLoading = false
        private var pickerShown = false
        private var saveWork: DispatchWorkItem?

        init(parent: TeachingPencilOverlayView) {
            self.parent = parent
            self.lastClearSignal = parent.clearSignal
        }

        func loadPage(_ path: String, root: URL?) {
            loadedPath = path
            guard let canvas else { return }
            isLoading = true
            if let root, !path.isEmpty {
                canvas.drawing = TeachingDrawingStore.load(page:path,root:root)
            } else {
                canvas.drawing = PKDrawing()
            }
            isLoading = false
        }

        func clearDrawing() {
            guard let canvas else { return }
            saveWork?.cancel()
            isLoading = true
            canvas.drawing = PKDrawing()
            isLoading = false
            if let root = parent.vaultRoot, !loadedPath.isEmpty {
                TeachingDrawingStore.save(PKDrawing(),page:loadedPath,root:root)
            }
        }

        func updateToolPicker(visible: Bool) {
            guard let canvas, visible != pickerShown else { return }
            pickerShown = visible
            if visible {
                toolPicker.setVisible(true,forFirstResponder:canvas)
                toolPicker.addObserver(canvas)
                canvas.becomeFirstResponder()
            } else {
                toolPicker.setVisible(false,forFirstResponder:canvas)
                toolPicker.removeObserver(canvas)
                canvas.resignFirstResponder()
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isLoading, let root = parent.vaultRoot, !loadedPath.isEmpty else { return }
            let path = loadedPath
            let drawing = canvasView.drawing
            saveWork?.cancel()
            let work = DispatchWorkItem {
                TeachingDrawingStore.save(drawing,page:path,root:root)
            }
            saveWork = work
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.5,execute:work)
        }

        func flushSave() {
            guard let work = saveWork else { return }
            saveWork = nil
            work.cancel()
            guard let canvas, let root = parent.vaultRoot, !loadedPath.isEmpty else { return }
            TeachingDrawingStore.save(canvas.drawing,page:loadedPath,root:root)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard parent.active, !isSyncingFromWeb else { return }
            isSyncingFromCanvas = true
            parent.onCanvasScroll(max(0,scrollView.contentOffset.y))
            isSyncingFromCanvas = false
        }
    }
}
