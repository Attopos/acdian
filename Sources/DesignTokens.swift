import SwiftUI
import QuartzCore
import CoreText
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
    static let contentWidth: CGFloat = 780
    static let editorColumnWidth: CGFloat = 876
    static let edgeTriggerWidth = 14.0
    static let drawerWidth: CGFloat = 268
    static let claudeSidebarWidth: CGFloat = 236
    static let outlineWidth: CGFloat = 216
    static let moduleRailWidth: CGFloat = 108
    static let grid: CGFloat = 8
}

enum ACFontRegistration {
    private static var didRegister = false
    private static let lock = NSLock()

    static func registerBundledFontsIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !didRegister else { return }
        didRegister = true
        for name in ["Newsreader", "Newsreader-Italic"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "vendor/fonts")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

enum ACFont {
    static func tech(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default).monospacedDigit()
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        #if os(macOS)
        let nsWeight: NSFont.Weight
        switch weight {
        case .bold, .heavy, .black: nsWeight = .bold
        case .semibold: nsWeight = .semibold
        case .medium: nsWeight = .medium
        default: nsWeight = .regular
        }
        let jbDesc = NSFontDescriptor(fontAttributes: [
            .family: "JetBrains Mono",
            .traits: [NSFontDescriptor.TraitKey.weight: nsWeight]
        ])
        if let jb = NSFont(descriptor: jbDesc, size: size), jb.familyName?.contains("JetBrains") == true {
            return Font(jb).monospacedDigit()
        }
        #endif
        return .system(size: size, weight: weight, design: .monospaced).monospacedDigit()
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
    static let magentaLight: (Double, Double, Double) = (0.776, 0.286, 0.427)
    static let magentaDark: (Double, Double, Double) = (0.875, 0.416, 0.549)
    static let roseTileLight: (Double, Double, Double) = (0.776, 0.286, 0.427)
    static let roseTileDark: (Double, Double, Double) = (0.722, 0.267, 0.400)
    static let cutoutPaperLight: (Double, Double, Double) = (0.980, 0.973, 0.957)
    static let cutoutPaperDark: (Double, Double, Double) = (0.949, 0.925, 0.902)
    static let canvasLight: (Double, Double, Double) = (0.980, 0.973, 0.957)
    static let canvasDark: (Double, Double, Double) = (0.086, 0.078, 0.082)
    static let cardLight: (Double, Double, Double) = (0.953, 0.937, 0.914)
    static let cardDark: (Double, Double, Double) = (0.129, 0.118, 0.125)
    static let railLight: (Double, Double, Double) = (0.941, 0.922, 0.898)
    static let railDark: (Double, Double, Double) = (0.114, 0.102, 0.110)
    static let inkLight: (Double, Double, Double) = (0.106, 0.090, 0.094)
    static let inkDark: (Double, Double, Double) = (0.957, 0.937, 0.918)
    static let magentaHexLight = "#c6496d"
    static let magentaHexDark = "#df6a8c"
    static let canvasHexLight = "#faf8f4"
    static let canvasHexDark = "#161415"
    static let pureCarbon = Color(red: 0.106, green: 0.090, blue: 0.094)
    static let rawCotton = Color(red: 0.980, green: 0.973, blue: 0.957)
    static let onAccent = Color(red: 0.984, green: 0.976, blue: 0.965)
    static let accentFill = Color(red: 0.745, green: 0.251, blue: 0.396)

    #if os(macOS)
    static let roseField = Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.darkAqua, .aqua]) == .aqua
            ? NSColor(red: roseTileLight.0, green: roseTileLight.1, blue: roseTileLight.2, alpha: 1)
            : NSColor(red: roseTileDark.0, green: roseTileDark.1, blue: roseTileDark.2, alpha: 1)
    })
    static let mineralIndigo = Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.darkAqua, .aqua]) == .aqua
            ? NSColor(red: magentaLight.0, green: magentaLight.1, blue: magentaLight.2, alpha: 1)
            : NSColor(red: magentaDark.0, green: magentaDark.1, blue: magentaDark.2, alpha: 1)
    })
    static let mineralIndigoField = roseField
    static let surfaceCard = Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.darkAqua, .aqua]) == .aqua
            ? NSColor(red: cardLight.0, green: cardLight.1, blue: cardLight.2, alpha: 1)
            : NSColor(red: cardDark.0, green: cardDark.1, blue: cardDark.2, alpha: 1)
    })
    #else
    static let roseField = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: roseTileDark.0, green: roseTileDark.1, blue: roseTileDark.2, alpha: 1)
            : UIColor(red: roseTileLight.0, green: roseTileLight.1, blue: roseTileLight.2, alpha: 1)
    })
    static let mineralIndigo = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: magentaDark.0, green: magentaDark.1, blue: magentaDark.2, alpha: 1)
            : UIColor(red: magentaLight.0, green: magentaLight.1, blue: magentaLight.2, alpha: 1)
    })
    static let mineralIndigoField = roseField
    static let surfaceCard = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: cardDark.0, green: cardDark.1, blue: cardDark.2, alpha: 1)
            : UIColor(red: cardLight.0, green: cardLight.1, blue: cardLight.2, alpha: 1)
    })
    #endif
}

enum ACCutoutPolarity: String, Hashable {
    case whiteOnRose
    case roseOnWhite

    var inverted: ACCutoutPolarity {
        self == .whiteOnRose ? .roseOnWhite : .whiteOnRose
    }
}

enum ACCutoutMotif: String, CaseIterable, Hashable {
    case paperPlane
    case summitFlag
    case symbolBridge
    case dominoSpark
    case atelierCurve
    case terminalPrompt
    case horizonOrbit
    case specimenLoupe
    case openSpread
    case prismFrame
    case constellation
    case cityArch
    case seedSprout
    case balanceScale
    case quoteFolio
    case scissorsClip
    case mysteryCube
    case soundWave
    case foldedMap
    case archiveBox

    static func forModule(folder: String, icon: String = "", kindString: String = "", index: Int? = nil) -> (motif: ACCutoutMotif, polarity: ACCutoutPolarity) {
        let f = folder.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ic = icon.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let k = kindString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let motif: ACCutoutMotif
        let basePolarity: ACCutoutPolarity
        if k == "books" || f == "library" || f.contains("library") || ic == "books.vertical" || ic == "book.closed" {
            motif = .openSpread
            basePolarity = .whiteOnRose
        } else if k == "attachments" || f == "attachments" || f.contains("attach") || f.contains("media") || ic.contains("photo") {
            motif = .prismFrame
            basePolarity = .roseOnWhite
        } else if f == "reader" || ic == "book.pages" || ic == "text.book.closed" {
            motif = .quoteFolio
            basePolarity = .roseOnWhite
        } else if f.contains("wander") || f.contains("wonder") || ic.contains("brain") {
            motif = .paperPlane
            basePolarity = .whiteOnRose
        } else if f.contains("arena") || f.contains("goal") || ic.contains("target") || ic.contains("scope") || ic.contains("flame") {
            motif = .summitFlag
            basePolarity = .roseOnWhite
        } else if f.contains("lang") || ic.contains("bubble") || ic.contains("character") {
            motif = .symbolBridge
            basePolarity = .whiteOnRose
        } else if f.contains("teach") || ic.contains("graduation") {
            motif = .constellation
            basePolarity = .roseOnWhite
        } else if f.contains("design") || f.contains("art") || ic.contains("paint") || ic.contains("scribble") {
            motif = .atelierCurve
            basePolarity = .whiteOnRose
        } else if f == "cs" || f.contains("code") || f.contains("tech") || ic.contains("terminal") || ic.contains("cpu") || ic.contains("chevron.left.forwardslash") {
            motif = .terminalPrompt
            basePolarity = .roseOnWhite
        } else if f.contains("atlas") || ic == "map" || ic.contains("map.") {
            motif = .foldedMap
            basePolarity = .whiteOnRose
        } else if f.contains("case") || ic.contains("lightbulb") || ic.contains("magnifying") {
            motif = .specimenLoupe
            basePolarity = .roseOnWhite
        } else if f.contains("world") || ic == "globe" || ic.contains("globe.") {
            motif = .horizonOrbit
            basePolarity = .whiteOnRose
        } else if f.contains("anti") || ic == "leaf" || ic.contains("leaf.") || ic.contains("shield") {
            motif = .seedSprout
            basePolarity = .roseOnWhite
        } else if f.contains("market") || f.contains("money") || f.contains("fin") || ic.contains("scale") || ic.contains("chart") {
            motif = .balanceScale
            basePolarity = .whiteOnRose
        } else if ic.contains("waveform") || ic.contains("mic") || ic.contains("music") {
            motif = .soundWave
            basePolarity = .roseOnWhite
        } else if ic.contains("scissors") || ic.contains("paperclip") {
            motif = .scissorsClip
            basePolarity = .whiteOnRose
        } else if ic.contains("cube") || ic.contains("gift") {
            motif = .mysteryCube
            basePolarity = .roseOnWhite
        } else if ic.contains("building") || ic.contains("house") {
            motif = .cityArch
            basePolarity = .whiteOnRose
        } else if ic.contains("archive") || ic.contains("tray") {
            motif = .archiveBox
            basePolarity = .roseOnWhite
        } else {
            motif = .quoteFolio
            basePolarity = .whiteOnRose
        }
        if let index {
            return (motif, index.isMultiple(of: 2) ? .whiteOnRose : .roseOnWhite)
        }
        return (motif, basePolarity)
    }
}

enum ACSemanticNoteRole: String, CaseIterable, Hashable {
    case bookNotes
    case webClip
    case interactive
    case arenaDossier
    case systemSpec
    case caseStudy
    case languageStudy
    case visualStudy
    case marketRisk
    case societyNote
    case voiceMemo
    case essay

    var motif: ACCutoutMotif {
        switch self {
        case .bookNotes: return .openSpread
        case .webClip: return .scissorsClip
        case .interactive: return .constellation
        case .arenaDossier: return .summitFlag
        case .systemSpec: return .terminalPrompt
        case .caseStudy: return .specimenLoupe
        case .languageStudy: return .symbolBridge
        case .visualStudy: return .atelierCurve
        case .marketRisk: return .balanceScale
        case .societyNote: return .cityArch
        case .voiceMemo: return .soundWave
        case .essay: return .quoteFolio
        }
    }

    var labelKey: String {
        switch self {
        case .bookNotes: return "书摘"
        case .webClip: return "剪藏"
        case .interactive: return "交互"
        case .arenaDossier: return "对标"
        case .systemSpec: return "技术"
        case .caseStudy: return "拆解"
        case .languageStudy: return "语料"
        case .visualStudy: return "视觉"
        case .marketRisk: return "研判"
        case .societyNote: return "观察"
        case .voiceMemo: return "速记"
        case .essay: return "随笔"
        }
    }
}

enum ACTotemKind: String, CaseIterable {
    case portal
    case codex
    case bird
    case cairn
    case compass
    case amphora

    var cutoutMotif: ACCutoutMotif {
        switch self {
        case .portal: return .paperPlane
        case .codex: return .openSpread
        case .bird: return .symbolBridge
        case .cairn: return .terminalPrompt
        case .compass: return .summitFlag
        case .amphora: return .atelierCurve
        }
    }

    static func forModule(folder: String, icon: String = "") -> ACTotemKind {
        let f = folder.lowercased()
        if f.contains("wander") || f.contains("wonder") { return .portal }
        if f.contains("lang") { return .bird }
        if f.contains("lib") || f.contains("book") || f.contains("teach") { return .codex }
        if f.contains("arena") { return .compass }
        if f.contains("design") || f.contains("case") { return .amphora }
        return .cairn
    }
}

enum ACCutoutRenderer {
    private struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { self.state = seed &+ 0x9E3779B97F4A7C15 }
        mutating func next() -> UInt64 {
            var z = state
            state = state &+ 0x9E3779B97F4A7C15
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> CGFloat {
            CGFloat(next() >> 11) / CGFloat(1 << 53)
        }
    }

