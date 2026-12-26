import Foundation
import SwiftUI
#if os(macOS)
import AppKit
import CoreImage
import ImageIO
import QuartzCore
import UniformTypeIdentifiers
#endif

struct HomepageSticker: Codable, Identifiable, Equatable {
    enum Side: String, Codable { case left, right }
    var id: String
    var module: String
    var page: String? = nil
    var file: String
    var side: Side
    var relX: Double
    var relY: Double
    var size: Double
    var rotation: Double
    var multiply: Bool
}

@MainActor final class PageScrollTracker {
    private(set) var top: CGFloat = 0
    private(set) var contentHeight: CGFloat = 0
    private var listeners: [UUID: (CGFloat, CGFloat) -> Void] = [:]

    func update(top: CGFloat, contentHeight: CGFloat) {
        let clampedTop = max(0,top)
        let clampedHeight = max(0,contentHeight)
        guard abs(self.top - clampedTop) >= 0.25 || abs(self.contentHeight - clampedHeight) >= 0.5 else { return }
        self.top = clampedTop
        self.contentHeight = clampedHeight
        for listener in listeners.values {
            listener(clampedTop,clampedHeight)
        }
    }

    func reset() {
        top = 0
        contentHeight = 0
        for listener in listeners.values {
            listener(0,0)
        }
    }

    func addListener(_ handler: @escaping (CGFloat, CGFloat) -> Void) -> UUID {
        let id = UUID()
        listeners[id] = handler
        handler(top,contentHeight)
        return id
    }

    func removeListener(_ id: UUID) {
        listeners.removeValue(forKey:id)
    }
}

@MainActor final class StickerEditorState: ObservableObject {
    var stickers: [HomepageSticker] = [] { willSet { objectWillChange.send() } }
    private(set) var editing = false
    private(set) var activeID: String?

    func setEditing(_ value: Bool) {
        guard editing != value || (!value && activeID != nil) else { return }
        objectWillChange.send()
        editing = value
        if !value { activeID = nil }
    }

    func select(_ id: String?) {
        guard activeID != id else { return }
        objectWillChange.send()
        activeID = id
    }

    func enterEdit(selecting id: String? = nil) {
        guard !editing || activeID != id else { return }
        objectWillChange.send()
        editing = true
        activeID = id
    }

    func exitEdit() {
        guard editing || activeID != nil else { return }
        objectWillChange.send()
        editing = false
        activeID = nil
    }
}

enum StickerStore {
    static let configName = ".acdian-stickers.json"
    static let folderPath = "Attachments/stickers"

    static func load(root: URL) -> [HomepageSticker] {
        let url = root.appendingPathComponent(configName)
        guard let data = try? Data(contentsOf:url),
              let list = try? JSONDecoder().decode([HomepageSticker].self,from:data) else { return [] }
        return list
    }

    private static let saveQueue = DispatchQueue(label:"com.acdian.stickers.save",qos:.utility)

    static func save(_ stickers: [HomepageSticker], root: URL) {
        let url = root.appendingPathComponent(configName)
        let snapshot = stickers
        saveQueue.async {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
            if let data = try? encoder.encode(snapshot) {
                try? FileCoordination.write(data,to:url)
            }
        }
    }

    static let imageExtensions: Set<String> = ["png","webp","jpg","jpeg","gif","svg","heic","tiff","tif"]

    static func libraryFiles(root: URL) -> [String] {
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at:dir,
            includingPropertiesForKeys:[.contentModificationDateKey,.isRegularFileKey],
            options:[.skipsHiddenFiles]
        ) else { return [] }
        let items = urls.compactMap { url -> (String, Date)? in
            guard imageExtensions.contains(url.pathExtension.lowercased()) else { return nil }
            let vals = try? url.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey])
            guard vals?.isRegularFile != false else { return nil }
            return ("\(folderPath)/\(url.lastPathComponent)",vals?.contentModificationDate ?? .distantPast)
        }
        return items.sorted { $0.1 > $1.1 }.map(\.0)
    }

    static func importImage(from source: URL, root: URL) -> String? {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased()
        let rawBase = source.deletingPathExtension().lastPathComponent
        let cleanBase = rawBase.replacingOccurrences(of:"/",with:"-").trimmingCharacters(in:.whitespacesAndNewlines)
        let stem = cleanBase.isEmpty ? UUID().uuidString.lowercased() : cleanBase
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            var candidate = "\(stem).\(ext)"
            var dest = dir.appendingPathComponent(candidate)
            if FileManager.default.fileExists(atPath:dest.path) {
                candidate = "\(stem)-\(UUID().uuidString.prefix(6).lowercased()).\(ext)"
                dest = dir.appendingPathComponent(candidate)
            }
            try FileManager.default.copyItem(at:source,to:dest)
            return "\(folderPath)/\(candidate)"
        } catch {
            return nil
        }
    }

    static func importImages(from sources: [URL], root: URL) -> [String] {
        sources.compactMap { url in
            guard imageExtensions.contains(url.pathExtension.lowercased()) else { return nil }
            return importImage(from:url,root:root)
        }
    }

    static func deleteFromLibrary(relativePath: String, root: URL) {
        let url = root.appendingPathComponent(relativePath)
        if (try? FileManager.default.trashItem(at:url,resultingItemURL:nil)) == nil {
            try? FileManager.default.removeItem(at:url)
        }
    }
}

#if os(macOS)
enum StickerImages {
    private static let cache: NSCache<NSString,NSImage> = {
        let c = NSCache<NSString,NSImage>()
        c.countLimit = 32
        c.totalCostLimit = 32 * 1024 * 1024
        return c
    }()

    static func cached(for relativePath: String, root: URL) -> NSImage? {
        cache.object(forKey:root.appendingPathComponent(relativePath).path as NSString)
    }

    static func loadAsync(for relativePath: String, root: URL) async -> NSImage? {
        let url = root.appendingPathComponent(relativePath)
        let key = url.path as NSString
        if let hit = cache.object(forKey:key) { return hit }
        return await Task.detached(priority:.userInitiated) {
            let image = decodeDownsampled(url:url,maxPixels:768)
            if let image {
                let cost = Int(image.size.width * image.size.height * 4)
                cache.setObject(image,forKey:key,cost:max(1,cost))
            }
            return image
        }.value
    }

    private static func decodeDownsampled(url: URL, maxPixels: Int) -> NSImage? {
        if url.pathExtension.lowercased() == "svg" { return NSImage(contentsOf:url) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil) else { return NSImage(contentsOf:url) }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { return NSImage(contentsOf:url) }
        return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
    }

    private static let invertedCache: NSCache<NSString,CGImage> = {
        let c = NSCache<NSString,CGImage>()
        c.countLimit = 32
        c.totalCostLimit = 32 * 1024 * 1024
        return c
    }()

    private static let cgCache: NSCache<NSString,CGImage> = {
        let c = NSCache<NSString,CGImage>()
        c.countLimit = 32
        c.totalCostLimit = 32 * 1024 * 1024
        return c
    }()

    private static func versionedKey(for url: URL) -> NSString {
        let mtime = (try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate?.timeIntervalSinceReferenceDate) ?? 0
        return "\(url.path)|\(mtime)" as NSString
    }

    static func cachedCGImage(for relativePath: String, root: URL, inverted: Bool) -> CGImage? {
        let key = versionedKey(for:root.appendingPathComponent(relativePath))
        return inverted ? invertedCache.object(forKey:key) : cgCache.object(forKey:key)
    }

