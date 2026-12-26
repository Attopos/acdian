import SwiftUI
import QuartzCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum ACRadius {
    static let sharp: CGFloat = 0
    static let control: CGFloat = 2
    static let surface: CGFloat = 4
}

enum ACLayout {
    static let topbarHeight: CGFloat = 46
    static let contentWidth: CGFloat = 760
    static let editorColumnWidth: CGFloat = 876
    static let edgeTriggerWidth: CGFloat = 14
    static let drawerWidth: CGFloat = 276
    static let grid: CGFloat = 8
}

enum ACFont {
    static func tech(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

enum ACPaperMotion {
    static let sheetTurn = Animation.spring(response: 0.38, dampingFraction: 0.84, blendDuration: 0.06)
    static let sheetPull = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let flapUnfold = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let stampPress = Animation.spring(response: 0.20, dampingFraction: 0.78)
    static let ticketTug = Animation.easeOut(duration: 0.16)
}

enum ACPalette {
    static let magentaLight: (Double, Double, Double) = (0.847, 0.106, 0.408)
    static let magentaDark: (Double, Double, Double) = (1.000, 0.231, 0.541)
    static let canvasLight: (Double, Double, Double) = (0.937, 0.914, 0.863)
    static let canvasDark: (Double, Double, Double) = (0.082, 0.067, 0.078)
    static let railLight: (Double, Double, Double) = (0.898, 0.871, 0.816)
    static let railDark: (Double, Double, Double) = (0.114, 0.092, 0.106)
    static let inkLight: (Double, Double, Double) = (0.078, 0.071, 0.067)
    static let inkDark: (Double, Double, Double) = (0.937, 0.914, 0.863)
    static let magentaHexLight = "#d81b68"
    static let magentaHexDark = "#ff3b8a"
    static let canvasHexLight = "#efe9dc"
    static let canvasHexDark = "#151114"
    static let pureCarbon = Color(red: 0.078, green: 0.071, blue: 0.067)
    static let rawCotton = Color(red: 0.937, green: 0.914, blue: 0.863)
    static let onAccent = Color(red: 0.992, green: 0.980, blue: 0.957)
    static let accentFill = Color(red: 0.808, green: 0.106, blue: 0.388)
}

enum ACSpriteAnimationKind: String {
    case leap = "anim-leap"
    case eye = "anim-eye"
    case pages = "anim-pages"
    case birds = "anim-birds"
}

enum ACSignalKind: String {
    case hands = "signal-hands"
    case portal = "signal-portal"
    case stack = "signal-stack"
    case wave = "signal-wave"
}

enum ACSpotKind: String {
    case emptyPage = "collage-nib-pen"
    case emptyLibrary = "collage-reader"
    case blindBox = "collage-blindbox"
    case archiveCrane = "collage-monitors"
}

enum ACCollageKind: String {
    case reader = "collage-reader"
    case blindBox = "collage-blindbox"
    case megaphone = "collage-megaphone"
    case monitors = "collage-monitors"
    case arrowScrap = "collage-arrow-scrap"
    case scissors = "collage-scissors"
    case tape = "collage-tape"
    case filmstrip = "collage-filmstrip"
    case paperclip = "collage-paperclip"
    case handsLink = "collage-hands-link"
    case bustAI = "collage-bust-ai"
    case key = "collage-key"
    case crumpled = "collage-crumpled"
    case nibPen = "collage-nib-pen"
    case loupe = "collage-loupe"
    case pressGears = "collage-press-gears"
    case stampPad = "collage-stamp-pad"
    case cassette = "collage-cassette"
    case bookplate = "collage-bookplate"
    case cardBack = "collage-card-back"
}

enum ACTornStripStyle: String {
    case pink = "torn-strip-pink"
    case dark = "torn-strip-dark"
    case light = "torn-strip-light"
}

enum ACPrintAssets {
    private static func resourceURL(_ name: String, ext: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "print")
            ?? Bundle.main.url(forResource: name, withExtension: ext)
    }

    #if os(macOS)
    private static let lock = NSLock()
    private static var cache: [String: NSImage] = [:]

    static func paperTile(dark: Bool) -> NSImage? {
        let name = dark ? "paper-dark" : "paper-light"
        return loadImage(name, ext: "jpg", pointSize: NSSize(width: 256, height: 256))
    }

    static func spotImage(_ kind: ACSpotKind, dark: Bool) -> NSImage? {
        loadImage(kind.rawValue, ext: "png")
    }

    static func collageImage(_ kind: ACCollageKind) -> NSImage? {
        loadImage(kind.rawValue, ext: "png")
    }

    static func tornStrip(_ style: ACTornStripStyle) -> NSImage? {
        let size = style == .pink ? NSSize(width: 340, height: 73.5) : NSSize(width: 340, height: 100)
        return loadImage(style.rawValue, ext: "png", pointSize: size)
    }

    static func tornVerticalEdge(dark: Bool) -> NSImage? {
        let name = dark ? "torn-edge-dark" : "torn-edge-light"
        return loadImage(name, ext: "png")
    }

    static func brushUnderline(dark: Bool) -> NSImage? {
        let name = dark ? "brush-underline-dark" : "brush-underline-pink"
        return loadImage(name, ext: "png")
    }

    static func brushCheck(dark: Bool) -> NSImage? {
        let name = dark ? "brush-check-dark" : "brush-check-pink"
        return loadImage(name, ext: "png")
    }

    static func animFrame(_ kind: ACSpriteAnimationKind, index: Int, dark: Bool) -> NSImage? {
        let clamped = ((index % 4) + 4) % 4 + 1
        let suffix = dark ? "dark" : "light"
        return loadImage("\(kind.rawValue)-\(clamped)-\(suffix)", ext: "png")
    }

    static func signalImage(_ kind: ACSignalKind, dark: Bool) -> NSImage? {
        let suffix = dark ? "dark" : "light"
        return loadImage("\(kind.rawValue)-\(suffix)", ext: "png")
    }

    private static func loadImage(_ name: String, ext: String, pointSize: NSSize? = nil) -> NSImage? {
        let key = "\(name).\(ext)"
        lock.lock()
        if let hit = cache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let url = resourceURL(name, ext: ext), let img = NSImage(contentsOf: url) else { return nil }
        if let pointSize { img.size = pointSize }
        lock.lock()
        cache[key] = img
        lock.unlock()
        return img
    }
    #else
    private static let lock = NSLock()
    private static var cache: [String: UIImage] = [:]

    static func paperTile(dark: Bool) -> UIImage? {
        let name = dark ? "paper-dark" : "paper-light"
        return loadImage(name, ext: "jpg", scale: 2)
    }

    static func spotImage(_ kind: ACSpotKind, dark: Bool) -> UIImage? {
        loadImage(kind.rawValue, ext: "png", scale: 2)
    }

    static func collageImage(_ kind: ACCollageKind) -> UIImage? {
        loadImage(kind.rawValue, ext: "png", scale: 2)
    }

    static func tornStrip(_ style: ACTornStripStyle) -> UIImage? {
        loadImage(style.rawValue, ext: "png", scale: 2)
    }

    static func tornVerticalEdge(dark: Bool) -> UIImage? {
        let name = dark ? "torn-edge-dark" : "torn-edge-light"
        return loadImage(name, ext: "png", scale: 2)
    }

    static func brushUnderline(dark: Bool) -> UIImage? {
        let name = dark ? "brush-underline-dark" : "brush-underline-pink"
        return loadImage(name, ext: "png", scale: 2)
    }

    static func brushCheck(dark: Bool) -> UIImage? {
        let name = dark ? "brush-check-dark" : "brush-check-pink"
        return loadImage(name, ext: "png", scale: 2)
    }

    static func animFrame(_ kind: ACSpriteAnimationKind, index: Int, dark: Bool) -> UIImage? {
        let clamped = ((index % 4) + 4) % 4 + 1
        let suffix = dark ? "dark" : "light"
        return loadImage("\(kind.rawValue)-\(clamped)-\(suffix)", ext: "png", scale: 2)
    }

    static func signalImage(_ kind: ACSignalKind, dark: Bool) -> UIImage? {
        let suffix = dark ? "dark" : "light"
        return loadImage("\(kind.rawValue)-\(suffix)", ext: "png", scale: 2)
    }

    private static func loadImage(_ name: String, ext: String, scale: CGFloat? = nil) -> UIImage? {
        let key = "\(name).\(ext)"
        lock.lock()
        if let hit = cache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let url = resourceURL(name, ext: ext), let img = UIImage(contentsOfFile: url.path) else { return nil }
        let resolved: UIImage
        if let scale, let cg = img.cgImage {
            resolved = UIImage(cgImage: cg, scale: scale, orientation: .up)
        } else {
            resolved = img
        }
        lock.lock()
        cache[key] = resolved
        lock.unlock()
        return resolved
    }
    #endif
}

struct ACCollageCutout: View {
    let kind: ACCollageKind
    var height: CGFloat = 104
    var shadow: Bool = true
    var animateEntry: Bool = false
    @State private var settled = false

