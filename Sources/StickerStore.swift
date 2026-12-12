import Foundation
import SwiftUI
#if os(macOS)
import AppKit
import ImageIO
import UniformTypeIdentifiers
#endif

struct HomepageSticker: Codable, Identifiable, Equatable {
    enum Side: String, Codable { case left, right }
    var id: String
    var module: String
    var file: String
    var side: Side
    var relX: Double
    var relY: Double
    var size: Double
    var rotation: Double
    var multiply: Bool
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

    static func save(_ stickers: [HomepageSticker], root: URL) {
        let url = root.appendingPathComponent(configName)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        if let data = try? encoder.encode(stickers) {
            try? data.write(to:url,options:.atomic)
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
        c.totalCostLimit = 16 * 1024 * 1024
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
            let image = decodeDownsampled(url:url,maxPixels:384)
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
}

struct HomepageStickerCanvas: View {
    @EnvironmentObject var model: AppModel
    let moduleFolder: String
    var contentLeft: CGFloat? = nil
    let contentWidth: CGFloat
    var leftReserve: CGFloat = 0
    let viewportHeight: CGFloat

    var body: some View {
        let items = model.stickers.filter { $0.module == moduleFolder }
        let editing = model.editingStickers
        if !items.isEmpty || editing {
            GeometryReader { geo in
                let vw = geo.size.width
                let vh = geo.size.height
                let leftArea = contentLeft ?? max(0,(vw - contentWidth) / 2)
                let rightMarginW = max(0,vw - leftArea - contentWidth)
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
                                    .padding(.trailing,10)
                            }
                        }
                        .padding(.vertical,14)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                    if editing {
                        StickerEditKeyCatcher {
                            withAnimation(ACMotion.gentle) { model.editingStickers = false }
                        }
                        .frame(width:0,height:0)
                        .allowsHitTesting(false)
                    }
                    if showRight, let root = model.index?.root {
                        ForEach(items) { sticker in
                            if sticker.side == .right || showLeft {
                                StickerCanvasItem(
                                    sticker:sticker,
                                    root:root,
                                    accent:model.accentColor,
                                    canvasSize:geo.size,
                                    viewportHeight:max(1,viewportHeight),
                                    leftMarginWidth:leftMarginW,
                                    rightMarginWidth:rightMarginW,
                                    editing:editing,
                                    localized:{ model.localized($0) },
                                    onStartEdit:{ withAnimation(ACMotion.gentle) { model.editingStickers = true } },
                                    onUpdate:{ updated in model.updateSticker(updated) },
                                    onDelete:{ model.deleteSticker(sticker.id) }
                                )
                            }
                        }
                    }
                }
                .frame(width:vw,height:vh)
                .coordinateSpace(name:"stickerCanvas")
                .animation(ACMotion.gentle,value:editing)
            }
        }
    }

    private func marginGuide(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius:12,style:.continuous)
            .strokeBorder(model.accentColor.opacity(0.24),style:StrokeStyle(lineWidth:1,dash:[5,5]))
            .background(model.accentColor.opacity(0.025),in:RoundedRectangle(cornerRadius:12,style:.continuous))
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
    }
    final class KeyView: NSView {
        var onExit: (() -> Void)?
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { install() } else { remove() }
        }
        private func install() {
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
        private func remove() {
            if let m = monitor { NSEvent.removeMonitor(m) }
            monitor = nil
        }
        deinit { remove() }
    }
}

private struct StickerCanvasItem: View {
    @Environment(\.colorScheme) private var colorScheme
    let sticker: HomepageSticker
    let root: URL
    let accent: Color
    let canvasSize: CGSize
    let viewportHeight: CGFloat
    let leftMarginWidth: CGFloat
    let rightMarginWidth: CGFloat
    let editing: Bool
    let localized: (String) -> String
    let onStartEdit: () -> Void
    let onUpdate: (HomepageSticker) -> Void
    let onDelete: () -> Void

    @State private var loadedImage: NSImage?
    @State private var dragStart: CGPoint?
    @State private var rotateStartAngle: Double?
    @State private var rotateBaseDegrees: Double?
    @State private var livePos: CGPoint?
    @State private var liveRatio: Double?
    @State private var liveRotation: Double?

    private var storedRatio: Double {
        sticker.size > 2.0 ? min(0.92,max(0.2,sticker.size / 240.0)) : min(0.92,max(0.2,sticker.size))
    }

