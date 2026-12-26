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
    static let flapUnfold = Animation.spring(response: 0.44, dampingFraction: 0.78, blendDuration: 0.06)
    static let stampPress = Animation.spring(response: 0.20, dampingFraction: 0.68)
    static let ticketTug = Animation.spring(response: 0.26, dampingFraction: 0.72)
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
    case handPoint = "collage-hand-point"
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

    static func stampRect(dark: Bool, accent: Bool) -> NSImage? {
        let name = accent ? "stamp-rect-pink" : (dark ? "stamp-rect-dark" : "stamp-rect-light")
        return loadImage(name, ext: "png", pointSize: NSSize(width: 105, height: 38.25))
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

    static func stampRect(dark: Bool, accent: Bool) -> UIImage? {
        let name = accent ? "stamp-rect-pink" : (dark ? "stamp-rect-dark" : "stamp-rect-light")
        return loadImage(name, ext: "png", scale: 4)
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
    @State private var pressed = false

    private var tilt: Double {
        var h: UInt32 = 2166136261
        for byte in text.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        let angles: [Double] = [-2.4, -1.6, 1.4, -2.0, 1.8, -1.2]
        return angles[Int(h % UInt32(angles.count))]
    }

    var body: some View {
        let dark = onDarkSurface ?? (colorScheme == .dark)
        let magenta = dark ? ACPalette.magentaDark : ACPalette.magentaLight
        let inkColor: Color = accent
            ? Color(red: magenta.0, green: magenta.1, blue: magenta.2)
            : (dark ? ACPalette.rawCotton.opacity(0.84) : ACPalette.pureCarbon.opacity(0.78))
        let caps = EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
        Text(text.uppercased())
            .font(ACFont.tech(compact ? 8.5 : 9.5, weight: .bold))
            .tracking(0.9)
            .foregroundStyle(inkColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, compact ? 9 : 11)
            .padding(.vertical, compact ? 5 : 6)
            .background {
                #if os(macOS)
                if let img = ACPrintAssets.stampRect(dark: dark, accent: accent) {
                    Image(nsImage: img)
                        .resizable(capInsets: caps, resizingMode: .stretch)
                        .interpolation(.high)
                        .opacity(accent ? (dark ? 0.94 : 0.88) : 0.76)
                } else {
                    Rectangle().strokeBorder(inkColor.opacity(0.72), lineWidth: 1.1)
                }
                #else
                if let img = ACPrintAssets.stampRect(dark: dark, accent: accent) {
                    Image(uiImage: img)
                        .resizable(capInsets: caps, resizingMode: .stretch)
                        .interpolation(.high)
                        .opacity(accent ? (dark ? 0.94 : 0.88) : 0.76)
                } else {
                    Rectangle().strokeBorder(inkColor.opacity(0.72), lineWidth: 1.1)
                }
                #endif
            }
            .rotationEffect(.degrees(tilt))
            .scaleEffect(!animatePress || pressed ? 1 : 1.18)
            .opacity(!animatePress || pressed ? 1 : 0)
            .onAppear {
                guard animatePress, !pressed else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.64)) {
                    pressed = true
                }
            }
    }
}

struct ACPaperTearClipShape: Shape {
    var progress: CGFloat
    var seed: UInt32
    var fromTrailing: Bool = false

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let padded = rect.insetBy(dx: -24, dy: -24)
        if progress >= 0.995 { return Path(padded) }
        if progress <= 0.001 { return Path() }
        var s = seed == 0 ? 0x6A29F1B3 : seed
        func unit() -> CGFloat {
            s = s &* 1664525 &+ 1013904223
            return CGFloat((s >> 16) & 0xFFFF) / 65535.0
        }
        let span = padded.width
        let slant: CGFloat = 10
        let teeth = 7
        var p = Path()
        if fromTrailing {
            let leadX = padded.maxX - span * progress
            p.move(to: CGPoint(x: padded.maxX, y: padded.minY))
            p.addLine(to: CGPoint(x: leadX - slant * 0.5, y: padded.minY))
            for i in 1..<teeth {
                let t = CGFloat(i) / CGFloat(teeth)
                let y = padded.minY + padded.height * t
                let jag = (unit() - 0.5) * 11.0
                let x = leadX - (0.5 - t) * slant + jag
                p.addLine(to: CGPoint(x: x, y: y))
            }
            p.addLine(to: CGPoint(x: leadX + slant * 0.5, y: padded.maxY))
            p.addLine(to: CGPoint(x: padded.maxX, y: padded.maxY))
        } else {
            let leadX = padded.minX + span * progress
            p.move(to: CGPoint(x: padded.minX, y: padded.minY))
            p.addLine(to: CGPoint(x: leadX + slant * 0.5, y: padded.minY))
            for i in 1..<teeth {
                let t = CGFloat(i) / CGFloat(teeth)
                let y = padded.minY + padded.height * t
                let jag = (unit() - 0.5) * 11.0
                let x = leadX + (0.5 - t) * slant + jag
                p.addLine(to: CGPoint(x: x, y: y))
            }
            p.addLine(to: CGPoint(x: leadX - slant * 0.5, y: padded.maxY))
            p.addLine(to: CGPoint(x: padded.minX, y: padded.maxY))
        }
        p.closeSubpath()
        return p
    }
}