    static func loadCGImageAsync(for relativePath: String, root: URL, inverted: Bool) async -> CGImage? {
        let url = root.appendingPathComponent(relativePath)
        return await Task.detached(priority:.userInitiated) {
            let key = versionedKey(for:url)
            if inverted, let hit = invertedCache.object(forKey:key) { return hit }
            if !inverted, let hit = cgCache.object(forKey:key) { return hit }
            let image: NSImage?
            if let hit = cache.object(forKey:url.path as NSString) {
                image = hit
            } else {
                let decoded = decodeDownsampled(url:url,maxPixels:768)
                if let decoded {
                    let cost = Int(decoded.size.width * decoded.size.height * 4)
                    cache.setObject(decoded,forKey:url.path as NSString,cost:max(1,cost))
                }
                image = decoded
            }
            guard let image, let base = renderCGImage(from:image) else { return nil }
            let baseCost = max(1,base.bytesPerRow * base.height)
            cgCache.setObject(base,forKey:key,cost:baseCost)
            guard inverted else { return base }
            let inv = invertRGB(base)
            let invCost = max(1,inv.bytesPerRow * inv.height)
            invertedCache.setObject(inv,forKey:key,cost:invCost)
            return inv
        }.value
    }

    private static func renderCGImage(from image: NSImage) -> CGImage? {
        var rect = CGRect(origin:.zero,size:image.size)
        if let direct = image.cgImage(forProposedRect:&rect,context:nil,hints:nil) {
            return direct
        }
        let maxDim: CGFloat = 1024
        let rawW = max(1,image.size.width * 2), rawH = max(1,image.size.height * 2)
        let factor = max(rawW,rawH) > maxDim ? (maxDim / max(rawW,rawH)) : 1
        let w = max(1,Int(ceil(rawW * factor))), h = max(1,Int(ceil(rawH * factor)))
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:false)
        image.draw(in:CGRect(x:0,y:0,width:w,height:h))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private static let ciContext = CIContext(options:nil)

    private static func invertRGB(_ cg: CGImage) -> CGImage {
        let input = CIImage(cgImage:cg)
        guard let filter = CIFilter(name:"CIColorInvert") else { return cg }
        filter.setValue(input,forKey:kCIInputImageKey)
        guard let out = filter.outputImage, let result = ciContext.createCGImage(out,from:input.extent) else { return cg }
        return result
    }
}

struct HomepageStickerCanvas: View {
    @EnvironmentObject var model: AppModel
    let moduleFolder: String
    var pagePath: String? = nil
    var scrollTracker: PageScrollTracker? = nil
    var contentLeft: CGFloat? = nil
    let contentWidth: CGFloat
    var leftReserve: CGFloat = 0
    var rightReserve: CGFloat = 0
    let viewportHeight: CGFloat

    var body: some View {
        StickerCanvasStage(
            state:model.stickerState,
            moduleFolder:moduleFolder,
            pagePath:pagePath,
            scrollTracker:scrollTracker,
            root:model.index?.root,
            accent:model.accentColor,
            contentLeft:contentLeft,
            contentWidth:contentWidth,
            leftReserve:leftReserve,
            rightReserve:rightReserve,
            viewportHeight:viewportHeight,
            localized:{ model.localized($0) },
            onUpdate:{ model.updateSticker($0) },
            onDelete:{ model.deleteSticker($0) }
        )
    }
}

private struct StickerCanvasStage: View {
    @ObservedObject var state: StickerEditorState
    let moduleFolder: String
    let pagePath: String?
    let scrollTracker: PageScrollTracker?
    let root: URL?
    let accent: Color
    let contentLeft: CGFloat?
    let contentWidth: CGFloat
    let leftReserve: CGFloat
    let rightReserve: CGFloat
    let viewportHeight: CGFloat
    let localized: (String) -> String
    let onUpdate: (HomepageSticker) -> Void
    let onDelete: (String) -> Void

    var body: some View {
        let items: [HomepageSticker] = {
            if let pagePath {
                return state.stickers.filter { $0.page == pagePath }
            }
            return state.stickers.filter { $0.module == moduleFolder && $0.page == nil }
        }()
        let editing = state.editing
        if !items.isEmpty || editing {
            GeometryReader { geo in
                let vw = geo.size.width
                let vh = geo.size.height
                let leftArea = contentLeft ?? max(0,(vw - contentWidth) / 2)
                let rightMarginW = max(0,vw - leftArea - contentWidth - rightReserve)
                let leftMarginW = max(0,leftArea - leftReserve)
                let showRight = rightMarginW >= 72
                let showLeft = leftMarginW >= 64
                ZStack {
                    if editing && (showLeft || showRight) {
                        HStack(spacing:0) {
                            if showLeft {
                                marginGuide(width:leftMarginW - 14)
                                    .padding(.leading,10)
                            }
                            Spacer(minLength:contentWidth + leftReserve)
                            if showRight {
                                marginGuide(width:rightMarginW - 14)
                                    .padding(.trailing,10 + rightReserve)
                            }
                        }
                        .padding(.vertical,14)
                        .allowsHitTesting(false)
                    }
                    if editing {
                        StickerEditKeyCatcher {
                            state.exitEdit()
                        }
                        .frame(width:0,height:0)
                        .allowsHitTesting(false)
                    }
                    if (showRight || showLeft), let root {
                        StickerInteractiveCanvas(
                            items:items.filter { ($0.side == .right && showRight) || ($0.side == .left && showLeft) },
                            contextKey:"\(moduleFolder)|\(pagePath ?? "")",
                            root:root,
                            accent:NSColor(accent),
                            canvasSize:geo.size,
                            viewportHeight:max(1,viewportHeight),
                            leftMarginWidth:leftMarginW,
                            rightMarginWidth:rightMarginW,
                            rightReserve:rightReserve,
                            isPageMode:pagePath != nil,
                            scrollTracker:scrollTracker,
                            editing:editing,
                            activeID:editing ? state.activeID : nil,
                            localized:localized,
                            onSelect:{ state.select($0) },
                            onStartEdit:{ state.enterEdit(selecting:$0) },
                            onUpdate:onUpdate,
                            onDelete:onDelete
                        )
                    }
                }
                .frame(width:vw,height:vh)
            }
        }
    }

    private func marginGuide(width: CGFloat) -> some View {
        Rectangle()
            .strokeBorder(accent.opacity(0.32),style:StrokeStyle(lineWidth:1,dash:[4,4]))
            .background(accent.opacity(0.025))
            .frame(width:max(0,width))
            .frame(maxHeight:.infinity)
    }
}

private struct StickerEditKeyCatcher: NSViewRepresentable {
    let onExit: () -> Void
    func makeNSView(context: Context) -> KeyView {
        let view = KeyView()
        view.onExit = onExit
        return view
    }
    func updateNSView(_ nsView: KeyView, context: Context) {
        nsView.onExit = onExit
        if nsView.window != nil { nsView.ensureInstalled() }
    }
    static func dismantleNSView(_ nsView: KeyView, coordinator: ()) {
        nsView.remove()
    }
    final class KeyView: NSView {
        var onExit: (() -> Void)?
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { ensureInstalled() } else { remove() }
        }
        func ensureInstalled() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self, self.window?.isKeyWindow == true else { return event }
                if self.window?.firstResponder is NSTextView { return event }
                if event.keyCode == 36 || event.keyCode == 76 || event.keyCode == 53 {
                    self.onExit?()
                    return nil
                }
                return event
            }
        }
        func remove() {
            if let m = monitor { NSEvent.removeMonitor(m) }
            monitor = nil
        }
        deinit { remove() }
    }
}

