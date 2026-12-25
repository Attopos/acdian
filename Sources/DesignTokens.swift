import SwiftUI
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
    static let flapUnfold = Animation.spring(response: 0.34, dampingFraction: 0.82, blendDuration: 0.05)
    static let stampPress = Animation.spring(response: 0.20, dampingFraction: 0.68)
    static let posterPendulum = Animation.spring(response: 0.40, dampingFraction: 0.66)
    static let ticketTug = Animation.spring(response: 0.26, dampingFraction: 0.72)
}

enum ACPalette {
    static let magentaLight: (Double, Double, Double) = (0.878, 0.118, 0.427)
    static let magentaDark: (Double, Double, Double) = (1.000, 0.200, 0.522)
    static let canvasLight: (Double, Double, Double) = (0.937, 0.914, 0.863)
    static let canvasDark: (Double, Double, Double) = (0.055, 0.055, 0.059)
    static let railLight: (Double, Double, Double) = (0.898, 0.871, 0.816)
    static let railDark: (Double, Double, Double) = (0.086, 0.086, 0.094)
    static let inkLight: (Double, Double, Double) = (0.067, 0.063, 0.063)
    static let inkDark: (Double, Double, Double) = (0.937, 0.914, 0.863)
    static let magentaHexLight = "#e01e6d"
    static let magentaHexDark = "#ff3385"
    static let pureCarbon = Color(red: 0.067, green: 0.063, blue: 0.063)
    static let rawCotton = Color(red: 0.937, green: 0.914, blue: 0.863)
}

enum ACSpotKind: String {
    case emptyPage = "spot-empty-page"
    case emptyLibrary = "spot-empty-library"
    case blindBox = "spot-blindbox"
    case archiveCrane = "spot-archive-crane"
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
        let name = "\(kind.rawValue)-\(dark ? "dark" : "light")"
        return loadImage(name, ext: "png")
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
        let name = "\(kind.rawValue)-\(dark ? "dark" : "light")"
        return loadImage(name, ext: "png")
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

struct ACSpotIllustration: View {
    let kind: ACSpotKind
    var height: CGFloat = 96
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        #if os(macOS)
        if let img = ACPrintAssets.spotImage(kind, dark: dark) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
        }
        #else
        if let img = ACPrintAssets.spotImage(kind, dark: dark) {
            Image(uiImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
        }
        #endif
    }
}