struct ACPaperTearFlashModifier: ViewModifier, Animatable {
    var progress: CGFloat
    var fromTrailing: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = max(0, min(1, progress))
        let intensity = (p > 0.03 && p < 0.95) ? sin(Double(p) * .pi) * 0.82 : 0
        content.overlay {
            if intensity > 0.01 {
                GeometryReader { geo in
                    let x = fromTrailing ? geo.size.width * (1 - p) : geo.size.width * p
                    Rectangle()
                        .fill(Color.white.opacity(intensity))
                        .frame(width: 4.5, height: geo.size.height + 10)
                        .rotationEffect(.degrees(fromTrailing ? -8 : 8))
                        .offset(x: x - 2.25, y: -5)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

struct ACAccordionPaperUnfold<LiveContent: View, FoldContent: View>: View, Animatable {
    var progress: CGFloat
    let edge: HorizontalEdge
    let bodyWidth: CGFloat
    let tornOverhang: CGFloat
    let height: CGFloat
    @ViewBuilder let liveContent: () -> LiveContent
    @ViewBuilder let foldContent: () -> FoldContent

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func foldMatrix(anchorX: CGFloat, anchorY: CGFloat, angle: CGFloat, translateX: CGFloat, depth: CGFloat) -> CATransform3D {
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, translateX + anchorX, anchorY, 0)
        var p = CATransform3DIdentity
        p.m34 = -1.0 / depth
        t = CATransform3DConcat(p, t)
        t = CATransform3DConcat(CATransform3DMakeRotation(angle, 0, 1, 0), t)
        t = CATransform3DConcat(CATransform3DMakeTranslation(-anchorX, -anchorY, 0), t)
        return t
    }

    var body: some View {
        let p = max(0, min(1, progress))
        let totalW = bodyWidth + tornOverhang
        let safeH = max(1, height)
        if p >= 0.996 {
            liveContent()
                .frame(width: totalW, height: safeH, alignment: .topLeading)
        } else if p <= 0.002 {
            Color.clear
                .frame(width: totalW, height: safeH)
                .allowsHitTesting(false)
        } else {
            let s = bodyWidth / 3.0
            let rad = CGFloat(1 - p) * (84.0 * .pi / 180.0)
            let depth: CGFloat = 950.0
            let seamX = (s * cos(rad)) / (1.0 + (s * sin(rad)) / depth)
            let shade = Double(sin(rad))
            let midY = safeH * 0.5
            let opacity = min(1.0, Double(p) * 5.0)
            let outerMargin = tornOverhang + 14

            ZStack(alignment: .topLeading) {
                if edge == .leading {
                    stripView(srcX: 0, stripW: s, totalW: totalW, h: safeH)
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(shade * 0.06), location: 0),
                                    .init(color: Color.black.opacity(shade * 0.40), location: 1)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                        .overlay(alignment: .trailing) {
                            Rectangle().fill(Color.black.opacity(shade * 0.28)).frame(width: 1)
                        }
                        .projectionEffect(ProjectionTransform(foldMatrix(anchorX: 0, anchorY: midY, angle: rad, translateX: 0, depth: depth)))

                    stripView(srcX: s, stripW: s, totalW: totalW, h: safeH)
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(shade * 0.34), location: 0),
                                    .init(color: Color.clear, location: 0.55),
                                    .init(color: Color.white.opacity(shade * 0.16), location: 1)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                        .overlay(alignment: .trailing) {
                            Rectangle().fill(Color.white.opacity(shade * 0.26)).frame(width: 1)
                        }
                        .projectionEffect(ProjectionTransform(foldMatrix(anchorX: s, anchorY: midY, angle: -rad, translateX: 2 * seamX - s, depth: depth)))

                    stripView(srcX: 2 * s, stripW: s + tornOverhang, totalW: totalW, h: safeH)
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(shade * 0.24), location: 0),
                                    .init(color: Color.black.opacity(shade * 0.08), location: 0.65),
                                    .init(color: Color.clear, location: 1)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .padding(.trailing, outerMargin)
                        }
                        .projectionEffect(ProjectionTransform(foldMatrix(anchorX: 0, anchorY: midY, angle: rad, translateX: 2 * seamX, depth: depth)))
                } else {
                    stripView(srcX: tornOverhang + 2 * s, stripW: s, totalW: totalW, h: safeH)
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(shade * 0.40), location: 0),
                                    .init(color: Color.black.opacity(shade * 0.06), location: 1)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.black.opacity(shade * 0.28)).frame(width: 1)
                        }
                        .projectionEffect(ProjectionTransform(foldMatrix(anchorX: s, anchorY: midY, angle: -rad, translateX: totalW - s, depth: depth)))