    var body: some View {
        let s: CGFloat = (!animateEntry || settled) ? 1 : 0.92
        let rot: Double = (!animateEntry || settled) ? 0 : -3.5
        let op: Double = (!animateEntry || settled) ? 1 : 0
        Group {
            #if os(macOS)
            if let img = ACPrintAssets.collageImage(kind) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: height)
                    .shadow(color: shadow ? .black.opacity(0.28) : .clear, radius: shadow ? 5 : 0, x: 2, y: 4)
            }
            #else
            if let img = ACPrintAssets.collageImage(kind) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: height)
                    .shadow(color: shadow ? .black.opacity(0.24) : .clear, radius: shadow ? 4 : 0, x: 1.5, y: 3)
            }
            #endif
        }
        .scaleEffect(s)
        .rotationEffect(.degrees(rot))
        .opacity(op)
        .onAppear {
            guard animateEntry, !settled else { return }
            withAnimation(ACPaperMotion.sheetTurn) { settled = true }
        }
    }
}

struct ACBrushUnderlineView: View {
    var height: CGFloat = 8
    var animatedDraw: Bool = false
    var seed: UInt32 = 0x4E81B93D
    @Environment(\.colorScheme) private var colorScheme
    @State private var progress: CGFloat = 0

    var body: some View {
        let dark = colorScheme == .dark
        let shown = animatedDraw ? progress : 1
        Group {
            #if os(macOS)
            if let img = ACPrintAssets.brushUnderline(dark: dark) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
            } else {
                ACWildScribbleUnderline(color: Color.acPink, seed: seed, lineWidth: 2.2)
            }
            #else
            if let img = ACPrintAssets.brushUnderline(dark: dark) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
            } else {
                ACWildScribbleUnderline(color: Color.acPink, seed: seed, lineWidth: 2.2)
            }
            #endif
        }
        .frame(height: height)
        .blendMode(dark ? .normal : .multiply)
        .mask(alignment: .leading) {
            GeometryReader { geo in
                Rectangle()
                    .frame(width: max(0, geo.size.width * shown))
            }
        }
        .onAppear {
            guard animatedDraw else { return }
            progress = 0
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                progress = 1
            }
        }
        .allowsHitTesting(false)
    }
}

struct ACDateStamp: View {
    let text: String
    var accent: Bool = true
    var compact: Bool = false
    var animatePress: Bool = false
    var onDarkSurface: Bool? = nil
    @Environment(\.colorScheme) private var colorScheme
    @State private var shown = false

    var body: some View {
        let dark = onDarkSurface ?? (colorScheme == .dark)
        let magenta = dark ? ACPalette.magentaDark : ACPalette.magentaLight
        let accentColor = Color(red: magenta.0, green: magenta.1, blue: magenta.2)
        let inkColor = dark ? ACPalette.rawCotton : ACPalette.pureCarbon
        HStack(spacing: compact ? 4 : 5) {
            if accent {
                Rectangle()
                    .fill(accentColor)
                    .frame(width: compact ? 3.5 : 4, height: compact ? 3.5 : 4)
            }
            Text(text.uppercased())
                .font(ACFont.tech(compact ? 8.5 : 9.5, weight: .bold))
                .monospacedDigit()
                .tracking(0.8)
                .foregroundStyle(inkColor.opacity(accent ? 0.90 : 0.72))
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, compact ? 5 : 7)
        .padding(.vertical, compact ? 3 : 4)
        .overlay(alignment: .top) {
            Rectangle().fill(inkColor.opacity(accent ? 0.72 : 0.42)).frame(height: 1.5)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(inkColor.opacity(accent ? 0.36 : 0.24)).frame(height: 1)
        }
        .opacity(!animatePress || shown ? 1 : 0)
        .onAppear {
            guard animatePress, !shown else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                shown = true
            }
        }
    }
}

private struct ACSlotClipShape: Shape {
    let edge: HorizontalEdge
    var bleed: CGFloat = 48
    var verticalBleed: CGFloat = 80

    func path(in rect: CGRect) -> Path {
        let minX = edge == .leading ? rect.minX : rect.minX - bleed
        let maxX = edge == .leading ? rect.maxX + bleed : rect.maxX
        let clipRect = CGRect(
            x: minX,
            y: rect.minY - verticalBleed,
            width: max(0, maxX - minX),
            height: rect.height + verticalBleed * 2
        )
        return Path(clipRect)
    }
}

