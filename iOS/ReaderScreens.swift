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
        let strokeW: CGFloat = size > 40 ? 1.5 : 1.1
        ZStack {
            Rectangle()
                .fill(active ? Color.ink : Color.canvas)
            ACWornInkOverlay(seed:0x4B71E39C,opacity:active ? 0.14 : 0.08)
            Image(systemName:ModuleStyle.symbol(icon))
                .font(.system(size:size * 0.40,weight:.semibold))
                .foregroundStyle(active ? Color.acPink : Color.ink.opacity(0.86))
        }
        .frame(width:size,height:size)
        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:strokeW))
        .overlay(alignment:.top) {
            if active {
                Rectangle()
                    .fill(Color.acPink)
                    .frame(height:2.5)
            }
        }
        .overlay(alignment:.topTrailing) {
            if size >= 44 {
                ACCropMark(size:7,color:active ? Color.canvas : Color.ink,opacity:0.46)
                    .padding(4)
            }
        }
        .background {
            Rectangle()
                .fill(active ? Color.acPink : Color.ink.opacity(0.28))
                .offset(x:size > 40 ? 3 : 2,y:size > 40 ? 3 : 2)
        }
    }
}