    private struct SmoothField {
        let terms: [(fx: Double, fy: Double, phase: Double, amp: Double)]
        init(seed: UInt64, scale: Double) {
            var rng = SplitMix(seed: seed)
            var list: [(Double, Double, Double, Double)] = []
            let freqs: [Double] = [1.0, 1.9, 3.3, 5.7]
            let amps: [Double] = [0.50, 0.28, 0.14, 0.08]
            for i in 0..<freqs.count {
                for _ in 0..<2 {
                    let ang = Double(rng.unit()) * 2.0 * .pi
                    let f = freqs[i] * scale
                    let ph = Double(rng.unit()) * 2.0 * .pi
                    list.append((cos(ang) * f, sin(ang) * f, ph, amps[i] * 0.5))
                }
            }
            self.terms = list
        }
        func eval(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            var sum = 0.0
            let dx = Double(x), dy = Double(y)
            for t in terms {
                sum += t.amp * sin(dx * t.fx + dy * t.fy + t.phase)
            }
            return CGFloat(sum)
        }
    }

    private static func fbm1D(count: Int, seed: UInt64, freqs: [Double], amps: [Double]) -> [CGFloat] {
        var rng = SplitMix(seed: seed)
        let phases = freqs.map { _ in Double(rng.unit()) * 2.0 * .pi }
        guard count > 1 else { return [0] }
        return (0..<count).map { i in
            let x = Double(i) / Double(count - 1)
            var v = 0.0
            for k in 0..<min(freqs.count, amps.count) {
                v += amps[k] * sin(2.0 * .pi * freqs[k] * x + phases[k])
            }
            return CGFloat(v)
        }
    }