struct ACPaperPullOutDrawer<Content: View>: View, Animatable {
    var progress: CGFloat
    let edge: HorizontalEdge
    let bodyWidth: CGFloat
    let tornOverhang: CGFloat
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = max(0, min(1, progress))
        let totalW = bodyWidth + tornOverhang
        let safeH = max(1, height)
        if p <= 0.002 {
            Color.clear
                .frame(width: totalW, height: safeH)
                .allowsHitTesting(false)
        } else if p >= 0.999 {
            content()
                .frame(width: totalW, height: safeH, alignment: .topLeading)
        } else {
            let dir: CGFloat = edge == .leading ? -1 : 1
            let slideX = dir * (1 - p) * (totalW + 12)
            let slotGrip = Double(sin(p * .pi) * 0.24 + p * 0.10)
            ZStack(alignment: edge == .leading ? .leading : .trailing) {
                content()
                    .frame(width: totalW, height: safeH, alignment: .topLeading)
                    .offset(x: slideX)
                LinearGradient(
                    colors: [
                        Color.black.opacity(slotGrip),
                        Color.black.opacity(slotGrip * 0.28),
                        Color.clear
                    ],
                    startPoint: edge == .leading ? .leading : .trailing,
                    endPoint: edge == .leading ? .trailing : .leading
                )
                .frame(width: 12, height: safeH)
                .allowsHitTesting(false)
            }
            .frame(width: totalW, height: safeH, alignment: .topLeading)
            .clipShape(ACSlotClipShape(edge: edge))
            .allowsHitTesting(p > 0.85)
        }
    }
}

struct ACPaperGatefoldModifier: ViewModifier, Animatable {
    var progress: CGFloat
    let edge: HorizontalEdge
    var tornMargin: CGFloat = 0
    var slideWidth: CGFloat = 340

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = max(0, min(1, progress))
        if p >= 0.999 {
            content
        } else {
            let dir: CGFloat = edge == .leading ? -1 : 1
            let slideX = dir * (1 - p) * (slideWidth + tornMargin + 16)
            let slotAlpha = Double(sin(p * .pi) * 0.22)
            content
                .offset(x: slideX)
                .overlay(alignment: edge == .leading ? .leading : .trailing) {
                    if p > 0.01 {
                        LinearGradient(
                            colors: [Color.black.opacity(slotAlpha), Color.clear],
                            startPoint: edge == .leading ? .leading : .trailing,
                            endPoint: edge == .leading ? .trailing : .leading
                        )
                        .frame(width: 12)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                    }
                }
                .clipShape(ACSlotClipShape(edge: edge))
                .opacity(min(1, Double(p) * 5.0))
        }
    }
}

struct ACSpotIllustration: View {
    let kind: ACSpotKind
    var height: CGFloat = 104

    var body: some View {
        switch kind {
        case .emptyPage:
            ACSpriteLoopView(kind: .pages, height: height, fps: 5.0)
        case .emptyLibrary:
            ACSignalArtwork(kind: .stack, height: height)
        case .blindBox:
            ACSpriteLoopView(kind: .birds, height: height, fps: 5.5)
        case .archiveCrane:
            ACSpriteLoopView(kind: .leap, height: height, fps: 5.5)
        }
    }
}

struct ACStampPressStyle: ButtonStyle {
    var depth: CGFloat = 2
    #if os(iOS)
    var haptic: UIImpactFeedbackGenerator.FeedbackStyle? = .light
    #endif
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(x: configuration.isPressed ? depth : 0, y: configuration.isPressed ? depth : 0)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(ACPaperMotion.stampPress, value: configuration.isPressed)
            #if os(iOS)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed, let style = haptic {
                    UIImpactFeedbackGenerator(style: style).impactOccurred()
                }
            }
            #endif
    }
}

struct ACChamferedShape: Shape {
    var chamfer: CGFloat = 12
    func path(in rect: CGRect) -> Path {
        let c = min(chamfer, min(rect.width, rect.height) * 0.45)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
        p.closeSubpath()
        return p
    }
}

struct ACScallopedTicketShape: Shape {
    var cornerNotch: CGFloat = 5
    var splitNotch: CGFloat = 5
    var splitRatio: CGFloat? = nil

    func path(in rect: CGRect) -> Path {
        let c = min(cornerNotch, min(rect.width, rect.height) * 0.22)
        let s = min(splitNotch, rect.height * 0.22)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
        if let ratio = splitRatio {
            let sx = rect.minX + rect.width * ratio
            p.addLine(to: CGPoint(x: sx - s, y: rect.minY))
            p.addArc(center: CGPoint(x: sx, y: rect.minY), radius: s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        }
        p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX, y: rect.minY), radius: c, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
        p.addArc(center: CGPoint(x: rect.maxX, y: rect.maxY), radius: c, startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
        if let ratio = splitRatio {
            let sx = rect.minX + rect.width * ratio
            p.addLine(to: CGPoint(x: sx + s, y: rect.maxY))
            p.addArc(center: CGPoint(x: sx, y: rect.maxY), radius: s, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
        }
        p.addLine(to: CGPoint(x: rect.minX + c, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX, y: rect.maxY), radius: c, startAngle: .degrees(0), endAngle: .degrees(270), clockwise: true)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
        p.addArc(center: CGPoint(x: rect.minX, y: rect.minY), radius: c, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        p.closeSubpath()
        return p
    }
}

struct ACBookmarkRibbonShape: Shape {
    var notchDepth: CGFloat = 10
    func path(in rect: CGRect) -> Path {
        let d = min(notchDepth, rect.height * 0.45)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - d))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct ACDogEarCorner: View {
    var size: CGFloat = 14
    var curled: Bool = false
    var accentFlip: Bool = false

    var body: some View {
        let s: CGFloat = curled ? size * 1.45 : size
        ZStack(alignment: .bottomTrailing) {
            Path { p in
                p.move(to: CGPoint(x: s, y: 0))
                p.addLine(to: CGPoint(x: s, y: s))
                p.addLine(to: CGPoint(x: 0, y: s))
                p.closeSubpath()
            }
            .fill(Color.black.opacity(curled ? 0.24 : 0.14))
            Path { p in
                p.move(to: CGPoint(x: 0, y: s))
                p.addLine(to: CGPoint(x: s, y: 0))
                p.addLine(to: CGPoint(x: 0, y: 0))
                p.closeSubpath()
            }
            .fill(accentFlip && curled ? Color.acPink : Color.rail)
            .overlay {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: s))
                    p.addLine(to: CGPoint(x: s, y: 0))
                    p.addLine(to: CGPoint(x: 0, y: 0))
                    p.closeSubpath()
                }
                .stroke(accentFlip && curled ? ACPalette.pureCarbon.opacity(0.75) : Color.ink.opacity(0.65), lineWidth: 1)
            }
        }
        .frame(width: s, height: s)
        .animation(ACPaperMotion.ticketTug, value: curled)
        .allowsHitTesting(false)
    }
}

struct ACStackedSheetModifier: ViewModifier {
    var layers: Int = 2
    var step: CGFloat = 3.5

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    ForEach((1...max(1, layers)).reversed(), id: \.self) { idx in
                        Rectangle()
                            .fill(idx == layers ? Color.rail : Color.canvas)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(idx == 1 ? 0.72 : 0.45), lineWidth: 1.2))
                            .offset(x: CGFloat(idx) * step, y: CGFloat(idx) * step)
                    }
                }
            }
    }
}

extension View {
    func acStackedSheet(layers: Int = 2, step: CGFloat = 3.5) -> some View {
        modifier(ACStackedSheetModifier(layers: layers, step: step))
    }
}