    private var activeMarginWidth: CGFloat {
        sticker.side == .left ? leftMarginWidth : rightMarginWidth
    }

    var body: some View {
        let ratio = liveRatio ?? storedRatio
        let baseMargin = max(64,activeMarginWidth)
        let currentSize = min(max(44,baseMargin - 16),max(44,rightMarginWidth * CGFloat(ratio)))
        let currentRot = liveRotation ?? sticker.rotation
        let pos = livePos ?? resolvedPosition(size:currentSize)
        ZStack {
            if let image = loadedImage ?? StickerImages.cached(for:sticker.file,root:root) {
                ZStack {
                    Group {
                        if sticker.multiply && colorScheme == .dark {
                            Image(nsImage:image)
                                .resizable()
                                .scaledToFit()
                                .colorInvert()
                                .opacity(0.78)
                                .blendMode(.screen)
                        } else {
                            Image(nsImage:image)
                                .resizable()
                                .scaledToFit()
                                .saturation(colorScheme == .dark && !sticker.multiply ? 0.9 : 1)
                                .brightness(colorScheme == .dark && !sticker.multiply ? -0.09 : 0)
                                .opacity(colorScheme == .dark && !sticker.multiply ? 0.92 : 1)
                                .blendMode(sticker.multiply ? .multiply : .normal)
                        }
                    }
                    .frame(width:currentSize,height:currentSize)
                    .shadow(color:sticker.multiply ? .clear : .black.opacity(colorScheme == .dark ? 0.32 : 0.09),radius:4,y:1.5)
                    .rotationEffect(.degrees(currentRot))
                    .compositingGroup()
                    if editing {
                        RoundedRectangle(cornerRadius:8,style:.continuous)
                            .strokeBorder(accent.opacity(0.65),style:StrokeStyle(lineWidth:1,dash:[4,3]))
                            .frame(width:currentSize + 14,height:currentSize + 14)
                            .rotationEffect(.degrees(currentRot))
                            .overlay(alignment:.topLeading) {
                                handleButton(icon:"xmark",tint:accent) { onDelete() }
                                    .offset(x:-10,y:-10)
                            }
                            .overlay(alignment:.bottomLeading) {
                                handleButton(icon:sticker.multiply ? "seal.fill" : "seal",tint:sticker.multiply ? accent : .secondary) {
                                    var next = sticker; next.multiply.toggle(); onUpdate(next)
                                }
                                .offset(x:-10,y:10)
                            }
                            .overlay(alignment:.topTrailing) {
                                handleGlyph(icon:"arrow.clockwise",tint:accent)
                                    .offset(x:10,y:-10)
                                    .gesture(DragGesture(coordinateSpace:.named("stickerCanvas")).onChanged { value in
                                        let angle = atan2(Double(value.location.y - pos.y),Double(value.location.x - pos.x)) * 180 / .pi
                                        if rotateStartAngle == nil {
                                            rotateStartAngle = angle
                                            rotateBaseDegrees = sticker.rotation
                                        }
                                        liveRotation = (rotateBaseDegrees ?? sticker.rotation) + (angle - (rotateStartAngle ?? angle))
                                    }.onEnded { _ in
                                        if let r = liveRotation {
                                            var next = sticker; next.rotation = r; onUpdate(next)
                                        }
                                        rotateStartAngle = nil; rotateBaseDegrees = nil; liveRotation = nil
                                    })
                            }
                            .overlay(alignment:.bottomTrailing) {
                                handleGlyph(icon:"arrow.up.left.and.arrow.down.right",tint:accent)
                                    .offset(x:10,y:10)
                                    .gesture(DragGesture(coordinateSpace:.named("stickerCanvas")).onChanged { value in
                                        let dist = hypot(Double(value.location.x - pos.x),Double(value.location.y - pos.y)) * 1.42
                                        let nextRatio = dist / max(1,Double(rightMarginWidth))
                                        liveRatio = min(0.92,max(0.22,nextRatio))
                                    }.onEnded { _ in
                                        if let r = liveRatio {
                                            var next = sticker; next.size = r; onUpdate(next)
                                        }
                                        liveRatio = nil
                                    })
                            }
                    }
                }
                .onTapGesture(count:2) {
                    if !editing { onStartEdit() }
                }
                .position(pos)
                .gesture(editing ? DragGesture(coordinateSpace:.named("stickerCanvas")).onChanged { value in
                    if dragStart == nil { dragStart = pos }
                    let raw = CGPoint(x:(dragStart?.x ?? pos.x) + value.translation.width,y:(dragStart?.y ?? pos.y) + value.translation.height)
                    livePos = clampedPosition(raw,size:currentSize).point
                }.onEnded { value in
                    let start = dragStart ?? pos
                    let raw = CGPoint(x:start.x + value.translation.width,y:start.y + value.translation.height)
                    let clamped = clampedPosition(raw,size:currentSize)
                    var next = sticker
                    next.side = clamped.side
                    next.relX = clamped.relX
                    next.relY = clamped.relY
                    next.size = storedRatio
                    onUpdate(next)
                    dragStart = nil; livePos = nil
                } : nil)
                .contextMenu {
                    if editing {
                        Button { var next = sticker; next.multiply.toggle(); onUpdate(next) } label: {
                            Label(localized(sticker.multiply ? "普通模式" : "印章模式"),systemImage:"seal")
                        }
                        Button { var next = sticker; next.rotation = 0; onUpdate(next) } label: {
                            Label(localized("重置角度"),systemImage:"arrow.counterclockwise")
                        }
                        Divider()
                        Button(role:.destructive) { onDelete() } label: {
                            Label(localized("删除"),systemImage:"trash")
                        }
                    }
                }
            }
        }
        .task(id:sticker.file) {
            if loadedImage == nil {
                loadedImage = await StickerImages.loadAsync(for:sticker.file,root:root)
            }
        }
    }

