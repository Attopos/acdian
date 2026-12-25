import SwiftUI
import UIKit

extension Color {
    static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor:UIColor { $0.userInterfaceStyle == .light ? light : dark })
    }
    static let acPink = adaptive(
        dark:UIColor(red:ACPalette.magentaDark.0,green:ACPalette.magentaDark.1,blue:ACPalette.magentaDark.2,alpha:1),
        light:UIColor(red:ACPalette.magentaLight.0,green:ACPalette.magentaLight.1,blue:ACPalette.magentaLight.2,alpha:1)
    )
    static let canvas = adaptive(
        dark:UIColor(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2,alpha:1),
        light:UIColor(red:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2,alpha:1)
    )
    static let rail = adaptive(
        dark:UIColor(red:ACPalette.railDark.0,green:ACPalette.railDark.1,blue:ACPalette.railDark.2,alpha:1),
        light:UIColor(red:ACPalette.railLight.0,green:ACPalette.railLight.1,blue:ACPalette.railLight.2,alpha:1)
    )
    static let faint = adaptive(
        dark:UIColor(red:0.941,green:0.929,blue:0.910,alpha:0.095),
        light:UIColor(red:0.082,green:0.078,blue:0.078,alpha:0.095)
    )
    static let ink = adaptive(
        dark:UIColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:1),
        light:UIColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:1)
    )
    static let wash = adaptive(
        dark:UIColor(red:0.941,green:0.929,blue:0.910,alpha:0.048),
        light:UIColor(red:0.082,green:0.078,blue:0.078,alpha:0.042)
    )
}

private struct IOSEditorialFontKey: Hashable {
    let size: Int
    let weight: Int
}

extension Font {
    private static var editorialCache: [IOSEditorialFontKey:Font] = [:]
    static func editorial(_ size: CGFloat, weight: UIFont.Weight = .regular) -> Font {
        let key = IOSEditorialFontKey(size:Int((size * 10).rounded()),weight:Int((weight.rawValue * 1000).rounded()))
        if let cached = editorialCache[key] { return cached }
        let base = UIFont.systemFont(ofSize:size,weight:weight)
        let preferredCJK = weight.rawValue >= UIFont.Weight.semibold.rawValue ? "STSongti-SC-Bold" : "STSongti-SC-Regular"
        let resolvedCJK: String?
        if UIFont(name:preferredCJK,size:size) != nil {
            resolvedCJK = preferredCJK
        } else if preferredCJK != "STSongti-SC-Regular", UIFont(name:"STSongti-SC-Regular",size:size) != nil {
            resolvedCJK = "STSongti-SC-Regular"
        } else {
            resolvedCJK = nil
        }
        let font: Font
        if let cjkName = resolvedCJK, let serifDesc = base.fontDescriptor.withDesign(.serif) {
            let desc = serifDesc.addingAttributes([
                UIFontDescriptor.AttributeName.cascadeList: [
                    UIFontDescriptor(name:cjkName,size:size)
                ]
            ])
            font = Font(UIFont(descriptor:desc,size:size))
        } else {
            font = Font(base)
        }
        editorialCache[key] = font
        return font
    }
}

enum ACMotion {
    static let silk = Animation.timingCurve(0.22,1,0.36,1,duration:0.32)
    static let gentle = Animation.timingCurve(0.25,0.1,0.25,1,duration:0.26)
}

struct PaperSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    private static func makeTile(r: Int, g: Int, b: Int, scale: Int) -> UIImage {
        let size = 160
        var bytes = [UInt8](repeating:0,count:size * size * 4)
        var seed: UInt32 = 0x51A7F3C9
        for i in 0..<(size * size) {
            seed = seed &* 1664525 &+ 1013904223
            let a1 = Int((seed >> 24) & 0xFF)
            seed = seed &* 1664525 &+ 1013904223
            let a2 = Int((seed >> 24) & 0xFF)
            let alpha = ((a1 + a2) / 2) * scale / 255
            let o = i * 4
            bytes[o] = UInt8(r * alpha / 255)
            bytes[o + 1] = UInt8(g * alpha / 255)
            bytes[o + 2] = UInt8(b * alpha / 255)
            bytes[o + 3] = UInt8(alpha)
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data:&bytes,width:size,height:size,bitsPerComponent:8,bytesPerRow:size * 4,space:colorSpace,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage() else { return UIImage() }
        return UIImage(cgImage:cg)
    }
    private static let lightTile = makeTile(r:94,g:82,b:66,scale:165)
    private static let darkTile = makeTile(r:238,g:226,b:208,scale:130)
    var body: some View {
        ZStack {
            Color.canvas
            if colorScheme == .dark {
                RadialGradient(
                    colors:[Color(.sRGB,red:1.0,green:0.89,blue:0.74,opacity:0.042),.clear],
                    center:UnitPoint(x:0.5,y:0.08),
                    startRadius:20,
                    endRadius:680
                )
            }
            Image(uiImage:colorScheme == .dark ? Self.darkTile : Self.lightTile)
                .resizable(resizingMode:.tile)
                .opacity(colorScheme == .dark ? 0.032 : 0.09)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

@main struct ReaderApp: App {
    var body: some Scene { WindowGroup { EditorRoot() } }
}

extension View {
    func readerBackground() -> some View { scrollContentBackground(.hidden).background(Color.canvas) }
}

struct ReaderEmptyState: View {
    let icon: String
    let message: String
    var body: some View {
        ZStack {
            PaperSurface()
            VStack(spacing:12) {
                Image(systemName:icon).font(.system(size:38,weight:.ultraLight)).foregroundStyle(Color.acPink.opacity(0.75))
                Text(message).font(.editorial(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