    private static func catmullRom(_ pts: [CGPoint], samplesPerSeg: Int = 72) -> [CGPoint] {
        guard pts.count >= 2 else { return pts }
        if pts.count == 2 {
            return (0...samplesPerSeg).map { k in
                let t = CGFloat(k) / CGFloat(samplesPerSeg)
                return CGPoint(x: pts[0].x + (pts[1].x - pts[0].x) * t, y: pts[0].y + (pts[1].y - pts[0].y) * t)
            }
        }
        let first = CGPoint(x: 2 * pts[0].x - pts[1].x, y: 2 * pts[0].y - pts[1].y)
        let last = CGPoint(x: 2 * pts[pts.count - 1].x - pts[pts.count - 2].x, y: 2 * pts[pts.count - 1].y - pts[pts.count - 2].y)
        let ext = [first] + pts + [last]
        var out: [CGPoint] = []
        out.reserveCapacity((ext.count - 3) * samplesPerSeg + 1)
        for i in 1..<(ext.count - 2) {
            let p0 = ext[i - 1], p1 = ext[i], p2 = ext[i + 1], p3 = ext[i + 2]
            let end = (i == ext.count - 3) ? samplesPerSeg : (samplesPerSeg - 1)
            for k in 0...end {
                let t = CGFloat(k) / CGFloat(samplesPerSeg)
                let t2 = t * t, t3 = t2 * t
                let x = 0.5 * ((2 * p1.x) + (-p0.x + p2.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
                let y = 0.5 * ((2 * p1.y) + (-p0.y + p2.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
                out.append(CGPoint(x: x, y: y))
            }
        }
        return out
    }

    private static func fillCutoutPath(_ ctx: CGContext, _ pts: [CGPoint], color: CGColor, seed: UInt64, wobble: CGFloat = 2.8, scale u: CGFloat) {
        guard pts.count >= 3 else { return }
        let fx = SmoothField(seed: seed &* 31 &+ 7, scale: Double(0.015 / max(u, 0.01)))
        let fy = SmoothField(seed: seed &* 47 &+ 13, scale: Double(0.015 / max(u, 0.01)))
        let path = CGMutablePath()
        var started = false
        for i in 0..<pts.count {
            let a = pts[i]
            let b = pts[(i + 1) % pts.count]
            let dist = hypot(b.x - a.x, b.y - a.y)
            let steps = max(2, Int(ceil(dist / max(3.5 * u, 1.0))))
            for k in 0..<steps {
                let t = CGFloat(k) / CGFloat(steps)
                let px = a.x + (b.x - a.x) * t
                let py = a.y + (b.y - a.y) * t
                let wx = px + fx.eval(px, py) * wobble
                let wy = py + fy.eval(px, py) * wobble
                if !started {
                    started = true
                    path.move(to: CGPoint(x: wx, y: wy))
                } else {
                    path.addLine(to: CGPoint(x: wx, y: wy))
                }
            }
        }
        path.closeSubpath()
        ctx.setFillColor(color)
        ctx.addPath(path)
        ctx.fillPath()
    }

    private static func fillCutoutOval(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat, rot: CGFloat = 0, color: CGColor, seed: UInt64, wobble: CGFloat = 2.8, scale u: CGFloat) {
        let steps = 72
        let ca = cos(rot), sa = sin(rot)
        let pts: [CGPoint] = (0..<steps).map { k in
            let a = CGFloat(k) / CGFloat(steps) * 2.0 * .pi
            let lx = rx * cos(a), ly = ry * sin(a)
            return CGPoint(x: cx + lx * ca - ly * sa, y: cy + lx * sa + ly * ca)
        }
        fillCutoutPath(ctx, pts, color: color, seed: seed, wobble: wobble, scale: u)
    }

    private static func fillCutoutRoundedRect(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, w: CGFloat, h: CGFloat, corner: CGFloat, rot: CGFloat = 0, color: CGColor, seed: UInt64, wobble: CGFloat = 2.4, scale u: CGFloat) {
        let hw = w * 0.5, hh = h * 0.5
        let r = min(corner, min(hw, hh))
        let corners: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (hw - r, -hh + r, -.pi * 0.5, 0),
            (hw - r, hh - r, 0, .pi * 0.5),
            (-hw + r, hh - r, .pi * 0.5, .pi),
            (-hw + r, -hh + r, .pi, .pi * 1.5)
        ]
        var pts: [CGPoint] = []
        let ca = cos(rot), sa = sin(rot)
        for (ox, oy, a0, a1) in corners {
            for s in 0...6 {
                let a = a0 + (a1 - a0) * CGFloat(s) / 6.0
                let lx = ox + r * cos(a), ly = oy + r * sin(a)
                pts.append(CGPoint(x: cx + lx * ca - ly * sa, y: cy + lx * sa + ly * ca))
            }
        }
        fillCutoutPath(ctx, pts, color: color, seed: seed, wobble: wobble, scale: u)
    }

    fileprivate static func drawRoughCharcoalStroke(_ ctx: CGContext, _ rawPts: [CGPoint], radii: [CGFloat], color: CGColor, bgColor: CGColor?, seed: UInt64, scale u: CGFloat) {
        let baseCurve = catmullRom(rawPts, samplesPerSeg: 72)
        let n = baseCurve.count
        guard n >= 4 else { return }

        let jx = fbm1D(count: n, seed: seed &* 19 &+ 11, freqs: [1, 2.4, 5.5], amps: [0.58, 0.28, 0.14])
        let jy = fbm1D(count: n, seed: seed &* 23 &+ 17, freqs: [1, 2.8, 6.2], amps: [0.58, 0.28, 0.14])
        let curve: [CGPoint] = (0..<n).map { i in
            CGPoint(x: baseCurve[i].x + jx[i] * 2.3 * u, y: baseCurve[i].y + jy[i] * 2.3 * u)
        }

        var s: [CGFloat] = [0]
        var total: CGFloat = 0
        for i in 1..<n {
            total += hypot(curve[i].x - curve[i - 1].x, curve[i].y - curve[i - 1].y)
            s.append(total)
        }
        let denom = max(total, 0.001)

        let leftTooth = fbm1D(count: n, seed: seed &* 41 &+ 3, freqs: [3, 9, 23, 51, 89], amps: [0.34, 0.26, 0.20, 0.12, 0.08])
        let rightTooth = fbm1D(count: n, seed: seed &* 53 &+ 9, freqs: [3, 10, 25, 53, 93], amps: [0.34, 0.26, 0.20, 0.12, 0.08])

        var leftEdge: [CGPoint] = []
        var rightEdge: [CGPoint] = []
        var radAt: [CGFloat] = []
        let m = max(radii.count - 1, 1)

        for i in 0..<n {
            let prev = curve[max(0, i - 1)]
            let next = curve[min(n - 1, i + 1)]
            let tx = next.x - prev.x, ty = next.y - prev.y
            let tlen = max(hypot(tx, ty), 0.0001)
            let nx = -ty / tlen, ny = tx / tlen

            let uPos = (s[i] / denom) * CGFloat(m)
            let idx = min(Int(uPos), radii.count - 1)
            let idx2 = min(idx + 1, radii.count - 1)
            let frac = uPos - CGFloat(idx)
            let baseR = max(3.2 * u, radii[idx] * (1 - frac) + radii[idx2] * frac)
            radAt.append(baseR)

            let rl = max(2.4 * u, baseR * (1.0 + 0.27 * leftTooth[i]))
            let rr = max(2.4 * u, baseR * (1.0 + 0.27 * rightTooth[i]))
            leftEdge.append(CGPoint(x: curve[i].x + nx * rl, y: curve[i].y + ny * rl))
            rightEdge.append(CGPoint(x: curve[i].x - nx * rr, y: curve[i].y - ny * rr))
        }

        let path = CGMutablePath()
        path.move(to: leftEdge[0])
        for i in 1..<n { path.addLine(to: leftEdge[i]) }
        let endC = curve[n - 1]
        let endR = hypot(leftEdge[n - 1].x - endC.x, leftEdge[n - 1].y - endC.y) * 0.92
        let endA = atan2(leftEdge[n - 1].y - endC.y, leftEdge[n - 1].x - endC.x)
        for k in 1...7 {
            let a = endA - (.pi * CGFloat(k) / 8.0)
            path.addLine(to: CGPoint(x: endC.x + endR * cos(a), y: endC.y + endR * sin(a)))
        }
        for i in stride(from: n - 1, through: 0, by: -1) { path.addLine(to: rightEdge[i]) }
        let startC = curve[0]
        let startR = hypot(rightEdge[0].x - startC.x, rightEdge[0].y - startC.y) * 0.92
        let startA = atan2(rightEdge[0].y - startC.y, rightEdge[0].x - startC.x)
        for k in 1...7 {
            let a = startA - (.pi * CGFloat(k) / 8.0)
            path.addLine(to: CGPoint(x: startC.x + startR * cos(a), y: startC.y + startR * sin(a)))
        }
        path.closeSubpath()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(color)
        ctx.fillPath()

        if let bgColor, let poreColor = bgColor.copy(alpha: 0.22) {
            ctx.addPath(path)
            ctx.clip()
            var rng = SplitMix(seed: seed &* 131 &+ 19)
            ctx.setFillColor(poreColor)
            let poreCount = Int(total / max(8.0 * u, 1.5))
            for _ in 0..<poreCount {
                let idx = Int(rng.unit() * CGFloat(n - 1))
                let r = radAt[idx]
                let ang = rng.unit() * 2.0 * .pi
                let dist = r * (0.45 + 0.50 * rng.unit())
                let pr = (0.7 + 1.1 * rng.unit()) * u
                let px = curve[idx].x + cos(ang) * dist
                let py = curve[idx].y + sin(ang) * dist
                ctx.fillEllipse(in: CGRect(x: px - pr, y: py - pr, width: 2 * pr, height: 2 * pr))
            }
        }
        ctx.restoreGState()
    }

    private static func pt(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat) -> CGPoint {
        CGPoint(x: x * u, y: y * u)
    }

    static func drawMotif(_ motif: ACCutoutMotif, in ctx: CGContext, unit u: CGFloat, fg: CGColor, bg: CGColor?, ink: CGColor) {
        switch motif {
        case .paperPlane:
            fillCutoutPath(ctx, [pt(448, 198, u), pt(258, 256, u), pt(318, 294, u)], color: fg, seed: 101, wobble: 2.2 * u, scale: u)
            fillCutoutPath(ctx, [pt(448, 206, u), pt(334, 306, u), pt(368, 356, u)], color: fg, seed: 102, wobble: 2.2 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [
                pt(184, 430, u), pt(222, 376, u), pt(274, 356, u), pt(296, 396, u),
                pt(256, 418, u), pt(236, 378, u), pt(266, 330, u), pt(314, 314, u)
            ], radii: [3.6 * u, 6.8 * u, 8.6 * u, 5.4 * u, 4.4 * u, 7.2 * u, 8.4 * u, 3.8 * u], color: ink, bgColor: bg, seed: 1001, scale: u)

        case .summitFlag:
            fillCutoutRoundedRect(ctx, cx: 244 * u, cy: 382 * u, w: 86 * u, h: 120 * u, corner: 8 * u, color: fg, seed: 201, wobble: 2.5 * u, scale: u)
            fillCutoutRoundedRect(ctx, cx: 350 * u, cy: 342 * u, w: 92 * u, h: 200 * u, corner: 8 * u, color: fg, seed: 202, wobble: 2.5 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(348, 244, u), pt(346, 152, u)], radii: [5.4 * u, 6.8 * u, 4.6 * u], color: ink, bgColor: bg, seed: 2001, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(350, 156, u), pt(398, 174, u), pt(444, 158, u), pt(396, 204, u), pt(350, 198, u)], radii: [4.8 * u, 8.6 * u, 5.2 * u, 7.8 * u, 4.4 * u], color: ink, bgColor: bg, seed: 2002, scale: u)

        case .symbolBridge:
            fillCutoutRoundedRect(ctx, cx: 238 * u, cy: 256 * u, w: 118 * u, h: 118 * u, corner: 16 * u, rot: -0.10, color: fg, seed: 301, wobble: 2.6 * u, scale: u)
            fillCutoutOval(ctx, cx: 406 * u, cy: 376 * u, rx: 64 * u, ry: 62 * u, color: fg, seed: 302, wobble: 2.6 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [
                pt(244, 258, u), pt(336, 224, u), pt(362, 294, u), pt(296, 336, u), pt(326, 396, u), pt(406, 376, u)
            ], radii: [4.2 * u, 8.8 * u, 6.4 * u, 5.6 * u, 8.4 * u, 4.2 * u], color: ink, bgColor: bg, seed: 3001, scale: u)

        case .dominoSpark:
            fillCutoutRoundedRect(ctx, cx: 222 * u, cy: 356 * u, w: 54 * u, h: 148 * u, corner: 8 * u, rot: 0.16, color: fg, seed: 401, wobble: 2.4 * u, scale: u)
            fillCutoutRoundedRect(ctx, cx: 318 * u, cy: 358 * u, w: 54 * u, h: 148 * u, corner: 8 * u, rot: 0.36, color: fg, seed: 402, wobble: 2.4 * u, scale: u)
            fillCutoutOval(ctx, cx: 438 * u, cy: 256 * u, rx: 32 * u, ry: 31 * u, color: fg, seed: 403, wobble: 2.2 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(232, 280, u), pt(274, 218, u), pt(336, 284, u)], radii: [4.0 * u, 8.4 * u, 4.2 * u], color: ink, bgColor: bg, seed: 4001, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(336, 284, u), pt(376, 198, u), pt(434, 246, u)], radii: [4.2 * u, 8.6 * u, 4.0 * u], color: ink, bgColor: bg, seed: 4002, scale: u)

        case .atelierCurve:
            fillCutoutRoundedRect(ctx, cx: 286 * u, cy: 336 * u, w: 158 * u, h: 186 * u, corner: 12 * u, rot: -0.09, color: fg, seed: 501, wobble: 2.6 * u, scale: u)
            fillCutoutOval(ctx, cx: 394 * u, cy: 236 * u, rx: 54 * u, ry: 52 * u, color: fg, seed: 502, wobble: 2.6 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [
                pt(214, 396, u), pt(274, 258, u), pt(328, 368, u), pt(406, 358, u)
            ], radii: [4.0 * u, 9.2 * u, 7.4 * u, 4.2 * u], color: ink, bgColor: bg, seed: 5001, scale: u)

        case .terminalPrompt:
            fillCutoutRoundedRect(ctx, cx: 336 * u, cy: 320 * u, w: 214 * u, h: 176 * u, corner: 16 * u, color: fg, seed: 601, wobble: 2.8 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(196, 274, u), pt(266, 320, u), pt(196, 366, u)], radii: [4.4 * u, 9.0 * u, 4.4 * u], color: ink, bgColor: bg, seed: 6001, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(306, 364, u), pt(352, 363, u), pt(396, 364, u)], radii: [4.6 * u, 8.2 * u, 4.6 * u], color: ink, bgColor: bg, seed: 6002, scale: u)

        case .horizonOrbit:
            fillCutoutPath(ctx, [pt(186, 412, u), pt(274, 224, u), pt(338, 314, u), pt(394, 250, u), pt(458, 412, u)], color: fg, seed: 701, wobble: 2.6 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [
                pt(208, 304, u), pt(164, 354, u), pt(268, 386, u), pt(424, 344, u), pt(472, 282, u), pt(418, 258, u)
            ], radii: [3.4 * u, 6.6 * u, 9.4 * u, 7.8 * u, 5.2 * u, 3.4 * u], color: ink, bgColor: bg, seed: 7001, scale: u)
            fillCutoutOval(ctx, cx: 396 * u, cy: 186 * u, rx: 11 * u, ry: 11 * u, color: ink, seed: 7002, wobble: 1.5 * u, scale: u)

        case .specimenLoupe:
            fillCutoutRoundedRect(ctx, cx: 266 * u, cy: 292 * u, w: 124 * u, h: 158 * u, corner: 10 * u, rot: -0.08, color: fg, seed: 801, wobble: 2.6 * u, scale: u)
            fillCutoutRoundedRect(ctx, cx: 376 * u, cy: 332 * u, w: 96 * u, h: 124 * u, corner: 10 * u, rot: 0.10, color: fg, seed: 802, wobble: 2.6 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [
                pt(378, 376, u), pt(318, 392, u), pt(272, 344, u), pt(286, 278, u),
                pt(350, 264, u), pt(396, 312, u), pt(378, 376, u)
            ], radii: [5.2 * u, 7.8 * u, 8.8 * u, 6.4 * u, 7.6 * u, 8.4 * u, 5.2 * u], color: ink, bgColor: bg, seed: 8001, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(382, 380, u), pt(414, 412, u), pt(444, 442, u)], radii: [5.6 * u, 8.8 * u, 6.8 * u], color: ink, bgColor: bg, seed: 8002, scale: u)

        case .openSpread:
            fillCutoutPath(ctx, [pt(174, 218, u), pt(308, 242, u), pt(308, 408, u), pt(174, 384, u)], color: fg, seed: 901, wobble: 2.6 * u, scale: u)
            fillCutoutPath(ctx, [pt(332, 242, u), pt(466, 218, u), pt(466, 384, u), pt(332, 408, u)], color: fg, seed: 902, wobble: 2.6 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(208, 286, u), pt(236, 300, u), pt(274, 292, u)], radii: [3.6 * u, 6.8 * u, 3.6 * u], color: ink, bgColor: bg, seed: 9001, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(208, 332, u), pt(242, 346, u), pt(276, 338, u)], radii: [3.6 * u, 6.6 * u, 3.6 * u], color: ink, bgColor: bg, seed: 9002, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(320, 246, u), pt(320, 396, u), pt(302, 456, u)], radii: [3.8 * u, 7.6 * u, 5.4 * u], color: ink, bgColor: bg, seed: 9003, scale: u)

        case .prismFrame:
            fillCutoutRoundedRect(ctx, cx: 318 * u, cy: 326 * u, w: 236 * u, h: 178 * u, corner: 14 * u, rot: -0.05, color: fg, seed: 1001, wobble: 2.6 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(184, 376, u), pt(258, 306, u), pt(328, 352, u), pt(392, 296, u), pt(456, 354, u)], radii: [4.0 * u, 8.6 * u, 5.8 * u, 8.4 * u, 4.0 * u], color: ink, bgColor: bg, seed: 10001, scale: u)
            fillCutoutOval(ctx, cx: 382 * u, cy: 204 * u, rx: 16 * u, ry: 15 * u, color: ink, seed: 10002, wobble: 2.0 * u, scale: u)

        case .constellation:
            fillCutoutOval(ctx, cx: 232 * u, cy: 246 * u, rx: 52 * u, ry: 50 * u, color: fg, seed: 1101, wobble: 2.6 * u, scale: u)
            fillCutoutPath(ctx, [pt(404, 198, u), pt(462, 296, u), pt(346, 296, u)], color: fg, seed: 1102, wobble: 2.4 * u, scale: u)
            fillCutoutRoundedRect(ctx, cx: 318 * u, cy: 404 * u, w: 116 * u, h: 82 * u, corner: 10 * u, color: fg, seed: 1103, wobble: 2.4 * u, scale: u)
            let a = pt(232, 246, u), b = pt(404, 260, u), c = pt(318, 404, u)
            drawRoughCharcoalStroke(ctx, [a, pt(318, 242, u), b], radii: [4.2 * u, 8.4 * u, 4.2 * u], color: ink, bgColor: bg, seed: 11001, scale: u)
            drawRoughCharcoalStroke(ctx, [a, pt(266, 332, u), c], radii: [4.2 * u, 8.2 * u, 4.2 * u], color: ink, bgColor: bg, seed: 11002, scale: u)
            for (i, node) in [a, b, c].enumerated() {
                fillCutoutOval(ctx, cx: node.x, cy: node.y, rx: 12 * u, ry: 12 * u, color: ink, seed: UInt64(11010 + i), wobble: 1.6 * u, scale: u)
            }

        case .cityArch:
            var gate: [CGPoint] = [pt(186, 220, u), pt(454, 220, u), pt(454, 412, u), pt(382, 412, u)]
            for k in 0...24 {
                let a = -(.pi * CGFloat(k) / 24.0)
                gate.append(pt(320 + 62 * cos(a), 412 + 78 * sin(a), u))
            }
            gate.append(pt(186, 412, u))
            fillCutoutPath(ctx, gate, color: fg, seed: 1201, wobble: 2.6 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(320, 356, u), pt(304, 408, u), pt(354, 444, u), pt(254, 468, u)], radii: [3.6 * u, 6.8 * u, 8.8 * u, 4.2 * u], color: ink, bgColor: bg, seed: 12001, scale: u)

        case .seedSprout:
            fillCutoutOval(ctx, cx: 274 * u, cy: 408 * u, rx: 78 * u, ry: 44 * u, rot: -0.10, color: fg, seed: 1301, wobble: 2.6 * u, scale: u)
            fillCutoutOval(ctx, cx: 386 * u, cy: 232 * u, rx: 56 * u, ry: 34 * u, rot: -0.45, color: fg, seed: 1302, wobble: 2.4 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(274, 404, u), pt(266, 314, u), pt(314, 250, u), pt(378, 236, u)], radii: [4.2 * u, 8.8 * u, 7.2 * u, 3.8 * u], color: ink, bgColor: bg, seed: 13001, scale: u)

        case .balanceScale:
            fillCutoutPath(ctx, [pt(320, 298, u), pt(376, 424, u), pt(264, 424, u)], color: fg, seed: 1401, wobble: 2.5 * u, scale: u)
            fillCutoutOval(ctx, cx: 204 * u, cy: 294 * u, rx: 40 * u, ry: 39 * u, color: fg, seed: 1402, wobble: 2.4 * u, scale: u)
            fillCutoutOval(ctx, cx: 436 * u, cy: 232 * u, rx: 28 * u, ry: 27 * u, color: fg, seed: 1403, wobble: 2.2 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(174, 326, u), pt(320, 292, u), pt(458, 256, u)], radii: [4.4 * u, 9.0 * u, 4.2 * u], color: ink, bgColor: bg, seed: 14001, scale: u)

        case .quoteFolio:
            fillCutoutPath(ctx, [pt(220, 182, u), pt(372, 182, u), pt(418, 228, u), pt(418, 448, u), pt(220, 448, u)], color: fg, seed: 1501, wobble: 2.8 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(436, 242, u), pt(438, 356, u), pt(434, 466, u), pt(326, 468, u), pt(238, 466, u)], radii: [3.8 * u, 7.6 * u, 9.0 * u, 7.4 * u, 3.8 * u], color: ink, bgColor: bg, seed: 15001, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(264, 294, u), pt(294, 312, u), pt(326, 292, u), pt(362, 308, u)], radii: [3.8 * u, 7.2 * u, 4.8 * u, 3.8 * u], color: ink, bgColor: bg, seed: 15002, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(264, 358, u), pt(298, 376, u), pt(334, 356, u), pt(368, 372, u)], radii: [3.8 * u, 7.0 * u, 4.6 * u, 3.8 * u], color: ink, bgColor: bg, seed: 15003, scale: u)

        case .scissorsClip:
            fillCutoutRoundedRect(ctx, cx: 248 * u, cy: 320 * u, w: 126 * u, h: 206 * u, corner: 10 * u, rot: -0.09, color: fg, seed: 1601, wobble: 2.6 * u, scale: u)
            fillCutoutRoundedRect(ctx, cx: 344 * u, cy: 252 * u, w: 46 * u, h: 102 * u, corner: 7 * u, rot: 0.14, color: fg, seed: 1602, wobble: 2.2 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(268, 304, u), pt(354, 338, u), pt(428, 308, u), pt(454, 274, u), pt(418, 266, u), pt(406, 304, u)], radii: [3.8 * u, 8.2 * u, 5.6 * u, 6.8 * u, 5.6 * u, 4.0 * u], color: ink, bgColor: bg, seed: 16001, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(272, 366, u), pt(354, 338, u), pt(426, 372, u), pt(452, 408, u), pt(414, 412, u), pt(404, 372, u)], radii: [3.8 * u, 8.2 * u, 5.6 * u, 6.8 * u, 5.6 * u, 4.0 * u], color: ink, bgColor: bg, seed: 16002, scale: u)

        case .mysteryCube:
            fillCutoutRoundedRect(ctx, cx: 320 * u, cy: 382 * u, w: 176 * u, h: 118 * u, corner: 10 * u, color: fg, seed: 1701, wobble: 2.6 * u, scale: u)
            fillCutoutRoundedRect(ctx, cx: 326 * u, cy: 272 * u, w: 194 * u, h: 42 * u, corner: 8 * u, rot: -0.14, color: fg, seed: 1702, wobble: 2.4 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(320, 258, u), pt(300, 198, u), pt(352, 166, u), pt(376, 206, u), pt(336, 218, u)], radii: [4.0 * u, 8.4 * u, 7.6 * u, 5.8 * u, 3.8 * u], color: ink, bgColor: bg, seed: 17001, scale: u)

        case .soundWave:
            fillCutoutOval(ctx, cx: 262 * u, cy: 320 * u, rx: 68 * u, ry: 92 * u, color: fg, seed: 1801, wobble: 2.8 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(366, 276, u), pt(368, 320, u), pt(366, 364, u)], radii: [4.2 * u, 8.2 * u, 4.2 * u], color: ink, bgColor: bg, seed: 18001, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(412, 224, u), pt(416, 320, u), pt(412, 416, u)], radii: [4.4 * u, 9.2 * u, 4.4 * u], color: ink, bgColor: bg, seed: 18002, scale: u)
            drawRoughCharcoalStroke(ctx, [pt(458, 260, u), pt(460, 320, u), pt(458, 380, u)], radii: [4.0 * u, 7.8 * u, 4.0 * u], color: ink, bgColor: bg, seed: 18003, scale: u)

        case .foldedMap:
            fillCutoutPath(ctx, [pt(166, 224, u), pt(258, 198, u), pt(258, 414, u), pt(166, 440, u)], color: fg, seed: 1901, wobble: 2.4 * u, scale: u)
            fillCutoutPath(ctx, [pt(274, 200, u), pt(364, 232, u), pt(364, 442, u), pt(274, 412, u)], color: fg, seed: 1902, wobble: 2.4 * u, scale: u)
            fillCutoutPath(ctx, [pt(380, 230, u), pt(474, 202, u), pt(474, 416, u), pt(380, 444, u)], color: fg, seed: 1903, wobble: 2.4 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [
                pt(198, 362, u), pt(266, 304, u), pt(332, 342, u), pt(424, 274, u)
            ], radii: [4.0 * u, 8.6 * u, 7.2 * u, 4.4 * u], color: ink, bgColor: bg, seed: 19001, scale: u)
            fillCutoutOval(ctx, cx: 432 * u, cy: 266 * u, rx: 14 * u, ry: 14 * u, color: ink, seed: 19002, wobble: 1.8 * u, scale: u)

        case .archiveBox:
            fillCutoutPath(ctx, [pt(194, 294, u), pt(446, 294, u), pt(422, 434, u), pt(218, 434, u)], color: fg, seed: 2001, wobble: 2.6 * u, scale: u)
            fillCutoutRoundedRect(ctx, cx: 320 * u, cy: 256 * u, w: 274 * u, h: 36 * u, corner: 8 * u, color: fg, seed: 2002, wobble: 2.2 * u, scale: u)
            drawRoughCharcoalStroke(ctx, [
                pt(268, 354, u), pt(320, 356, u), pt(372, 354, u)
            ], radii: [4.4 * u, 8.4 * u, 4.4 * u], color: ink, bgColor: bg, seed: 20001, scale: u)
            drawRoughCharcoalStroke(ctx, [
                pt(276, 176, u), pt(316, 198, u), pt(330, 236, u)
            ], radii: [3.6 * u, 7.4 * u, 4.2 * u], color: ink, bgColor: bg, seed: 20002, scale: u)
        }
    }

    private static func makeCGImage(motif: ACCutoutMotif, polarity: ACCutoutPolarity, pixelW: Int, pixelH: Int, dark: Bool, frameless: Bool, zoom: CGFloat = 1.0) -> CGImage? {
        guard pixelW > 2, pixelH > 2, let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let ctx = CGContext(
            data: nil, width: pixelW, height: pixelH, bitsPerComponent: 8, bytesPerRow: 0,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: 1, y: -1)

        let roseT = dark ? ACPalette.roseTileDark : ACPalette.roseTileLight
        let paperT = dark ? ACPalette.cutoutPaperDark : ACPalette.cutoutPaperLight
        let roseCG = CGColor(srgbRed: roseT.0, green: roseT.1, blue: roseT.2, alpha: 1.0)
        let paperCG = CGColor(srgbRed: paperT.0, green: paperT.1, blue: paperT.2, alpha: 1.0)
        let darkCardCG = CGColor(srgbRed: 0.165, green: 0.148, blue: 0.157, alpha: 1.0)
        let charcoalCG = CGColor(srgbRed: 0.106, green: 0.090, blue: 0.094, alpha: 1.0)
        let lightInkCG = CGColor(srgbRed: 0.957, green: 0.937, blue: 0.918, alpha: 1.0)

        let bgCG: CGColor
        let fgCG: CGColor
        let strokeCG: CGColor
        if polarity == .whiteOnRose {
            bgCG = roseCG
            fgCG = paperCG
            strokeCG = charcoalCG
        } else if dark {
            bgCG = frameless ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0) : darkCardCG
            fgCG = CGColor(srgbRed: ACPalette.magentaDark.0, green: ACPalette.magentaDark.1, blue: ACPalette.magentaDark.2, alpha: 1.0)
            strokeCG = lightInkCG
        } else {
            bgCG = paperCG
            fgCG = roseCG
            strokeCG = charcoalCG
        }

        if !frameless {
            ctx.setFillColor(bgCG)
            ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(pixelW), height: CGFloat(pixelH)))
        }

        let side = min(CGFloat(pixelW), CGFloat(pixelH))
        let unit = (side / 640.0) * max(0.5, zoom)
        let ox = (CGFloat(pixelW) - 640.0 * unit) * 0.5
        let oy = (CGFloat(pixelH) - 640.0 * unit) * 0.5
        ctx.saveGState()
        ctx.translateBy(x: ox, y: oy)
        drawMotif(motif, in: ctx, unit: unit, fg: fgCG, bg: frameless ? nil : bgCG, ink: strokeCG)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    static func makeMastheadCGImage(pixelW: Int, pixelH: Int, dark: Bool) -> CGImage? {
        guard pixelW > 2, pixelH > 2, let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let ctx = CGContext(
            data: nil, width: pixelW, height: pixelH, bitsPerComponent: 8, bytesPerRow: 0,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: 1, y: -1)

        let roseT = dark ? ACPalette.magentaDark : ACPalette.magentaLight
        let inkT = dark ? ACPalette.inkDark : ACPalette.inkLight
        let roseCG = CGColor(srgbRed: roseT.0, green: roseT.1, blue: roseT.2, alpha: 1.0)
        let inkCG = CGColor(srgbRed: inkT.0, green: inkT.1, blue: inkT.2, alpha: 1.0)
        let u = min(CGFloat(pixelW) / 140.0, CGFloat(pixelH) / 88.0)
        fillCutoutOval(ctx, cx: 88 * u, cy: 26 * u, rx: 14 * u, ry: 13.5 * u, color: roseCG, seed: 71, wobble: 1.2 * u, scale: u)
        drawRoughCharcoalStroke(ctx, [CGPoint(x: 14 * u, y: 60 * u), CGPoint(x: 42 * u, y: 50 * u), CGPoint(x: 68 * u, y: 66 * u)], radii: [1.8 * u, 3.1 * u, 2.0 * u], color: inkCG, bgColor: nil, seed: 72, scale: u * 0.48)
        drawRoughCharcoalStroke(ctx, [CGPoint(x: 68 * u, y: 66 * u), CGPoint(x: 96 * u, y: 50 * u), CGPoint(x: 124 * u, y: 58 * u)], radii: [2.0 * u, 3.1 * u, 1.8 * u], color: inkCG, bgColor: nil, seed: 73, scale: u * 0.48)
        return ctx.makeImage()
    }

    #if os(macOS)
    private static let imageCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 220
        return c
    }()

    static func image(motif: ACCutoutMotif, polarity: ACCutoutPolarity, pointSize: CGSize, dark: Bool, frameless: Bool = false, zoom: CGFloat = 1.0) -> NSImage? {
        let w = max(24, Int(round(pointSize.width)))
        let h = max(24, Int(round(pointSize.height)))
        let z = Int(round(zoom * 100))
        let key = "\(motif.rawValue)|\(polarity.rawValue)|\(w)x\(h)|\(dark ? 1 : 0)|\(frameless ? 1 : 0)|\(z)" as NSString
        if let hit = imageCache.object(forKey: key) { return hit }
        guard let cg = makeCGImage(motif: motif, polarity: polarity, pixelW: w * 2, pixelH: h * 2, dark: dark, frameless: frameless, zoom: zoom) else { return nil }
        let ns = NSImage(cgImage: cg, size: NSSize(width: w, height: h))
        imageCache.setObject(ns, forKey: key)
        return ns
    }

    static func mastheadImage(dark: Bool) -> NSImage? {
        let key = "masthead|\(dark ? 1 : 0)" as NSString
        if let hit = imageCache.object(forKey: key) { return hit }
        guard let cg = makeMastheadCGImage(pixelW: 112, pixelH: 70, dark: dark) else { return nil }
        let ns = NSImage(cgImage: cg, size: NSSize(width: 56, height: 35))
        imageCache.setObject(ns, forKey: key)
        return ns
    }
    #else
    private static let imageCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 220
        return c
    }()

    static func image(motif: ACCutoutMotif, polarity: ACCutoutPolarity, pointSize: CGSize, dark: Bool, frameless: Bool = false, zoom: CGFloat = 1.0) -> UIImage? {
        let w = max(24, Int(round(pointSize.width)))
        let h = max(24, Int(round(pointSize.height)))
        let z = Int(round(zoom * 100))
        let key = "\(motif.rawValue)|\(polarity.rawValue)|\(w)x\(h)|\(dark ? 1 : 0)|\(frameless ? 1 : 0)|\(z)" as NSString
        if let hit = imageCache.object(forKey: key) { return hit }
        guard let cg = makeCGImage(motif: motif, polarity: polarity, pixelW: w * 2, pixelH: h * 2, dark: dark, frameless: frameless, zoom: zoom) else { return nil }
        let ui = UIImage(cgImage: cg, scale: 2, orientation: .up)
        imageCache.setObject(ui, forKey: key)
        return ui
    }

    static func mastheadImage(dark: Bool) -> UIImage? {
        let key = "masthead|\(dark ? 1 : 0)" as NSString
        if let hit = imageCache.object(forKey: key) { return hit }
        guard let cg = makeMastheadCGImage(pixelW: 112, pixelH: 70, dark: dark) else { return nil }
        let ui = UIImage(cgImage: cg, scale: 2, orientation: .up)
        imageCache.setObject(ui, forKey: key)
        return ui
    }
    #endif
}

