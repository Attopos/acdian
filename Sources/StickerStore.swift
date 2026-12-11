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

    static func importImage(from source: URL, root: URL) -> String? {
        let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased()
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let name = "\(UUID().uuidString.lowercased()).\(ext)"
            let dest = dir.appendingPathComponent(name)
            try FileManager.default.copyItem(at:source,to:dest)
            return "\(folderPath)/\(name)"
        } catch {
            return nil
        }
    }
}

#if os(macOS)
enum StickerImages {
    private static let cache: NSCache<NSString,NSImage> = {
        let c = NSCache<NSString,NSImage>()
        c.countLimit = 48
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
            let image = decodeDownsampled(url:url,maxPixels:512)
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
    let contentWidth: CGFloat
    let viewportHeight: CGFloat

    var body: some View {
        let items = model.stickers.filter { $0.module == moduleFolder }
        let editing = model.editingStickers
        if !items.isEmpty || editing {
            GeometryReader { geo in
                let vw = geo.size.width
                let vh = geo.size.height
                let marginW = max(0,(vw - contentWidth) / 2)
                let showStickers = marginW >= 72
                ZStack {
                    if editing && showStickers {
                        HStack(spacing:0) {
                            marginGuide(width:marginW - 14)
                                .padding(.leading,10)
                            Spacer(minLength:contentWidth)
                            marginGuide(width:marginW - 14)
                                .padding(.trailing,10)
                        }
                        .padding(.vertical,14)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                    if showStickers, let root = model.index?.root {
                        ForEach(items) { sticker in
                            StickerCanvasItem(
                                sticker:sticker,
                                root:root,
                                canvasSize:geo.size,
                                viewportHeight:max(1,viewportHeight),
                                marginWidth:marginW,
                                editing:editing,
                                localized:{ model.localized($0) },
                                onUpdate:{ updated in model.updateSticker(updated) },
                                onDelete:{ model.deleteSticker(sticker.id) }
                            )
                        }
                    }
                }
                .frame(width:vw,height:vh)
                .coordinateSpace(name:"stickerCanvas")
                .animation(ACMotion.gentle,value:editing)
            }
            .allowsHitTesting(editing)
        }
    }

    private func marginGuide(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius:12,style:.continuous)
            .strokeBorder(Color.acPink.opacity(0.24),style:StrokeStyle(lineWidth:1,dash:[5,5]))
            .background(Color.acPink.opacity(0.025),in:RoundedRectangle(cornerRadius:12,style:.continuous))
            .frame(width:max(0,width))
            .frame(maxHeight:.infinity)
    }
}

struct HomepageStickerEditBar: View {
    @EnvironmentObject var model: AppModel
    let moduleFolder: String

    var body: some View {
        if model.editingStickers {
            HStack(spacing:12) {
                Button { model.pickAndAddSticker(for:moduleFolder) } label: {
                    HStack(spacing:5) {
                        Image(systemName:"plus")
                            .font(.system(size:11,weight:.semibold))
                        Text(model.localized("添加贴纸"))
                            .font(.system(size:12.5,weight:.medium))
                    }
                    .foregroundStyle(Color.acPink)
                    .padding(.horizontal,12)
                    .padding(.vertical,6)
                    .background(Color.acPink.opacity(0.10),in:Capsule())
                }
                .buttonStyle(.plain)
                Text(model.localized("仅可贴于左右留白 · 拖拽移动 / 缩放 / 旋转"))
                    .font(.system(size:11.5))
                    .foregroundStyle(.secondary)
                Button { withAnimation(ACMotion.gentle) { model.editingStickers = false } } label: {
                    Text(model.localized("完成"))
                        .font(.system(size:12.5,weight:.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal,14)
                        .padding(.vertical,6)
                        .background(Color.acPink,in:Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape,modifiers:[])
            }
            .padding(.horizontal,14)
            .padding(.vertical,8)
            .background(.regularMaterial,in:Capsule())
            .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))
            .shadow(color:.black.opacity(0.10),radius:14,y:4)
            .padding(.bottom,22)
            .transition(.opacity.combined(with:.move(edge:.bottom)))
        }
    }
}

private struct StickerCanvasItem: View {
    @Environment(\.colorScheme) private var colorScheme
    let sticker: HomepageSticker
    let root: URL
    let canvasSize: CGSize
    let viewportHeight: CGFloat
    let marginWidth: CGFloat
    let editing: Bool
    let localized: (String) -> String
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

    var body: some View {
        let ratio = liveRatio ?? storedRatio
        let currentSize = min(max(48,marginWidth - 20),max(48,marginWidth * CGFloat(ratio)))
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
                            .strokeBorder(Color.acPink.opacity(0.65),style:StrokeStyle(lineWidth:1,dash:[4,3]))
                            .frame(width:currentSize + 14,height:currentSize + 14)
                            .rotationEffect(.degrees(currentRot))
                            .overlay(alignment:.topLeading) {
                                handleButton(icon:"xmark",tint:.acPink) { onDelete() }
                                    .offset(x:-10,y:-10)
                            }
                            .overlay(alignment:.bottomLeading) {
                                handleButton(icon:sticker.multiply ? "seal.fill" : "seal",tint:sticker.multiply ? .acPink : .secondary) {
                                    var next = sticker; next.multiply.toggle(); onUpdate(next)
                                }
                                .offset(x:-10,y:10)
                            }
                            .overlay(alignment:.topTrailing) {
                                handleGlyph(icon:"arrow.clockwise",tint:.acPink)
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
                                handleGlyph(icon:"arrow.up.left.and.arrow.down.right",tint:.acPink)
                                    .offset(x:10,y:10)
                                    .gesture(DragGesture(coordinateSpace:.named("stickerCanvas")).onChanged { value in
                                        let dist = hypot(Double(value.location.x - pos.x),Double(value.location.y - pos.y)) * 1.42
                                        let nextRatio = dist / max(1,Double(marginWidth))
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
            let maxX = max(minX,marginWidth - half - 10)
            let x = minX + CGFloat(min(1,max(0,sticker.relX))) * (maxX - minX)
            return CGPoint(x:x,y:y)
        } else {
            let minX = min(canvasSize.width - half - pad,canvasSize.width - marginWidth + half + 10)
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
        let side: HomepageSticker.Side = raw.x < canvasSize.width / 2 ? .left : .right
        if side == .left {
            let minX = half + pad
            let maxX = max(minX,marginWidth - half - 10)
            let cx = min(maxX,max(minX,raw.x))
            let relX = maxX > minX ? Double((cx - minX) / (maxX - minX)) : 0.5
            return (CGPoint(x:cx,y:cy),.left,relX,relY)
        } else {
            let minX = min(canvasSize.width - half - pad,canvasSize.width - marginWidth + half + 10)
            let maxX = max(minX,canvasSize.width - half - pad)
            let cx = min(maxX,max(minX,raw.x))
            let relX = maxX > minX ? Double((cx - minX) / (maxX - minX)) : 0.5
            return (CGPoint(x:cx,y:cy),.right,relX,relY)
        }
    }
}
#endif
