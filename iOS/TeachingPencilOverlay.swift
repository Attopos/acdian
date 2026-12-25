import SwiftUI
import UIKit
import PencilKit

enum TeachingDrawingStore {
    enum LoadResult {
        case loaded(PKDrawing)
        case empty
        case unavailable
    }

    private static let saveQueue = DispatchQueue(label:"com.acdian.teaching.drawing.save",qos:.utility)

    static func sidecarURL(for relativePath: String, root: URL) -> URL {
        let fileURL = root.appendingPathComponent(relativePath)
        let dir = fileURL.deletingLastPathComponent()
        let name = fileURL.lastPathComponent
        return dir.appendingPathComponent(".\(name).drawing")
    }

    static func loadAsync(page relativePath: String, root: URL) async -> LoadResult {
        let url = sidecarURL(for:relativePath,root:root)
        return await Task.detached(priority:.userInitiated) {
            let fm = FileManager.default
            let exists = fm.fileExists(atPath:url.path)
            let evicted = CloudFiles.isNotDownloaded(url) || fm.fileExists(atPath:CloudFiles.placeholder(of:url).path)
            if !exists && !evicted { return .empty }
            do {
                let data = try CloudFiles.coordinatedRead(url,timeout:15) { actual in
                    try Data(contentsOf:actual)
                }
                if data.isEmpty { return .empty }
                if let drawing = try? PKDrawing(data:data) {
                    return .loaded(drawing)
                }
                return .unavailable
            } catch {
                if !fm.fileExists(atPath:url.path) && !CloudFiles.isNotDownloaded(url) && !fm.fileExists(atPath:CloudFiles.placeholder(of:url).path) {
                    return .empty
                }
                return .unavailable
            }
        }.value
    }

    static func save(_ drawing: PKDrawing, page relativePath: String, root: URL, synchronous: Bool = false) {
        let url = sidecarURL(for:relativePath,root:root)
        let isEmpty = drawing.strokes.isEmpty
        let data = isEmpty ? nil : drawing.dataRepresentation()
        let work = {
            if isEmpty {
                try? FileCoordination.writing(url,options:.forDeleting) {
                    if FileManager.default.fileExists(atPath:url.path) {
                        try FileManager.default.removeItem(at:url)
                    }
                }
                return
            }
            if let data {
                try? FileCoordination.write(data,to:url)
            }
        }
        if synchronous {
            saveQueue.sync(execute:work)
        } else {
            saveQueue.async(execute:work)
        }
    }
}