    private func handleButton(icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action:action) { handleGlyph(icon:icon,tint:tint) }.buttonStyle(.plain)
    }

    private func handleGlyph(icon: String, tint: Color) -> some View {
        Image(systemName:icon)
            .font(.system(size:9,weight:.semibold))
            .foregroundStyle(tint)
            .frame(width:22,height:22)
            .background(Color.canvas,in:Circle())
            .overlay(Circle().strokeBorder(Color.faint,lineWidth:1))
            .shadow(color:.black.opacity(0.12),radius:3,y:1)
    }

    private func resolvedPosition(size: CGFloat) -> CGPoint {
        let half = size / 2
        let pad: CGFloat = 14
        let minY = half + 16
        let maxY = max(minY,canvasSize.height - half - 16)
        let y = min(maxY,max(minY,CGFloat(max(0,sticker.relY)) * viewportHeight))
        if sticker.side == .left {
            let minX = half + pad
            let maxX = max(minX,leftMarginWidth - half - 10)
            let x = minX + CGFloat(min(1,max(0,sticker.relX))) * (maxX - minX)
            return CGPoint(x:x,y:y)
        } else {
            let minX = min(canvasSize.width - half - pad,canvasSize.width - rightMarginWidth + half + 10)
            let maxX = max(minX,canvasSize.width - half - pad)
            let x = minX + CGFloat(min(1,max(0,sticker.relX))) * (maxX - minX)
            return CGPoint(x:x,y:y)
        }
    }

    private func clampedPosition(_ raw: CGPoint, size: CGFloat) -> (point: CGPoint, side: HomepageSticker.Side, relX: Double, relY: Double) {
        let half = size / 2
        let pad: CGFloat = 14
        let minY = half + 16
        let maxY = max(minY,canvasSize.height - half - 16)
        let cy = min(maxY,max(minY,raw.y))
        let relY = Double(cy / viewportHeight)
        let side: HomepageSticker.Side = (raw.x < canvasSize.width / 2 && leftMarginWidth >= 64) ? .left : .right
        if side == .left {
            let minX = half + pad
            let maxX = max(minX,leftMarginWidth - half - 10)
            let cx = min(maxX,max(minX,raw.x))
            let relX = maxX > minX ? Double((cx - minX) / (maxX - minX)) : 0.5
            return (CGPoint(x:cx,y:cy),.left,relX,relY)
        } else {
            let minX = min(canvasSize.width - half - pad,canvasSize.width - rightMarginWidth + half + 10)
            let maxX = max(minX,canvasSize.width - half - pad)
            let cx = min(maxX,max(minX,raw.x))
            let relX = maxX > minX ? Double((cx - minX) / (maxX - minX)) : 0.5
            return (CGPoint(x:cx,y:cy),.right,relX,relY)
        }
    }
}

