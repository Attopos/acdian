import SwiftUI
import AppKit
import AVKit
import QuickLookThumbnailing

enum ModuleStyle {
    static func tile(_ name: String) -> Color {
        switch name {
        case "black": return Color.ink
        case "rose": return Color(.sRGB,red:0.88,green:0.42,blue:0.62,opacity:1)
        case "plum": return Color(.sRGB,red:0.52,green:0.30,blue:0.70,opacity:1)
        case "amber": return Color(.sRGB,red:0.93,green:0.62,blue:0.16,opacity:1)
        case "teal": return Color(.sRGB,red:0.12,green:0.62,blue:0.56,opacity:1)
        case "sky": return Color(.sRGB,red:0.22,green:0.50,blue:0.92,opacity:1)
        case "graphite": return Color(.sRGB,red:0.45,green:0.45,blue:0.50,opacity:1)
        default: return .acPink
        }
    }
    static func accentColor(_ name: String) -> Color {
        switch name {
        case "black": return .acPink
        case "amber": return Color(.sRGB,red:0.83,green:0.53,blue:0.09,opacity:1)
        default: return tile(name)
        }
    }
    static func accentHex(_ name: String) -> String {
        switch name {
        case "rose": return "#e06b9e"
        case "plum": return "#854cb3"
        case "amber": return "#d48817"
        case "teal": return "#1f9e8f"
        case "sky": return "#3880eb"
        case "graphite": return "#737380"
        default: return "#d93b86"
        }
    }
    static func glyph(_ name: String, active: Bool) -> LinearGradient {
        let base: Color = active && name == "black" ? .acPink : active && name == "graphite" ? .white : tile(name)
        let second: Color = name == "black" ? (active ? Color(.sRGB,red:0.97,green:0.55,blue:0.75,opacity:1) : .acPink) : base.opacity(0.62)
        return LinearGradient(colors:[base,second],startPoint:.topLeading,endPoint:.bottomTrailing)
    }
    static let frost = Color.adaptive(dark:NSColor.white.withAlphaComponent(0.07),light:NSColor(red:0.93,green:0.92,blue:0.95,alpha:1))
    static let frostEdge = Color.adaptive(dark:NSColor.white.withAlphaComponent(0.10),light:NSColor.black.withAlphaComponent(0.07))
    static let lit = Color.adaptive(dark:NSColor.white.withAlphaComponent(0.18),light:NSColor.white)
    static let litEdge = Color.adaptive(dark:NSColor.white.withAlphaComponent(0.35),light:NSColor(red:0.85,green:0.23,blue:0.53,alpha:0.35))
    static let dark = Color.adaptive(dark:NSColor(red:0.20,green:0.20,blue:0.23,alpha:1),light:NSColor(red:0.16,green:0.16,blue:0.19,alpha:1))
    static func symbol(_ name: String) -> String { NSImage(systemSymbolName:name,accessibilityDescription:nil) != nil ? name : "folder" }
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
    var accentHex: String { ModuleStyle.accentHex(moduleColor(for:selected)) }
}

struct ModuleTileIcon: View {
    let icon: String
    let color: String
    var size: CGFloat = 76
    var active = false
    var hovering = false
    var body: some View {
        let corner = size * 0.24, width = (size * 1.3).rounded()
        ZStack {
            RoundedRectangle(cornerRadius:corner,style:.continuous).fill(active ? ModuleStyle.dark : ModuleStyle.frost)
            RoundedRectangle(cornerRadius:corner,style:.continuous).strokeBorder(active ? Color.white.opacity(0.12) : hovering ? Color.acPink.opacity(0.45) : ModuleStyle.frostEdge,lineWidth:size > 40 ? 1.5 : 1)
            Image(systemName:ModuleStyle.symbol(icon)).font(.system(size:size * 0.38,weight:.medium)).foregroundStyle(ModuleStyle.glyph(color,active:active))
        }
        .shadow(color:.black.opacity(active ? 0.28 : hovering ? 0.12 : 0),radius:size > 40 ? 10 : 3,y:size > 40 ? 4 : 1)
        .frame(width:width,height:size)
    }
}