struct ACTornPaperShape: Shape {
    var seed: UInt32 = 0x71A3C91F
    var tearRight: Bool = true
    var tearLeft: Bool = false
    var tearHorizontal: Bool = true
    var jagDepth: CGFloat = 5.5

    func path(in rect: CGRect) -> Path {
        guard rect.width > 4, rect.height > 4 else { return Path(rect) }
        var s = seed == 0 ? 0x71A3C91F : seed
        func nextUnit() -> CGFloat {
            s = s &* 1664525 &+ 1013904223
            return CGFloat((s >> 16) & 0xFFFF) / 65535.0
        }
        var p = Path()
        let leftBase = rect.minX + (tearLeft ? jagDepth * 0.65 : 0)
        let rightBase = rect.maxX - (tearRight ? jagDepth * 0.65 : 0)

        p.move(to: CGPoint(x: leftBase, y: rect.minY))

        if tearHorizontal {
            let topSteps = max(6, Int(rect.width / 14))
            for i in 1..<topSteps {
                let x = leftBase + (rightBase - leftBase) * CGFloat(i) / CGFloat(topSteps)
                let dy = (nextUnit() - 0.5) * 1.6
                p.addLine(to: CGPoint(x: x, y: rect.minY + max(0, dy)))
            }
        }
        p.addLine(to: CGPoint(x: rightBase, y: rect.minY))

        if tearRight {
            let steps = max(7, Int(rect.height / 3.8))
            var drift: CGFloat = 0
            for i in 1..<steps {
                let t = CGFloat(i) / CGFloat(steps)
                let y = rect.minY + rect.height * t
                drift = drift * 0.45 + (nextUnit() - 0.45) * jagDepth
                let micro = (nextUnit() - 0.5) * 2.4
                let x = min(rect.maxX, max(rect.maxX - jagDepth * 1.45, rightBase + drift + micro))
                p.addLine(to: CGPoint(x: x, y: y))
            }
            p.addLine(to: CGPoint(x: rightBase - nextUnit() * 2.2, y: rect.maxY))
        } else {
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }

        if tearHorizontal {
            let botSteps = max(6, Int(rect.width / 14))
            for i in (1..<botSteps).reversed() {
                let x = leftBase + (rightBase - leftBase) * CGFloat(i) / CGFloat(botSteps)
                let dy = (nextUnit() - 0.5) * 1.8
                p.addLine(to: CGPoint(x: x, y: rect.maxY - max(0, dy)))
            }
        }
        p.addLine(to: CGPoint(x: leftBase, y: rect.maxY))

        if tearLeft {
            let steps = max(7, Int(rect.height / 3.8))
            var drift: CGFloat = 0
            for i in (1..<steps).reversed() {
                let t = CGFloat(i) / CGFloat(steps)
                let y = rect.minY + rect.height * t
                drift = drift * 0.45 + (nextUnit() - 0.55) * jagDepth
                let micro = (nextUnit() - 0.5) * 2.4
                let x = max(rect.minX, min(rect.minX + jagDepth * 1.45, leftBase + drift + micro))
                p.addLine(to: CGPoint(x: x, y: y))
            }
        }

        p.closeSubpath()
        return p
    }
}

struct ACTornPaperBackground: View {
    var fill: Color = .acPink
    var stripStyle: ACTornStripStyle? = nil
    var seed: UInt32 = 0x71A3C91F
    var tearRight: Bool = true
    var tearLeft: Bool = false
    var animatedTear: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var resolvedStyle: ACTornStripStyle {
        if let stripStyle { return stripStyle }
        if fill == .acPink { return .pink }
        return colorScheme == .dark ? .light : .dark
    }

    var body: some View {
        let flipX: CGFloat = (seed & 1) == 0 ? 1 : -1
        let flipY: CGFloat = (seed & 2) == 0 ? 1 : -1
        let caps = EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22)
        Group {
            #if os(macOS)
            if let img = ACPrintAssets.tornStrip(resolvedStyle) {
                Image(nsImage: img)
                    .resizable(capInsets: caps, resizingMode: .stretch)
                    .interpolation(.high)
                    .scaleEffect(x: flipX, y: flipY)
                    .padding(.horizontal, -7)
                    .padding(.vertical, -5)
            } else {
                fallbackShape
            }
            #else
            if let img = ACPrintAssets.tornStrip(resolvedStyle) {
                Image(uiImage: img)
                    .resizable(capInsets: caps, resizingMode: .stretch)
                    .interpolation(.high)
                    .scaleEffect(x: flipX, y: flipY)
                    .padding(.horizontal, -7)
                    .padding(.vertical, -5)
            } else {
                fallbackShape
            }
            #endif
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.44 : 0.18), radius: 3.5, x: 1, y: 2)
    }

    private var fallbackShape: some View {
        ACTornPaperShape(seed: seed, tearRight: tearRight, tearLeft: tearLeft, jagDepth: 5.5)
            .fill(fill)
    }
}

struct ACTornVerticalEdgeView: View {
    var flippedHorizontal: Bool = false
    var invertedY: Bool = false
    var castShadow: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        Group {
            #if os(macOS)
            if let img = ACPrintAssets.tornVerticalEdge(dark: dark) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaleEffect(x: flippedHorizontal ? -1 : 1, y: invertedY ? -1 : 1)
            }
            #else
            if let img = ACPrintAssets.tornVerticalEdge(dark: dark) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaleEffect(x: flippedHorizontal ? -1 : 1, y: invertedY ? -1 : 1)
            }
            #endif
        }
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.26),
                    .init(color: .black, location: 1)
                ],
                startPoint: flippedHorizontal ? .trailing : .leading,
                endPoint: flippedHorizontal ? .leading : .trailing
            )
        }
        .shadow(
            color: castShadow ? .black.opacity(dark ? 0.56 : 0.22) : .clear,
            radius: castShadow ? 10 : 0,
            x: castShadow ? (flippedHorizontal ? -5 : 5) : 0,
            y: 0
        )
        .allowsHitTesting(false)
    }
}

struct ACWildScribbleUnderline: View {
    var color: Color = .acPink
    var seed: UInt32 = 0x91E2A7C5
    var lineWidth: CGFloat = 2.4

    var body: some View {
        let pad: CGFloat = ceil(lineWidth + 3.5)
        Canvas { ctx, size in
            let w = size.width - pad * 2
            let h = size.height - pad * 2
            guard w > 6, h > 2 else { return }
            ctx.translateBy(x: pad, y: pad)
            var s = seed == 0 ? 0x91E2A7C5 : seed
            func unit() -> CGFloat {
                s = s &* 1664525 &+ 1013904223
                return CGFloat((s >> 16) & 0xFFFF) / 65535.0
            }
            let midY = h * 0.52
            let steps = max(6, Int(w / 16))
            var primary = Path()
            primary.move(to: CGPoint(x: -1.5, y: midY + (unit() - 0.5) * 2.2))
            for i in 1...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let x = -1.5 + (w + 3.0) * t
                let arch = sin(t * .pi) * -1.4
                let y = midY + arch + (unit() - 0.5) * 2.6
                primary.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.stroke(primary, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))

            var second = Path()
            let startX = w * (0.06 + unit() * 0.08)
            let endX = w * (0.82 + unit() * 0.14)
            let subSteps = max(4, steps - 2)
            second.move(to: CGPoint(x: endX, y: midY + 1.2 + (unit() - 0.5) * 1.8))
            for i in 1...subSteps {
                let t = CGFloat(i) / CGFloat(subSteps)
                let x = endX - (endX - startX) * t
                let y = midY + 1.5 + (unit() - 0.5) * 2.8
                second.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.stroke(second, with: .color(color.opacity(0.82)), style: StrokeStyle(lineWidth: max(1.1, lineWidth * 0.58), lineCap: .round, lineJoin: .round))
        }
        .padding(-pad)
        .allowsHitTesting(false)
    }
}