struct ACCutoutArtView: View {
    let motif: ACCutoutMotif
    var polarity: ACCutoutPolarity = .whiteOnRose
    var cornerRadius: CGFloat = 0
    var frameless: Bool = false
    var zoom: CGFloat = 1.0
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        GeometryReader { geo in
            let sz = CGSize(width: max(32, geo.size.width), height: max(32, geo.size.height))
            Group {
                #if os(macOS)
                if let img = ACCutoutRenderer.image(motif: motif, polarity: polarity, pointSize: sz, dark: dark, frameless: frameless, zoom: zoom) {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                }
                #else
                if let img = ACCutoutRenderer.image(motif: motif, polarity: polarity, pointSize: sz, dark: dark, frameless: frameless, zoom: zoom) {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                }
                #endif
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .allowsHitTesting(false)
    }
}

struct ACMastheadMotif: View {
    var body: some View {
        EmptyView()
    }
}

struct ACEditorialMasthead: View {
    let title: String
    var breadcrumb: String? = nil
    var motif: ACCutoutMotif? = nil
    var compact: Bool = false
    var onClearBreadcrumb: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    if let breadcrumb, !breadcrumb.isEmpty {
                        if let onClearBreadcrumb {
                            Button(action: onClearBreadcrumb) {
                                HStack(spacing: 4) {
                                    Text(breadcrumb)
                                        .font(ACFont.tech(11.5, weight: .medium))
                                        .tracking(0.3)
                                    Text("/")
                                        .font(ACFont.tech(11, weight: .regular))
                                        .opacity(0.62)
                                }
                                .foregroundStyle(Color.acPink)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text("\(breadcrumb) /")
                                .font(ACFont.tech(11.5, weight: .medium))
                                .tracking(0.3)
                                .foregroundStyle(Color.acPink)
                        }
                    }

                    Text(title)
                        .font(.editorial(compact ? 30 : 36, weight: .regular))
                        .tracking(compact ? -0.55 : -0.75)
                        .foregroundStyle(Color.ink)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                if let motif {
                    ACCutoutArtView(
                        motif: motif,
                        polarity: .roseOnWhite,
                        frameless: true,
                        zoom: 1.34
                    )
                    .frame(width: compact ? 64 : 80, height: compact ? 50 : 64)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }

            Rectangle()
                .fill(Color.ink.opacity(0.09))
                .frame(height: 0.8)
        }
    }
}