private struct StickerInteractiveCanvas: NSViewRepresentable {
    let items: [HomepageSticker]
    let contextKey: String
    let root: URL
    let accent: NSColor
    let canvasSize: CGSize
    let viewportHeight: CGFloat
    let leftMarginWidth: CGFloat
    let rightMarginWidth: CGFloat
    let rightReserve: CGFloat
    let isPageMode: Bool
    let scrollTracker: PageScrollTracker?
    let editing: Bool
    let activeID: String?
    let localized: (String) -> String
    let onSelect: (String?) -> Void
    let onStartEdit: (String) -> Void
    let onUpdate: (HomepageSticker) -> Void
    let onDelete: (String) -> Void

    func makeNSView(context: Context) -> StageView {
        let view = StageView()
        apply(to:view)
        return view
    }

    func updateNSView(_ nsView: StageView, context: Context) {
        apply(to:nsView)
    }

    static func dismantleNSView(_ nsView: StageView, coordinator: ()) {
        nsView.detachScrollTracker()
    }

    private func apply(to view: StageView) {
        view.configure(
            items:items,
            contextKey:contextKey,
            root:root,
            accent:accent,
            canvasSize:canvasSize,
            viewportHeight:viewportHeight,
            leftMarginWidth:leftMarginWidth,
            rightMarginWidth:rightMarginWidth,
            rightReserve:rightReserve,
            isPageMode:isPageMode,
            scrollTracker:scrollTracker,
            editing:editing,
            activeID:activeID,
            localized:localized,
            onSelect:onSelect,
            onStartEdit:onStartEdit,
            onUpdate:onUpdate,
            onDelete:onDelete
        )
    }

    final class StageView: NSView {
        private static let minRatio: Double = 0.06
        private static let maxRatio: Double = 1.80
        private static let maxMarginScale: CGFloat = 1.65

        private enum HandleKind: CaseIterable { case delete, multiply, rotate, scale }
        private enum Interaction {
            case move(id: String, startMouse: CGPoint, startCenter: CGPoint, baseSize: CGFloat, currentPoint: CGPoint, moved: Bool)
            case rotate(id: String, center: CGPoint, startAngle: Double, baseDegrees: Double, currentDegrees: Double)
            case scale(id: String, center: CGPoint, baseSize: CGFloat, rotation: Double, currentRatio: Double)
        }

        private final class Node {
            let root = CALayer()
            let imageHolder = CALayer()
            let imageLayer = CALayer()
            let borderLayer = CAShapeLayer()
            var handles: [HandleKind: CALayer] = [:]
            var sticker: HomepageSticker
            var baseSize: CGFloat = 100
            var basePos: CGPoint = .zero
            var renderedFile: String = ""
            var renderedMultiply: Bool = false
            var renderedDark: Bool = false
            var loadingTask: Task<Void, Never>?

            init(sticker: HomepageSticker) {
                self.sticker = sticker
                root.anchorPoint = CGPoint(x:0.5,y:0.5)
                imageHolder.anchorPoint = CGPoint(x:0.5,y:0.5)
                imageLayer.contentsGravity = .resizeAspect
                imageHolder.addSublayer(imageLayer)
                root.addSublayer(imageHolder)
                borderLayer.fillColor = nil
                borderLayer.lineWidth = 1
                borderLayer.lineDashPattern = [4,3]
                root.addSublayer(borderLayer)
                for kind in HandleKind.allCases {
                    let h = CALayer()
                    h.bounds = CGRect(x:0,y:0,width:20,height:20)
                    h.cornerRadius = 0
                    h.borderWidth = 1.2
                    h.shadowColor = NSColor.black.cgColor
                    h.shadowOpacity = 0.24
                    h.shadowRadius = 0
                    h.shadowOffset = CGSize(width:1.5,height:1.5)
                    h.isHidden = true
                    let glyph = CALayer()
                    glyph.frame = CGRect(x:4.5,y:4.5,width:11,height:11)
                    glyph.contentsGravity = .resizeAspect
                    h.addSublayer(glyph)
                    root.addSublayer(h)
                    handles[kind] = h
                }
            }
        }

        private var items: [HomepageSticker] = []
        private var nodes: [String: Node] = [:]
        private var rootURL: URL?
        private var accentColor: NSColor = .systemPink
        private var canvasSize: CGSize = .zero
        private var viewportHeight: CGFloat = 1
        private var leftMarginWidth: CGFloat = 0
        private var rightMarginWidth: CGFloat = 0
        private var rightReserve: CGFloat = 0
        private var isPageMode = false
        private weak var scrollTracker: PageScrollTracker?
        private var scrollListenerID: UUID?
        private var scrollOffset: CGFloat = 0
        private var contentHeight: CGFloat = 0
        private var editing = false
        private var activeID: String?
        private var hoveredID: String?
        private var localized: (String) -> String = { $0 }
        private var onSelect: (String?) -> Void = { _ in }
        private var onStartEdit: (String) -> Void = { _ in }
        private var onUpdate: (HomepageSticker) -> Void = { _ in }
        private var onDelete: (String) -> Void = { _ in }
        private var interaction: Interaction?
        private var trackingArea: NSTrackingArea?
        private var menuTargetID: String?
        private var lastSyncKey: String = ""
        private var contextKey: String = ""
        private var initializedContextKey: String?
        private var knownStickerIDs: Set<String> = []
        private var droppingID: String?
        private var resignObserver: NSObjectProtocol?

        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override init(frame frameRect: NSRect) {
            super.init(frame:frameRect)
            wantsLayer = true
            layer?.masksToBounds = false
        }

        required init?(coder: NSCoder) { nil }

        deinit {
            if let obs = resignObserver {
                NotificationCenter.default.removeObserver(obs)
            }
            for node in nodes.values { node.loadingTask?.cancel() }
            if let id = scrollListenerID, let tracker = scrollTracker {
                Task { @MainActor in tracker.removeListener(id) }
            }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow:newWindow)
            if let obs = resignObserver {
                NotificationCenter.default.removeObserver(obs)
                resignObserver = nil
            }
            if newWindow == nil {
                cancelActiveDragLift()
            } else if let win = newWindow {
                resignObserver = NotificationCenter.default.addObserver(forName:NSWindow.didResignKeyNotification,object:win,queue:.main) { [weak self] _ in
                    self?.cancelActiveDragLift()
                }
            }
        }

        private func cancelActiveDragLift() {
            guard let active = interaction else { return }
            interaction = nil
            droppingID = nil
            if case .move(let id, _, _, _, _, _) = active, let node = nodes[id] {
                setDragLift(false,on:node,animated:false)
            }
            syncLayers()
        }

        func detachScrollTracker() {
            if let id = scrollListenerID {
                scrollTracker?.removeListener(id)
                scrollListenerID = nil
            }
            scrollTracker = nil
        }

        private func bindScrollTracker(_ tracker: PageScrollTracker?) {
            if scrollTracker === tracker { return }
            detachScrollTracker()
            scrollTracker = tracker
            guard let tracker else {
                scrollOffset = 0
                contentHeight = 0
                return
            }
            scrollOffset = tracker.top
            contentHeight = tracker.contentHeight
            scrollListenerID = tracker.addListener { [weak self] top, height in
                self?.updatePageScroll(top:top,contentHeight:height)
            }
        }

