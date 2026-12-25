import SwiftUI

enum ACRadius {
    static let sharp: CGFloat = 0
    static let control: CGFloat = 4
    static let surface: CGFloat = 8
}

enum ACLayout {
    static let topbarHeight: CGFloat = 44
    static let contentWidth: CGFloat = 760
    static let editorColumnWidth: CGFloat = 876
    static let edgeTriggerWidth: CGFloat = 14
    static let drawerWidth: CGFloat = 264
    static let grid: CGFloat = 8
}

enum ACFont {
    static func tech(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

enum ACPalette {
    static let magentaLight: (Double, Double, Double) = (0.839, 0.157, 0.447)
    static let magentaDark: (Double, Double, Double) = (0.949, 0.298, 0.580)
    static let canvasLight: (Double, Double, Double) = (0.957, 0.949, 0.933)
    static let canvasDark: (Double, Double, Double) = (0.067, 0.067, 0.071)
    static let railLight: (Double, Double, Double) = (0.925, 0.914, 0.890)
    static let railDark: (Double, Double, Double) = (0.094, 0.094, 0.102)
    static let inkLight: (Double, Double, Double) = (0.082, 0.078, 0.078)
    static let inkDark: (Double, Double, Double) = (0.941, 0.929, 0.910)
    static let magentaHexLight = "#d62872"
    static let magentaHexDark = "#f24c94"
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

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.acPink.opacity(active ? 0.24 : (hovered ? 0.14 : 0)))
                .frame(width: size * 0.62, height: size * 0.62)
                .offset(x: active || hovered ? 2.5 : 0, y: active || hovered ? 2.5 : 0)
            ACHandShape(kind: kind)
                .stroke(
                    active ? Color.acPink : (hovered ? Color.ink : Color.ink.opacity(0.62)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                )
        }
        .frame(width: size, height: size)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.2), value: active)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.2), value: hovered)
    }
}

struct ACHandBrandGlyph: View {
    var height: CGFloat = 17
    var hovered: Bool = false

    var body: some View {
        let width = height * 1.48
        ZStack(alignment: .bottomTrailing) {
            Canvas { ctx, size in
                let sx = size.width / 28
                let sy = size.height / 20
                var a = Path()
                a.move(to: CGPoint(x: 2.5 * sx, y: 17.5 * sy))
                a.addLine(to: CGPoint(x: 8.6 * sx, y: 3.2 * sy))
                a.addLine(to: CGPoint(x: 13.8 * sx, y: 17.5 * sy))
                a.move(to: CGPoint(x: 4.8 * sx, y: 12.8 * sy))
                a.addLine(to: CGPoint(x: 11.7 * sx, y: 12.8 * sy))
                ctx.stroke(a, with: .color(Color.ink), style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round))

                var c = Path()
                c.move(to: CGPoint(x: 23.6 * sx, y: 6.4 * sy))
                c.addCurve(
                    to: CGPoint(x: 14.4 * sx, y: 10.6 * sy),
                    control1: CGPoint(x: 21.8 * sx, y: 3.0 * sy),
                    control2: CGPoint(x: 15.0 * sx, y: 4.4 * sy)
                )
                c.addCurve(
                    to: CGPoint(x: 23.6 * sx, y: 14.8 * sy),
                    control1: CGPoint(x: 13.9 * sx, y: 16.4 * sy),
                    control2: CGPoint(x: 20.6 * sx, y: 18.6 * sy)
                )
                ctx.stroke(c, with: .color(Color.ink), style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round))
            }
            Circle()
                .fill(Color.acPink)
                .frame(width: hovered ? 5.2 : 4.2, height: hovered ? 5.2 : 4.2)
                .offset(x: 1, y: -1)
        }
        .frame(width: width, height: height)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.2), value: hovered)
    }
}

struct ACHandEmptyPageView: View {
    let action: () -> Void
    @State private var hovered = false
    @State private var caretOn = true

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: ACRadius.control, style: .continuous)
                    .fill(Color.acPink.opacity(hovered ? 0.22 : 0.13))
                    .frame(width: 44, height: 56)
                    .offset(x: hovered ? 8 : 6, y: hovered ? 6 : 5)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: ACRadius.control, style: .continuous)
                        .fill(Color.canvas)
                    RoundedRectangle(cornerRadius: ACRadius.control, style: .continuous)
                        .strokeBorder(Color.ink.opacity(hovered ? 0.92 : 0.72), lineWidth: 1.75)
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule().fill(Color.ink.opacity(0.65)).frame(width: 24, height: 1.8)
                        Capsule().fill(Color.ink.opacity(0.35)).frame(width: 18, height: 1.6)
                        HStack(spacing: 3) {
                            Rectangle()
                                .fill(Color.acPink)
                                .frame(width: 2, height: 10)
                                .opacity(caretOn ? 1 : 0.15)
                        }
                        .padding(.top, 2)
                    }
                    .padding(.top, 13)
                    .padding(.leading, 10)
                }
                .frame(width: 44, height: 56)
                .offset(y: hovered ? -2 : 0)
            }
            .frame(width: 72, height: 76)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22), value: hovered)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 720_000_000)
                withAnimation(.easeInOut(duration: 0.25)) { caretOn.toggle() }
            }
        }
    }
}