struct StickerLibraryOverlay: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false
    @State private var dropTargeted = false
    @State private var files: [String] = []
    private let columns = [GridItem(.adaptive(minimum:118,maximum:142),spacing:22,alignment:.center)]

    var body: some View {
        let root = model.index?.root
        let accent = model.accentColor
        ZStack {
            Color.black.opacity(appeared ? (scheme == .dark ? 0.50 : 0.16) : 0)
                .ignoresSafeArea()
                .onTapGesture { close() }
            VStack(spacing:0) {
                HStack(alignment:.center,spacing:10) {
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Text(model.localized("贴纸库"))
                            .font(.editorial(21,weight:.semibold))
                            .foregroundStyle(Color.ink)
                        if !files.isEmpty {
                            Text("\(files.count)")
                                .font(.editorial(12))
                                .foregroundStyle(Color.secondary.opacity(0.55))
                        }
                    }
                    Spacer()
                    Button { model.pickStickersForLibrary() } label: {
                        HStack(spacing:5) {
                            Image(systemName:"plus")
                                .font(.system(size:10.5,weight:.semibold))
                            Text(model.localized("导入图片"))
                                .font(.system(size:12,weight:.medium))
                        }
                        .foregroundStyle(accent)
                        .padding(.horizontal,11)
                        .padding(.vertical,5.5)
                        .background(accent.opacity(0.11),in:Capsule())
                    }
                    .buttonStyle(.plain)
                    Button { close() } label: {
                        Image(systemName:"xmark")
                            .font(.system(size:11,weight:.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width:26,height:26)
                            .background(Color.wash,in:Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Esc")
                }
                .padding(.horizontal,24)
                .padding(.top,18)
                .padding(.bottom,14)

                Rectangle().fill(Color.faint).frame(height:1)

                if let root {
                    if files.isEmpty {
                        VStack(spacing:12) {
                            Image(systemName:"sparkles.rectangle.stack")
                                .font(.system(size:32,weight:.ultraLight))
                                .foregroundStyle(accent.opacity(0.55))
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
            .frame(width:680,height:490)
            .background(PaperSurface())
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(
                RoundedRectangle(cornerRadius:16,style:.continuous)
                    .strokeBorder(
                        dropTargeted ? accent.opacity(0.65) : Color.faint,
                        style:dropTargeted ? StrokeStyle(lineWidth:1.8,dash:[6,5]) : StrokeStyle(lineWidth:1)
                    )
            )
            .shadow(color:.black.opacity(scheme == .dark ? 0.50 : 0.16),radius:30,y:12)
            .scaleEffect(appeared ? 1 : 0.965)
            .opacity(appeared ? 1 : 0)
            .onDrop(of:[.fileURL],isTargeted:$dropTargeted) { providers in
                handleDrop(providers)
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
        if let mod = model.activeModule {
            if model.selected != nil { model.showModuleHome(mod.id) }
            model.placeStickerFromLibrary(relativePath,for:mod.folder)
        } else {
            close()
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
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
        group.notify(queue:.main) {
            if !urls.isEmpty { model.importStickersToLibrary(urls:urls) }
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

    private var baseAngle: Double {
        var h: UInt64 = 1469598103934665603
        for b in relativePath.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Double(Int(h % 9) - 4) * 1.15
    }

    var body: some View {
        Button(action:onPlace) {
            ZStack {
                if let image = loadedImage ?? StickerImages.cached(for:relativePath,root:root) {
                    Image(nsImage:image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth:106,maxHeight:106)
                        .saturation(colorScheme == .dark ? 0.92 : 1)
                        .brightness(colorScheme == .dark ? -0.05 : 0)
                        .shadow(
                            color:.black.opacity(hovering ? (colorScheme == .dark ? 0.52 : 0.22) : (colorScheme == .dark ? 0.36 : 0.13)),
                            radius:hovering ? 12 : 5,
                            y:hovering ? 6 : 2.5
                        )
                        .rotationEffect(.degrees(hovering ? 0 : baseAngle))
                        .scaleEffect(hovering ? 1.09 : 1)
                        .offset(y:hovering ? -3 : 0)
                        .animation(ACMotion.overlay,value:hovering)
                } else {
                    RoundedRectangle(cornerRadius:10,style:.continuous)
                        .fill(Color.wash)
                        .frame(width:84,height:84)
                }
            }
            .frame(width:118,height:118)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(model.localized("点击贴到当前首页"))
        .contextMenu {
            Button(action:onPlace) { Label(model.localized("贴到当前首页"),systemImage:"plus.square.on.square") }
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
