import SwiftUI
import UIKit

enum ModuleStyle {
    static func tile(_ name: String) -> Color {
        if name == "black" { return Color.ink }
        let s = ModuleStore.swatch(name)
        return Color.adaptive(
            dark:UIColor(red:s.dark.0,green:s.dark.1,blue:s.dark.2,alpha:1),
            light:UIColor(red:s.light.0,green:s.light.1,blue:s.light.2,alpha:1)
        )
    }
    static func glyph(_ name: String, active: Bool = false) -> LinearGradient {
        let base: Color = active && name == "black" ? .acPink : active && name == "graphite" ? .white : tile(name)
        let second: Color = name == "black" ? (active ? Color(.sRGB,red:0.97,green:0.55,blue:0.75,opacity:1) : .acPink) : base.opacity(0.62)
        return LinearGradient(colors:[base,second],startPoint:.topLeading,endPoint:.bottomTrailing)
    }
    static func accentColor(_ name: String) -> Color {
        name == "black" ? .acPink : tile(name)
    }
    static func accentHex(_ name: String, dark: Bool = false) -> String {
        ModuleStore.accentHex(name,dark:dark)
    }
    static let frost = Color.adaptive(dark:UIColor.white.withAlphaComponent(0.07),light:UIColor(red:0.93,green:0.92,blue:0.95,alpha:1))
    static let frostEdge = Color.adaptive(dark:UIColor.white.withAlphaComponent(0.10),light:UIColor.black.withAlphaComponent(0.07))
    static let dark = Color.adaptive(dark:UIColor(red:0.20,green:0.20,blue:0.23,alpha:1),light:UIColor(red:0.16,green:0.16,blue:0.19,alpha:1))
    static func symbol(_ name: String) -> String { UIImage(systemName:name) != nil ? name : "folder" }
}

extension AppModel {
    func moduleColor(for entry: VaultEntry?) -> String {
        if let path = entry?.relativePath,
           let owner = modules.first(where: { path.hasPrefix($0.folder + "/") }) {
            return owner.color
        }
        return activeModule?.color ?? "pink"
    }
    var accentColor: Color { ModuleStyle.accentColor(moduleColor(for:selected)) }
    func accentHex(dark: Bool) -> String { ModuleStyle.accentHex(moduleColor(for:selected),dark:dark) }
}

struct ModuleTileIcon: View {
    let icon: String
    let color: String
    var size: CGFloat = 76
    var active = false
    var body: some View {
        let corner = size * 0.24
        ZStack {
            RoundedRectangle(cornerRadius:corner,style:.continuous).fill(active ? ModuleStyle.dark : ModuleStyle.frost)
            RoundedRectangle(cornerRadius:corner,style:.continuous).strokeBorder(active ? Color.white.opacity(0.12) : ModuleStyle.frostEdge,lineWidth:size > 40 ? 1.5 : 1)
            Image(systemName:ModuleStyle.symbol(icon)).font(.system(size:size * 0.38,weight:.medium)).foregroundStyle(ModuleStyle.glyph(color,active:active))
        }
        .shadow(color:.black.opacity(active ? 0.24 : 0),radius:size > 40 ? 8 : 3,y:size > 40 ? 3 : 1)
        .frame(width:(size * 1.3).rounded(),height:size)
    }
}
