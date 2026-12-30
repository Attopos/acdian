import SwiftUI
import UIKit

enum ModuleStyle {
    static func tile(_ name: String) -> Color {
        Color.ink
    }
    static func glyph(_ name: String, active: Bool = false) -> LinearGradient {
        let base: Color = active ? .acPink : Color.ink.opacity(0.84)
        return LinearGradient(colors:[base,base],startPoint:.topLeading,endPoint:.bottomTrailing)
    }
    static func accentColor(_ name: String) -> Color {
        .acPink
    }
    static func accentHex(_ name: String, dark: Bool = false) -> String {
        ModuleStore.accentHex(name,dark:dark)
    }
    static let frost = Color.rail
    static let frostEdge = Color.faint
    static let dark = Color.ink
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
        let radius = round(size * 0.24)
        ZStack {
            RoundedRectangle(cornerRadius:radius,style:.continuous)
                .fill(active ? ACPalette.mineralIndigoField : ACPalette.surfaceCard)
            Image(systemName:ModuleStyle.symbol(icon))
                .font(.system(size:size * 0.38,weight:.medium))
                .foregroundStyle(active ? ACPalette.rawCotton : ACPalette.mineralIndigo)
        }
        .frame(width:size,height:size)
        .overlay(
            RoundedRectangle(cornerRadius:radius,style:.continuous)
                .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
        )
        .shadow(color:.black.opacity(0.05),radius:10,y:3)
    }
}