        private func updatePageScroll(top: CGFloat, contentHeight: CGFloat) {
            guard isPageMode else { return }
            let changed = abs(self.scrollOffset - top) >= 0.25 || abs(self.contentHeight - contentHeight) >= 0.5
            guard changed else { return }
            self.scrollOffset = top
            self.contentHeight = contentHeight
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for node in nodes.values {
                if case .move(let id, _, _, _, _, _) = interaction, id == node.sticker.id { continue }
                let pos = resolvedPosition(for:node.sticker,size:node.baseSize)
                node.basePos = pos
                node.root.position = pos
            }
            CATransaction.commit()
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea { removeTrackingArea(trackingArea) }
            let area = NSTrackingArea(rect:bounds,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
            addTrackingArea(area)
            trackingArea = area
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            syncLayers()
        }

        private var isDark: Bool {
            effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        }

        private var backingScale: CGFloat {
            window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        }

        func configure(
            items: [HomepageSticker],
            contextKey: String,
            root: URL,
            accent: NSColor,
            canvasSize: CGSize,
            viewportHeight: CGFloat,
            leftMarginWidth: CGFloat,
            rightMarginWidth: CGFloat,
            rightReserve: CGFloat,
            isPageMode: Bool,
            scrollTracker: PageScrollTracker?,
            editing: Bool,
            activeID: String?,
            localized: @escaping (String) -> String,
            onSelect: @escaping (String?) -> Void,
            onStartEdit: @escaping (String) -> Void,
            onUpdate: @escaping (HomepageSticker) -> Void,
            onDelete: @escaping (String) -> Void
        ) {
            let contextChanged = initializedContextKey != contextKey
            self.items = items
            self.contextKey = contextKey
            self.rootURL = root
            self.accentColor = accent
            self.canvasSize = canvasSize
            self.viewportHeight = viewportHeight
            self.leftMarginWidth = leftMarginWidth
            self.rightMarginWidth = rightMarginWidth
            self.rightReserve = rightReserve
            self.isPageMode = isPageMode
            self.layer?.masksToBounds = isPageMode
            bindScrollTracker(isPageMode ? scrollTracker : nil)
            self.editing = editing
            self.activeID = activeID
            self.localized = localized
            self.onSelect = onSelect
            self.onStartEdit = onStartEdit
            self.onUpdate = onUpdate
            self.onDelete = onDelete
            if contextChanged {
                initializedContextKey = contextKey
                let freshFirstPlacement = editing && items.count == 1 && items[0].id == activeID
                knownStickerIDs = freshFirstPlacement ? [] : Set(items.map(\.id))
            }
            if !editing {
                if case .move(let id, _, _, _, _, _) = interaction, let node = nodes[id] {
                    setDragLift(false,on:node,animated:false)
                }
                hoveredID = nil
                interaction = nil
            } else if let active = interaction {
                let interactingID: String
                switch active {
                case .move(let id, _, _, _, _, _), .rotate(let id, _, _, _, _), .scale(let id, _, _, _, _):
                    interactingID = id
                }
                if !items.contains(where: { $0.id == interactingID }) {
                    if case .move(let id, _, _, _, _, _) = active, let node = nodes[id] {
                        setDragLift(false,on:node,animated:false)
                    }
                    interaction = nil
                }
            }
            let key = currentSyncKey()
            if key != lastSyncKey {
                lastSyncKey = key
                syncLayers()
            }
        }

        private func currentSyncKey() -> String {
            "\(contextKey)|\(items.count)|\(isPageMode)|\(editing)|\(activeID ?? "")|\(Int(canvasSize.width))x\(Int(canvasSize.height))|\(Int(viewportHeight))|\(Int(leftMarginWidth))|\(Int(rightMarginWidth))|\(Int(rightReserve))|\(isDark)|\(items.map { "\($0.id):\($0.file):\($0.side.rawValue):\($0.relX):\($0.relY):\($0.size):\($0.rotation):\($0.multiply)" }.joined(separator:","))"
        }

        private func storedRatio(for sticker: HomepageSticker) -> Double {
            let raw = sticker.size > 2.0 ? sticker.size / 240.0 : sticker.size
            return min(Self.maxRatio,max(Self.minRatio,raw))
        }

        private func resolvedSize(for sticker: HomepageSticker, ratio: Double) -> CGFloat {
            let sideWidth = sticker.side == .left ? leftMarginWidth : rightMarginWidth
            let baseMargin = max(64,sideWidth)
            let cap = max(44,baseMargin * Self.maxMarginScale)
            return min(cap,max(20,baseMargin * CGFloat(ratio)))
        }

        private func horizontalBounds(side: HomepageSticker.Side, size: CGFloat) -> (minX: CGFloat, maxX: CGFloat) {
            let half = size / 2
            let pad: CGFloat = 14
            if side == .left {
                let maxX = leftMarginWidth - half - 10
                let minX = min(maxX,half + pad)
                return (minX,maxX)
            } else {
                let rightEdge = canvasSize.width - rightReserve
                let minX = rightEdge - rightMarginWidth + half + 10
                let maxX = max(minX,rightEdge - half - pad)
                return (minX,maxX)
            }
        }

        private func resolvedPosition(for sticker: HomepageSticker, size: CGFloat) -> CGPoint {
            let half = size / 2
            let minY = half + 16
            let bounds = horizontalBounds(side:sticker.side,size:size)
            let x = bounds.minX + CGFloat(min(1,max(0,sticker.relX))) * (bounds.maxX - bounds.minX)
            if isPageMode {
                let docMax = max(canvasSize.height,contentHeight) - half - 16
                let docY = max(minY,min(max(minY,docMax),CGFloat(max(0,sticker.relY)) * viewportHeight))
                return CGPoint(x:x,y:docY - scrollOffset)
            }
            let maxY = max(minY,canvasSize.height - half - 16)
            let y = min(maxY,max(minY,CGFloat(max(0,sticker.relY)) * viewportHeight))
            return CGPoint(x:x,y:y)
        }

        private func clampedPoint(_ raw: CGPoint, side: HomepageSticker.Side, size: CGFloat) -> (point: CGPoint, relX: Double, relY: Double) {
            let half = size / 2
            let minY = half + 16
            let bounds = horizontalBounds(side:side,size:size)
            let cx = min(bounds.maxX,max(bounds.minX,raw.x))
            let relX = bounds.maxX > bounds.minX ? Double((cx - bounds.minX) / (bounds.maxX - bounds.minX)) : 0.5
            if isPageMode {
                let docMax = max(canvasSize.height,contentHeight) - half - 16
                let cyScreen = min(canvasSize.height - half - 8,max(half + 8,raw.y))
                let docY = max(minY,min(max(minY,docMax),cyScreen + scrollOffset))
                let relY = Double(docY / viewportHeight)
                return (CGPoint(x:cx,y:docY - scrollOffset),relX,relY)
            }
            let maxY = max(minY,canvasSize.height - half - 16)
            let cy = min(maxY,max(minY,raw.y))
            let relY = Double(cy / viewportHeight)
            return (CGPoint(x:cx,y:cy),relX,relY)
        }

        private func clampedPosition(_ raw: CGPoint, ratio: Double) -> (point: CGPoint, side: HomepageSticker.Side, relX: Double, relY: Double) {
            let side: HomepageSticker.Side
            if raw.x < canvasSize.width / 2 && leftMarginWidth >= 64 {
                side = .left
            } else if rightMarginWidth >= 72 {
                side = .right
            } else {
                side = .left
            }
            let sideWidth = side == .left ? leftMarginWidth : rightMarginWidth
            let baseMargin = max(64,sideWidth)
            let cap = max(44,baseMargin * Self.maxMarginScale)
            let size = min(cap,max(20,baseMargin * CGFloat(ratio)))
            let result = clampedPoint(raw,side:side,size:size)
            return (result.point,side,result.relX,result.relY)
        }

        private func playStampSlam(on layer: CALayer) {
            let anim = CAKeyframeAnimation(keyPath:"transform.scale")
            anim.values = [1.28,0.94,1.02,1.0]
            anim.keyTimes = [0,0.55,0.80,1.0]
            anim.duration = 0.30
            anim.timingFunctions = [
                CAMediaTimingFunction(controlPoints:0.22,1.0,0.36,1.0),
                CAMediaTimingFunction(name:.easeOut),
                CAMediaTimingFunction(name:.easeInEaseOut)
            ]
            layer.add(anim,forKey:"acStampSlam")
        }

        private func setDragLift(_ lifted: Bool, on node: Node, animated: Bool) {
            CATransaction.begin()
            CATransaction.setDisableActions(!animated)
            CATransaction.setAnimationDuration(lifted ? 0.18 : 0.20)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name:.easeOut))
            if lifted {
                node.imageHolder.transform = CATransform3DMakeScale(1.045,1.045,1)
                node.imageHolder.shadowColor = NSColor.black.cgColor
                node.imageHolder.shadowOpacity = 0.28
                node.imageHolder.shadowRadius = 10
                node.imageHolder.shadowOffset = CGSize(width:2,height:6)
            } else {
                node.imageHolder.transform = CATransform3DIdentity
                if node.sticker.multiply {
                    node.imageHolder.shadowOpacity = 0
                } else {
                    node.imageHolder.shadowColor = NSColor.black.cgColor
                    node.imageHolder.shadowOpacity = isDark ? 0.32 : 0.09
                    node.imageHolder.shadowRadius = 4
                    node.imageHolder.shadowOffset = CGSize(width:0,height:1.5)
                }
            }
            CATransaction.commit()
        }

        private func syncLayers() {
            guard let hostLayer = layer else { return }
            let dark = isDark
            let scale = backingScale
            let validIDs = Set(items.map(\.id))
            for (id, node) in nodes where !validIDs.contains(id) {
                node.loadingTask?.cancel()
                node.root.removeFromSuperlayer()
                nodes.removeValue(forKey:id)
            }
            var newlyCreatedNodes: [Node] = []
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for sticker in items {
                let node: Node
                if let existing = nodes[sticker.id] {
                    node = existing
                    node.sticker = sticker
                } else {
                    node = Node(sticker:sticker)
                    nodes[sticker.id] = node
                    hostLayer.addSublayer(node.root)
                    if editing && sticker.id == activeID && !knownStickerIDs.contains(sticker.id) {
                        newlyCreatedNodes.append(node)
                    }
                }
                let ratio = storedRatio(for:sticker)
                let size = resolvedSize(for:sticker,ratio:ratio)
                let pos = resolvedPosition(for:sticker,size:size)
                node.baseSize = size
                node.basePos = pos

                let isInteractingThis: Bool
                let isMovingThis: Bool
                switch interaction {
                case .move(let id, _, _, _, _, _):
                    isInteractingThis = (id == sticker.id)
                    isMovingThis = (id == sticker.id)
                case .rotate(let id, _, _, _, _), .scale(let id, _, _, _, _):
                    isInteractingThis = (id == sticker.id)
                    isMovingThis = false
                case nil:
                    isInteractingThis = false
                    isMovingThis = false
                }

                let isActive = editing && activeID == sticker.id
                let isHovered = editing && !isActive && hoveredID == sticker.id
                node.root.zPosition = isActive ? 10 : 0

                if !isInteractingThis {
                    let frameSize = size + 14
                    node.root.bounds = CGRect(x:0,y:0,width:frameSize,height:frameSize)
                    node.root.position = pos
                    node.root.transform = CATransform3DMakeRotation(CGFloat(sticker.rotation * .pi / 180),0,0,1)
                    node.imageHolder.bounds = CGRect(x:0,y:0,width:size,height:size)
                    node.imageHolder.position = CGPoint(x:frameSize / 2,y:frameSize / 2)
                    node.imageLayer.frame = node.imageHolder.bounds
                }

                let skipShadowReset = isMovingThis || droppingID == sticker.id
                updateImageAppearance(node:node,dark:dark,scale:scale,preserveShadow:skipShadowReset)
                updateChrome(node:node,isActive:isActive,isHovered:isHovered,interacting:isInteractingThis,dark:dark,scale:scale)
            }
            CATransaction.commit()
            knownStickerIDs.formUnion(validIDs)
            for node in newlyCreatedNodes {
                playStampSlam(on:node.imageHolder)
            }
        }

        private func updateImageAppearance(node: Node, dark: Bool, scale: CGFloat, preserveShadow: Bool = false) {
            guard let rootURL else { return }
            let sticker = node.sticker
            let needsReload = node.renderedFile != sticker.file || node.renderedMultiply != sticker.multiply || node.renderedDark != dark || node.imageLayer.contents == nil
            if needsReload {
                node.renderedFile = sticker.file
                node.renderedMultiply = sticker.multiply
                node.renderedDark = dark
                let invert = sticker.multiply && dark
                if let cached = StickerImages.cachedCGImage(for:sticker.file,root:rootURL,inverted:invert) {
                    node.loadingTask?.cancel()
                    node.imageLayer.contents = cached
                } else {
                    node.loadingTask?.cancel()
                    let file = sticker.file
                    node.loadingTask = Task { @MainActor [weak self, weak node] in
                        let cg = await StickerImages.loadCGImageAsync(for:file,root:rootURL,inverted:invert)
                        guard let self, let node, !Task.isCancelled, node.sticker.file == file, (node.sticker.multiply && self.isDark) == invert else { return }
                        if let cg {
                            CATransaction.begin()
                            CATransaction.setDisableActions(true)
                            node.imageLayer.contents = cg
                            CATransaction.commit()
                            self.needsDisplay = true
                        }
                    }
                }
            }
            if sticker.multiply && dark {
                node.imageHolder.opacity = 0.78
                node.imageHolder.compositingFilter = "screenBlendMode"
                if !preserveShadow { node.imageHolder.shadowOpacity = 0 }
                node.imageHolder.shouldRasterize = false
            } else if sticker.multiply {
                node.imageHolder.opacity = 1
                node.imageHolder.compositingFilter = "multiplyBlendMode"
                if !preserveShadow { node.imageHolder.shadowOpacity = 0 }
                node.imageHolder.shouldRasterize = false
            } else {
                node.imageHolder.opacity = dark ? 0.92 : 1
                node.imageHolder.compositingFilter = nil
                if !preserveShadow {
                    node.imageHolder.shadowColor = NSColor.black.cgColor
                    node.imageHolder.shadowOpacity = dark ? 0.32 : 0.09
                    node.imageHolder.shadowRadius = 4
                    node.imageHolder.shadowOffset = CGSize(width:0,height:1.5)
                }
                node.imageHolder.shouldRasterize = true
                node.imageHolder.rasterizationScale = scale
            }
        }

        private func updateChrome(node: Node, isActive: Bool, isHovered: Bool, interacting: Bool, dark: Bool, scale: CGFloat) {
            let w = node.root.bounds.width
            let h = node.root.bounds.height
            if isActive {
                node.borderLayer.isHidden = false
                node.borderLayer.strokeColor = accentColor.withAlphaComponent(0.75).cgColor
                node.borderLayer.path = CGPath(rect:CGRect(x:0,y:0,width:w,height:h),transform:nil)
            } else if isHovered {
                node.borderLayer.isHidden = false
                node.borderLayer.strokeColor = accentColor.withAlphaComponent(0.38).cgColor
                node.borderLayer.path = CGPath(rect:CGRect(x:2,y:2,width:w - 4,height:h - 4),transform:nil)
            } else {
                node.borderLayer.isHidden = true
            }

            let canvasBg = (dark ? NSColor(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2,alpha:1) : NSColor(red:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2,alpha:1)).cgColor
            let borderBg = (dark ? NSColor(red:0.941,green:0.929,blue:0.910,alpha:0.22) : NSColor(red:0.082,green:0.078,blue:0.078,alpha:0.22)).cgColor
            let positions: [HandleKind: CGPoint] = [
                .delete: CGPoint(x:0,y:0),
                .multiply: CGPoint(x:0,y:h),
                .rotate: CGPoint(x:w,y:0),
                .scale: CGPoint(x:w,y:h)
            ]
            let showAll = isActive && !interacting
            for kind in HandleKind.allCases {
                guard let handle = node.handles[kind] else { continue }
                let show: Bool
                if showAll {
                    show = true
                } else if isActive {
                    switch (kind, interaction) {
                    case (.rotate, .rotate): show = true
                    case (.scale, .scale): show = true
                    default: show = false
                    }
                } else {
                    show = false
                }
                handle.isHidden = !show
                if show {
                    handle.position = positions[kind] ?? .zero
                    handle.backgroundColor = canvasBg
                    handle.borderColor = borderBg
                    handle.contentsScale = scale
                    let symbolName: String
                    let tint: NSColor
                    switch kind {
                    case .delete: symbolName = "xmark"; tint = accentColor
                    case .multiply: symbolName = node.sticker.multiply ? "seal.fill" : "seal"; tint = node.sticker.multiply ? accentColor : .secondaryLabelColor
                    case .rotate: symbolName = "arrow.clockwise"; tint = accentColor
                    case .scale: symbolName = "arrow.up.left.and.arrow.down.right"; tint = accentColor
                    }
                    if let glyph = handle.sublayers?.first {
                        glyph.contents = symbolCGImage(name:symbolName,tint:tint)
                        glyph.contentsScale = scale
                    }
                }
            }
        }

        private var symbolCache: [String: CGImage] = [:]

        private func symbolCGImage(name: String, tint: NSColor) -> CGImage? {
            let rgba = tint.usingColorSpace(.sRGB) ?? tint
            let key = "\(name)|\(Int(rgba.redComponent * 255))|\(Int(rgba.greenComponent * 255))|\(Int(rgba.blueComponent * 255))|\(Int(rgba.alphaComponent * 255))"
            if let hit = symbolCache[key] { return hit }
            let config = NSImage.SymbolConfiguration(pointSize:10,weight:.semibold).applying(NSImage.SymbolConfiguration(paletteColors:[tint]))
            guard let img = NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(config) else { return nil }
            var rect = CGRect(origin:.zero,size:img.size)
            guard let cg = img.cgImage(forProposedRect:&rect,context:nil,hints:nil) else { return nil }
            if symbolCache.count > 32 { symbolCache.removeAll() }
            symbolCache[key] = cg
            return cg
        }

        private func localPoint(in node: Node, from canvasPoint: CGPoint) -> CGPoint {
            let dx = canvasPoint.x - node.root.position.x
            let dy = canvasPoint.y - node.root.position.y
            let rad = -CGFloat(node.sticker.rotation * .pi / 180)
            let c = cos(rad), s = sin(rad)
            return CGPoint(x:dx * c - dy * s + node.root.bounds.width / 2,y:dx * s + dy * c + node.root.bounds.height / 2)
        }

        private func hitHandle(at point: CGPoint) -> (Node, HandleKind)? {
            guard editing, let activeID, let node = nodes[activeID] else { return nil }
            let local = localPoint(in:node,from:point)
            for kind in HandleKind.allCases {
                guard let handle = node.handles[kind], !handle.isHidden else { continue }
                if hypot(local.x - handle.position.x,local.y - handle.position.y) <= 14 {
                    return (node,kind)
                }
            }
            return nil
        }

        private func hitNode(at point: CGPoint) -> Node? {
            if editing, let activeID, let active = nodes[activeID] {
                let local = localPoint(in:active,from:point)
                if active.root.bounds.insetBy(dx:-4,dy:-4).contains(local) { return active }
            }
            for sticker in items.reversed() {
                guard let node = nodes[sticker.id] else { continue }
                let local = localPoint(in:node,from:point)
                if node.root.bounds.contains(local) { return node }
            }
            return nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            if NSApp.currentEvent?.type == .scrollWheel { return nil }
            let local = convert(point,from:superview)
            guard bounds.contains(local) else { return nil }
            let isRightClick = NSApp.currentEvent?.type == .rightMouseDown
            if !editing && isRightClick && !isPageMode { return nil }
            if hitHandle(at:local) != nil || hitNode(at:local) != nil { return self }
            if editing && activeID != nil, NSApp.currentEvent?.type == .leftMouseDown { return self }
            return nil
        }

        override func scrollWheel(with event: NSEvent) {
            nextResponder?.scrollWheel(with:event)
        }

        override func mouseMoved(with event: NSEvent) {
            guard editing, interaction == nil else { return }
            let pt = convert(event.locationInWindow,from:nil)
            let hit = hitNode(at:pt)?.sticker.id
            let nextHover = (hit == activeID) ? nil : hit
            if nextHover != hoveredID {
                hoveredID = nextHover
                syncLayers()
            }
        }

        override func mouseExited(with event: NSEvent) {
            if hoveredID != nil {
                hoveredID = nil
                syncLayers()
            }
        }

        override func mouseDown(with event: NSEvent) {
            let pt = convert(event.locationInWindow,from:nil)
            if let (node, kind) = hitHandle(at:pt) {
                switch kind {
                case .delete:
                    onDelete(node.sticker.id)
                case .multiply:
                    var next = node.sticker
                    next.multiply.toggle()
                    onUpdate(next)
                case .rotate:
                    let center = node.root.position
                    let angle = atan2(Double(pt.y - center.y),Double(pt.x - center.x)) * 180 / .pi
                    interaction = .rotate(id:node.sticker.id,center:center,startAngle:angle,baseDegrees:node.sticker.rotation,currentDegrees:node.sticker.rotation)
                    syncLayers()
                case .scale:
                    let ratio = storedRatio(for:node.sticker)
                    interaction = .scale(id:node.sticker.id,center:node.root.position,baseSize:node.baseSize,rotation:node.sticker.rotation,currentRatio:ratio)
                    syncLayers()
                }
                return
            }

            if let node = hitNode(at:pt) {
                if !editing {
                    if event.clickCount == 2 { onStartEdit(node.sticker.id) }
                    return
                }
                if activeID != node.sticker.id {
                    activeID = node.sticker.id
                    onSelect(node.sticker.id)
                }
                interaction = .move(id:node.sticker.id,startMouse:pt,startCenter:node.root.position,baseSize:node.baseSize,currentPoint:node.root.position,moved:false)
                syncLayers()
                setDragLift(true,on:node,animated:true)
                return
            }

            if editing && activeID != nil {
                onSelect(nil)
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let active = interaction else { return }
            let pt = convert(event.locationInWindow,from:nil)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            switch active {
            case .move(let id, let startMouse, let startCenter, let baseSize, _, _):
                guard let node = nodes[id] else { break }
                let raw = CGPoint(x:startCenter.x + (pt.x - startMouse.x),y:startCenter.y + (pt.y - startMouse.y))
                let clamped = clampedPosition(raw,ratio:storedRatio(for:node.sticker)).point
                node.root.position = clamped
                interaction = .move(id:id,startMouse:startMouse,startCenter:startCenter,baseSize:baseSize,currentPoint:clamped,moved:true)
            case .rotate(let id, let center, let startAngle, let baseDegrees, _):
                guard let node = nodes[id] else { break }
                let angle = atan2(Double(pt.y - center.y),Double(pt.x - center.x)) * 180 / .pi
                let nextDeg = baseDegrees + (angle - startAngle)
                node.root.transform = CATransform3DMakeRotation(CGFloat(nextDeg * .pi / 180),0,0,1)
                interaction = .rotate(id:id,center:center,startAngle:startAngle,baseDegrees:baseDegrees,currentDegrees:nextDeg)
            case .scale(let id, let center, let baseSize, let rotation, _):
                guard let node = nodes[id] else { break }
                let dist = hypot(Double(pt.x - center.x),Double(pt.y - center.y)) * 1.42
                let sideWidth = node.sticker.side == .left ? leftMarginWidth : rightMarginWidth
                let nextRatio = min(Self.maxRatio,max(Self.minRatio,dist / max(1,Double(max(64,sideWidth)))))
                let targetSize = resolvedSize(for:node.sticker,ratio:nextRatio)
                let s = baseSize > 0 ? targetSize / baseSize : 1
                let rot = CATransform3DMakeRotation(CGFloat(rotation * .pi / 180),0,0,1)
                node.root.position = clampedPoint(center,side:node.sticker.side,size:targetSize).point
                node.root.transform = CATransform3DConcat(CATransform3DMakeScale(s,s,1),rot)
                interaction = .scale(id:id,center:center,baseSize:baseSize,rotation:rotation,currentRatio:nextRatio)
            }
            CATransaction.commit()
        }

        override func mouseUp(with event: NSEvent) {
            guard let active = interaction else { return }
            interaction = nil
            var updated: HomepageSticker?
            var droppedNode: Node?
            switch active {
            case .move(let id, _, _, _, let currentPoint, let moved):
                if let node = nodes[id] {
                    droppedNode = node
                    droppingID = id
                    if moved {
                        let ratio = storedRatio(for:node.sticker)
                        let clamped = clampedPosition(currentPoint,ratio:ratio)
                        var next = node.sticker
                        next.side = clamped.side
                        next.relX = clamped.relX
                        next.relY = clamped.relY
                        next.size = ratio
                        updated = next
                    }
                }
            case .rotate(let id, _, _, _, let currentDegrees):
                if let node = nodes[id] {
                    var next = node.sticker
                    next.rotation = currentDegrees
                    updated = next
                }
            case .scale(let id, let center, _, _, let currentRatio):
                if let node = nodes[id] {
                    let targetSize = resolvedSize(for:node.sticker,ratio:currentRatio)
                    let clamped = clampedPoint(center,side:node.sticker.side,size:targetSize)
                    var next = node.sticker
                    next.size = currentRatio
                    next.relX = clamped.relX
                    next.relY = clamped.relY
                    updated = next
                }
            }
            if let next = updated {
                if let idx = items.firstIndex(where: { $0.id == next.id }) { items[idx] = next }
                nodes[next.id]?.sticker = next
                lastSyncKey = currentSyncKey()
                syncLayers()
                droppingID = nil
                if let droppedNode { setDragLift(false,on:droppedNode,animated:true) }
                onUpdate(next)
            } else {
                syncLayers()
                droppingID = nil
                if let droppedNode { setDragLift(false,on:droppedNode,animated:true) }
            }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard editing || isPageMode else { return nil }
            let pt = convert(event.locationInWindow,from:nil)
            guard let node = hitNode(at:pt) else { return nil }
            menuTargetID = node.sticker.id
            let menu = NSMenu()
            if !editing {
                let edit = NSMenuItem(title:localized("编辑贴纸"),action:#selector(editStickerMenu),keyEquivalent:"")
                edit.target = self
                menu.addItem(edit)
                menu.addItem(.separator())
            }
            let mul = NSMenuItem(title:localized(node.sticker.multiply ? "普通模式" : "印章模式"),action:#selector(toggleMultiplyMenu),keyEquivalent:"")
            mul.target = self
            menu.addItem(mul)
            let reset = NSMenuItem(title:localized("重置角度"),action:#selector(resetRotationMenu),keyEquivalent:"")
            reset.target = self
            menu.addItem(reset)
            menu.addItem(.separator())
            let del = NSMenuItem(title:localized("删除"),action:#selector(deleteStickerMenu),keyEquivalent:"")
            del.target = self
            menu.addItem(del)
            return menu
        }

        @objc private func editStickerMenu() {
            guard let id = menuTargetID else { return }
            onStartEdit(id)
        }

        @objc private func toggleMultiplyMenu() {
            guard let id = menuTargetID, let node = nodes[id] else { return }
            var next = node.sticker; next.multiply.toggle(); onUpdate(next)
        }

        @objc private func resetRotationMenu() {
            guard let id = menuTargetID, let node = nodes[id] else { return }
            var next = node.sticker; next.rotation = 0; onUpdate(next)
        }

        @objc private func deleteStickerMenu() {
            guard let id = menuTargetID else { return }
            onDelete(id)
        }
    }
}

struct StickerLibraryButton: View {
    @EnvironmentObject var model: AppModel
    @State private var hovering = false
    var body: some View {
        Button { model.showingStickerLibrary.toggle() } label: {
            ACHandIcon(kind:.stickers,size:17,active:model.showingStickerLibrary,hovered:hovering,inverted:model.showingStickerLibrary)
                .frame(width:28,height:28)
                .background(model.showingStickerLibrary ? Color.ink : .clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.2))
        .onHover { hovering = $0 }
        .help(model.localized("贴纸库"))
        .accessibilityLabel(model.localized("贴纸库"))
    }
}

struct StickerLibraryOverlay: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false
    @State private var dropTargeted = false
    @State private var files: [String] = []
    private let columns = [GridItem(.adaptive(minimum:118,maximum:142),spacing:22,alignment:.center)]

    private var targetPageEntry: VaultEntry? {
        guard let sel = model.selected, sel.ext == "md", !model.isDraft, !model.selectedIsReadOnly else { return nil }
        return sel
    }

    private var targetHasStickers: Bool {
        if let page = targetPageEntry {
            return model.stickers.contains { $0.page == page.relativePath }
        }
        if let mod = model.activeModule {
            return model.stickers.contains { $0.module == mod.folder && $0.page == nil }
        }
        return false
    }

    var body: some View {
        let root = model.index?.root
        let accent = model.accentColor
        let pageTarget = targetPageEntry
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(appeared ? (scheme == .dark ? 0.50 : 0.16) : 0)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                VStack(spacing:0) {
                HStack(alignment:.center,spacing:10) {
                    HStack(alignment:.center,spacing:10) {
                        ACCollageCutout(kind:.stampPad,height:34,shadow:false)
                            .rotationEffect(.degrees(-5))
                        Text(model.localized("贴纸库"))
                            .font(.poster(16,weight:.heavy))
                            .tracking(-0.4)
                            .foregroundStyle(Color.canvas)
                        if let pageTarget {
                            Text("· \(AppModel.editableName(pageTarget))")
                                .font(ACFont.tech(11))
                                .foregroundStyle(Color.canvas.opacity(0.65))
                                .lineLimit(1)
                        } else if let mod = model.activeModule {
                            Text("· \(mod.name)")
                                .font(ACFont.tech(11))
                                .foregroundStyle(Color.canvas.opacity(0.65))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    if targetHasStickers {
                        Button {
                            close()
                            model.editingStickers.toggle()
                        } label: {
                            Text(model.localized(model.editingStickers ? "完成贴纸编辑" : "编辑贴纸"))
                                .font(ACFont.tech(11,weight:.semibold))
                                .foregroundStyle(Color.canvas)
                                .padding(.horizontal,10)
                                .padding(.vertical,5)
                                .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.45),lineWidth:1))
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                    }
                    Button { model.pickStickersForLibrary() } label: {
                        HStack(spacing:5) {
                            Text("+").font(ACFont.tech(11.5,weight:.bold))
                            Text(model.localized("导入图片")).font(ACFont.tech(11,weight:.bold))
                        }
                        .foregroundStyle(ACPalette.onAccent)
                        .padding(.horizontal,12)
                        .padding(.vertical,5.5)
                        .background {
                            ACChamferedShape(chamfer:7).fill(ACPalette.accentFill)
                        }
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    Button { close() } label: {
                        Image(systemName:"xmark")
                            .font(.system(size:10.5,weight:.bold))
                            .foregroundStyle(Color.canvas.opacity(0.75))
                            .frame(width:26,height:26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .help("Esc")
                }
                .padding(.horizontal,22)
                .padding(.vertical,13)
                .background {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x51A8C302,opacity:0.12)
                    }
                }

                ACBrushUnderlineView(height:6,animatedDraw:true,seed:0x51A8C302)
                    .padding(.top,2)

                if let root {
                    if files.isEmpty {
                        VStack(spacing:14) {
                            ACSpriteLoopView(kind:.leap,height:104,fps:5.0)
                            Text(model.localized("把透明 PNG、胶片照或印章拖到这里"))
                                .font(.editorial(14.5))
                                .foregroundStyle(Color.ink.opacity(0.75))
                            Text(model.localized("收藏的贴纸会存在 Attachments/stickers，随时贴到任意模块首页"))
                                .font(.system(size:11.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                        .padding(32)
                    } else {
                        BookScrollView(accent:accent,inset:14,trailing:5) {
                            LazyVGrid(columns:columns,spacing:26) {
                                ForEach(files,id:\.self) { relPath in
                                    StickerTrayItem(
                                        relativePath:relPath,
                                        root:root,
                                        accent:accent,
                                        onPlace:{ place(relPath) },
                                        onReveal:{ model.services.reveal(root.appendingPathComponent(relPath)) },
                                        onDelete:{ model.deleteStickerFromLibrary(relPath) }
                                    )
                                }
                            }
                            .padding(.horizontal,28)
                            .padding(.vertical,26)
                        }
                    }
                }
            }
            .frame(width:min(680,max(360,geo.size.width - 36)),height:min(490,max(320,geo.size.height - 48)))
            .background(PaperSurface())
            .clipShape(Rectangle())
            .overlay(
                Rectangle()
                    .strokeBorder(
                        dropTargeted ? accent : Color.ink,
                        style:dropTargeted ? StrokeStyle(lineWidth:2.5,dash:[6,5]) : StrokeStyle(lineWidth:2)
                    )
            )
            .acStackedSheet(layers:2,step:4)
            .shadow(color:.black.opacity(scheme == .dark ? 0.55 : 0.20),radius:22,x:6,y:8)
            .scaleEffect(appeared ? 1 : 0.965)
            .opacity(appeared ? 1 : 0)
            .onDrop(of:[.fileURL],isTargeted:$dropTargeted) { providers in
                handleDrop(providers)
            }
            }
        }
        .onAppear { withAnimation(ACMotion.overlay) { appeared = true } }
        .onExitCommand { close() }
        .task(id:model.stickerLibraryRevision) {
            guard let root = model.index?.root else { files = []; return }
            files = await Task.detached(priority:.userInitiated) { StickerStore.libraryFiles(root:root) }.value
        }
    }

    private func close() {
        model.showingStickerLibrary = false
    }

    private func place(_ relativePath: String) {
        guard model.showingStickerLibrary else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        if let page = targetPageEntry {
            let folder = model.activeModule?.folder ?? page.relativePath.split(separator:"/").first.map(String.init) ?? ""
            let vh = max(500,(NSApp.keyWindow?.contentView?.bounds.height ?? 760) - 56)
            model.placeStickerFromLibrary(relativePath,for:folder,page:page.relativePath,viewportHeight:vh)
            return
        }
        if let mod = model.activeModule {
            let folder = mod.folder
            if model.selected != nil {
                close()
                model.showModuleHome(mod.id) { [weak model] in
                    model?.placeStickerFromLibrary(relativePath,for:folder)
                }
            } else {
                model.placeStickerFromLibrary(relativePath,for:folder)
            }
        } else {
            close()
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let root = model.index?.root else { return false }
        let items = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !items.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in items {
            group.enter()
            _ = provider.loadObject(ofClass:URL.self) { url, _ in
                if let url, url.isFileURL {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue:.global(qos:.userInitiated)) {
            let dropped = urls
            guard !dropped.isEmpty else { return }
            let imported = StickerStore.importImages(from:dropped,root:root)
            guard !imported.isEmpty else { return }
            DispatchQueue.main.async {
                model.stickerLibraryRevision += 1
                model.refresh()
            }
        }
        return true
    }
}

private struct StickerTrayItem: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let relativePath: String
    let root: URL
    let accent: Color
    let onPlace: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void
    @State private var loadedImage: NSImage?
    @State private var hovering = false
    @State private var stamping = false

    private var baseAngle: Double {
        var h: UInt64 = 1469598103934665603
        for b in relativePath.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Double(Int(h % 9) - 4) * 1.15
    }

    private func triggerPlace() {
        guard !stamping else { return }
        withAnimation(ACPaperMotion.stampPress) {
            stamping = true
        }
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.18) {
            onPlace()
            stamping = false
        }
    }

    var body: some View {
        Button(action:triggerPlace) {
            ZStack {
                if let image = loadedImage ?? StickerImages.cached(for:relativePath,root:root) {
                    Image(nsImage:image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth:106,maxHeight:106)
                        .saturation(colorScheme == .dark ? 0.92 : 1)
                        .brightness(colorScheme == .dark ? -0.05 : 0)
                        .drawingGroup(opaque:false)
                        .shadow(
                            color:.black.opacity(stamping ? 0.08 : (hovering ? (colorScheme == .dark ? 0.52 : 0.22) : (colorScheme == .dark ? 0.36 : 0.13))),
                            radius:stamping ? 1 : (hovering ? 12 : 5),
                            y:stamping ? 0.5 : (hovering ? 6 : 2.5)
                        )
                        .rotationEffect(.degrees(hovering || stamping ? 0 : baseAngle))
                        .scaleEffect(stamping ? 0.88 : (hovering ? 1.09 : 1))
                        .offset(y:stamping ? 3 : (hovering ? -3 : 0))
                        .animation(ACPaperMotion.stampPress,value:stamping)
                        .animation(ACMotion.overlay,value:hovering)
                } else {
                    ZStack {
                        Rectangle().fill(Color.canvas)
                        Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1)
                        ACPressSpinner(size:14)
                    }
                    .frame(width:84,height:84)
                }
                if stamping {
                    ZStack {
                        Rectangle().fill(Color.ink)
                        ACBrushCheckView(size:20,animated:true)
                    }
                    .frame(width:32,height:32)
                    .overlay(Rectangle().strokeBorder(Color.acPink,lineWidth:1.5))
                    .shadow(color:.black.opacity(0.26),radius:0,x:2.5,y:2.5)
                    .transition(.scale(scale:1.25).combined(with:.opacity))
                }
            }
            .frame(width:118,height:118)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5))
        .onHover { hovering = $0 }
        .help(model.localized("点击贴到当前首页"))
        .contextMenu {
            Button(action:triggerPlace) { Label(model.localized("贴到当前首页"),systemImage:"plus.square.on.square") }
            Button(action:onReveal) { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            Divider()
            Button(role:.destructive,action:onDelete) { Label(model.localized("从贴纸库移除"),systemImage:"trash") }
        }
        .task(id:relativePath) {
            if loadedImage == nil {
                loadedImage = await StickerImages.loadAsync(for:relativePath,root:root)
            }
        }
    }
}
#endif
