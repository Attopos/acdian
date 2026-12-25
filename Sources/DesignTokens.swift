import SwiftUI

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
            .foregroundStyle(accent ? Color(red: 0.067, green: 0.063, blue: 0.063) : Color.canvas)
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
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18), value: active)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18), value: hovered)
    }
}

struct ACHandEmptyPageView: View {
    let action: () -> Void
    @State private var hovered = false
    @State private var caretOn = true

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    ACChamferedShape(chamfer: 9)
                        .fill(Color.acPink)
                        .overlay(ACWornInkOverlay(seed: 0x44A18B07, opacity: 0.12))
                        .frame(width: 58, height: 74)
                        .offset(x: hovered ? 11 : 8, y: hovered ? 9 : 7)
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(Color.canvas)
                        Rectangle().strokeBorder(Color.ink, lineWidth: 2)
                        VStack(alignment: .leading, spacing: 8) {
                            Rectangle().fill(Color.ink).frame(width: 30, height: 2.5)
                            Rectangle().fill(Color.ink.opacity(0.45)).frame(width: 22, height: 1.5)
                            Rectangle()
                                .fill(Color.acPink)
                                .frame(width: 2.5, height: 13)
                                .opacity(caretOn ? 1 : 0.12)
                                .padding(.top, 4)
                        }
                        .padding(.top, 14)
                        .padding(.leading, 11)
                    }
                    .frame(width: 58, height: 74)
                    .offset(y: hovered ? -2 : 0)
                }
                .frame(width: 80, height: 92)
                HStack(spacing: 6) {
                    ACKnockoutStamp(text: "00", accent: hovered, size: 10)
                    Text("BLANK SHEET · ⌘N")
                        .font(ACFont.tech(10.5, weight: .medium))
                        .tracking(0.8)
                        .foregroundStyle(Color.ink.opacity(hovered ? 0.95 : 0.52))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18), value: hovered)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 680_000_000)
                withAnimation(.easeInOut(duration: 0.22)) { caretOn.toggle() }
            }
        }
    }
}