enum ACSpriteAnimationKind: String {
    case leap = "anim-leap"
    case eye = "anim-eye"
    case pages = "anim-pages"
    case birds = "anim-birds"

    var cutoutMotif: ACCutoutMotif {
        switch self {
        case .leap: return .specimenLoupe
        case .eye: return .specimenLoupe
        case .pages: return .quoteFolio
        case .birds: return .archiveBox
        }
    }
}

enum ACSignalKind: String {
    case hands = "signal-hands"
    case portal = "signal-portal"
    case stack = "signal-stack"
    case wave = "signal-wave"

    var cutoutMotif: ACCutoutMotif {
        switch self {
        case .hands: return .symbolBridge
        case .portal: return .prismFrame
        case .stack: return .specimenLoupe
        case .wave: return .soundWave
        }
    }
}

enum ACSpotKind: String {
    case emptyPage = "collage-nib-pen"
    case emptyLibrary = "collage-reader"
    case blindBox = "collage-blindbox"
    case archiveCrane = "collage-monitors"

    var cutoutMotif: ACCutoutMotif {
        switch self {
        case .emptyPage: return .quoteFolio
        case .emptyLibrary: return .openSpread
        case .blindBox: return .mysteryCube
        case .archiveCrane: return .archiveBox
        }
    }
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

    static func brushUnderline(dark: Bool) -> NSImage? {
        let name = dark ? "brush-underline-dark" : "brush-underline-pink"
        return loadImage(name, ext: "png")
    }

    static func brushCheck(dark: Bool) -> NSImage? {
        let name = dark ? "brush-check-dark" : "brush-check-pink"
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

    static func brushUnderline(dark: Bool) -> UIImage? {
        let name = dark ? "brush-underline-dark" : "brush-underline-pink"
        return loadImage(name, ext: "png", scale: 2)
    }

    static func brushCheck(dark: Bool) -> UIImage? {
        let name = dark ? "brush-check-dark" : "brush-check-pink"
        return loadImage(name, ext: "png", scale: 2)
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
    var color: Color = Color.acPink

    var body: some View {
        ACCutoutArtView(motif: kind.cutoutMotif, polarity: .roseOnWhite, cornerRadius: round(size * 0.24), frameless: true)
            .frame(width: size, height: size)
    }
}

struct ACTotemPlaque: View {
    let kind: ACTotemKind
    var size: CGFloat = 52
    var indigoField: Bool = true

    var body: some View {
        let radius = round(size * 0.24)
        ACCutoutArtView(
            motif: kind.cutoutMotif,
            polarity: indigoField ? .whiteOnRose : .roseOnWhite,
            cornerRadius: radius
        )
        .frame(width: size, height: size)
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
        ACCutoutArtView(
            motif: kind.cutoutMotif,
            polarity: kind == .blindBox ? .whiteOnRose : .roseOnWhite,
            cornerRadius: round(height * 0.20),
            frameless: kind != .blindBox
        )
        .frame(width: height, height: height)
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
            .fill(color.opacity(0.08))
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

enum ACCharcoalGlyph: String, CaseIterable {
    case paperPlane
    case summitFlag
    case speechBridge
    case constellation
    case atelierNib
    case terminalPrompt
    case foldedMap
    case loupe
    case openBook
    case prismFrame
    case shield
    case sparkStar
    case folder
    case sidebar
    case plus
    case minus
    case search
    case inboxTray
    case outline
    case sliders
    case dice
    case sticker
    case trash
    case trashSlash
    case close
    case chevronRight
    case chevronLeft
    case chevronDown
    case chevronUp
    case pageDoc
    case link
    case arrowUpRight
    case restore
    case eye
    case eyeOff
    case pencil
    case split
    case swap
    case clipboard
    case photo
    case film
    case refresh
    case share
    case icloud
    case highlighter

    var stableSeed: Int {
        var h = 5381
        for b in rawValue.utf8 {
            h = ((h << 5) &+ h &+ Int(b)) & 0x0FFF
        }
        return h
    }

    static func forModule(folder: String, icon: String = "", kindString: String = "pages") -> ACCharcoalGlyph {
        if kindString == "books" { return .openBook }
        if kindString == "attachments" { return .prismFrame }
        let low = folder.lowercased()
        if low.contains("wander") || low.contains("wonder") { return .paperPlane }
        if low == "arena" { return .summitFlag }
        if low.contains("lang") { return .speechBridge }
        if low.contains("teach") { return .constellation }
        if low.contains("design") { return .atelierNib }
        if low == "cs" || low.contains("code") || low.contains("dev") { return .terminalPrompt }
        if low.contains("atlas") || low.contains("map") { return .foldedMap }
        if low.contains("case") { return .loupe }
        if low.contains("lib") || low.contains("book") || low.contains("read") { return .openBook }
        if low.contains("attach") || low.contains("media") { return .prismFrame }
        if low.contains("anti") || low.contains("fragile") { return .shield }
        return forSymbol(icon)
    }

    static func forSymbol(_ symbol: String) -> ACCharcoalGlyph {
        let s = symbol.lowercased()
        if s.contains("paperplane") || s.contains("wind") { return .paperPlane }
        if s.contains("flag") || s.contains("trophy") || s.contains("target") || s.contains("chart") { return .summitFlag }
        if s.contains("character") || s.contains("globe") || s.contains("bubble") || s.contains("textformat") { return .speechBridge }
        if s.contains("graduation") || s.contains("lightbulb") || s.contains("atom") { return .constellation }
        if s.contains("paint") || s.contains("pencil.and") || s.contains("scribble") || s.contains("wand") { return .atelierNib }
        if s.contains("terminal") || s.contains("chevron.left.forwardslash") || s.contains("cpu") { return .terminalPrompt }
        if s.contains("map") || s.contains("safari") || s.contains("compass") { return .foldedMap }
        if s.contains("magnifying") || s.contains("doc.text.magnifyingglass") { return .loupe }
        if s.contains("book") { return .openBook }
        if s.contains("photo") || s.contains("camera") { return .prismFrame }
        if s.contains("shield") || s.contains("lock") { return .shield }
        if s.contains("folder") { return .folder }
        if s.contains("sparkle") || s.contains("star") { return .sparkStar }
        return .sparkStar
    }
}

enum ACCharcoalTint: Int {
    case ink = 0
    case muted = 1
    case rose = 2
    case onAccent = 3
}

enum ACCharcoalPenRenderer {
    #if os(macOS)
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 512
        return c
    }()
    #else
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 512
        return c
    }()
    #endif

    private struct GlyphSpec {
        var strokes: [[CGPoint]]
        var dots: [(CGPoint, CGFloat)] = []
        var roseSpot: (CGPoint, CGFloat)? = nil
    }

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x, y: y)
    }

    private static func arc(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat, from a0: CGFloat, to a1: CGFloat, steps: Int = 18) -> [CGPoint] {
        guard steps > 1 else { return [p(cx + cos(a0) * rx, cy + sin(a0) * ry)] }
        return (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            let a = a0 + (a1 - a0) * t
            let wob = 1.0 + 0.022 * sin(a * 3.0 + cx * 0.4)
            return p(cx + cos(a) * rx * wob, cy + sin(a) * ry * wob)
        }
    }