struct ACWildChalkFrame: View {
    var color: Color = .ink
    var seed: UInt32 = 0x5C3A7F19
    var lineWidth: CGFloat = 1.45
    var overshoot: CGFloat = 4.5

    var body: some View {
        let pad: CGFloat = ceil(overshoot + lineWidth + 3.5)
        Canvas { ctx, size in
            let w = size.width - pad * 2
            let h = size.height - pad * 2
            guard w > 12, h > 12 else { return }
            ctx.translateBy(x: pad, y: pad)
            var s = seed == 0 ? 0x5C3A7F19 : seed
            func jitter(_ amp: CGFloat) -> CGFloat {
                s = s &* 1664525 &+ 1013904223
                return (CGFloat((s >> 16) & 0xFFFF) / 65535.0 - 0.5) * 2 * amp
            }
            let o = overshoot
            var p = Path()

            p.move(to: CGPoint(x: -o * 0.6, y: jitter(1.6)))
            p.addQuadCurve(to: CGPoint(x: w + o, y: jitter(1.8)), control: CGPoint(x: w * 0.52, y: jitter(2.2)))

            p.move(to: CGPoint(x: w + jitter(1.4), y: -o * 0.5))
            p.addQuadCurve(to: CGPoint(x: w + jitter(1.8), y: h + o * 0.8), control: CGPoint(x: w + jitter(2.2), y: h * 0.48))

            p.move(to: CGPoint(x: w + o * 0.7, y: h + jitter(1.6)))
            p.addQuadCurve(to: CGPoint(x: -o * 0.9, y: h + jitter(1.8)), control: CGPoint(x: w * 0.46, y: h + jitter(2.2)))

            p.move(to: CGPoint(x: jitter(1.5), y: h + o * 0.6))
            p.addQuadCurve(to: CGPoint(x: jitter(1.6), y: -o * 0.8), control: CGPoint(x: jitter(2.0), y: h * 0.54))

            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))

            var accentPass = Path()
            accentPass.move(to: CGPoint(x: w * 0.68, y: h + jitter(1.2)))
            accentPass.addLine(to: CGPoint(x: w + o * 0.5, y: h + jitter(1.4)))
            accentPass.move(to: CGPoint(x: -o * 0.3, y: h * 0.14))
            accentPass.addLine(to: CGPoint(x: jitter(1.2), y: -o * 0.4))
            ctx.stroke(accentPass, with: .color(color.opacity(0.55)), style: StrokeStyle(lineWidth: max(0.85, lineWidth * 0.62), lineCap: .round))
        }
        .padding(-pad)
        .allowsHitTesting(false)
    }
}

struct ACWildCrossMark: View {
    var color: Color = .ink
    var seed: UInt32 = 0x31F8B207
    var lineWidth: CGFloat = 1.5

    var body: some View {
        let pad: CGFloat = ceil(lineWidth + 3.0)
        Canvas { ctx, size in
            let w = size.width - pad * 2
            let h = size.height - pad * 2
            guard w > 2, h > 2 else { return }
            ctx.translateBy(x: pad, y: pad)
            var s = seed == 0 ? 0x31F8B207 : seed
            func jitter(_ amp: CGFloat) -> CGFloat {
                s = s &* 1664525 &+ 1013904223
                return (CGFloat((s >> 16) & 0xFFFF) / 65535.0 - 0.5) * 2 * amp
            }
            var p = Path()
            p.move(to: CGPoint(x: jitter(1.5), y: jitter(1.5)))
            p.addQuadCurve(to: CGPoint(x: w + jitter(1.5), y: h + jitter(1.5)), control: CGPoint(x: w * 0.5 + jitter(2), y: h * 0.5 + jitter(2)))
            p.move(to: CGPoint(x: w + jitter(1.5), y: jitter(1.5)))
            p.addQuadCurve(to: CGPoint(x: jitter(1.5), y: h + jitter(1.5)), control: CGPoint(x: w * 0.5 + jitter(2), y: h * 0.5 + jitter(2)))
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [6, 4.5]))
        }
        .padding(-pad)
        .allowsHitTesting(false)
    }
}

struct ACDoubleRule: View {
    var color: Color = .ink
    var body: some View {
        VStack(spacing: 2.5) {
            Rectangle().fill(color.opacity(0.90)).frame(height: 2)
            Rectangle().fill(color.opacity(0.45)).frame(height: 0.75)
        }
    }
}