struct ACStampPressStyle: ButtonStyle {
    var depth: CGFloat = 2
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(x: configuration.isPressed ? depth : 0, y: configuration.isPressed ? depth : 0)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(ACPaperMotion.stampPress, value: configuration.isPressed)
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

struct ACDieCutTabShape: Shape {
    var slant: CGFloat = 9
    func path(in rect: CGRect) -> Path {
        let s = min(slant, rect.width * 0.16)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + s, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - s, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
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
    var seed: UInt32 = 0x71A3C91F
    var tearRight: Bool = true
    var tearLeft: Bool = false
    var showDeckleFiber: Bool = true

    var body: some View {
        let fiber = Color(red: 0.961, green: 0.941, blue: 0.898)
        let topShape = ACTornPaperShape(seed: seed, tearRight: tearRight, tearLeft: tearLeft, jagDepth: 5.5)
        let fiberShape = ACTornPaperShape(seed: seed ^ 0x5A17D309, tearRight: tearRight, tearLeft: tearLeft, jagDepth: 7.5)
        ZStack {
            if showDeckleFiber {
                fiberShape
                    .fill(fiber)
                    .padding(.trailing, tearRight ? -2.5 : 0)
                    .padding(.leading, tearLeft ? -2.5 : 0)
                    .padding(.vertical, -0.8)
            }
            topShape
                .fill(fill)
            ACWornInkOverlay(seed: seed ^ 0x11F09A23, opacity: 0.13)
                .clipShape(topShape)
        }
        .shadow(color: .black.opacity(0.22), radius: 3.5, x: 1.5, y: 2.5)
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
            .foregroundStyle(accent ? ACPalette.pureCarbon : Color.canvas)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background {
                ZStack {
                    Rectangle().fill(accent ? Color.acPink : Color.ink)
                    ACWornInkOverlay(seed: accent ? 0x33D4A109 : 0x91B2C3D4, opacity: accent ? 0.11 : 0.14)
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
            VStack(alignment: .leading, spacing: 12) {
                ACSpotIllustration(kind: .emptyPage, height: 108)
                    .rotationEffect(.degrees(hovered ? -2 : 0))
                    .offset(y: hovered ? -3 : 0)
                HStack(spacing: 6) {
                    ACKnockoutStamp(text: "00", accent: hovered, size: 10)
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

#if os(macOS)
struct ACReadingRibbonView: NSViewRepresentable {
    let scrollTracker: PageScrollTracker
    let onTap: () -> Void

    func makeNSView(context: Context) -> RibbonHostView {
        let view = RibbonHostView()
        view.configure(tracker: scrollTracker, onTap: onTap)
        return view
    }

    func updateNSView(_ nsView: RibbonHostView, context: Context) {
        nsView.configure(tracker: scrollTracker, onTap: onTap)
    }

    static func dismantleNSView(_ nsView: RibbonHostView, coordinator: ()) {
        nsView.detach()
    }

    final class RibbonHostView: NSView {
        private weak var tracker: PageScrollTracker?
        private var listenerID: UUID?
        private var onTap: () -> Void = {}
        private var hovering = false
        private var fraction: CGFloat = 0
        private var currentHeight: CGFloat = 46
        private var trackingHeight: CGFloat = 0
        private var trackingArea: NSTrackingArea?
        private let ribbonLayer = CAShapeLayer()
        private let weaveLayer = CAShapeLayer()

        override var isFlipped: Bool { true }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.masksToBounds = false
            ribbonLayer.shadowColor = NSColor.black.cgColor
            ribbonLayer.shadowOpacity = 0.24
            ribbonLayer.shadowRadius = 4
            ribbonLayer.shadowOffset = CGSize(width: 1.5, height: 2.5)
            layer?.addSublayer(ribbonLayer)
            weaveLayer.fillColor = nil
            weaveLayer.lineWidth = 0.9
            weaveLayer.lineDashPattern = [2.5, 2.5]
            ribbonLayer.addSublayer(weaveLayer)
        }

        required init?(coder: NSCoder) { nil }

        deinit {
            if let id = listenerID, let t = tracker {
                Task { @MainActor in t.removeListener(id) }
            }
        }

        func detach() {
            if hovering {
                NSCursor.pop()
                hovering = false
            }
            if let id = listenerID {
                tracker?.removeListener(id)
                listenerID = nil
            }
            tracker = nil
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil && hovering {
                NSCursor.pop()
                hovering = false
            }
        }

        func configure(tracker: PageScrollTracker, onTap: @escaping () -> Void) {
            self.onTap = onTap
            if self.tracker !== tracker {
                detach()
                self.tracker = tracker
                listenerID = tracker.addListener { [weak self] top, contentH in
                    self?.updateScroll(top: top, contentHeight: contentH)
                }
                updateScroll(top: tracker.top, contentHeight: tracker.contentHeight)
            }
            redraw(animated: false)
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            redraw(animated: false)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            if NSApp.currentEvent?.type == .scrollWheel { return nil }
            let local = convert(point, from: superview)
            return CGRect(x: 0, y: 0, width: 19, height: currentHeight).contains(local) ? self : nil
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea { removeTrackingArea(trackingArea) }
            trackingHeight = currentHeight
            let rect = NSRect(x: 0, y: 0, width: 19, height: currentHeight)
            let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            if !hovering {
                hovering = true
                NSCursor.pointingHand.push()
            }
            redraw(animated: true)
        }

        override func mouseExited(with event: NSEvent) {
            if hovering {
                NSCursor.pop()
                hovering = false
            }
            redraw(animated: true)
        }

        override func mouseDown(with event: NSEvent) {
            onTap()
        }

        private func updateScroll(top: CGFloat, contentHeight: CGFloat) {
            let maxScroll = max(1, contentHeight - max(420, window?.contentView?.bounds.height ?? 720))
            let nextFrac = min(1, max(0, top / maxScroll))
            guard abs(nextFrac - fraction) > 0.004 else { return }
            fraction = nextFrac
            redraw(animated: false)
        }

        private func redraw(animated: Bool) {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let w: CGFloat = 15
            let h: CGFloat = 46 + fraction * 108 + (hovering ? 10 : 0)
            currentHeight = h
            if abs(currentHeight - trackingHeight) > 1 {
                updateTrackingAreas()
            }
            let notch: CGFloat = 9
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 2, y: 0))
            path.addLine(to: CGPoint(x: 2 + w, y: 0))
            path.addLine(to: CGPoint(x: 2 + w, y: h))
            path.addLine(to: CGPoint(x: 2 + w / 2, y: h - notch))
            path.addLine(to: CGPoint(x: 2, y: h))
            path.closeSubpath()

            let stitch = CGMutablePath()
            stitch.move(to: CGPoint(x: 2 + w / 2, y: 4))
            stitch.addLine(to: CGPoint(x: 2 + w / 2, y: h - notch - 5))

            let fillNS = dark
                ? NSColor(red: ACPalette.magentaDark.0, green: ACPalette.magentaDark.1, blue: ACPalette.magentaDark.2, alpha: 1)
                : NSColor(red: ACPalette.magentaLight.0, green: ACPalette.magentaLight.1, blue: ACPalette.magentaLight.2, alpha: 1)
            let inkNS = NSColor(red: 0.067, green: 0.063, blue: 0.063, alpha: 1)

            if animated {
                let timing = CAMediaTimingFunction(name: .easeInEaseOut)
                if let prevRibbon = ribbonLayer.presentation()?.path ?? ribbonLayer.path {
                    let anim = CABasicAnimation(keyPath: "path")
                    anim.fromValue = prevRibbon
                    anim.toValue = path
                    anim.duration = 0.20
                    anim.timingFunction = timing
                    ribbonLayer.add(anim, forKey: "ribbonPath")
                }
                if let prevWeave = weaveLayer.presentation()?.path ?? weaveLayer.path {
                    let anim = CABasicAnimation(keyPath: "path")
                    anim.fromValue = prevWeave
                    anim.toValue = stitch
                    anim.duration = 0.20
                    anim.timingFunction = timing
                    weaveLayer.add(anim, forKey: "weavePath")
                }
            } else {
                ribbonLayer.removeAnimation(forKey: "ribbonPath")
                weaveLayer.removeAnimation(forKey: "weavePath")
            }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            ribbonLayer.path = path
            ribbonLayer.fillColor = fillNS.cgColor
            ribbonLayer.strokeColor = inkNS.cgColor
            ribbonLayer.lineWidth = 1.2
            weaveLayer.path = stitch
            weaveLayer.strokeColor = inkNS.withAlphaComponent(0.32).cgColor
            CATransaction.commit()
        }
    }
}
#endif