struct LauncherView: View {
    @EnvironmentObject var model: AppModel
    @State private var editing: ModuleEditorTarget?
    @State private var showHidden = false
    @State private var dragging: String?
    private let columns = [GridItem(.adaptive(minimum:118,maximum:140),spacing:18,alignment:.top)]
    var body: some View {
        let present = model.presentModules
        let hidden = present.filter(\.hidden)
        ScrollView {
            VStack(alignment:.leading,spacing:26) {
                VStack(alignment:.leading,spacing:6) {
                    Text(model.localized("模块")).font(.system(size:28,weight:.bold))
                    Text(model.localized("每个模块是一个文件夹，打开后侧栏只显示其中的页面。")).font(.system(size:12)).foregroundStyle(.secondary)
                }
                LazyVGrid(columns:columns,alignment:.leading,spacing:26) {
                    ForEach(present.filter { !$0.hidden || showHidden }) { module in
                        ModuleTile(module:module) { editing = .edit(module) }
                            .opacity(module.hidden ? 0.45 : 1)
                            .onDrag { dragging = module.id; return NSItemProvider(object:(SidebarDrops.modulePrefix + module.id) as NSString) }
                            .onDrop(of:[.text],isTargeted:nil) { _ in
                                if let dragging { model.moveModule(dragging,before:module.id) }
                                dragging = nil; return true
                            }
                    }
                    Button { editing = .new } label: {
                        VStack(spacing:9) {
                            RoundedRectangle(cornerRadius:76 * 0.24,style:.continuous).strokeBorder(Color.secondary.opacity(0.35),style:StrokeStyle(lineWidth:1.5,dash:[5,4]))
                                .overlay { Image(systemName:"plus").font(.system(size:26,weight:.light)).foregroundStyle(.secondary) }
                                .frame(width:99,height:76)
                            Text(model.localized("新建模块")).font(.system(size:12)).foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("newModule")
                }
                if !hidden.isEmpty {
                    Button { withAnimation(.easeInOut(duration:0.15)) { showHidden.toggle() } } label: {
                        Label(showHidden ? model.localized("收起已隐藏的模块") : model.localized("显示已隐藏的模块 (%@)",model.language.number(hidden.count)),systemImage:showHidden ? "eye.slash" : "eye")
                            .font(.system(size:11))
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }.padding(.horizontal,48).padding(.vertical,40).frame(maxWidth:820,alignment:.leading).frame(maxWidth:.infinity)
        }
        .background(Color.clear)
        .sheet(item:$editing) { target in ModuleEditor(target:target).environmentObject(model) }
    }
}

struct ModuleTile: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    let edit: () -> Void
    @State private var hovering = false
    var body: some View {
        Button { model.enterModule(module.id) } label: {
            VStack(spacing:9) {
                ModuleTileIcon(icon:module.icon,color:module.color,hovering:hovering).offset(y:hovering ? -2 : 0)
                Text(module.name).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.middle)
            }.frame(maxWidth:.infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(module.folder)
        .onHover { hover in withAnimation(.easeOut(duration:0.12)) { hovering = hover } }
        .contextMenu {
            Button { model.enterModule(module.id) } label: { Label(model.localized("打开"),systemImage:"arrow.up.forward.app") }
            Button(action:edit) { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
            Button { model.setModuleHidden(module.id,!module.hidden) } label: { Label(module.hidden ? model.localized("取消隐藏") : model.localized("隐藏"),systemImage:module.hidden ? "eye" : "eye.slash") }
            Divider()
            Button { NSWorkspace.shared.activateFileViewerSelecting([model.index!.root.appendingPathComponent(module.folder)]) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            Button(role:.destructive) { model.removeModule(module.id) } label: { Label(model.localized("从模块中移除（保留文件夹）"),systemImage:"minus.circle") }
            if module.kind == .pages {
                Button(role:.destructive) { model.confirmDeleteModule(module.id) } label: { Label(model.localized("删除模块…"),systemImage:"trash") }
            }
        }
        .accessibilityIdentifier("module-\(module.folder)")
    }
}

enum ModuleEditorTarget: Identifiable {
    case new, edit(PageModule)
    var id: String { if case .edit(let module) = self { return module.id }; return "+" }
}

struct ModuleEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let target: ModuleEditorTarget
    @State private var name = ""
    @State private var icon = "sparkles"
    @State private var color = "pink"
    private var isNew: Bool { if case .new = target { return true }; return false }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:14) {
                ModuleTileIcon(icon:icon,color:color,size:52)
                VStack(alignment:.leading,spacing:4) {
                    Text(isNew ? model.localized("新建模块") : model.localized("编辑模块")).font(.system(size:17,weight:.semibold))
                    Text(isNew ? model.localized("会在页面文件夹中新建同名文件夹。") : model.localized("只改模块的显示名称，文件夹不变。")).font(.system(size:11)).foregroundStyle(.secondary)
                }
            }
            TextField(model.localized("模块名称"),text:$name).textFieldStyle(.roundedBorder).onSubmit(commit)
            Text(model.localized("图标")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns:Array(repeating:GridItem(.fixed(34),spacing:6),count:10),spacing:6) {
                    ForEach(ModuleStore.icons.filter { NSImage(systemSymbolName:$0,accessibilityDescription:nil) != nil },id:\.self) { symbol in
                        Button { icon = symbol } label: {
                            Image(systemName:symbol).font(.system(size:15)).frame(width:34,height:30)
                                .background(icon == symbol ? Color.acPink.opacity(0.18) : Color.wash,in:RoundedRectangle(cornerRadius:7))
                                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(icon == symbol ? Color.acPink : .clear,lineWidth:1.5))
                        }.buttonStyle(.plain)
                    }
                }.padding(1)
            }.frame(height:180).scrollIndicators(.hidden)
            Text(model.localized("颜色")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
            HStack(spacing:10) {
                ForEach(ModuleStore.colors,id:\.self) { option in
                    Button { color = option } label: {
                        Circle().fill(ModuleStyle.tile(option)).frame(width:22,height:22)
                            .overlay(Circle().strokeBorder(Color.faint))
                            .padding(3).overlay(Circle().strokeBorder(color == option ? Color.acPink : .clear,lineWidth:2))
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                if case .edit(let module) = target, module.kind == .pages {
                    Button(model.localized("删除模块…"),role:.destructive) {
                        dismiss()
                        DispatchQueue.main.async { model.confirmDeleteModule(module.id) }
                    }
                }
                Spacer()
                Button(model.localized("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? model.localized("创建") : model.localized("保存"),action:commit).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in:.whitespaces).isEmpty)
            }
        }
        .padding(22).frame(width:440).tint(.acPink)
        .onAppear { if case .edit(let module) = target { name = module.name; icon = module.icon; color = module.color } }
    }
    private func commit() {
        switch target {
        case .new: if model.createModule(name:name,icon:icon,color:color) { dismiss() }
        case .edit(let module): model.updateModule(module.id,name:name,icon:icon,color:color); dismiss()
        }
    }
}

struct ModuleSwitcher<Actions: View>: View {
    @EnvironmentObject var model: AppModel
    var highlighted = false
    let edit: (ModuleEditorTarget) -> Void
    @ViewBuilder var actions: Actions
    @State private var open = false
    @State private var hovering = false
    var body: some View {
        let active = model.activeModule
        HStack(spacing:6) {
            Button { open.toggle() } label: {
                HStack(spacing:6) {
                    if let active {
                        Image(systemName:ModuleStyle.symbol(active.icon)).font(.system(size:12,weight:.medium)).foregroundStyle(ModuleStyle.tile(active.color)).frame(width:15)
                        Text(active.name).font(.system(size:13,weight:.semibold)).foregroundStyle(.primary).lineLimit(1).truncationMode(.tail)
                    } else {
                        Image(systemName:"square.grid.2x2").font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary).frame(width:15)
                        Text(model.localized("全部模块")).font(.system(size:13,weight:.semibold)).foregroundStyle(.primary).lineLimit(1)
                    }
                    Image(systemName:"chevron.up.chevron.down").font(.system(size:8.5,weight:.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal,7).frame(height:28)
                .background(highlighted ? Color.acPink.opacity(0.12) : (hovering || open ? Color.wash : .clear),in:RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(active?.name ?? model.localized("全部模块"))
            .popover(isPresented:$open,arrowEdge:.bottom) {
                ModuleSwitcherPopover(open:$open,edit:edit).environmentObject(model)
            }
            .contextMenu {
                if let active {
                    Button { model.showModuleHome(active.id) } label: { Label(model.localized("打开"),systemImage:"arrow.up.forward.app") }
                    Button { edit(.edit(active)) } label: { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
                    Button { model.setModuleHidden(active.id,true) } label: { Label(model.localized("隐藏"),systemImage:"eye.slash") }
                    Divider()
                    if let root = model.index?.root {
                        Button { NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent(active.folder)]) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
                    }
                    if active.kind == .pages {
                        Button(role:.destructive) { model.confirmDeleteModule(active.id) } label: { Label(model.localized("删除模块…"),systemImage:"trash") }
                    }
                }
            }
            Spacer(minLength:4)
            HStack(spacing:10) { actions }.font(.system(size:11.5,weight:.medium)).foregroundStyle(Color.secondary.opacity(0.75)).buttonStyle(.plain)
        }
        .padding(.horizontal,8).frame(height:32)
    }
}

struct ModuleSwitcherPopover: View {
    @EnvironmentObject var model: AppModel
    @Binding var open: Bool
    let edit: (ModuleEditorTarget) -> Void
    @State private var dragging: String?
    var body: some View {
        let visible = model.presentModules.filter { !$0.hidden }
        let content = visible.filter { $0.kind != .attachments }
        let attachments = visible.filter { $0.kind == .attachments }
        VStack(alignment:.leading,spacing:2) {
            FacetRow(selected:model.activeModuleID == nil,action:{ model.enterModule(nil); open = false }) {
                Image(systemName:"square.grid.2x2").font(.system(size:11.5)).frame(width:16)
                Text(model.localized("全部模块"))
            }
            if !content.isEmpty {
                Divider().padding(.vertical,3)
                ForEach(content) { module in
                    popoverRow(module)
                }
            }
            if !attachments.isEmpty {
                Divider().padding(.vertical,3)
                ForEach(attachments) { module in
                    popoverRow(module)
                }
            }
            Divider().padding(.vertical,3)
            FacetRow(selected:false,action:{ open = false; edit(.new) }) {
                Image(systemName:"plus").font(.system(size:11,weight:.semibold)).frame(width:16)
                Text(model.localized("新建模块"))
            }.accessibilityIdentifier("newModule")
        }
        .padding(6)
        .frame(width:214)
        .environment(\.moduleDockDragging,$dragging)
    }
    private func popoverRow(_ module: PageModule) -> some View {
        let active = model.activeModuleID == module.id
        return FacetRow(selected:active,action:{
            if active { model.showModuleHome(module.id) } else { model.enterModule(module.id) }
            open = false
        }) {
            Image(systemName:ModuleStyle.symbol(module.icon)).font(.system(size:11.5,weight:.medium)).foregroundStyle(ModuleStyle.tile(module.color)).frame(width:16)
            Text(module.name).lineLimit(1).truncationMode(.tail)
            Spacer(minLength:4)
            if active { Image(systemName:"checkmark").font(.system(size:10,weight:.semibold)).foregroundStyle(Color.acPink) }
        }
        .accessibilityIdentifier("sidebar-module-\(module.folder)")
        .contextMenu {
            Button { model.showModuleHome(module.id); open = false } label: { Label(model.localized("打开"),systemImage:"arrow.up.forward.app") }
            Button { open = false; edit(.edit(module)) } label: { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
            Button { model.setModuleHidden(module.id,true) } label: { Label(model.localized("隐藏"),systemImage:"eye.slash") }
            Divider()
            if let root = model.index?.root {
                Button { NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent(module.folder)]) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            }
            if module.kind == .pages {
                Button(role:.destructive) { open = false; model.confirmDeleteModule(module.id) } label: { Label(model.localized("删除模块…"),systemImage:"trash") }
            }
        }
    }
}

struct ModuleDock: View {
    @EnvironmentObject var model: AppModel
    let edit: (ModuleEditorTarget) -> Void
    @State private var dragging: String?
    @AppStorage("sidebarModulesCollapsed") private var collapsed = false
    var body: some View {
        let modules = model.presentModules.filter { !$0.hidden }
        let folded = collapsed && model.activeModuleID != nil
        VStack(alignment:.leading,spacing:1) {
            SidebarSectionHeader(title:model.localized("模块"),highlighted:model.activeModuleID != nil) {
                if model.activeModuleID != nil {
                    Button { withAnimation(.easeInOut(duration:0.18)) { collapsed.toggle() } } label: { Image(systemName:"chevron.down").rotationEffect(.degrees(folded ? -90 : 0)) }
                        .help(model.localized(folded ? "展开模块" : "收起模块"))
                }
                Button { edit(.new) } label: { Image(systemName:"plus") }.help(model.localized("新建模块")).accessibilityIdentifier("newModule")
            }
            ForEach(modules.filter { !folded || $0.id == model.activeModuleID }) { module in
                ModuleDockTile(module:module,edit:edit)
                    .onDrag { dragging = module.id; return NSItemProvider(object:(SidebarDrops.modulePrefix + module.id) as NSString) }
            }
        }
        .environment(\.moduleDockDragging,$dragging)
    }
}

struct SidebarSectionHeader<Actions: View>: View {
    let title: String
    var highlighted = false
    @ViewBuilder var actions: Actions
    var body: some View {
        HStack(spacing:12) {
            Text(title).font(.system(size:11,weight:.semibold)).tracking(0.4).lineLimit(1)
                .foregroundStyle(highlighted ? Color.acPink : Color.secondary.opacity(0.7))
            Spacer(minLength:8)
            HStack(spacing:12) { actions }.font(.system(size:11.5,weight:.medium)).foregroundStyle(Color.secondary.opacity(0.8)).buttonStyle(.plain)
        }
        .padding(.horizontal,8).frame(height:26)
    }
}

private struct ModuleDockDraggingKey: EnvironmentKey { static let defaultValue: Binding<String?> = .constant(nil) }
extension EnvironmentValues {
    var moduleDockDragging: Binding<String?> { get { self[ModuleDockDraggingKey.self] } set { self[ModuleDockDraggingKey.self] = newValue } }
}

struct ModuleDockTile: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.moduleDockDragging) private var dragging
    let module: PageModule
    let edit: (ModuleEditorTarget) -> Void
    @State private var hovering = false
    @State private var dropTargeted = false
    @State private var dropBelow: Bool?
    @State private var rowHeight: CGFloat = 28
    var body: some View {
        let active = model.activeModuleID == module.id
        let reordering = model.draggingPath == nil && dragging.wrappedValue != nil
        Button { withAnimation(.easeInOut(duration:0.15)) { model.toggleModule(module.id) } } label: {
            HStack(spacing:8) {
                Image(systemName:ModuleStyle.symbol(module.icon)).font(.system(size:11.5,weight:.medium)).foregroundStyle(ModuleStyle.tile(module.color)).frame(width:16)
                Text(module.name).font(.system(size:12.5,weight:active ? .semibold : .regular)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength:0)
            }
            .foregroundStyle(active ? Color.primary : Color.secondary)
            .modifier(FacetRowBackground(selected:active,hovering:hovering || (dropTargeted && !reordering)))
            .contentShape(Rectangle())
            .background(GeometryReader { proxy in Color.clear.onAppear { rowHeight = proxy.size.height }.onChange(of:proxy.size.height) { rowHeight = $1 } })
        }
        .buttonStyle(.plain).help(module.name)
        .accessibilityLabel(module.name)
        .onHover { hovering = $0 }
        .contextMenu {
            Button { model.enterModule(module.id) } label: { Label(model.localized("打开"),systemImage:"arrow.up.forward.app") }
            Button { edit(.edit(module)) } label: { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
            Button { model.setModuleHidden(module.id,true) } label: { Label(model.localized("隐藏"),systemImage:"eye.slash") }
            Divider()
            Button { NSWorkspace.shared.activateFileViewerSelecting([model.index!.root.appendingPathComponent(module.folder)]) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            if module.kind == .pages {
                Button(role:.destructive) { model.confirmDeleteModule(module.id) } label: { Label(model.localized("删除模块…"),systemImage:"trash") }
            }
        }
        .overlay(alignment:dropBelow == true ? .bottom : .top) {
            if let below = dropBelow {
                HStack(spacing:0) {
                    Circle().strokeBorder(Color.acPink,lineWidth:1.5).frame(width:7,height:7)
                    Rectangle().fill(Color.acPink).frame(height:2)
                }
                .padding(.leading,4).offset(y:below ? 1.5 : -1.5).allowsHitTesting(false)
            }
        }
        .onDrop(of:SidebarDrops.types,delegate:ModuleDropDelegate(module:module,model:model,dragging:dragging,height:rowHeight,targeted:$dropTargeted,below:$dropBelow))
        .accessibilityIdentifier("sidebar-module-\(module.folder)")
    }
}

private struct ModuleDropDelegate: DropDelegate {
    let module: PageModule
    let model: AppModel
    let dragging: Binding<String?>
    let height: CGFloat
    @Binding var targeted: Bool
    @Binding var below: Bool?
    private var moving: String? { model.draggingPath == nil ? dragging.wrappedValue : nil }
    private func place(_ info: DropInfo) {
        guard let moving else { below = nil; return }
        let lower = info.location.y > height / 2
        let order = model.presentModules.filter { !$0.hidden }.map(\.id)
        guard let from = order.firstIndex(of:moving), let at = order.firstIndex(of:module.id) else { below = nil; return }
        let slot = at + (lower ? 1 : 0)
        below = slot == from || slot == from + 1 ? nil : lower
    }
    func dropEntered(info: DropInfo) { targeted = true; place(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { place(info); return DropProposal(operation:moving != nil ? .move : .copy) }
    func dropExited(info: DropInfo) { targeted = false; below = nil }
    func performDrop(info: DropInfo) -> Bool {
        let lower = below
        targeted = false; below = nil
        if let moving {
            dragging.wrappedValue = nil
            if let lower { withAnimation(.easeInOut(duration:0.15)) { lower ? model.moveModule(moving,after:module.id) : model.moveModule(moving,before:module.id) } }
            return true
        }
        let target = PageDropTarget(folder:module.folder)
        return SidebarDrops.perform(info.itemProviders(for:SidebarDrops.types),target:target,model:model) { model.movePage($0,to:target) }
    }
}

struct ModuleHomeView: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    @State private var selectedTop: String?
    @State private var selectedSub: String?
    @StateObject private var scrollState = BookScrollState()
    var body: some View {
        let prefix = module.folder + "/"
        let accent = ModuleStyle.accentColor(module.color)
        let pages: [VaultEntry] = model.memo("pages:" + module.folder) { (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" } }
        let sorted: [VaultEntry] = model.memo("sorted:" + module.folder) { Array(pages.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }.prefix(200)) }
        let groups: [SubtagGroup] = model.memo("subtags:" + module.folder) { buildSubtagGroups(sorted,prefix:prefix) }
        let hasRoot: Bool = model.memo("hasRoot:" + module.folder) { sorted.contains { pageParts($0,prefix:prefix).isEmpty } }
        let showRail = groups.count > 1 || (groups.count == 1 && (!groups[0].children.isEmpty || hasRoot))
        let activeTop = selectedTop.flatMap { top in groups.contains { $0.name == top } ? top : nil }
        let activeSub = activeTop.flatMap { top in
            selectedSub.flatMap { sub in
                groups.first { $0.name == top }?.children.contains { $0.name == sub } == true ? sub : nil
            }
        }
        let visible = sorted.filter { page in
            guard let activeTop else { return true }
            let parts = pageParts(page,prefix:prefix)
            guard parts.first == activeTop else { return false }
            guard let activeSub else { return true }
            return parts.count > 1 && parts.dropFirst().joined(separator:" / ") == activeSub
        }
        GeometryReader { viewport in
            ScrollView {
                HStack(alignment:.top,spacing:48) {
                if showRail {
                    SubtagRail(groups:groups,totalCount:sorted.count,allLabel:model.localized("全部"),selectedTop:$selectedTop,selectedSub:$selectedSub)
                        .frame(width:208,alignment:.leading)
                        .padding(.top,14)
                }
                VStack(alignment:.leading,spacing:24) {
                    VStack(alignment:.leading,spacing:6) {
                        HStack(alignment:.firstTextBaseline,spacing:10) {
                            Text(activeSub ?? activeTop ?? module.name)
                                .font(.editorial(32,weight:.bold))
                                .tracking(-0.3)
                            if activeTop != nil {
                                Text("\(visible.count)")
                                    .font(.editorial(13,weight:.regular))
                                    .foregroundStyle(Color.secondary.opacity(0.5))
                            }
                        }
                        if activeTop == nil, let resume = model.lastReadPage(in:module) {
                            ContinueReadingRow(title:AppModel.editableName(resume)) { model.open(resume) }
                        }
                    }
                    if visible.isEmpty {
                        Text(model.localized("这个模块还没有页面，按 ⌘N 新建。"))
                            .font(.editorial(14))
                            .foregroundStyle(.secondary)
                            .padding(.top,24)
                    } else {
                        let sections = buildSections(visible,prefix:prefix,activeTop:activeTop,activeSub:activeSub)
                        let filterKey = "\(activeTop ?? "")|\(activeSub ?? "")"
                        VStack(alignment:.leading,spacing:28) {
                            ForEach(sections) { section in
                                VStack(alignment:.leading,spacing:10) {
                                    if let heading = section.heading {
                                        EditorialSectionHeader(title:heading,count:section.pages.count,accent:accent) {
                                            withAnimation(ACMotion.silk) {
                                                if activeTop == nil {
                                                    selectedTop = heading
                                                    selectedSub = nil
                                                } else {
                                                    selectedSub = heading
                                                }
                                            }
                                        }
                                    }
                                    let compact = isCompactGrid(section.pages.map { AppModel.editableName($0) })
                                    if compact {
                                        LazyVGrid(columns:[GridItem(.flexible(),spacing:32,alignment:.leading),GridItem(.flexible(),spacing:32,alignment:.leading)],alignment:.leading,spacing:2) {
                                            ForEach(section.pages) { page in
                                                modulePageRow(page,accent:accent)
                                            }
                                        }
                                    } else {
                                        LazyVStack(alignment:.leading,spacing:2) {
                                            ForEach(section.pages) { page in
                                                modulePageRow(page,accent:accent)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .id(filterKey)
                        .transition(.opacity)
                        .animation(ACMotion.silk,value:filterKey)
                    }
                }
                .frame(maxWidth:.infinity,alignment:.leading)
            }
            .padding(.horizontal,48)
            .padding(.vertical,44)
            .frame(maxWidth:showRail ? 1020 : 760,alignment:.leading)
            .frame(maxWidth:.infinity,minHeight:viewport.size.height,alignment:.top)
            .overlay {
                HomepageStickerCanvas(moduleFolder:module.folder,contentWidth:showRail ? 1020 : 760,viewportHeight:viewport.size.height)
            }
            .trackBookScroll(scrollState)
        }
        .scrollIndicators(.hidden)
        .background(Color.clear)
        .overlay(alignment:.trailing) {
            BookOrnamentScrollbar(state:scrollState,accent:accent)
        }
        .overlay(alignment:.bottom) {
            HomepageStickerEditBar(moduleFolder:module.folder)
        }
        .contextMenu {
            Button { model.pickAndAddSticker(for:module.folder) } label: { Label(model.localized("添加贴纸…"),systemImage:"photo.badge.plus") }
            Button { withAnimation(ACMotion.gentle) { model.editingStickers.toggle() } } label: {
                Label(model.localized(model.editingStickers ? "完成贴纸编辑" : "编辑贴纸"),systemImage:model.editingStickers ? "checkmark.circle" : "slider.horizontal.below.square.and.square.filled")
            }
        }
        .onChange(of:module.id) { _, _ in selectedTop = nil; selectedSub = nil; model.editingStickers = false }
        }
    }
    private struct PageSection: Identifiable {
        let id: String
        let heading: String?
        let pages: [VaultEntry]
    }
    private func modulePageRow(_ page: VaultEntry, accent: Color) -> some View {
        ModuleIndexRow(title:AppModel.editableName(page),accent:accent,onOpen:{ model.open(page) })
            .contextMenu {
                Button { model.openInSplit(page) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                Button { model.services.reveal(page.url) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
                if !model.isReadOnly(page.relativePath) {
                    MoveToMenu(entry:page)
                    Divider()
                    Button(role:.destructive) { model.delete(page) } label: { Label(model.localized("删除"),systemImage:"trash") }
                }
            }
    }
    private func buildSections(_ pages: [VaultEntry], prefix: String, activeTop: String?, activeSub: String?) -> [PageSection] {
        if activeSub != nil {
            return [PageSection(id:"flat",heading:nil,pages:pages)]
        }
        var order: [String] = []
        var buckets: [String:[VaultEntry]] = [:]
        var rootPages: [VaultEntry] = []
        for page in pages {
            let parts = pageParts(page,prefix:prefix)
            let key: String?
            if activeTop == nil {
                key = parts.first
            } else {
                key = parts.count > 1 ? parts.dropFirst().joined(separator:" / ") : nil
            }
            if let key, !key.isEmpty {
                if buckets[key] == nil { order.append(key) }
                buckets[key,default:[]].append(page)
            } else {
                rootPages.append(page)
            }
        }
        if order.isEmpty || (order.count == 1 && rootPages.isEmpty) {
            return [PageSection(id:"flat",heading:nil,pages:pages)]
        }
        var result: [PageSection] = []
        if !rootPages.isEmpty {
            result.append(PageSection(id:"root",heading:nil,pages:rootPages))
        }
        for key in order {
            if let list = buckets[key] {
                result.append(PageSection(id:"s:" + key,heading:key,pages:list))
            }
        }
        return result
    }
    private func isCompactGrid(_ titles: [String]) -> Bool {
        guard titles.count >= 4 else { return false }
        let shortCount = titles.filter { $0.count <= 14 }.count
        return Double(shortCount) / Double(titles.count) >= 0.7
    }
    private func pageParts(_ page: VaultEntry, prefix: String) -> [String] {
        Array(String(page.relativePath.dropFirst(prefix.count)).components(separatedBy:"/").dropLast()).filter { !$0.isEmpty }
    }
    private func buildSubtagGroups(_ pages: [VaultEntry], prefix: String) -> [SubtagGroup] {
        var topOrder: [String] = []
        var topCounts: [String:Int] = [:]
        var childOrder: [String:[String]] = [:]
        var childCounts: [String:[String:Int]] = [:]
        for page in pages {
            let parts = pageParts(page,prefix:prefix)
            guard let top = parts.first else { continue }
            if topCounts[top] == nil { topOrder.append(top) }
            topCounts[top,default:0] += 1
            if parts.count > 1 {
                let sub = parts.dropFirst().joined(separator:" / ")
                if childCounts[top]?[sub] == nil { childOrder[top,default:[]].append(sub) }
                childCounts[top,default:[:]][sub,default:0] += 1
            }
        }
        return topOrder.map { top in
            let children = (childOrder[top] ?? []).map { SubtagChild(name:$0,count:childCounts[top]?[$0] ?? 0) }
            return SubtagGroup(name:top,count:topCounts[top] ?? 0,children:children)
        }
    }
}

struct SubtagChild: Identifiable {
    let name: String
    let count: Int
    var id: String { name }
}

struct SubtagGroup: Identifiable {
    let name: String
    let count: Int
    let children: [SubtagChild]
    var id: String { name }
}

struct SubtagRail: View {
    @EnvironmentObject var model: AppModel
    let groups: [SubtagGroup]
    let totalCount: Int
    let allLabel: String
    @Binding var selectedTop: String?
    @Binding var selectedSub: String?

    var body: some View {
        let singleParent = groups.count == 1
        let accent = model.accentColor
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:8) {
                Text(model.localized("索引"))
                    .font(.system(size:9.5,weight:.medium))
                    .tracking(2.2)
                    .foregroundStyle(Color.secondary.opacity(0.45))
                Rectangle()
                    .fill(Color.secondary.opacity(0.22))
                    .frame(width:22,height:1)
            }
            .padding(.bottom,16)
            VStack(alignment:.leading,spacing:3) {
                SubtagRailRow(label:allLabel,count:totalCount,active:selectedTop == nil,indented:false,accent:accent) {
                    withAnimation(ACMotion.silk) {
                        selectedTop = nil
                        selectedSub = nil
                    }
                }
                ForEach(groups) { group in
                    let isTopActive = selectedTop == group.name && selectedSub == nil
                    let isExpanded = (selectedTop == group.name || singleParent) && !group.children.isEmpty
                    SubtagRailRow(label:group.name,count:group.count,active:isTopActive,indented:false,accent:accent) {
                        withAnimation(ACMotion.silk) {
                            if selectedTop == group.name && selectedSub == nil {
                                selectedTop = nil
                            } else {
                                selectedTop = group.name
                                selectedSub = nil
                            }
                        }
                    }
                    if isExpanded {
                        VStack(alignment:.leading,spacing:2) {
                            ForEach(group.children) { child in
                                let isSubActive = selectedTop == group.name && selectedSub == child.name
                                SubtagRailRow(label:child.name,count:child.count,active:isSubActive,indented:true,accent:accent) {
                                    withAnimation(ACMotion.silk) {
                                        if isSubActive {
                                            selectedTop = group.name
                                            selectedSub = nil
                                        } else {
                                            selectedTop = group.name
                                            selectedSub = child.name
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.leading,14)
                        .padding(.vertical,3)
                        .overlay(alignment:.leading) {
                            Rectangle()
                                .fill(accent.opacity(0.26))
                                .frame(width:1)
                                .padding(.leading,4)
                                .padding(.vertical,6)
                        }
                        .transition(.opacity.combined(with:.move(edge:.top)))
                    }
                }
            }
        }
    }
}

private struct SubtagRailRow: View {
    let label: String
    let count: Int
    let active: Bool
    let indented: Bool
    let accent: Color
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action:action) {
            HStack(alignment:.firstTextBaseline,spacing:0) {
                if active {
                    Rectangle()
                        .fill(accent)
                        .frame(width:indented ? 7 : 10,height:1.2)
                        .offset(y:-3.5)
                        .padding(.trailing,7)
                }
                Group {
                    Text(label)
                        .font(.editorial(indented ? 12.5 : 13.5,weight:active ? .medium : .regular))
                        .foregroundStyle(active ? accent : (hovered ? Color.ink : Color.secondary.opacity(indented ? 0.68 : 0.78)))
                    + Text(" \(count)")
                        .font(.editorial(9.5,weight:.regular))
                        .baselineOffset(4)
                        .foregroundStyle(active ? accent.opacity(0.72) : Color.secondary.opacity(hovered ? 0.62 : 0.38))
                }
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
            }
            .padding(.vertical,indented ? 4.5 : 5.5)
            .offset(x:hovered && !active ? 3 : 0)
            .animation(.easeOut(duration:0.16),value:hovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct ContinueReadingRow: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action:action) {
            HStack(spacing:6) {
                Image(systemName:"book.closed")
                    .font(.system(size:10.5))
                    .foregroundStyle(model.accentColor.opacity(hovered ? 0.9 : 0.6))
                Text(model.localized("继续阅读"))
                    .font(.editorial(12))
                    .foregroundStyle(.tertiary)
                Text(title)
                    .font(.editorial(12.5,weight:hovered ? .medium : .regular))
                    .foregroundStyle(hovered ? Color.ink : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if hovered {
                    Image(systemName:"arrow.right")
                        .font(.system(size:9.5,weight:.semibold))
                        .foregroundStyle(model.accentColor.opacity(0.85))
                }
            }
            .padding(.vertical,4)
            .offset(x:hovered ? 2 : 0)
            .animation(.easeOut(duration:0.15),value:hovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct EditorialSectionHeader: View {
    let title: String
    let count: Int
    let accent: Color
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Button(action:action) {
                HStack(alignment:.firstTextBaseline,spacing:0) {
                    Text(title)
                        .font(.editorial(13,weight:.medium))
                        .foregroundStyle(hovered ? accent : Color.secondary.opacity(0.72))
                    + Text(" \(count)")
                        .font(.editorial(9.5))
                        .baselineOffset(3.5)
                        .foregroundStyle(hovered ? accent.opacity(0.7) : Color.secondary.opacity(0.4))
                    Spacer(minLength:0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            Rectangle()
                .fill(Color.faint)
                .frame(height:1)
        }
    }
}

private struct ModuleIndexRow: View {
    let title: String
    let accent: Color
    let onOpen: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action:onOpen) {
            HStack(spacing:9) {
                Image(systemName:"doc.text")
                    .font(.system(size:11.5,weight:.light))
                    .foregroundStyle(hovered ? accent : Color.secondary.opacity(0.38))
                    .frame(width:14,alignment:.center)
                Text(title)
                    .font(.editorial(14.5,weight:hovered ? .medium : .regular))
                    .foregroundStyle(hovered ? Color.ink : Color.ink.opacity(0.84))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName:"arrow.up.right")
                    .font(.system(size:9,weight:.medium))
                    .foregroundStyle(accent.opacity(0.72))
                    .opacity(hovered ? 1 : 0)
                    .offset(x:hovered ? 0 : -3)
                Spacer(minLength:0)
            }
            .padding(.vertical,7.5)
            .offset(x:hovered ? 2.5 : 0)
            .animation(.easeOut(duration:0.16),value:hovered)
            .frame(maxWidth:.infinity,alignment:.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct AttachmentsView: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    enum Filter: String, CaseIterable, Identifiable { case all, images, videos, unused; var id: String { rawValue } }
    @State private var filter: Filter = .all
    @State private var usage: [String:[String]] = [:]
    @State private var counted = false
    private let columns = [GridItem(.adaptive(minimum:150,maximum:190),spacing:16,alignment:.top)]
    var body: some View {
        let prefix = module.folder + "/"
        let media = (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && MediaKinds.isMedia($0.ext) }
        let shown = media.filter { file in
            switch filter {
            case .all: return true
            case .images: return MediaKinds.images.contains(file.ext)
            case .videos: return MediaKinds.videos.contains(file.ext)
            case .unused: return counted && model.allPagesSearched && usage[file.relativePath] == nil
            }
        }
        VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.firstTextBaseline,spacing:12) {
                Text(module.name).font(.system(size:28,weight:.bold))
                Text(ByteCountFormatter.string(fromByteCount:Int64(media.reduce(0) { $0 + $1.size }),countStyle:.file)).font(.system(size:12)).foregroundStyle(.secondary)
                Spacer()
                if model.modules.contains(where: { $0.id == module.id }) {
                    Button { model.setModuleHidden(module.id,!module.hidden) } label: {
                        Label(module.hidden ? model.localized("取消隐藏") : model.localized("隐藏此模块"),systemImage:module.hidden ? "eye" : "eye.slash").font(.system(size:11))
                    }.buttonStyle(.bordered).help(model.localized("隐藏后不在模块和侧栏中显示，附件照常使用。"))
                }
            }
            Text(model.localized("在页面中删掉图片或视频后，没有其他页面引用的附件会自动移到垃圾桶，15 天内可恢复。")).font(.system(size:11)).foregroundStyle(.secondary)
            SettingsSegments(options:Filter.allCases,selection:filter,title:{ title($0) }) { filter = $0 }.frame(maxWidth:360)
            ScrollView {
                LazyVGrid(columns:columns,spacing:16) {
                    ForEach(shown) { file in AttachmentCard(file:file,pages:usage[file.relativePath] ?? [],counted:counted) }
                }.padding(.bottom,20)
                if shown.isEmpty { Text(model.localized("没有找到匹配的文件")).font(.system(size:12)).foregroundStyle(.tertiary).frame(maxWidth:.infinity).padding(.top,40) }
            }
        }
        .padding(.horizontal,32).padding(.top,26).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Color.clear)
        .task(id:"\(model.index?.files.count ?? 0)-\(model.searchedPageCount)-\(module.folder)") { await countUsage() }
    }
    private func title(_ filter: Filter) -> String {
        switch filter { case .all: return model.localized("全部"); case .images: return model.localized("图片"); case .videos: return model.localized("视频"); case .unused: return model.localized("未被引用") }
    }
    private func countUsage() async {
        guard let index = model.index else { return }
        let pages = model.searchedPages, folder = module.folder
        let result = await Task.detached(priority:.utility) { AttachmentReferences.usage(pages:pages,index:index,folder:folder) }.value
        usage = result; counted = true
    }
}

struct AttachmentCard: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    let pages: [String]
    let counted: Bool
    @State private var thumbnail: NSImage?
    @State private var hovering = false
    var body: some View {
        Button { model.open(file) } label: {
            VStack(alignment:.leading,spacing:7) {
                Color.wash.frame(height:118).frame(maxWidth:.infinity)
                .overlay {
                    if let thumbnail { Image(nsImage:thumbnail).resizable().scaledToFill() }
                    else { Image(systemName:MediaKinds.videos.contains(file.ext) ? "film" : "photo").font(.system(size:24,weight:.light)).foregroundStyle(.tertiary) }
                }
                .overlay { if MediaKinds.videos.contains(file.ext) { Image(systemName:"play.circle.fill").font(.system(size:26)).foregroundStyle(.white.opacity(0.9)).shadow(radius:3) } }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius:9,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(hovering ? Color.acPink.opacity(0.7) : Color.faint))
                Text(file.name).font(.system(size:11,weight:.medium)).lineLimit(1).truncationMode(.middle)
                Group {
                    if !counted { Text(" ") }
                    else if pages.isEmpty { Text(model.localized("未被引用")).foregroundStyle(Color.acPink) }
                    else { Text(" ") }
                }.font(.system(size:10))
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(file.relativePath)
        .onHover { hovering = $0 }
        .contextMenu {
            if !pages.isEmpty {
                Menu(model.localized("引用它的页面")) {
                    ForEach(pages.sorted(),id:\.self) { path in
                        Button((path as NSString).lastPathComponent.replacingOccurrences(of:".md",with:"")) {
                            if let page = model.index?.files.first(where: { $0.relativePath == path }) { model.open(page) }
                        }
                    }
                }
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            Divider()
            Button(role:.destructive) { model.delete(file) } label: { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
        }
        .task(id:file.relativePath) { thumbnail = await AttachmentThumbnails.image(for:file) }
    }
}

enum AttachmentThumbnails {
    private static let cache = NSCache<NSString,NSImage>()
    static func image(for file: VaultEntry) async -> NSImage? {
        let key = "\(file.url.path)|\(file.modified?.timeIntervalSince1970 ?? 0)" as NSString
        if let cached = cache.object(forKey:key) { return cached }
        let request = QLThumbnailGenerator.Request(fileAt:file.url,size:CGSize(width:380,height:240),scale:2,representationTypes:.thumbnail)
        guard let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:request).nsImage else { return nil }
        cache.setObject(image,forKey:key)
        return image
    }
}

struct VideoPane: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating; view.showsFullScreenToggleButton = true
        view.player = AVPlayer(url:url)
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {}
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player?.pause(); view.player = nil }
}

struct ModuleWheelOverlay: View {
    @EnvironmentObject var model: AppModel
    @State private var open = false
    @State private var hoveredID: String?
    @State private var pageIndex = 0
    @State private var closeTask: DispatchWorkItem?
    @State private var editingModule: ModuleEditorTarget?

    var body: some View {
        let modules = model.presentModules.filter { !$0.hidden }
        if !modules.isEmpty {
            GeometryReader { geo in
                let maxVisible = max(7,Int((geo.size.height - 160) / 50))
                let pageCount = max(1,Int(ceil(Double(modules.count) / Double(maxVisible))))
                let safePage = min(pageIndex,pageCount - 1)
                let startIdx = safePage * maxVisible
                let endIdx = min(modules.count,startIdx + maxVisible)
                let shown = Array(modules[startIdx..<endIdx])
                let stepY: CGFloat = min(54,max(46,(geo.size.height - 180) / CGFloat(max(1,shown.count))))
                let halfH = CGFloat(max(0,shown.count - 1)) * stepY / 2
                let radius: CGFloat = max(252,halfH / 0.82)
                let inset: CGFloat = 44
                let totalHeight = min(geo.size.height - 40,radius * 2 + 40)
                ZStack(alignment:.leading) {
                    Color.clear
                        .frame(width:36,height:min(geo.size.height - 80,720))
                        .contentShape(Rectangle())
                        .overlay(alignment:.leading) {
                            Capsule()
                                .fill(model.accentColor.opacity(open ? 0 : 0.34))
                                .frame(width:2.5,height:42)
                                .padding(.leading,3)
                                .animation(ACMotion.gentle,value:open)
                        }
                        .onHover { inside in
                            if inside { openWheel() } else { scheduleClose() }
                        }
                    if open {
                        ZStack(alignment:.leading) {
                            ZStack {
                                Circle()
                                    .fill(.ultraThinMaterial)
                                    .opacity(0.68)
                                Circle()
                                    .fill(Color.canvas.opacity(0.36))
                            }
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(Color.ink.opacity(0.08),lineWidth:0.8))
                            .shadow(color:.black.opacity(0.06),radius:28,x:6,y:0)
                            .frame(width:radius * 2,height:radius * 2)
                            .offset(x:-(radius + inset))
                            Circle()
                                .strokeBorder(Color.ink.opacity(0.055),lineWidth:0.75)
                                .frame(width:radius * 1.56,height:radius * 1.56)
                                .offset(x:-(radius * 0.78 + inset))
                            Circle()
                                .strokeBorder(Color.ink.opacity(0.05),style:StrokeStyle(lineWidth:0.75,dash:[2,5]))
                                .frame(width:radius * 1.08,height:radius * 1.08)
                                .offset(x:-(radius * 0.54 + inset))
                            VStack(alignment:.leading,spacing:6) {
                                Text(model.localized("模块目录"))
                                    .font(.editorial(15,weight:.semibold))
                                    .foregroundStyle(Color.ink.opacity(0.68))
                                Rectangle()
                                    .fill(model.accentColor.opacity(0.45))
                                    .frame(width:18,height:1)
                                if pageCount > 1 {
                                    HStack(spacing:8) {
                                        Button { withAnimation(ACMotion.silk) { pageIndex = (safePage - 1 + pageCount) % pageCount } } label: {
                                            Image(systemName:"chevron.up").font(.system(size:10,weight:.medium)).frame(width:20,height:20).contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                        Text("\(safePage + 1)/\(pageCount)")
                                            .font(.editorial(10.5))
                                            .foregroundStyle(Color.secondary.opacity(0.6))
                                        Button { withAnimation(ACMotion.silk) { pageIndex = (safePage + 1) % pageCount } } label: {
                                            Image(systemName:"chevron.down").font(.system(size:10,weight:.medium)).frame(width:20,height:20).contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                    }
                                    .foregroundStyle(Color.secondary.opacity(0.75))
                                    .padding(.top,6)
                                }
                            }
                            .padding(.leading,18)
                            ForEach(Array(shown.enumerated()),id:\.element.id) { index, mod in
                                let y = -halfH + CGFloat(index) * stepY
                                let isHover = hoveredID == mod.id
                                let isActive = model.activeModuleID == mod.id
                                let arcX = sqrt(max(0,radius * radius - y * y))
                                let x = arcX - inset - 17 + (isHover ? 6 : 0)
                                ModuleWheelNode(module:mod,active:isActive,hovered:isHover) {
                                    model.splitFocused = false
                                    model.showModuleHome(mod.id)
                                    closeWheelImmediately()
                                }
                                .contextMenu {
                                    Button {
                                        closeWheelImmediately()
                                        editingModule = .edit(mod)
                                    } label: { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
                                    Menu(model.localized("颜色")) {
                                        ForEach(ModuleStore.colors,id:\.self) { option in
                                            Button {
                                                model.updateModule(mod.id,name:mod.name,icon:mod.icon,color:option)
                                            } label: {
                                                if mod.color == option { Label(option.capitalized,systemImage:"checkmark") }
                                                else { Text(option.capitalized) }
                                            }
                                        }
                                    }
                                    Divider()
                                    if let root = model.index?.root {
                                        Button { NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent(mod.folder)]) } label: {
                                            Label(model.localized("在 Finder 中显示"),systemImage:"folder")
                                        }
                                    }
                                    Button { model.setModuleHidden(mod.id,true) } label: {
                                        Label(model.localized("隐藏"),systemImage:"eye.slash")
                                    }
                                }
                                .onHover { inside in
                                    withAnimation(ACMotion.gentle) { hoveredID = inside ? mod.id : (hoveredID == mod.id ? nil : hoveredID) }
                                }
                                .offset(x:x,y:y)
                            }
                        }
                        .frame(width:radius - inset + 230,height:totalHeight,alignment:.leading)
                        .contentShape(Rectangle())
                        .onHover { inside in
                            if inside { cancelClose() } else { scheduleClose() }
                        }
                        .transition(.asymmetric(
                            insertion:.opacity.combined(with:.scale(scale:0.88,anchor:.leading)).combined(with:.offset(x:-28)),
                            removal:.opacity.combined(with:.scale(scale:0.92,anchor:.leading)).combined(with:.offset(x:-20))
                        ))
                    }
                }
                .frame(maxHeight:.infinity,alignment:.leading)
                .animation(ACMotion.overlay,value:open)
                .sheet(item:$editingModule) { target in ModuleEditor(target:target).environmentObject(model) }
            }
        }
    }

    private func openWheel() {
        cancelClose()
        if !open { withAnimation(ACMotion.overlay) { open = true } }
    }

    private func cancelClose() {
        closeTask?.cancel()
        closeTask = nil
    }

    private func scheduleClose() {
        cancelClose()
        let task = DispatchWorkItem {
            withAnimation(ACMotion.overlay) {
                open = false
                hoveredID = nil
            }
        }
        closeTask = task
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.24,execute:task)
    }

    private func closeWheelImmediately() {
        cancelClose()
        withAnimation(ACMotion.overlay) {
            open = false
            hoveredID = nil
        }
    }
}

private struct ModuleWheelNode: View {
    let module: PageModule
    let active: Bool
    let hovered: Bool
    let action: () -> Void

    var body: some View {
        let tint = ModuleStyle.tile(module.color)
        Button(action:action) {
            HStack(spacing:12) {
                ZStack {
                    Circle()
                        .fill(.ultraThinMaterial)
                    Circle()
                        .fill(Color.canvas.opacity(active || hovered ? 0.88 : 0.65))
                    Circle()
                        .fill(active ? tint.opacity(0.12) : (hovered ? tint.opacity(0.08) : .clear))
                    Circle()
                        .strokeBorder(active ? tint : (hovered ? tint.opacity(0.75) : Color.ink.opacity(0.11)),lineWidth:active ? 1.4 : 0.85)
                    Image(systemName:ModuleStyle.symbol(module.icon))
                        .font(.system(size:13.5,weight:.regular))
                        .foregroundStyle(active || hovered ? tint : Color.secondary.opacity(0.82))
                }
                .frame(width:34,height:34)
                .shadow(color:.black.opacity(hovered || active ? 0.07 : 0.025),radius:hovered ? 8 : 3,y:1)
                Text(module.name)
                    .font(.editorial(14.5,weight:active || hovered ? .medium : .regular))
                    .foregroundStyle(active ? tint : (hovered ? Color.ink : Color.ink.opacity(0.74)))
                    .lineLimit(1)
                    .padding(.horizontal,8)
                    .padding(.vertical,3)
                    .background(Color.canvas.opacity(hovered || active ? 0.72 : 0.45),in:RoundedRectangle(cornerRadius:6,style:.continuous))
            }
            .scaleEffect(hovered ? 1.05 : 1,anchor:.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