struct ACPerforation: View {
    var axis: Axis = .vertical
    var color: Color = .ink
    var opacity: Double = 0.28
    var body: some View {
        GeometryReader { geo in
            Path { p in
                if axis == .vertical {
                    p.move(to: CGPoint(x: geo.size.width / 2, y: 0))
                    p.addLine(to: CGPoint(x: geo.size.width / 2, y: geo.size.height))
                } else {
                    p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
            }
            .stroke(color.opacity(opacity), style: StrokeStyle(lineWidth: 1, dash: [3, 3.5]))
        }
        .frame(width: axis == .vertical ? 2 : nil, height: axis == .horizontal ? 2 : nil)
    }
}

struct ACCropMark: View {
    var size: CGFloat = 9
    var color: Color = .ink
    var opacity: Double = 0.42
    var body: some View {
        Canvas { ctx, s in
            let cx = s.width / 2
            let cy = s.height / 2
            var p = Path()
            p.move(to: CGPoint(x: cx, y: 0))
            p.addLine(to: CGPoint(x: cx, y: s.height))
            p.move(to: CGPoint(x: 0, y: cy))
            p.addLine(to: CGPoint(x: s.width, y: cy))
            ctx.stroke(p, with: .color(color.opacity(opacity)), lineWidth: 0.9)
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

struct ACWornInkOverlay: View {
    var seed: UInt32 = 0x7A21F9B3
    var opacity: Double = 0.14
    var body: some View {
        Canvas { ctx, size in
            var s = seed
            let area = Int(size.width * size.height)
            let count = min(140, max(24, area / 240))
            for _ in 0..<count {
                s = s &* 1664525 &+ 1013904223
                let rx = CGFloat(s & 0xFFFF) / 65535.0 * size.width
                s = s &* 1664525 &+ 1013904223
                let ry = CGFloat(s & 0xFFFF) / 65535.0 * size.height
                s = s &* 1664525 &+ 1013904223
                let rw = 0.7 + CGFloat(s & 0xFF) / 255.0 * 1.4
                let rh = 0.7 + CGFloat((s >> 8) & 0xFF) / 255.0 * 0.9
                let rect = CGRect(x: rx, y: ry, width: rw, height: rh)
                ctx.fill(Path(rect), with: .color(Color.canvas.opacity(opacity)))
            }
        }
        .allowsHitTesting(false)
    }
}

struct ACKnockoutStamp: View {
    let text: String
    var accent: Bool = false
    var size: CGFloat = 10.5
    var body: some View {
        Text(text)
            .font(ACFont.tech(size, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(accent ? ACPalette.onAccent : Color.canvas)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background {
                ZStack {
                    Rectangle().fill(accent ? ACPalette.accentFill : Color.ink)
                    ACWornInkOverlay(seed: accent ? 0x33D4A109 : 0x91B2C3D4, opacity: accent ? 0.08 : 0.14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: ACRadius.sharp))
    }
}

enum ACHandKind {
    case blindBox
    case library
    case stickers
    case settings
    case pageDoc
    case plus
    case swap
}

struct ACHandShape: Shape {
    let kind: ACHandKind
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let x: (CGFloat) -> CGFloat = { rect.minX + $0 * w / 24 }
        let y: (CGFloat) -> CGFloat = { rect.minY + $0 * h / 24 }
        var p = Path()
        switch kind {
        case .blindBox:
            p.move(to: CGPoint(x: x(4.2), y: y(8.2)))
            p.addLine(to: CGPoint(x: x(12.0), y: y(4.0)))
            p.addLine(to: CGPoint(x: x(19.8), y: y(8.2)))
            p.addLine(to: CGPoint(x: x(19.6), y: y(16.6)))
            p.addLine(to: CGPoint(x: x(12.0), y: y(20.4)))
            p.addLine(to: CGPoint(x: x(4.4), y: y(16.6)))
            p.closeSubpath()
            p.move(to: CGPoint(x: x(4.4), y: y(8.4)))
            p.addLine(to: CGPoint(x: x(12.0), y: y(12.2)))
            p.addLine(to: CGPoint(x: x(19.6), y: y(8.4)))
            p.move(to: CGPoint(x: x(12.0), y: y(12.2)))
            p.addLine(to: CGPoint(x: x(12.0), y: y(20.2)))
        case .library:
            p.move(to: CGPoint(x: x(5.2), y: y(4.8)))
            p.addLine(to: CGPoint(x: x(5.0), y: y(19.4)))
            p.addLine(to: CGPoint(x: x(9.2), y: y(19.4)))
            p.addLine(to: CGPoint(x: x(9.4), y: y(4.8)))
            p.closeSubpath()
            p.move(to: CGPoint(x: x(11.4), y: y(6.2)))
            p.addLine(to: CGPoint(x: x(11.4), y: y(19.4)))
            p.addLine(to: CGPoint(x: x(15.2), y: y(19.4)))
            p.addLine(to: CGPoint(x: x(15.2), y: y(6.2)))
            p.closeSubpath()
            p.move(to: CGPoint(x: x(17.0), y: y(7.4)))
            p.addLine(to: CGPoint(x: x(19.8), y: y(19.2)))
        case .stickers:
            p.move(to: CGPoint(x: x(5.0), y: y(5.2)))
            p.addLine(to: CGPoint(x: x(19.0), y: y(5.0)))
            p.addLine(to: CGPoint(x: x(19.0), y: y(13.8)))
            p.addLine(to: CGPoint(x: x(13.8), y: y(19.0)))
            p.addLine(to: CGPoint(x: x(5.2), y: y(19.0)))
            p.closeSubpath()
            p.move(to: CGPoint(x: x(13.6), y: y(18.8)))
            p.addQuadCurve(to: CGPoint(x: x(13.8), y: y(13.8)), control: CGPoint(x: x(13.5), y: y(15.6)))
            p.addQuadCurve(to: CGPoint(x: x(18.8), y: y(13.8)), control: CGPoint(x: x(16.2), y: y(13.6)))
        case .settings:
            p.move(to: CGPoint(x: x(4.2), y: y(8.0)))
            p.addLine(to: CGPoint(x: x(19.8), y: y(8.0)))
            p.move(to: CGPoint(x: x(4.2), y: y(16.0)))
            p.addLine(to: CGPoint(x: x(19.8), y: y(16.0)))
            p.addEllipse(in: CGRect(x: x(7.2), y: y(5.8), width: w * 4.4 / 24, height: h * 4.4 / 24))
            p.addEllipse(in: CGRect(x: x(13.0), y: y(13.8), width: w * 4.4 / 24, height: h * 4.4 / 24))
        case .pageDoc:
            p.move(to: CGPoint(x: x(6.2), y: y(4.4)))
            p.addLine(to: CGPoint(x: x(15.2), y: y(4.4)))
            p.addLine(to: CGPoint(x: x(18.0), y: y(7.4)))
            p.addLine(to: CGPoint(x: x(18.0), y: y(19.6)))
            p.addLine(to: CGPoint(x: x(6.2), y: y(19.6)))
            p.closeSubpath()
            p.move(to: CGPoint(x: x(9.2), y: y(11.0)))
            p.addLine(to: CGPoint(x: x(15.0), y: y(11.0)))
            p.move(to: CGPoint(x: x(9.2), y: y(14.8)))
            p.addLine(to: CGPoint(x: x(13.4), y: y(14.8)))
        case .plus:
            p.move(to: CGPoint(x: x(12.0), y: y(5.2)))
            p.addLine(to: CGPoint(x: x(12.0), y: y(18.8)))
            p.move(to: CGPoint(x: x(5.2), y: y(12.0)))
            p.addLine(to: CGPoint(x: x(18.8), y: y(12.0)))
        case .swap:
            p.move(to: CGPoint(x: x(5.5), y: y(9.0)))
            p.addLine(to: CGPoint(x: x(18.5), y: y(9.0)))
            p.move(to: CGPoint(x: x(15.2), y: y(6.0)))
            p.addLine(to: CGPoint(x: x(18.5), y: y(9.0)))
            p.addLine(to: CGPoint(x: x(15.2), y: y(12.0)))
            p.move(to: CGPoint(x: x(18.5), y: y(15.0)))
            p.addLine(to: CGPoint(x: x(5.5), y: y(15.0)))
            p.move(to: CGPoint(x: x(8.8), y: y(12.0)))
            p.addLine(to: CGPoint(x: x(5.5), y: y(15.0)))
            p.addLine(to: CGPoint(x: x(8.8), y: y(18.0)))
        }
        return p
    }
}

struct ACHandIcon: View {
    let kind: ACHandKind
    var size: CGFloat = 17
    var lineWidth: CGFloat = 1.75
    var active: Bool = false
    var hovered: Bool = false
    var inverted: Bool = false
    var strokeColor: Color? = nil

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.acPink)
                .frame(width: size * 0.62, height: size * 0.62)
                .opacity(active ? 0.92 : (hovered ? 0.84 : 0))
                .offset(x: active || hovered ? 3 : 0, y: active || hovered ? 3 : 0)
            ACHandShape(kind: kind)
                .stroke(
                    strokeColor ?? (inverted ? Color.canvas : (active || hovered ? Color.ink : Color.ink.opacity(0.76))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                )
        }
        .frame(width: size, height: size)
        .animation(ACPaperMotion.ticketTug, value: active)
        .animation(ACPaperMotion.ticketTug, value: hovered)
    }
}

struct ACHandEmptyPageView: View {
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            ACSpriteLoopView(kind: .pages, height: 118, fps: 5.0)
                .offset(y: hovered ? -2 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle())
        .onHover { hovered = $0 }
        .animation(ACPaperMotion.ticketTug, value: hovered)
    }
}

struct ACBrushCheckView: View {
    var size: CGFloat = 16
    var animated: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @State private var shown = false

    var body: some View {
        let dark = colorScheme == .dark
        Group {
            #if os(macOS)
            if let img = ACPrintAssets.brushCheck(dark: dark) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.72, weight: .bold))
                    .foregroundStyle(Color.acPink)
            }
            #else
            if let img = ACPrintAssets.brushCheck(dark: dark) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.72, weight: .bold))
                    .foregroundStyle(Color.acPink)
            }
            #endif
        }
        .frame(width: size, height: size)
        .blendMode(dark ? .normal : .multiply)
        .scaleEffect(!animated || shown ? 1 : 0.45)
        .opacity(!animated || shown ? 1 : 0)
        .onAppear {
            guard animated, !shown else { return }
            withAnimation(.spring(response: 0.24, dampingFraction: 0.62)) {
                shown = true
            }
        }
        .allowsHitTesting(false)
    }
}