    private static func spec(for glyph: ACCharcoalGlyph) -> GlyphSpec {
        switch glyph {
        case .paperPlane:
            return GlyphSpec(
                strokes: [
                    [p(3.2, 11.4), p(20.4, 4.4), p(15.2, 19.6), p(10.8, 13.8), p(3.2, 11.4)],
                    [p(20.2, 4.5), p(10.8, 13.8), p(10.6, 18.4)]
                ],
                roseSpot: (p(14.2, 12.2), 2.5)
            )
        case .summitFlag:
            return GlyphSpec(
                strokes: [
                    [p(6.4, 20.2), p(6.6, 4.2)],
                    [p(6.7, 4.6), p(18.6, 7.6), p(14.8, 10.6), p(18.2, 13.2), p(6.7, 13.4)]
                ],
                roseSpot: (p(12.2, 9.0), 2.8)
            )
        case .speechBridge:
            return GlyphSpec(
                strokes: [
                    [p(4.0, 6.2), p(14.6, 5.8), p(14.8, 13.4), p(8.6, 13.6), p(5.2, 16.6), p(5.4, 13.5), p(4.0, 13.4), p(4.0, 6.2)],
                    [p(11.4, 10.4), p(20.0, 10.2), p(19.8, 16.8), p(18.2, 16.9), p(18.4, 19.5), p(15.4, 16.9), p(10.8, 16.8), p(10.8, 14.4)]
                ],
                roseSpot: (p(9.4, 9.6), 2.4)
            )
        case .constellation:
            return GlyphSpec(
                strokes: [
                    [p(5.2, 17.6), p(11.6, 7.0), p(18.8, 14.8)],
                    [p(11.6, 7.0), p(18.4, 5.4)]
                ],
                dots: [(p(5.2, 17.6), 1.7), (p(11.6, 7.0), 2.0), (p(18.8, 14.8), 1.7), (p(18.4, 5.4), 1.35)],
                roseSpot: (p(11.6, 7.0), 2.7)
            )
        case .atelierNib:
            return GlyphSpec(
                strokes: [
                    [p(18.8, 4.4), p(13.6, 6.8), p(6.2, 17.8), p(17.2, 10.4), p(19.6, 5.2), p(18.8, 4.4)],
                    [p(6.2, 17.8), p(10.8, 13.2)],
                    [p(4.4, 19.8), p(9.2, 19.2), p(14.6, 19.9), p(19.4, 18.8)]
                ],
                dots: [(p(11.4, 12.6), 1.15)],
                roseSpot: (p(13.6, 10.4), 2.5)
            )
        case .terminalPrompt:
            return GlyphSpec(
                strokes: [
                    [p(3.8, 5.4), p(20.2, 5.2), p(20.0, 18.8), p(4.0, 19.0), p(3.8, 5.4)],
                    [p(7.4, 9.4), p(11.2, 12.2), p(7.4, 15.0)],
                    [p(12.8, 15.2), p(16.8, 15.1)]
                ],
                roseSpot: (p(9.6, 12.2), 2.5)
            )
        case .foldedMap:
            return GlyphSpec(
                strokes: [
                    [p(3.6, 6.4), p(9.2, 4.4), p(14.8, 6.6), p(20.4, 4.6), p(20.2, 17.6), p(14.8, 19.6), p(9.2, 17.4), p(3.8, 19.4), p(3.6, 6.4)],
                    [p(9.2, 4.6), p(9.2, 17.2)],
                    [p(14.8, 6.8), p(14.8, 19.4)]
                ],
                roseSpot: (p(12.0, 12.0), 2.6)
            )
        case .loupe:
            return GlyphSpec(
                strokes: [
                    arc(cx: 10.4, cy: 10.4, rx: 5.8, ry: 5.7, from: 0.1, to: .pi * 2.06),
                    [p(14.7, 14.7), p(19.8, 19.8)]
                ],
                roseSpot: (p(10.2, 10.2), 3.1)
            )
        case .openBook:
            return GlyphSpec(
                strokes: [
                    [p(12.0, 6.4), p(9.0, 5.2), p(3.8, 5.8), p(3.8, 18.2), p(9.2, 17.6), p(12.0, 19.0)],
                    [p(12.0, 6.4), p(15.0, 5.2), p(20.2, 5.8), p(20.2, 18.2), p(14.8, 17.6), p(12.0, 19.0)],
                    [p(12.0, 6.4), p(12.0, 19.0)]
                ],
                roseSpot: (p(16.2, 11.6), 2.6)
            )
        case .prismFrame:
            return GlyphSpec(
                strokes: [
                    [p(3.8, 5.4), p(20.2, 5.2), p(20.0, 18.8), p(4.0, 19.0), p(3.8, 5.4)],
                    [p(4.6, 16.8), p(9.6, 11.8), p(13.4, 15.2), p(16.4, 12.6), p(19.6, 16.4)]
                ],
                dots: [(p(15.6, 9.0), 1.55)],
                roseSpot: (p(15.6, 9.0), 2.4)
            )
        case .shield:
            return GlyphSpec(
                strokes: [
                    [p(12.0, 3.6), p(19.2, 6.4), p(18.4, 13.4), p(12.0, 20.4), p(5.6, 13.4), p(4.8, 6.4), p(12.0, 3.6)],
                    [p(12.0, 7.4), p(12.0, 16.2)]
                ],
                roseSpot: (p(12.0, 11.6), 2.6)
            )
        case .sparkStar:
            return GlyphSpec(
                strokes: [
                    [p(12.0, 3.4), p(13.9, 10.1), p(20.6, 12.0), p(13.9, 13.9), p(12.0, 20.6), p(10.1, 13.9), p(3.4, 12.0), p(10.1, 10.1), p(12.0, 3.4)]
                ],
                dots: [(p(18.2, 5.8), 1.15)],
                roseSpot: (p(12.0, 12.0), 2.6)
            )
        case .folder:
            return GlyphSpec(
                strokes: [
                    [p(3.6, 6.4), p(9.6, 6.2), p(11.6, 8.6), p(20.4, 8.5), p(20.1, 18.6), p(3.9, 18.8), p(3.6, 6.4)]
                ],
                roseSpot: (p(12.0, 13.6), 2.7)
            )
        case .sidebar:
            return GlyphSpec(
                strokes: [
                    [p(3.6, 5.2), p(20.4, 5.0), p(20.2, 18.8), p(3.8, 19.0), p(3.6, 5.2)],
                    [p(9.2, 5.4), p(9.2, 18.8)]
                ],
                roseSpot: (p(6.4, 12.0), 2.2)
            )
        case .plus:
            return GlyphSpec(
                strokes: [
                    [p(12.0, 5.0), p(12.0, 19.0)],
                    [p(5.0, 12.0), p(19.0, 12.0)]
                ]
            )
        case .minus:
            return GlyphSpec(
                strokes: [
                    [p(5.2, 12.0), p(18.8, 12.0)]
                ]
            )
        case .search:
            return GlyphSpec(
                strokes: [
                    arc(cx: 10.5, cy: 10.5, rx: 5.7, ry: 5.6, from: 0.2, to: .pi * 2.08),
                    [p(14.8, 14.8), p(19.6, 19.6)]
                ],
                roseSpot: (p(10.5, 10.5), 2.7)
            )
        case .inboxTray:
            return GlyphSpec(
                strokes: [
                    [p(12.0, 4.0), p(12.0, 13.6)],
                    [p(8.4, 10.2), p(12.0, 13.8), p(15.6, 10.2)],
                    [p(4.2, 13.4), p(4.0, 19.2), p(20.0, 19.0), p(19.8, 13.4)]
                ],
                roseSpot: (p(12.0, 15.6), 2.4)
            )
        case .outline:
            return GlyphSpec(
                strokes: [
                    [p(4.2, 6.6), p(19.6, 6.5)],
                    [p(8.2, 12.0), p(19.6, 12.0)],
                    [p(8.2, 17.4), p(17.2, 17.3)]
                ],
                dots: [(p(4.6, 12.0), 1.15), (p(4.6, 17.4), 1.15)],
                roseSpot: (p(4.6, 12.0), 2.0)
            )
        case .sliders:
            return GlyphSpec(
                strokes: [
                    [p(4.0, 8.2), p(7.2, 8.2)],
                    [p(12.0, 8.2), p(20.0, 8.1)],
                    arc(cx: 9.6, cy: 8.2, rx: 2.2, ry: 2.2, from: 0, to: .pi * 2.04, steps: 12),
                    [p(4.0, 15.8), p(12.2, 15.9)],
                    [p(17.0, 15.8), p(20.0, 15.8)],
                    arc(cx: 14.6, cy: 15.8, rx: 2.2, ry: 2.2, from: 0, to: .pi * 2.04, steps: 12)
                ],
                roseSpot: (p(9.6, 8.2), 2.0)
            )
        case .dice:
            return GlyphSpec(
                strokes: [
                    [p(4.4, 8.2), p(12.0, 4.0), p(19.6, 8.2), p(19.4, 16.4), p(12.0, 20.2), p(4.6, 16.4), p(4.4, 8.2)],
                    [p(4.6, 8.4), p(12.0, 12.2), p(19.4, 8.4)],
                    [p(12.0, 12.2), p(12.0, 20.0)]
                ],
                dots: [(p(12.0, 8.0), 1.15), (p(8.2, 14.4), 1.1), (p(15.6, 14.4), 1.1)],
                roseSpot: (p(12.0, 8.0), 2.3)
            )
        case .sticker:
            return GlyphSpec(
                strokes: [
                    [p(4.8, 5.0), p(19.0, 4.8), p(19.0, 13.6), p(13.6, 19.0), p(5.0, 19.0), p(4.8, 5.0)],
                    [p(13.5, 18.8), p(13.6, 13.6), p(18.8, 13.6)]
                ],
                roseSpot: (p(10.2, 10.6), 2.5)
            )
        case .trash:
            return GlyphSpec(
                strokes: [
                    [p(4.4, 6.8), p(19.6, 6.6)],
                    [p(9.2, 6.6), p(9.6, 4.2), p(14.4, 4.2), p(14.8, 6.6)],
                    [p(6.4, 7.0), p(7.4, 19.6), p(16.6, 19.6), p(17.6, 7.0)],
                    [p(10.4, 10.4), p(10.6, 16.4)],
                    [p(13.6, 10.4), p(13.4, 16.4)]
                ],
                roseSpot: (p(12.0, 13.2), 2.5)
            )
        case .trashSlash:
            return GlyphSpec(
                strokes: [
                    [p(4.4, 6.8), p(19.6, 6.6)],
                    [p(6.4, 7.0), p(7.4, 19.6), p(16.6, 19.6), p(17.6, 7.0)],
                    [p(4.2, 4.2), p(19.8, 19.8)]
                ],
                roseSpot: (p(12.0, 13.0), 2.5)
            )
        case .close:
            return GlyphSpec(
                strokes: [
                    [p(6.0, 6.0), p(18.0, 18.0)],
                    [p(18.0, 6.0), p(6.0, 18.0)]
                ]
            )
        case .chevronRight:
            return GlyphSpec(
                strokes: [
                    [p(9.0, 5.6), p(15.6, 12.0), p(9.0, 18.4)]
                ]
            )
        case .chevronLeft:
            return GlyphSpec(
                strokes: [
                    [p(15.0, 5.6), p(8.4, 12.0), p(15.0, 18.4)]
                ]
            )
        case .chevronDown:
            return GlyphSpec(
                strokes: [
                    [p(5.6, 9.2), p(12.0, 15.6), p(18.4, 9.2)]
                ]
            )
        case .chevronUp:
            return GlyphSpec(
                strokes: [
                    [p(5.6, 15.0), p(12.0, 8.6), p(18.4, 15.0)]
                ]
            )
        case .pageDoc:
            return GlyphSpec(
                strokes: [
                    [p(6.0, 4.2), p(14.8, 4.2), p(18.2, 7.6), p(18.0, 19.8), p(6.0, 19.8), p(6.0, 4.2)],
                    [p(14.6, 4.4), p(14.6, 7.8), p(18.0, 7.8)],
                    [p(9.0, 11.4), p(15.0, 11.3)],
                    [p(9.0, 15.2), p(13.6, 15.1)]
                ],
                roseSpot: (p(11.6, 13.2), 2.3)
            )
        case .link:
            return GlyphSpec(
                strokes: [
                    [p(9.8, 14.2), p(7.4, 16.6), p(5.0, 16.6), p(4.4, 14.2), p(6.8, 11.6), p(9.4, 11.4)],
                    [p(14.2, 9.8), p(16.6, 7.4), p(19.0, 7.4), p(19.6, 9.8), p(17.2, 12.4), p(14.6, 12.6)],
                    [p(9.2, 14.8), p(14.8, 9.2)]
                ],
                roseSpot: (p(12.0, 12.0), 2.1)
            )
        case .arrowUpRight:
            return GlyphSpec(
                strokes: [
                    [p(6.4, 17.6), p(17.6, 6.4)],
                    [p(9.2, 6.4), p(17.6, 6.4), p(17.6, 14.8)]
                ]
            )
        case .restore:
            return GlyphSpec(
                strokes: [
                    [p(8.6, 6.2), p(4.6, 9.8), p(8.6, 13.4)],
                    [p(5.0, 9.8), p(14.4, 9.8), p(18.4, 11.6), p(19.0, 15.2), p(16.6, 18.4), p(10.8, 18.6)]
                ]
            )
        case .eye:
            return GlyphSpec(
                strokes: [
                    [p(3.2, 12.0), p(7.6, 7.2), p(12.0, 6.4), p(16.4, 7.2), p(20.8, 12.0), p(16.4, 16.8), p(12.0, 17.6), p(7.6, 16.8), p(3.2, 12.0)],
                    arc(cx: 12.0, cy: 12.0, rx: 2.4, ry: 2.4, from: 0, to: .pi * 2.04, steps: 12)
                ],
                roseSpot: (p(12.0, 12.0), 2.0)
            )
        case .eyeOff:
            return GlyphSpec(
                strokes: [
                    [p(3.4, 12.0), p(7.8, 7.4), p(12.0, 6.6), p(16.4, 7.4), p(20.6, 12.0)],
                    [p(4.6, 4.6), p(19.4, 19.4)]
                ]
            )
        case .pencil:
            return GlyphSpec(
                strokes: [
                    [p(15.6, 4.6), p(19.4, 8.4), p(8.8, 19.0), p(4.4, 19.6), p(5.0, 15.2), p(15.6, 4.6)],
                    [p(13.4, 6.8), p(17.2, 10.6)]
                ],
                roseSpot: (p(15.4, 8.6), 2.2)
            )
        case .split:
            return GlyphSpec(
                strokes: [
                    [p(3.8, 5.2), p(20.2, 5.0), p(20.0, 18.8), p(4.0, 19.0), p(3.8, 5.2)],
                    [p(12.0, 5.2), p(12.0, 18.8)]
                ],
                roseSpot: (p(16.0, 12.0), 2.3)
            )
        case .swap:
            return GlyphSpec(
                strokes: [
                    [p(5.2, 8.8), p(18.6, 8.8)],
                    [p(15.2, 5.8), p(18.6, 8.8), p(15.2, 11.8)],
                    [p(18.8, 15.2), p(5.4, 15.2)],
                    [p(8.8, 12.2), p(5.4, 15.2), p(8.8, 18.2)]
                ]
            )
        case .clipboard:
            return GlyphSpec(
                strokes: [
                    [p(8.8, 5.4), p(5.8, 5.6), p(5.6, 19.6), p(18.4, 19.4), p(18.2, 5.6), p(15.2, 5.4)],
                    [p(9.0, 3.8), p(15.0, 3.8), p(15.0, 6.8), p(9.0, 6.8), p(9.0, 3.8)]
                ],
                roseSpot: (p(12.0, 13.0), 2.4)
            )
        case .photo:
            return GlyphSpec(
                strokes: [
                    [p(3.8, 5.4), p(20.2, 5.2), p(20.0, 18.8), p(4.0, 19.0), p(3.8, 5.4)],
                    [p(4.6, 16.6), p(9.4, 11.8), p(13.6, 15.4), p(16.6, 12.8), p(19.6, 16.4)]
                ],
                dots: [(p(15.4, 9.0), 1.45)],
                roseSpot: (p(15.4, 9.0), 2.2)
            )
        case .film:
            return GlyphSpec(
                strokes: [
                    [p(3.8, 5.2), p(20.2, 5.0), p(20.0, 18.8), p(4.0, 19.0), p(3.8, 5.2)],
                    [p(7.6, 5.2), p(7.6, 18.8)],
                    [p(16.4, 5.2), p(16.4, 18.8)],
                    [p(10.4, 9.6), p(14.6, 12.0), p(10.4, 14.4), p(10.4, 9.6)]
                ],
                roseSpot: (p(12.0, 12.0), 2.2)
            )
        case .refresh:
            return GlyphSpec(
                strokes: [
                    arc(cx: 12.0, cy: 12.0, rx: 6.6, ry: 6.5, from: -0.6, to: .pi * 1.42, steps: 16),
                    [p(15.2, 4.4), p(18.6, 7.6), p(14.4, 8.6)]
                ]
            )
        case .share:
            return GlyphSpec(
                strokes: [
                    [p(12.0, 14.6), p(12.0, 4.2)],
                    [p(8.4, 7.8), p(12.0, 4.0), p(15.6, 7.8)],
                    [p(6.0, 11.4), p(5.8, 19.4), p(18.2, 19.2), p(18.0, 11.4)]
                ]
            )
        case .icloud:
            return GlyphSpec(
                strokes: [
                    [p(6.6, 17.6), p(17.8, 17.6), p(20.2, 15.2), p(19.6, 11.8), p(16.8, 10.6), p(15.2, 7.0), p(11.0, 6.4), p(8.2, 9.4), p(5.0, 10.4), p(4.0, 14.2), p(6.6, 17.6)]
                ],
                roseSpot: (p(12.2, 12.8), 2.5)
            )
        case .highlighter:
            return GlyphSpec(
                strokes: [
                    [p(14.6, 4.4), p(19.4, 9.2), p(11.2, 17.4), p(6.4, 12.6), p(14.6, 4.4)],
                    [p(6.4, 12.8), p(4.6, 18.8), p(10.8, 17.4)],
                    [p(4.4, 20.0), p(19.2, 20.0)]
                ],
                roseSpot: (p(12.8, 11.0), 2.5)
            )
        }
    }

