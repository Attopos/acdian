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
        dark:UIColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:0.14),
        light:UIColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:0.16)
    )
    static let ink = adaptive(
        dark:UIColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:1),
        light:UIColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:1)
    )
    static let wash = adaptive(
        dark:UIColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:0.075),
        light:UIColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:0.065)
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
    var body: some View {
        let dark = colorScheme == .dark
        ZStack {
            Color.canvas
            if let tile = ACPrintAssets.paperTile(dark:dark) {
                Image(uiImage:tile)
                    .resizable(resizingMode:.tile)
                    .opacity(dark ? 0.56 : 0.44)
            }
            if dark {
                RadialGradient(
                    colors:[Color(.sRGB,red:0.94,green:0.91,blue:0.86,opacity:0.032),.clear],
                    center:UnitPoint(x:0.5,y:0.08),
                    startRadius:20,
                    endRadius:680
                )
                RadialGradient(
                    colors:[.clear,Color.black.opacity(0.24)],
                    center:.center,
                    startRadius:180,
                    endRadius:720
                )
            } else {
                RadialGradient(
                    colors:[.clear,Color(.sRGB,red:0.32,green:0.27,blue:0.20,opacity:0.065)],
                    center:.center,
                    startRadius:180,
                    endRadius:760
                )
            }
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
    var collage: ACCollageKind? = nil
    var code: String = "ARCHIVE // EMPTY"
    var body: some View {
        ZStack {
            PaperSurface()
            VStack(spacing:14) {
                if let collage {
                    ACCollageCutout(kind:collage,height:92,animateEntry:true)
                } else {
                    ZStack {
                        Color.canvas
                        ACWornInkOverlay(seed:0x6D4A19C3,opacity:0.09)
                        Image(systemName:icon)
                            .font(.system(size:26,weight:.regular))
                            .foregroundStyle(Color.ink.opacity(0.82))
                    }
                    .frame(width:68,height:68)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.55),lineWidth:1.3))
                    .overlay(alignment:.topTrailing) {
                        Rectangle()
                            .fill(Color.acPink)
                            .frame(width:8,height:8)
                            .padding(5)
                    }
                    .background {
                        Rectangle()
                            .fill(Color.ink.opacity(0.85))
                            .offset(x:3,y:3)
                    }
                }
                HStack(spacing:6) {
                    ACCropMark(size:8,opacity:0.52)
                    Text(code.uppercased())
                        .font(ACFont.tech(10,weight:.bold))
                        .tracking(1.3)
                        .foregroundStyle(Color.ink.opacity(0.54))
                    ACCropMark(size:8,opacity:0.52)
                }
                Text(message)
                    .font(.poster(16,weight:.heavy))
                    .tracking(-0.4)
                    .foregroundStyle(Color.ink.opacity(0.78))
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