struct ACPressSpinner: View {
    var size: CGFloat = 14
    @State private var phase = false

    var body: some View {
        ZStack {
            ACCropMark(size: size, color: Color.ink, opacity: 0.80)
                .rotationEffect(.degrees(phase ? 180 : 0))
            Rectangle()
                .fill(Color.acPink)
                .frame(width: max(3, size * 0.28), height: max(3, size * 0.28))
                .scaleEffect(phase ? 1.15 : 0.65)
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
    }
}

struct ACSoftPaperMist: View {
    var tint: Color = .canvas
    var spread: CGFloat = 20
    var centerOpacity: Double = 0.78

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width + spread * 2)
            let h = max(1, geo.size.height + spread * 2)
            let base: CGFloat = 100
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: tint.opacity(centerOpacity), location: 0.0),
                            .init(color: tint.opacity(centerOpacity * 0.62), location: 0.42),
                            .init(color: tint.opacity(centerOpacity * 0.20), location: 0.72),
                            .init(color: .clear, location: 1.0)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: base * 0.5
                    )
                )
                .frame(width: base, height: base)
                .scaleEffect(x: w / base, y: h / base)
                .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
        }
        .allowsHitTesting(false)
    }
}

enum ACFeedbackVisual: Equatable {
    case birdsCheck
    case eyeLoop
    case pagesFile(String)
    case birdsCount(Int)
    case error(String)
}

struct ACDispatchToastView: View {
    let visual: ACFeedbackVisual
    @State private var eyePulse = false

    var body: some View {
        Group {
            switch visual {
            case .birdsCheck:
                ZStack(alignment: .bottomTrailing) {
                    ACSpriteLoopView(kind: .birds, height: 56, fps: 6.5, echoOnHover: false)
                    ACBrushCheckView(size: 16, animated: true)
                        .offset(x: 2, y: 2)
                }
            case .eyeLoop:
                ACSpriteLoopView(kind: .eye, height: 50, fps: 6.0, echoOnHover: false)
                    .scaleEffect(eyePulse ? 1.04 : 0.96)
                    .opacity(eyePulse ? 1.0 : 0.84)
                    .onAppear {
                        withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: true)) {
                            eyePulse = true
                        }
                    }
            case .birdsCount(let n):
                HStack(alignment: .bottom, spacing: 2) {
                    ACSpriteLoopView(kind: .birds, height: 54, fps: 6.5, echoOnHover: false)
                    Text("+\(n)")
                        .font(ACFont.tech(12, weight: .bold))
                        .foregroundStyle(Color.acPink)
                        .padding(.bottom, 5)
                }
            case .pagesFile(let name):
                HStack(alignment: .center, spacing: 6) {
                    ACSpriteLoopView(kind: .pages, height: 44, fps: 6.0, echoOnHover: false)
                    Text(name)
                        .font(ACFont.tech(11, weight: .semibold))
                        .foregroundStyle(Color.ink.opacity(0.76))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 200, alignment: .leading)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background { ACSoftPaperMist(spread: 22, centerOpacity: 0.78) }
            case .error(let message):
                HStack(alignment: .center, spacing: 8) {
                    Rectangle()
                        .fill(Color.acPink)
                        .frame(width: 2.5)
                    Text(message)
                        .font(ACFont.tech(11.5, weight: .semibold))
                        .foregroundStyle(Color.acPink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 280, alignment: .trailing)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background { ACSoftPaperMist(spread: 22, centerOpacity: 0.84) }
            }
        }
    }
}

struct ACClipboardClipBanner: View {
    let urlString: String
    let actionLabel: String
    let onClip: () -> Void
    let onDismiss: () -> Void

    private var displayHost: String {
        guard let host = URL(string: urlString)?.host, !host.isEmpty else {
            return String(urlString.prefix(32))
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.acPink)
                Text(displayHost)
                    .font(ACFont.tech(11.5, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 180, alignment: .leading)
                Button(action: onClip) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.acPink)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth: 1.0))
                .help(actionLabel)
                .accessibilityLabel(actionLabel)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(Color.ink.opacity(0.56))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.bottom, 9)
            .overlay(alignment: .bottom) {
                ACBrushUnderlineView(height: 5, animatedDraw: true)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background { ACSoftPaperMist(spread: 22, centerOpacity: 0.80) }
    }
}

struct ACPrintSheetHeader: View {
    var code: String = ""
    let title: String
    var collage: ACCollageKind? = nil
    var onClose: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                ACPosterTitle(text: title, size: 22, animateOverprint: false)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.ink)
                            .frame(width: 28, height: 28)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32), lineWidth: 1))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .padding(-8)
                    .buttonStyle(ACStampPressStyle(depth: 1.2))
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("sheetClose")
                }
            }
            ACDoubleRule()
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }
}

extension Font {
    static func poster(_ size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
}

struct ACPosterTitle: View {
    let text: String
    var size: CGFloat = 44
    var weight: Font.Weight = .heavy
    var color: Color = Color.ink
    var onDarkSurface: Bool? = nil
    var animateOverprint: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var echoOffset: CGFloat = 0
    @State private var echoOpacity: Double = 0
    @State private var showEcho: Bool = false
    @State private var echoToken = UUID()

