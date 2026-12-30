import SwiftUI
import QuartzCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum ACRadius {
    static let sharp: CGFloat = 6
    static let control: CGFloat = 9
    static let surface: CGFloat = 12
    static let card: CGFloat = 14
    static let pill: CGFloat = 999
}

enum ACLayout {
    static let topbarHeight: CGFloat = 46
    static let contentWidth: CGFloat = 760
    static let editorColumnWidth: CGFloat = 876
    static let edgeTriggerWidth = 14.0
    static let drawerWidth: CGFloat = 268
    static let grid: CGFloat = 8
}

enum ACFont {
    static func tech(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

enum ACPaperMotion {
    static let sheetTurn = Animation.spring(response: 0.36, dampingFraction: 0.88, blendDuration: 0.04)
    static let sheetPull = Animation.timingCurve(0.18, 1.0, 0.28, 1.0, duration: 0.28)
    static let flapUnfold = Animation.timingCurve(0.18, 1.0, 0.28, 1.0, duration: 0.28)
    static let stampPress = Animation.easeOut(duration: 0.14)
    static let ticketTug = Animation.easeOut(duration: 0.16)
}

enum ACPalette {
    static let magentaLight: (Double, Double, Double) = (0.745, 0.231, 0.396)
    static let magentaDark: (Double, Double, Double) = (0.886, 0.427, 0.573)
    static let indigoLight: (Double, Double, Double) = (0.208, 0.290, 0.451)
    static let indigoDark: (Double, Double, Double) = (0.557, 0.667, 0.843)
    static let indigoFieldDark: (Double, Double, Double) = (0.165, 0.227, 0.349)
    static let canvasLight: (Double, Double, Double) = (0.957, 0.937, 0.902)
    static let canvasDark: (Double, Double, Double) = (0.098, 0.094, 0.086)
    static let cardLight: (Double, Double, Double) = (0.982, 0.971, 0.949)
    static let cardDark: (Double, Double, Double) = (0.137, 0.131, 0.120)
    static let railLight: (Double, Double, Double) = (0.925, 0.900, 0.855)
    static let railDark: (Double, Double, Double) = (0.125, 0.120, 0.110)
    static let inkLight: (Double, Double, Double) = (0.122, 0.114, 0.102)
    static let inkDark: (Double, Double, Double) = (0.929, 0.906, 0.863)
    static let magentaHexLight = "#be3b65"
    static let magentaHexDark = "#e26d92"
    static let indigoHexLight = "#354a73"
    static let indigoHexDark = "#8eaad7"
    static let canvasHexLight = "#f4efe6"
    static let canvasHexDark = "#191816"
    static let pureCarbon = Color(red: 0.122, green: 0.114, blue: 0.102)
    static let rawCotton = Color(red: 0.957, green: 0.937, blue: 0.902)
    static let onAccent = Color(red: 0.984, green: 0.973, blue: 0.953)
    static let accentFill = Color(red: 0.714, green: 0.216, blue: 0.376)

    #if os(macOS)
    static let mineralIndigo = Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.darkAqua, .aqua]) == .aqua
            ? NSColor(red: indigoLight.0, green: indigoLight.1, blue: indigoLight.2, alpha: 1)
            : NSColor(red: indigoDark.0, green: indigoDark.1, blue: indigoDark.2, alpha: 1)
    })
    static let mineralIndigoField = Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.darkAqua, .aqua]) == .aqua
            ? NSColor(red: indigoLight.0, green: indigoLight.1, blue: indigoLight.2, alpha: 1)
            : NSColor(red: indigoFieldDark.0, green: indigoFieldDark.1, blue: indigoFieldDark.2, alpha: 1)
    })
    static let surfaceCard = Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.darkAqua, .aqua]) == .aqua
            ? NSColor(red: cardLight.0, green: cardLight.1, blue: cardLight.2, alpha: 1)
            : NSColor(red: cardDark.0, green: cardDark.1, blue: cardDark.2, alpha: 1)
    })
    #else
    static let mineralIndigo = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: indigoDark.0, green: indigoDark.1, blue: indigoDark.2, alpha: 1)
            : UIColor(red: indigoLight.0, green: indigoLight.1, blue: indigoLight.2, alpha: 1)
    })
    static let mineralIndigoField = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: indigoFieldDark.0, green: indigoFieldDark.1, blue: indigoFieldDark.2, alpha: 1)
            : UIColor(red: indigoLight.0, green: indigoLight.1, blue: indigoLight.2, alpha: 1)
    })
    static let surfaceCard = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: cardDark.0, green: cardDark.1, blue: cardDark.2, alpha: 1)
            : UIColor(red: cardLight.0, green: cardLight.1, blue: cardLight.2, alpha: 1)
    })
    #endif
}

enum ACTotemKind: String, CaseIterable {
    case portal = "totem-portal"
    case codex = "totem-codex"
    case bird = "totem-bird"
    case cairn = "totem-cairn"
    case compass = "totem-compass"
    case amphora = "totem-amphora"