    private static func subdivide(_ pts: [CGPoint], seed: Int) -> [CGPoint] {
        guard pts.count >= 2 else { return pts }
        var dense: [CGPoint] = [pts[0]]
        for i in 0..<(pts.count - 1) {
            let a = pts[i]
            let b = pts[i + 1]
            let dist = hypot(b.x - a.x, b.y - a.y)
            let steps = max(2, Int(ceil(dist / 0.72)))
            let dx = b.x - a.x
            let dy = b.y - a.y
            let len = max(0.001, dist)
            let nx = -dy / len
            let ny = dx / len
            for s in 1...steps {
                let t = CGFloat(s) / CGFloat(steps)
                let env = sin(.pi * t)
                let wob = 0.13 * env * sin(t * 7.3 + CGFloat((seed & 0x0FFF) * 3 + i) * 1.7)
                dense.append(CGPoint(x: a.x + dx * t + nx * wob, y: a.y + dy * t + ny * wob))
            }
        }
        return dense
    }

    private static func drawVariableStroke(_ rawPts: [CGPoint], in ctx: CGContext, scale: CGFloat, baseWidth: CGFloat, seed: Int) {
        let pts = subdivide(rawPts, seed: seed).map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
        guard pts.count >= 2 else { return }
        var cumLen: [CGFloat] = [0]
        for i in 1..<pts.count {
            cumLen.append(cumLen[i - 1] + hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y))
        }
        let total = max(0.001, cumLen.last ?? 1)
        let phase = CGFloat(seed) * 1.37
        var leftSide: [CGPoint] = []
        var rightSide: [CGPoint] = []
        var radii: [CGFloat] = []

        for i in 0..<pts.count {
            let prev = pts[max(0, i - 1)]
            let next = pts[min(pts.count - 1, i + 1)]
            var tx = next.x - prev.x
            var ty = next.y - prev.y
            let tLen = hypot(tx, ty)
            if tLen > 0.0001 {
                tx /= tLen
                ty /= tLen
            } else {
                tx = 1
                ty = 0
            }
            let nx = -ty
            let ny = tx
            let u = cumLen[i] / total
            let swell = 0.75 + 0.42 * sin(.pi * pow(u, 0.85)) + 0.14 * sin(u * .pi * 2.8 + phase)
            let halfW = max(0.45, baseWidth * scale * 0.5 * swell)
            radii.append(halfW)
            leftSide.append(CGPoint(x: pts[i].x + nx * halfW, y: pts[i].y + ny * halfW))
            rightSide.append(CGPoint(x: pts[i].x - nx * halfW, y: pts[i].y - ny * halfW))
        }

        ctx.beginPath()
        ctx.move(to: leftSide[0])
        for i in 1..<leftSide.count {
            ctx.addLine(to: leftSide[i])
        }
        for i in stride(from: rightSide.count - 1, through: 0, by: -1) {
            ctx.addLine(to: rightSide[i])
        }
        ctx.closePath()
        ctx.fillPath()

        for idx in [0, pts.count - 1] {
            let r = radii[idx]
            ctx.fillEllipse(in: CGRect(x: pts[idx].x - r, y: pts[idx].y - r, width: r * 2, height: r * 2))
        }
    }

    private static func renderCGImage(
        glyph: ACCharcoalGlyph,
        pointSize: CGFloat,
        lineWidth: CGFloat,
        dark: Bool,
        active: Bool,
        hovered: Bool,
        tint: ACCharcoalTint
    ) -> CGImage? {
        let pxScale: CGFloat = 3.0
        let dim = max(18, Int((pointSize * pxScale).rounded(.up)))
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dim,
            height: dim,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.translateBy(x: 0, y: CGFloat(dim))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let unitScale = CGFloat(dim) / 24.0
        let gSpec = spec(for: glyph)

        let roseRGB = dark ? ACPalette.magentaDark : ACPalette.magentaLight
        let inkRGB = dark ? ACPalette.inkDark : ACPalette.inkLight
        let paperRGB = ACPalette.canvasLight

        if active, tint != .onAccent, let (spotCenter, spotR) = gSpec.roseSpot {
            ctx.setFillColor(CGColor(
                colorSpace: cs,
                components: [CGFloat(roseRGB.0), CGFloat(roseRGB.1), CGFloat(roseRGB.2), dark ? 0.42 : 0.30]
            )!)
            let cx = (spotCenter.x + 0.7) * unitScale
            let cy = (spotCenter.y - 0.5) * unitScale
            let rx = spotR * unitScale * 1.08
            let ry = spotR * unitScale * 0.92
            ctx.fillEllipse(in: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
        }

        let strokeRGBA: [CGFloat]
        switch tint {
        case .onAccent:
            strokeRGBA = [CGFloat(paperRGB.0), CGFloat(paperRGB.1), CGFloat(paperRGB.2), 0.98]
        case .rose:
            strokeRGBA = [CGFloat(roseRGB.0), CGFloat(roseRGB.1), CGFloat(roseRGB.2), 0.96]
        case .muted:
            strokeRGBA = [CGFloat(inkRGB.0), CGFloat(inkRGB.1), CGFloat(inkRGB.2), hovered ? 0.76 : 0.46]
        case .ink:
            let alpha: CGFloat = active ? 0.98 : (hovered ? 0.90 : 0.66)
            strokeRGBA = [CGFloat(inkRGB.0), CGFloat(inkRGB.1), CGFloat(inkRGB.2), alpha]
        }

        ctx.setFillColor(CGColor(colorSpace: cs, components: strokeRGBA)!)

        let normalizedBaseW = lineWidth * (24.0 / max(12.0, pointSize)) * 0.88
        for (idx, stroke) in gSpec.strokes.enumerated() {
            drawVariableStroke(stroke, in: ctx, scale: unitScale, baseWidth: normalizedBaseW, seed: glyph.stableSeed + idx * 17)
        }
        for (center, radius) in gSpec.dots {
            let r = radius * unitScale
            let cx = center.x * unitScale
            let cy = center.y * unitScale
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }

        return ctx.makeImage()
    }

    #if os(macOS)
    static func image(
        glyph: ACCharcoalGlyph,
        pointSize: CGFloat,
        lineWidth: CGFloat,
        dark: Bool,
        active: Bool,
        hovered: Bool,
        tint: ACCharcoalTint
    ) -> NSImage? {
        let qSize = Int((pointSize * 2).rounded())
        let qW = Int((lineWidth * 10).rounded())
        let key = "\(glyph.rawValue)|\(qSize)|\(qW)|\(dark ? 1 : 0)|\(active ? 1 : 0)|\(hovered ? 1 : 0)|\(tint.rawValue)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let cg = renderCGImage(glyph: glyph, pointSize: pointSize, lineWidth: lineWidth, dark: dark, active: active, hovered: hovered, tint: tint) else {
            return nil
        }
        let img = NSImage(cgImage: cg, size: NSSize(width: pointSize, height: pointSize))
        cache.setObject(img, forKey: key)
        return img
    }
    #else
    static func image(
        glyph: ACCharcoalGlyph,
        pointSize: CGFloat,
        lineWidth: CGFloat,
        dark: Bool,
        active: Bool,
        hovered: Bool,
        tint: ACCharcoalTint
    ) -> UIImage? {
        let qSize = Int((pointSize * 2).rounded())
        let qW = Int((lineWidth * 10).rounded())
        let key = "\(glyph.rawValue)|\(qSize)|\(qW)|\(dark ? 1 : 0)|\(active ? 1 : 0)|\(hovered ? 1 : 0)|\(tint.rawValue)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let cg = renderCGImage(glyph: glyph, pointSize: pointSize, lineWidth: lineWidth, dark: dark, active: active, hovered: hovered, tint: tint) else {
            return nil
        }
        let img = UIImage(cgImage: cg, scale: 3.0, orientation: .up)
        cache.setObject(img, forKey: key)
        return img
    }
    #endif
}