    private var accentColor: Color {
        let dark = onDarkSurface ?? (colorScheme == .dark)
        let rgb = dark ? ACPalette.magentaDark : ACPalette.magentaLight
        return Color(red: rgb.0, green: rgb.1, blue: rgb.2)
    }

    var body: some View {
        let lineLead = max(-1.5, -size * 0.02)
        ZStack(alignment: .leading) {
            if showEcho {
                Text(text)
                    .font(.poster(size, weight: weight))
                    .tracking(-size * 0.044)
                    .lineSpacing(lineLead)
                    .foregroundStyle(accentColor)
                    .opacity(echoOpacity * 0.36)
                    .offset(x: -echoOffset * 1.4, y: echoOffset * 0.35)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Text(text)
                    .font(.poster(size, weight: weight))
                    .tracking(-size * 0.044)
                    .lineSpacing(lineLead)
                    .foregroundStyle(accentColor)
                    .opacity(echoOpacity * 0.64)
                    .offset(x: -echoOffset * 0.7, y: echoOffset * 0.18)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.poster(size, weight: weight))
                .tracking(-size * 0.044)
                .lineSpacing(lineLead)
                .foregroundStyle(color)
        }
        .onAppear { triggerOverprint() }
    }

    private func triggerOverprint() {
        guard animateOverprint, !reduceMotion else {
            showEcho = false
            return
        }
        let token = UUID()
        echoToken = token
        showEcho = true
        echoOffset = 4.5
        echoOpacity = 0.85
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.28)) {
                echoOffset = 0
                echoOpacity = 0
            } completion: {
                if echoToken == token { showEcho = false }
            }
        }
    }
}

struct ACSpriteLoopView: View {
    let kind: ACSpriteAnimationKind
    var height: CGFloat = 112
    var fps: Double = 5.5
    var paused: Bool = false
    var onDarkSurface: Bool? = nil
    var echoOnHover: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var isVisible = false
    @State private var settle: CGFloat = 0
    @State private var showEcho = false
    @State private var echoToken = UUID()

    var body: some View {
        let dark = onDarkSurface ?? (colorScheme == .dark)
        let rate = max(1.0, fps)
        let interval = 1.0 / rate
        let active = !paused && !reduceMotion && isVisible
        let shift = settle * 7.0 + (hovering ? 3.5 : 0)
        let echoOp = Double(min(1, settle * 0.45 + (hovering ? 0.28 : 0)))
        let renderEcho = showEcho || (echoOnHover && hovering && !reduceMotion)
        Group {
            if active {
                TimelineView(.periodic(from: .distantPast, by: interval)) { context in
                    let idx = Int(floor(context.date.timeIntervalSinceReferenceDate * rate)) & 3
                    spriteComposite(index: idx, dark: dark, renderEcho: renderEcho, echoOp: echoOp, shift: shift)
                }
            } else {
                spriteComposite(index: 0, dark: dark, renderEcho: renderEcho, echoOp: echoOp, shift: shift)
            }
        }
        .frame(height: height)
        .onHover { inside in
            guard echoOnHover, !reduceMotion else { return }
            withAnimation(ACPaperMotion.ticketTug) { hovering = inside }
        }
        .onAppear {
            isVisible = true
            guard !reduceMotion else {
                settle = 0
                showEcho = false
                return
            }
            let token = UUID()
            echoToken = token
            showEcho = true
            settle = 1
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.44, dampingFraction: 0.78)) {
                    settle = 0
                } completion: {
                    if echoToken == token { showEcho = false }
                }
            }
        }
        .onDisappear {
            isVisible = false
            hovering = false
        }
    }

    @ViewBuilder
    private func spriteComposite(index: Int, dark: Bool, renderEcho: Bool, echoOp: Double, shift: CGFloat) -> some View {
        ZStack {
            if renderEcho {
                frameView(index: index, dark: dark)
                    .opacity(echoOp)
                    .offset(x: -shift, y: shift * 0.25)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            frameView(index: index, dark: dark)
        }
    }

    @ViewBuilder
    private func frameView(index: Int, dark: Bool) -> some View {
        #if os(macOS)
        if let img = ACPrintAssets.animFrame(kind, index: index, dark: dark) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
                .blendMode(dark ? .normal : .multiply)
        }
        #else
        if let img = ACPrintAssets.animFrame(kind, index: index, dark: dark) {
            Image(uiImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
                .blendMode(dark ? .normal : .multiply)
        }
        #endif
    }
}

struct ACSignalArtwork: View {
    let kind: ACSignalKind
    var height: CGFloat = 104
    var onDarkSurface: Bool? = nil
    var animateEntry: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settle: CGFloat = 0
    @State private var showEcho = false
    @State private var echoToken = UUID()

    var body: some View {
        let dark = onDarkSurface ?? (colorScheme == .dark)
        ZStack {
            if showEcho {
                artImage(dark: dark)
                    .opacity(Double(settle * 0.42))
                    .offset(x: -settle * 7, y: settle * 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            artImage(dark: dark)
                .scaleEffect(!animateEntry || reduceMotion ? 1 : (1 - settle * 0.06))
                .opacity(!animateEntry || reduceMotion ? 1 : Double(1 - settle * 0.35))
        }
        .frame(height: height)
        .onAppear {
            guard animateEntry, !reduceMotion else {
                settle = 0
                showEcho = false
                return
            }
            let token = UUID()
            echoToken = token
            showEcho = true
            settle = 1
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                    settle = 0
                } completion: {
                    if echoToken == token { showEcho = false }
                }
            }
        }
    }

    @ViewBuilder
    private func artImage(dark: Bool) -> some View {
        #if os(macOS)
        if let img = ACPrintAssets.signalImage(kind, dark: dark) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
                .blendMode(dark ? .normal : .multiply)
        }
        #else
        if let img = ACPrintAssets.signalImage(kind, dark: dark) {
            Image(uiImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
                .blendMode(dark ? .normal : .multiply)
        }
        #endif
    }
}

struct ACMisregisterOverprintModifier<T: Equatable>: ViewModifier {
    let trigger: T
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var echoAlpha: Double = 0
    @State private var showEcho = false
    @State private var echoToken = UUID()

    func body(content: Content) -> some View {
        content
            .background {
                if showEcho {
                    content
                        .colorMultiply(Color.acPink)
                        .opacity(echoAlpha * 0.36)
                        .offset(x: -offset * 1.35, y: offset * 0.32)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onAppear { pulse() }
            .onChange(of: trigger) { _, _ in pulse() }
    }

    private func pulse() {
        guard !reduceMotion else {
            showEcho = false
            return
        }
        let token = UUID()
        echoToken = token
        showEcho = true
        offset = 8.5
        echoAlpha = 1
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.40, dampingFraction: 0.80)) {
                offset = 0
                echoAlpha = 0
            } completion: {
                if echoToken == token { showEcho = false }
            }
        }
    }
}

extension View {
    func acOverprintSettle<T: Equatable>(trigger: T) -> some View {
        modifier(ACMisregisterOverprintModifier(trigger: trigger))
    }
}