                    stripView(srcX: tornOverhang + s, stripW: s, totalW: totalW, h: safeH)
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(shade * 0.16), location: 0),
                                    .init(color: Color.clear, location: 0.45),
                                    .init(color: Color.black.opacity(shade * 0.34), location: 1)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(shade * 0.26)).frame(width: 1)
                        }
                        .projectionEffect(ProjectionTransform(foldMatrix(anchorX: 0, anchorY: midY, angle: rad, translateX: totalW - 2 * seamX, depth: depth)))

                    stripView(srcX: 0, stripW: s + tornOverhang, totalW: totalW, h: safeH)
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: Color.clear, location: 0),
                                    .init(color: Color.black.opacity(shade * 0.08), location: 0.35),
                                    .init(color: Color.black.opacity(shade * 0.24), location: 1)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .padding(.leading, outerMargin)
                        }
                        .projectionEffect(ProjectionTransform(foldMatrix(anchorX: s + tornOverhang, anchorY: midY, angle: -rad, translateX: totalW - 2 * seamX - (s + tornOverhang), depth: depth)))
                }
            }
            .frame(width: totalW, height: safeH, alignment: .topLeading)
            .opacity(opacity)
            .allowsHitTesting(false)
        }
    }

    private func stripView(srcX: CGFloat, stripW: CGFloat, totalW: CGFloat, h: CGFloat) -> some View {
        foldContent()
            .frame(width: totalW, height: h, alignment: .topLeading)
            .offset(x: -srcX)
            .frame(width: stripW, height: h, alignment: .topLeading)
            .clipped()
    }
}