struct ACCharcoalIcon: View {
    let glyph: ACCharcoalGlyph
    var size: CGFloat = 15.5
    var lineWidth: CGFloat = 1.65
    var active: Bool = false
    var hovered: Bool = false
    var tint: ACCharcoalTint = .ink
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        Group {
            #if os(macOS)
            if let img = ACCharcoalPenRenderer.image(
                glyph: glyph,
                pointSize: size,
                lineWidth: lineWidth,
                dark: dark,
                active: active,
                hovered: hovered,
                tint: tint
            ) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
            #else
            if let img = ACCharcoalPenRenderer.image(
                glyph: glyph,
                pointSize: size,
                lineWidth: lineWidth,
                dark: dark,
                active: active,
                hovered: hovered,
                tint: tint
            ) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
            #endif
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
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

    private var mappedGlyph: ACCharcoalGlyph {
        switch kind {
        case .blindBox: return .dice
        case .library: return .openBook
        case .stickers: return .sticker
        case .settings: return .sliders
        case .pageDoc: return .pageDoc
        case .plus: return .plus
        case .swap: return .swap
        }
    }

    var body: some View {
        let resolvedTint: ACCharcoalTint = inverted ? .onAccent : (strokeColor == .acPink ? .rose : .ink)
        ACCharcoalIcon(
            glyph: mappedGlyph,
            size: size,
            lineWidth: lineWidth,
            active: active,
            hovered: hovered,
            tint: resolvedTint
        )
    }
}

struct ACHandEmptyPageView: View {
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            ACCutoutArtView(motif: .quoteFolio, polarity: .whiteOnRose, cornerRadius: 18)
                .frame(width: 112, height: 112)
                .scaleEffect(hovered ? 1.03 : 1.0)
                .shadow(color: .black.opacity(hovered ? 0.08 : 0.03), radius: 14, y: 4)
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
    var onAccent: Bool = false
    @State private var phase = false

    var body: some View {
        let ink: Color = onAccent ? ACPalette.onAccent : Color.acPink
        ZStack {
            Circle()
                .fill(ink.opacity(onAccent ? 0.28 : 0.22))
                .frame(width: size * 0.48, height: size * 0.48)
            Circle()
                .trim(from: 0.14, to: 0.80)
                .stroke(ink, style: StrokeStyle(lineWidth: max(1.6, size * 0.13), lineCap: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(phase ? 360 : 0))
        }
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
    @State private var pulse = false

    var body: some View {
        Group {
            switch visual {
            case .birdsCheck:
                ACBrushCheckView(size: 24, animated: true)
                    .padding(10)
                    .background { ACSoftPaperMist(spread: 20, centerOpacity: 0.84) }
            case .eyeLoop:
                ACPressSpinner(size: 18)
                    .padding(11)
                    .background { ACSoftPaperMist(spread: 20, centerOpacity: 0.84) }
            case .birdsCount(let n):
                HStack(alignment: .center, spacing: 6) {
                    ACBrushCheckView(size: 18, animated: true)
                    Text("+\(n)")
                        .font(ACFont.tech(12, weight: .bold))
                        .foregroundStyle(Color.acPink)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background { ACSoftPaperMist(spread: 20, centerOpacity: 0.84) }
            case .pagesFile(let name):
                HStack(alignment: .center, spacing: 8) {
                    ACPressSpinner(size: 14)
                    Text(name)
                        .font(ACFont.tech(11.5, weight: .semibold))
                        .foregroundStyle(Color.ink.opacity(0.80))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 200, alignment: .leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background { ACSoftPaperMist(spread: 22, centerOpacity: 0.84) }
            case .error(let message):
                HStack(alignment: .center, spacing: 8) {
                    Capsule()
                        .fill(Color.acPink)
                        .frame(width: 3)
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
                .background { ACSoftPaperMist(spread: 22, centerOpacity: 0.86) }
            }
        }
    }
}

struct ACFloatingFindBar: View {
    @Binding var query: String
    var placeholder: String = ""
    var matchCount: Int? = nil
    var currentMatch: Int? = nil
    var isSearching: Bool = false
    var isFocused: FocusState<Bool>.Binding
    var onPrevious: (() -> Void)? = nil
    var onNext: (() -> Void)? = nil
    var onSubmit: (() -> Void)? = nil
    var onClose: () -> Void

    var body: some View {
        let hasQuery = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let barShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let btnShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 8) {
            ACCharcoalIcon(glyph: .search, size: 13.5, tint: .muted)

            #if os(macOS)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(Color.ink)
                .focused(isFocused)
                .frame(minWidth: 156, maxWidth: 210)
                .onSubmit { onSubmit?() }
                .onExitCommand { onClose() }
            #else
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Color.ink)
                .focused(isFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minWidth: 140, maxWidth: 220)
                .submitLabel(.search)
                .onSubmit { onSubmit?() }
            #endif

            if isSearching {
                ACPressSpinner(size: 11)
            } else if hasQuery, let matchCount {
                let text: String = {
                    if let currentMatch, matchCount > 0 {
                        return "\(currentMatch)/\(matchCount)"
                    }
                    return "\(matchCount)"
                }()
                Text(text)
                    .font(ACFont.tech(10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(matchCount == 0 ? Color.acPink : Color.ink.opacity(0.56))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(matchCount == 0 ? Color.acPink.opacity(0.12) : Color.ink.opacity(0.055))
                    )
            }

            if let onPrevious, let onNext {
                let empty = (matchCount ?? 0) == 0
                Button(action: onPrevious) {
                    ACCharcoalIcon(glyph: .chevronUp, size: 12)
                        .frame(width: 22, height: 22)
                        .background(Color.ink.opacity(0.055), in: btnShape)
                        .contentShape(btnShape)
                }
                .buttonStyle(ACStampPressStyle(depth: 1.0))
                .disabled(empty)
                .opacity(empty ? 0.35 : 1)

                Button(action: onNext) {
                    ACCharcoalIcon(glyph: .chevronDown, size: 12)
                        .frame(width: 22, height: 22)
                        .background(Color.ink.opacity(0.055), in: btnShape)
                        .contentShape(btnShape)
                }
                .buttonStyle(ACStampPressStyle(depth: 1.0))
                .disabled(empty)
                .opacity(empty ? 0.35 : 1)
            }

            #if os(macOS)
            Button(action: onClose) {
                ACCharcoalIcon(glyph: .close, size: 11.5)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.ink.opacity(0.055)))
                    .contentShape(Circle())
            }
            .buttonStyle(ACStampPressStyle(depth: 1.0))
            .keyboardShortcut(.escape, modifiers: [])
            #else
            Button(action: onClose) {
                ACCharcoalIcon(glyph: .close, size: 12)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.ink.opacity(0.06)))
                    .contentShape(Circle())
            }
            .buttonStyle(ACStampPressStyle(depth: 1.0, haptic: .light))
            #endif
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        #if os(macOS)
        .frame(height: 36)
        #else
        .frame(height: 40)
        #endif
        .background(ACPalette.surfaceCard, in: barShape)
        .overlay(barShape.strokeBorder(Color.ink.opacity(0.11), lineWidth: 0.85))
        .shadow(color: .black.opacity(0.07), radius: 14, x: 0, y: 4)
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
                ACCharcoalIcon(glyph: .link, size: 13.5, tint: .rose)
                Text(displayHost)
                    .font(ACFont.tech(11.5, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 180, alignment: .leading)
                Button(action: onClip) {
                    ACCharcoalIcon(glyph: .inboxTray, size: 14, tint: .rose)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth: 1.0))
                .help(actionLabel)
                .accessibilityLabel(actionLabel)
                Button(action: onDismiss) {
                    ACCharcoalIcon(glyph: .close, size: 11.5, tint: .muted)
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
                Text(title)
                    .font(.editorial(21, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let onClose {
                    Button(action: onClose) {
                        ACCharcoalIcon(glyph: .close, size: 13)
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
                .fill(Color.ink.opacity(0.075))
                .frame(height: 0.8)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 6)
    }
}

extension Font {
    static func poster(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        #if os(macOS)
        let mapped: NSFont.Weight
        switch weight {
        case .ultraLight: mapped = .ultraLight
        case .thin: mapped = .thin
        case .light: mapped = .light
        case .regular: mapped = .regular
        case .medium: mapped = .medium
        case .semibold: mapped = .semibold
        case .bold: mapped = .bold
        case .heavy: mapped = .heavy
        case .black: mapped = .black
        default: mapped = .semibold
        }
        return .editorial(size, weight: mapped)
        #else
        let mapped: UIFont.Weight
        switch weight {
        case .ultraLight: mapped = .ultraLight
        case .thin: mapped = .thin
        case .light: mapped = .light
        case .regular: mapped = .regular
        case .medium: mapped = .medium
        case .semibold: mapped = .semibold
        case .bold: mapped = .bold
        case .heavy: mapped = .heavy
        case .black: mapped = .black
        default: mapped = .semibold
        }
        return .editorial(size, weight: mapped)
        #endif
    }
}

struct ACPosterTitle: View {
    let text: String
    var size: CGFloat = 34
    var weight: Font.Weight = .semibold
    var color: Color = Color.ink
    var onDarkSurface: Bool? = nil
    var animateOverprint: Bool = true

    var body: some View {
        Text(text)
            .font(.poster(size, weight: weight == .bold || weight == .heavy ? .semibold : weight))
            .tracking(-size * 0.018)
            .foregroundStyle(color)
    }
}

struct ACSpriteLoopView: View {
    let kind: ACSpriteAnimationKind
    var height: CGFloat = 96
    var fps: Double = 5.5
    var paused: Bool = false
    var onDarkSurface: Bool? = nil
    var echoOnHover: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    var body: some View {
        let side = max(36, height)
        ACCutoutArtView(
            motif: kind.cutoutMotif,
            polarity: .roseOnWhite,
            cornerRadius: round(side * 0.22),
            frameless: true
        )
        .frame(width: side, height: side)
        .scaleEffect(!paused && !reduceMotion && breathing ? 1.035 : 0.985)
        .onAppear {
            guard !paused, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                breathing = true
            }
        }
    }
}

struct ACSignalArtwork: View {
    let kind: ACSignalKind
    var height: CGFloat = 104
    var onDarkSurface: Bool? = nil
    var animateEntry: Bool = true

    var body: some View {
        let side = max(44, height)
        ACCutoutArtView(
            motif: kind.cutoutMotif,
            polarity: .roseOnWhite,
            cornerRadius: round(side * 0.22),
            frameless: true
        )
        .frame(width: side, height: side)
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