    static func forModule(folder: String, icon: String = "") -> ACTotemKind {
        let f = folder.lowercased()
        let ic = icon.lowercased()
        if f.contains("wander") || f.contains("wonder") || ic.contains("brain") || ic.contains("sparkles") {
            return .portal
        }
        if f.contains("lang") || ic.contains("bubble") || ic.contains("character") || ic.contains("globe") {
            return .bird
        }
        if f.contains("lib") || f.contains("book") || f.contains("teach") || ic.contains("book") || ic.contains("graduation") {
            return .codex
        }
        if f.contains("arena") || f.contains("goal") || ic.contains("target") || ic.contains("scope") || ic.contains("flame") {
            return .compass
        }
        if f.contains("design") || f.contains("case") || f.contains("art") || ic.contains("paint") || ic.contains("lightbulb") {
            return .amphora
        }
        if f.contains("cs") || f.contains("atlas") || f.contains("code") || ic.contains("terminal") || ic.contains("map") {
            return .cairn
        }
        var h: UInt32 = 2166136261
        for b in f.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        let all = Self.allCases
        return all[Int(h % UInt32(all.count))]
    }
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

    static func totemImage(_ kind: ACTotemKind) -> NSImage? {
        guard let img = loadImage(kind.rawValue, ext: "png") else { return nil }
        img.isTemplate = true
        return img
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

    static func totemImage(_ kind: ACTotemKind) -> UIImage? {
        loadImage(kind.rawValue, ext: "png", scale: 2)?.withRenderingMode(.alwaysTemplate)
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

struct ACTotemMark: View {
    let kind: ACTotemKind
    var size: CGFloat = 40
    var color: Color = ACPalette.mineralIndigo

    var body: some View {
        Group {
            #if os(macOS)
            if let img = ACPrintAssets.totemImage(kind) {
                Image(nsImage: img)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
            #else
            if let img = ACPrintAssets.totemImage(kind) {
                Image(uiImage: img)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
            #endif
        }
        .foregroundStyle(color)
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

struct ACTotemPlaque: View {
    let kind: ACTotemKind
    var size: CGFloat = 52
    var indigoField: Bool = true

    var body: some View {
        let radius = round(size * 0.24)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(indigoField ? ACPalette.mineralIndigoField : Color.rail.opacity(0.75))
            ACTotemMark(
                kind: kind,
                size: round(size * 0.66),
                color: indigoField ? ACPalette.rawCotton : ACPalette.mineralIndigo
            )
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

struct ACCollageCutout: View {
    let kind: ACCollageKind
    var height: CGFloat = 104
    var shadow: Bool = true
    var animateEntry: Bool = false

    var body: some View {
        EmptyView()
    }
}

struct ACBrushUnderlineView: View {
    var height: CGFloat = 8
    var animatedDraw: Bool = false
    var seed: UInt32 = 0x4E81B93D
    @State private var progress: CGFloat = 0

    var body: some View {
        let shown = animatedDraw ? progress : 1
        let barHeight = min(2.2, max(1.6, height * 0.34))
        GeometryReader { geo in
            Capsule(style: .continuous)
                .fill(Color.acPink)
                .frame(width: max(0, geo.size.width * shown), height: barHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(height: max(2, barHeight))
        .onAppear {
            guard animatedDraw else { return }
            progress = 0
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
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
        let inkColor = dark ? ACPalette.rawCotton : ACPalette.pureCarbon
        Text(text)
            .font(ACFont.tech(compact ? 10 : 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(inkColor.opacity(accent ? 0.62 : 0.48))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, compact ? 6 : 8)
            .padding(.vertical, compact ? 2.5 : 3.5)
            .background(
                Capsule(style: .continuous)
                    .fill(inkColor.opacity(dark ? 0.08 : 0.055))
            )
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
            .scaleEffect(configuration.isPressed ? 0.984 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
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
    var chamfer: CGFloat = 10
    func path(in rect: CGRect) -> Path {
        let r = min(max(8, chamfer + 2), min(rect.width, rect.height) * 0.5)
        return RoundedRectangle(cornerRadius: r, style: .continuous).path(in: rect)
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
        EmptyView()
    }
}

struct ACStackedSheetModifier: ViewModifier {
    var layers: Int = 2
    var step: CGFloat = 3.5

    func body(content: Content) -> some View {
        content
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
        RoundedRectangle(cornerRadius: ACRadius.control, style: .continuous).path(in: rect)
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

    private var resolvedFill: Color {
        if let stripStyle {
            switch stripStyle {
            case .pink:
                return ACPalette.accentFill
            case .dark:
                return ACPalette.pureCarbon
            case .light:
                return ACPalette.rawCotton
            }
        }
        return fill
    }

    var body: some View {
        RoundedRectangle(cornerRadius: ACRadius.control, style: .continuous)
            .fill(resolvedFill)
    }
}

struct ACTornVerticalEdgeView: View {
    var flippedHorizontal: Bool = false
    var invertedY: Bool = false
    var castShadow: Bool = false

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
    }
}

struct ACWildScribbleUnderline: View {
    var color: Color = .acPink
    var seed: UInt32 = 0x91E2A7C5
    var lineWidth: CGFloat = 2.0

    var body: some View {
        Capsule(style: .continuous)
            .fill(color)
            .frame(height: max(1.5, lineWidth * 0.8))
            .allowsHitTesting(false)
    }
}

struct ACWildChalkFrame: View {
    var color: Color = .ink
    var seed: UInt32 = 0x5C3A7F19
    var lineWidth: CGFloat = 1.0
    var overshoot: CGFloat = 0

    var body: some View {
        RoundedRectangle(cornerRadius: ACRadius.control, style: .continuous)
            .strokeBorder(color.opacity(0.18), lineWidth: 1)
            .allowsHitTesting(false)
    }
}

struct ACWildCrossMark: View {
    var color: Color = .ink
    var seed: UInt32 = 0x31F8B207
    var lineWidth: CGFloat = 1.2

    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            p.move(to: CGPoint(x: 2, y: 2))
            p.addLine(to: CGPoint(x: size.width - 2, y: size.height - 2))
            p.move(to: CGPoint(x: size.width - 2, y: 2))
            p.addLine(to: CGPoint(x: 2, y: size.height - 2))
            ctx.stroke(p, with: .color(color.opacity(0.28)), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
        .allowsHitTesting(false)
    }
}

struct ACDoubleRule: View {
    var color: Color = .ink
    var body: some View {
        Rectangle()
            .fill(color.opacity(0.09))
            .frame(height: 0.8)
    }
}

struct ACPerforation: View {
    var axis: Axis = .vertical
    var color: Color = .ink
    var opacity: Double = 0.28
    var body: some View {
        Rectangle()
            .fill(color.opacity(min(0.14, opacity * 0.45)))
            .frame(width: axis == .vertical ? 0.8 : nil, height: axis == .horizontal ? 0.8 : nil)
    }
}

struct ACCropMark: View {
    var size: CGFloat = 9
    var color: Color = .ink
    var opacity: Double = 0.42
    var body: some View {
        EmptyView()
    }
}

struct ACWornInkOverlay: View {
    var seed: UInt32 = 0x7A21F9B3
    var opacity: Double = 0.14
    var body: some View {
        EmptyView()
    }
}

struct ACKnockoutStamp: View {
    let text: String
    var accent: Bool = false
    var size: CGFloat = 10.5
    var body: some View {
        Text(text)
            .font(ACFont.tech(size, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(accent ? ACPalette.onAccent : Color.canvas)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: ACRadius.sharp, style: .continuous)
                    .fill(accent ? ACPalette.accentFill : Color.ink.opacity(0.84))
            )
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
    var lineWidth: CGFloat = 1.65
    var active: Bool = false
    var hovered: Bool = false
    var inverted: Bool = false
    var strokeColor: Color? = nil

    var body: some View {
        ACHandShape(kind: kind)
            .stroke(
                strokeColor ?? (inverted ? Color.canvas : (active ? Color.acPink : (hovered ? Color.ink : Color.ink.opacity(0.66)))),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )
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
            VStack(spacing: 16) {
                ACTotemPlaque(kind: .portal, size: 78)
                    .scaleEffect(hovered ? 1.03 : 1.0)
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
        Circle()
            .trim(from: 0.14, to: 0.82)
            .stroke(Color.acPink, style: StrokeStyle(lineWidth: max(1.6, size * 0.13), lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(phase ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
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
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                ACPosterTitle(text: title, size: 20, weight: .semibold, animateOverprint: false)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.ink.opacity(0.68))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.ink.opacity(0.06)))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .padding(-8)
                    .buttonStyle(ACStampPressStyle(depth: 1))
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("sheetClose")
                }
            }
            Rectangle()
                .fill(Color.ink.opacity(0.08))
                .frame(height: 0.8)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 6)
    }
}

extension Font {
    static func poster(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
}

struct ACPosterTitle: View {
    let text: String
    var size: CGFloat = 40
    var weight: Font.Weight = .bold
    var color: Color = Color.ink
    var onDarkSurface: Bool? = nil
    var animateOverprint: Bool = true

    var body: some View {
        let lineLead = max(-1.2, -size * 0.018)
        Text(text)
            .font(.poster(size, weight: weight))
            .tracking(-size * 0.035)
            .lineSpacing(lineLead)
            .foregroundStyle(color)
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

    func body(content: Content) -> some View {
        content
    }
}

extension View {
    func acOverprintSettle<T: Equatable>(trigger: T) -> some View {
        modifier(ACMisregisterOverprintModifier(trigger: trigger))
    }
}