struct ACPaperGatefoldModifier: ViewModifier, Animatable {
    var progress: CGFloat
    let edge: HorizontalEdge
    var tornMargin: CGFloat = 0

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = max(0, min(1, progress))
        let c = 1 - p
        let anchor: UnitPoint = edge == .leading ? .leading : .trailing
        let scaleX = 0.42 + 0.58 * p
        let scaleY = 0.86 + 0.14 * p
        let crinkle3D = Double(c) * (edge == .leading ? 18.0 : -18.0)
        let tiltZ = Double(c) * (edge == .leading ? -2.8 : 2.8)
        let slideX = c * (edge == .leading ? -26 : 26)
        let creasePower = Double(c * c)
        content
            .overlay {
                if c > 0.01 {
                    Canvas { ctx, size in
                        let w = size.width
                        let h = size.height
                        guard w > 4, h > 4 else { return }
                        let drift = c * 18
                        let m1 = CGPoint(x: w * 0.34 + drift, y: h * 0.24 - drift * 0.4)
                        let m2 = CGPoint(x: w * 0.68 - drift * 0.6, y: h * 0.46 + drift * 0.5)
                        let m3 = CGPoint(x: w * 0.28 + drift * 0.8, y: h * 0.72 - drift * 0.3)
                        let m4 = CGPoint(x: w * 0.74 - drift * 0.5, y: h * 0.84 + drift * 0.4)
                        let tl = CGPoint(x: 0, y: 0)
                        let tr = CGPoint(x: w, y: 0)
                        let bl = CGPoint(x: 0, y: h)
                        let br = CGPoint(x: w, y: h)
                        let tm = CGPoint(x: w * 0.56, y: 0)
                        let lm = CGPoint(x: 0, y: h * 0.48)
                        let rm = CGPoint(x: w, y: h * 0.38)
                        let bm = CGPoint(x: w * 0.46, y: h)

                        func poly(_ pts: [CGPoint]) -> Path {
                            var path = Path()
                            guard let first = pts.first else { return path }
                            path.move(to: first)
                            for pt in pts.dropFirst() { path.addLine(to: pt) }
                            path.closeSubpath()
                            return path
                        }

                        ctx.fill(poly([tl, tm, m1, lm]), with: .color(Color.black.opacity(creasePower * 0.26)))
                        ctx.fill(poly([tm, tr, rm, m2, m1]), with: .color(Color.white.opacity(creasePower * 0.14)))
                        ctx.fill(poly([lm, m1, m2, m3]), with: .color(Color.black.opacity(creasePower * 0.20)))
                        ctx.fill(poly([m2, rm, br, m4]), with: .color(Color.black.opacity(creasePower * 0.24)))
                        ctx.fill(poly([lm, m3, bl]), with: .color(Color.white.opacity(creasePower * 0.12)))
                        ctx.fill(poly([m3, m2, m4, bm]), with: .color(Color.white.opacity(creasePower * 0.11)))
                        ctx.fill(poly([bl, m3, bm]), with: .color(Color.black.opacity(creasePower * 0.18)))

                        var ridges = Path()
                        let segments: [(CGPoint, CGPoint)] = [
                            (tm, m1), (m1, lm), (m1, m2), (m2, rm),
                            (m2, m3), (m3, bl), (m3, bm), (m2, m4), (m4, br), (m4, bm)
                        ]
                        for (a, b) in segments {
                            ridges.move(to: a)
                            ridges.addLine(to: b)
                        }
                        ctx.stroke(ridges, with: .color(Color.black.opacity(Double(c) * 0.22)), lineWidth: 1.0)
                        var hilite = Path()
                        for (a, b) in segments {
                            hilite.move(to: CGPoint(x: a.x + 1.2, y: a.y + 0.8))
                            hilite.addLine(to: CGPoint(x: b.x + 1.2, y: b.y + 0.8))
                        }
                        ctx.stroke(hilite, with: .color(Color.white.opacity(Double(c) * 0.16)), lineWidth: 0.9)
                    }
                    .padding(edge == .leading ? .trailing : .leading, tornMargin)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
            }
            .scaleEffect(x: scaleX, y: scaleY, anchor: anchor)
            .rotationEffect(.degrees(tiltZ), anchor: anchor)
            .rotation3DEffect(.degrees(crinkle3D), axis: (x: 0.34, y: 0.86, z: -0.22), anchor: anchor, perspective: 0.36)
            .offset(x: slideX)
            .opacity(min(1, Double(p) * 2.6))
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
    var animatedTear: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @State private var tearProgress: CGFloat = 0

    private var resolvedStyle: ACTornStripStyle {
        if let stripStyle { return stripStyle }
        if fill == .acPink { return .pink }
        return colorScheme == .dark ? .light : .dark
    }

    var body: some View {
        let flipX: CGFloat = (seed & 1) == 0 ? 1 : -1
        let flipY: CGFloat = (seed & 2) == 0 ? 1 : -1
        let caps = EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22)
        let p: CGFloat = animatedTear ? tearProgress : 1
        let fromTrailing = tearLeft && !tearRight
        let peelAnchor: UnitPoint = fromTrailing ? .trailing : .leading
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
        .modifier(ACPaperTearFlashModifier(progress: p, fromTrailing: fromTrailing))
        .clipShape(ACPaperTearClipShape(progress: p, seed: seed, fromTrailing: fromTrailing))
        .rotation3DEffect(.degrees(Double(1 - p) * (fromTrailing ? 13.0 : -13.0)), axis: (x: 0, y: 1, z: 0), anchor: peelAnchor, perspective: 0.38)
        .scaleEffect(1 + (1 - p) * 0.03, anchor: peelAnchor)
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.52 : 0.24), radius: 5, x: 1.5, y: 3)
        .onAppear {
            guard animatedTear else { return }
            tearProgress = 0
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                tearProgress = 1
            }
        }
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

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.acPink)
                .frame(width: size * 0.62, height: size * 0.62)
                .opacity(active ? 0.92 : (hovered ? 0.84 : 0))
                .offset(x: active || hovered ? 3 : 0, y: active || hovered ? 3 : 0)
            ACHandShape(kind: kind)
                .stroke(
                    inverted ? Color.canvas : (active || hovered ? Color.ink : Color.ink.opacity(0.76)),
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
            VStack(alignment: .leading, spacing: 14) {
                ACSpriteLoopView(kind: .pages, height: 118, fps: 5.0)
                    .rotationEffect(.degrees(hovered ? -2 : 0))
                    .offset(y: hovered ? -3 : 0)
                HStack(spacing: 6) {
                    ACCropMark(size: 8, opacity: hovered ? 0.85 : 0.45)
                    Text("BLANK FOLIO · ⌘N")
                        .font(ACFont.tech(10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color.ink.opacity(hovered ? 0.95 : 0.56))
                }
            }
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
    var label: String? = nil
    var size: CGFloat = 14
    @State private var phase = false

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                ACCropMark(size: size, color: Color.ink, opacity: 0.80)
                    .rotationEffect(.degrees(phase ? 180 : 0))
                Rectangle()
                    .fill(Color.acPink)
                    .frame(width: max(3, size * 0.28), height: max(3, size * 0.28))
                    .scaleEffect(phase ? 1.15 : 0.65)
            }
            .frame(width: size, height: size)
            if let label, !label.isEmpty {
                Text(label.uppercased())
                    .font(ACFont.tech(10, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(Color.ink.opacity(0.62))
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
    }
}

struct ACDispatchToastView: View {
    let text: String
    var badge: String = "FILED"
    var isError: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @State private var stamped = false

    var body: some View {
        HStack(spacing: 10) {
            ACSpriteLoopView(kind: .birds, height: 34, fps: 6.0)
                .rotationEffect(.degrees(stamped ? -3 : -12))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    ACCropMark(size: 6, color: Color.ink, opacity: 0.55)
                    Text(badge.uppercased())
                        .font(ACFont.tech(8.5, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(isError ? Color.ink.opacity(0.75) : Color.acPink)
                }
                Text(text)
                    .font(.editorial(12.5, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 8)
        .padding(.trailing, 14)
        .padding(.leading, 12)
        .frame(minWidth: 180, maxWidth: 320, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(PaperSurface().clipped())
        .overlay(Rectangle().strokeBorder(Color.ink, lineWidth: 1.5))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(isError ? Color.ink : Color.acPink)
                .frame(width: 3.5)
                .padding(.vertical, 1.5)
                .padding(.leading, 1.5)
        }
        .background {
            Rectangle()
                .fill(Color.ink)
                .offset(x: 3.5, y: 3.5)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.16), radius: 10, x: 0, y: 4)
        .onAppear {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.68)) {
                stamped = true
            }
        }
    }
}

struct ACPrintSheetHeader: View {
    var code: String = ""
    let title: String
    var collage: ACCollageKind? = nil
    var onClose: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    if !code.isEmpty {
                        HStack(spacing: 6) {
                            ACCropMark(size: 7, color: Color.canvas, opacity: 0.62)
                            Text(code.uppercased())
                                .font(ACFont.tech(10, weight: .bold))
                                .tracking(1.5)
                                .foregroundStyle(Color.canvas.opacity(0.78))
                        }
                    }
                    Text(title)
                        .font(.editorial(15.5, weight: .bold))
                        .foregroundStyle(Color.canvas)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let collage {
                    ACCollageCutout(kind: collage, height: 30, shadow: false)
                        .rotationEffect(.degrees(6))
                }
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(Color.canvas)
                            .frame(width: 26, height: 26)
                            .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.35), lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth: 1.5))
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("sheetClose")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background {
                ZStack {
                    Color.ink
                    ACWornInkOverlay(seed: 0x4B82E19A, opacity: 0.13)
                }
            }
            ACBrushUnderlineView(height: 6, animatedDraw: true, seed: 0x4B82E19A)
                .padding(.top, 2)
        }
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
        .onChange(of: text) { _, _ in triggerOverprint() }
    }

    private func triggerOverprint() {
        guard animateOverprint, !reduceMotion else {
            showEcho = false
            return
        }
        let token = UUID()
        echoToken = token
        showEcho = true
        echoOffset = 8.0
        echoOpacity = 1
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.78)) {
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
        }
        #else
        if let img = ACPrintAssets.animFrame(kind, index: index, dark: dark) {
            Image(uiImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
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
        }
        #else
        if let img = ACPrintAssets.signalImage(kind, dark: dark) {
            Image(uiImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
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