final class WindowAwareCanvasView: PKCanvasView {
    var onWindowChange: (() -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange?()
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
        let canvas = WindowAwareCanvasView()
        canvas.isOpaque = false
        canvas.backgroundColor = .clear
        canvas.drawingPolicy = .pencilOnly
        canvas.alwaysBounceVertical = true
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.delegate = context.coordinator
        let coordinator = context.coordinator
        canvas.onWindowChange = { [weak coordinator] in
            MainActor.assumeIsolated {
                guard let coordinator else { return }
                coordinator.updateToolPicker(visible:coordinator.parent.active)
            }
        }
        coordinator.canvas = canvas
        coordinator.loadPage(pagePath,root:vaultRoot)
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if c.loadedPath != pagePath || c.loadedRoot != vaultRoot {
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
        if !c.isSyncingFromCanvas {
            let shouldSync: Bool
            if !active {
                shouldSync = abs(canvas.contentOffset.y - scrollTop) > 0.5
            } else {
                shouldSync = !canvas.isDragging && !canvas.isDecelerating
                    && abs(scrollTop - c.lastAppliedScrollTop) > 0.5
                    && abs(scrollTop - c.lastCanvasScrollTop) > 2.0
                    && abs(canvas.contentOffset.y - scrollTop) > 0.5
            }
            if shouldSync {
                c.isSyncingFromWeb = true
                canvas.contentOffset = CGPoint(x:0,y:scrollTop)
                c.lastCanvasScrollTop = scrollTop
                c.isSyncingFromWeb = false
            }
        }
        c.lastAppliedScrollTop = scrollTop
        canvas.isUserInteractionEnabled = active && c.canWrite
        c.updateToolPicker(visible:active)
    }

    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor final class Coordinator: NSObject, PKCanvasViewDelegate, UIScrollViewDelegate {
        var parent: TeachingPencilOverlayView
        weak var canvas: PKCanvasView?
        private let toolPicker = PKToolPicker()
        var loadedPath = ""
        var loadedRoot: URL?
        var lastClearSignal = 0
        var isSyncingFromWeb = false
        var isSyncingFromCanvas = false
        var lastAppliedScrollTop: CGFloat = 0
        var lastCanvasScrollTop: CGFloat = 0
        private(set) var canWrite = false
        private var isLoading = false
        private var pickerShown = false
        private var saveWork: DispatchWorkItem?
        private var loadTask: Task<Void, Never>?
        private var loadGeneration = 0
        private var lifecycleObservers: [NSObjectProtocol] = []

        init(parent: TeachingPencilOverlayView) {
            self.parent = parent
            self.lastClearSignal = parent.clearSignal
            self.lastAppliedScrollTop = parent.scrollTop
            self.lastCanvasScrollTop = parent.scrollTop
            super.init()
            let nc = NotificationCenter.default
            for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
                lifecycleObservers.append(nc.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.flushSave(synchronous:true)
                    }
                })
            }
        }

        deinit {
            for observer in lifecycleObservers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        func teardown() {
            loadTask?.cancel()
            loadTask = nil
            updateToolPicker(visible:false)
            flushSave(synchronous:true)
            for observer in lifecycleObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            lifecycleObservers.removeAll()
        }

        func loadPage(_ path: String, root: URL?) {
            loadTask?.cancel()
            loadGeneration &+= 1
            let gen = loadGeneration
            loadedPath = path
            loadedRoot = root
            canWrite = false
            guard let canvas else { return }
            isLoading = true
            canvas.drawing = PKDrawing()
            isLoading = false
            canvas.isUserInteractionEnabled = false
            guard let root, !path.isEmpty else { return }
            loadTask = Task { @MainActor [weak self] in
                let result = await TeachingDrawingStore.loadAsync(page:path,root:root)
                guard let self, !Task.isCancelled, self.loadGeneration == gen, self.loadedPath == path, let canvas = self.canvas else { return }
                switch result {
                case .loaded(let drawing):
                    self.isLoading = true
                    canvas.drawing = drawing
                    self.isLoading = false
                    self.canWrite = true
                case .empty:
                    self.isLoading = true
                    canvas.drawing = PKDrawing()
                    self.isLoading = false
                    self.canWrite = true
                case .unavailable:
                    self.canWrite = false
                }
                canvas.isUserInteractionEnabled = self.parent.active && self.canWrite
            }
        }

        func clearDrawing() {
            guard let canvas, canWrite else { return }
            saveWork?.cancel()
            saveWork = nil
            isLoading = true
            canvas.drawing = PKDrawing()
            isLoading = false
            if let root = loadedRoot ?? parent.vaultRoot, !loadedPath.isEmpty {
                TeachingDrawingStore.save(PKDrawing(),page:loadedPath,root:root)
            }
        }

        func updateToolPicker(visible: Bool) {
            guard let canvas else { return }
            if visible {
                guard canvas.window != nil, !pickerShown else { return }
                pickerShown = true
                toolPicker.setVisible(true,forFirstResponder:canvas)
                toolPicker.addObserver(canvas)
                canvas.becomeFirstResponder()
            } else {
                guard pickerShown else { return }
                pickerShown = false
                toolPicker.setVisible(false,forFirstResponder:canvas)
                toolPicker.removeObserver(canvas)
                canvas.resignFirstResponder()
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isLoading, canWrite, let root = loadedRoot ?? parent.vaultRoot, !loadedPath.isEmpty else { return }
            let path = loadedPath
            let drawing = canvasView.drawing
            saveWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.saveWork = nil
                TeachingDrawingStore.save(drawing,page:path,root:root)
            }
            saveWork = work
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.5,execute:work)
        }

        func flushSave(synchronous: Bool = false) {
            guard let work = saveWork else { return }
            saveWork = nil
            work.cancel()
            guard canWrite, let canvas, let root = loadedRoot ?? parent.vaultRoot, !loadedPath.isEmpty else { return }
            TeachingDrawingStore.save(canvas.drawing,page:loadedPath,root:root,synchronous:synchronous)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard parent.active, !isSyncingFromWeb else { return }
            let y = max(0,scrollView.contentOffset.y)
            lastCanvasScrollTop = y
            isSyncingFromCanvas = true
            parent.onCanvasScroll(y)
            isSyncingFromCanvas = false
        }
    }
}
