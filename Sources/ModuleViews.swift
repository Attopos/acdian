import SwiftUI
import AppKit
import AVKit
import QuickLookThumbnailing

enum ModuleStyle {
    static func tile(_ name: String) -> Color {
        if name == "black" { return Color.ink }
        let s = ModuleStore.swatch(name)
        return Color.adaptive(
            dark:NSColor(red:s.dark.0,green:s.dark.1,blue:s.dark.2,alpha:1),
            light:NSColor(red:s.light.0,green:s.light.1,blue:s.light.2,alpha:1)
        )
    }
    static func accentColor(_ name: String) -> Color {
        name == "black" ? .acPink : tile(name)
    }
    static func accentHex(_ name: String, dark: Bool = false) -> String {
        ModuleStore.accentHex(name,dark:dark)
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
    private static let validSymbols: Set<String> = Set(ModuleStore.icons.filter { NSImage(systemSymbolName:$0,accessibilityDescription:nil) != nil })
    static let availableIcons: [String] = ModuleStore.icons.filter { validSymbols.contains($0) }
    static func symbol(_ name: String) -> String { validSymbols.contains(name) || NSImage(systemSymbolName:name,accessibilityDescription:nil) != nil ? name : "folder" }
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
        BookScrollView(accent:model.accentColor,inset:18,trailing:6) {
            VStack(alignment:.leading,spacing:26) {
                Text(model.localized("模块")).font(.system(size:28,weight:.bold))
                LazyVGrid(columns:columns,alignment:.leading,spacing:26) {
                    ForEach(present.filter { !$0.hidden || showHidden }) { module in
                        ModuleTile(module:module) { editing = .edit(module) }
                            .opacity(module.hidden ? 0.45 : 1)
                            .onDrag { dragging = module.id; return NSItemProvider(object:("acdian-module:" + module.id) as NSString) }
                            .onDrop(of:[.text],isTargeted:nil) { providers in
                                guard let provider = providers.first else { return false }
                                let targetID = module.id
                                _ = provider.loadObject(ofClass:NSString.self) { item, _ in
                                    guard let str = item as? String, str.hasPrefix("acdian-module:") else { return }
                                    let sourceID = String(str.dropFirst("acdian-module:".count))
                                    DispatchQueue.main.async {
                                        model.moveModule(sourceID,before:targetID)
                                        dragging = nil
                                    }
                                }
                                return true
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
            Button { if let root = model.index?.root { NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent(module.folder)]) } } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            Button(role:.destructive) { model.removeModule(module.id) } label: { Label(model.localized("从模块中移除（保留文件夹）"),systemImage:"minus.circle") }
            if module.kind == .pages && !module.readOnly {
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
                Text(isNew ? model.localized("新建模块") : model.localized("编辑模块")).font(.system(size:17,weight:.semibold))
            }
            TextField(model.localized("模块名称"),text:$name).textFieldStyle(.roundedBorder).onSubmit(commit)
            Text(model.localized("图标")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
            BookScrollView(accent:.acPink,inset:8,trailing:2) {
                LazyVGrid(columns:Array(repeating:GridItem(.fixed(34),spacing:6),count:10),spacing:6) {
                    ForEach(ModuleStyle.availableIcons,id:\.self) { symbol in
                        Button { icon = symbol } label: {
                            Image(systemName:symbol).font(.system(size:15)).frame(width:34,height:30)
                                .background(icon == symbol ? Color.acPink.opacity(0.18) : Color.wash,in:RoundedRectangle(cornerRadius:7))
                                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(icon == symbol ? Color.acPink : .clear,lineWidth:1.5))
                        }.buttonStyle(.plain)
                    }
                }.padding(1).padding(.trailing,14)
            }.frame(height:180)
            Text(model.localized("颜色")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
            HStack(spacing:8) {
                ForEach(ModuleStore.colors,id:\.self) { option in
                    Button { color = option } label: {
                        Circle().fill(ModuleStyle.tile(option)).frame(width:20,height:20)
                            .overlay(Circle().strokeBorder(Color.faint))
                            .padding(2.5).overlay(Circle().strokeBorder(color == option ? Color.acPink : .clear,lineWidth:2))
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

struct ModuleHomeView: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    @State private var selectedTop: String?
    @State private var selectedSub: String?
    @StateObject private var scroll = BookScrollState()
    @State private var sectionTops: [String:CGFloat] = [:]
    var body: some View {
        let prefix = module.folder + "/"
        let accent = ModuleStyle.accentColor(module.color)
        let pages: [VaultEntry] = model.memo("pages:" + module.folder) { (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" } }
        let sorted: [VaultEntry] = model.memo("sorted:" + module.folder) { Array(pages.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }.prefix(200)) }
        let groups: [SubtagGroup] = model.memo("subtags:" + module.folder) { buildSubtagGroups(sorted,prefix:prefix) }
        let hasRoot: Bool = model.memo("hasRoot:" + module.folder) { sorted.contains { pageParts($0,prefix:prefix).isEmpty } }
        let hasRail = groups.count > 1 || (groups.count == 1 && (!groups[0].children.isEmpty || hasRoot))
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
            let colWidth = min(max(320,viewport.size.width - 96),760)
            let shift: CGFloat = (hasRail && viewport.size.width >= 1120) ? 96 : 0
            let textLeft = max(48,((viewport.size.width - colWidth) / 2 + shift).rounded(.down))
            let railWidth = min(192,max(0,textLeft - 68))
            let showRail = hasRail && textLeft >= 216
            TrackedBookScrollView(state:scroll,accent:accent,inset:22,trailing:6) {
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
                        Button { model.newPageFromEditor() } label: {
                            Image(systemName:"plus")
                                .font(.system(size:18,weight:.light))
                                .foregroundStyle(.secondary)
                                .frame(width:36,height:36)
                                .background(Color.wash,in:Circle())
                                .overlay(Circle().strokeBorder(Color.faint,lineWidth:1))
                        }
                        .buttonStyle(.plain)
                        .help(model.localized("新建页面 ⌘N"))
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
                                        .background(GeometryReader { g in
                                            Color.clear.preference(key:SectionTopKey.self,value:[heading:g.frame(in:.named("homeContent")).minY])
                                        })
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
                .frame(width:colWidth,alignment:.leading)
                .padding(.leading,textLeft)
                .padding(.top,44)
                .padding(.bottom,120)
                .coordinateSpace(name:"homeContent")
                .onPreferenceChange(SectionTopKey.self) { sectionTops = $0 }
                .frame(width:viewport.size.width,alignment:.topLeading)
                .frame(minHeight:viewport.size.height,alignment:.topLeading)
                .overlay {
                    HomepageStickerCanvas(moduleFolder:module.folder,contentLeft:textLeft,contentWidth:colWidth,leftReserve:showRail ? railWidth + 44 : 0,viewportHeight:viewport.size.height)
                }
            }
            .background(Color.clear)
            .overlay(alignment:.topLeading) {
                if showRail {
                    StickySubtagRailOverlay(
                        scroll:scroll,
                        groups:groups,
                        totalCount:sorted.count,
                        allLabel:model.localized("全部"),
                        selectedTop:$selectedTop,
                        selectedSub:$selectedSub,
                        activeTop:activeTop,
                        sectionTops:sectionTops,
                        railWidth:railWidth,
                        viewportHeight:viewport.size.height,
                        leading:max(24,textLeft - railWidth - 44)
                    )
                }
            }
        .contextMenu {
            Button { model.openStickerLibrary() } label: { Label(model.localized("贴纸库…"),systemImage:"sparkles.rectangle.stack") }
            Button { model.editingStickers.toggle() } label: {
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
        let author: String? = page.ext == "md" ? model.author(for: page.relativePath) : nil
        return EditorialIndexRow(title:AppModel.editableName(page),accent:accent,byline:author,onOpen:{ model.open(page) })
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

struct SectionTopKey: PreferenceKey {
    static var defaultValue: [String:CGFloat] = [:]
    static func reduce(value: inout [String:CGFloat], nextValue: () -> [String:CGFloat]) {
        value.merge(nextValue(),uniquingKeysWith:{ _, new in new })
    }
}

private final class ScrollSpyBox: ObservableObject {
    var groups: [SubtagGroup] = []
    var activeTop: String? = nil
    var sectionTops: [String:CGFloat] = [:]
    var viewportHeight: CGFloat = 0
}

struct StickySubtagRailOverlay: View {
    let scroll: BookScrollState
    let groups: [SubtagGroup]
    let totalCount: Int
    let allLabel: String
    @Binding var selectedTop: String?
    @Binding var selectedSub: String?
    let activeTop: String?
    let sectionTops: [String:CGFloat]
    let railWidth: CGFloat
    let viewportHeight: CGFloat
    let leading: CGFloat

    @StateObject private var box = ScrollSpyBox()
    @State private var spyTop: String? = nil
    @State private var topPad: CGFloat = 58
    @State private var listenerID: UUID? = nil

    private static func computeSpy(box: ScrollSpyBox, fraction: CGFloat, offsetY: CGFloat) -> String? {
        guard box.activeTop == nil, offsetY >= 48 else { return nil }
        let ordered = box.groups.map(\.name).filter { box.sectionTops[$0] != nil }
        if fraction >= 0.985, let last = ordered.last { return last }
        let lead = 120 + pow(max(0,fraction),1.6) * max(0,box.viewportHeight - 200)
        let threshold = offsetY + lead
        return ordered.last { (box.sectionTops[$0] ?? .infinity) <= threshold }
    }

    private func syncFromScroll(fraction: CGFloat, offsetY: CGFloat) {
        let nextPad = max(28,(58 - offsetY).rounded())
        let nextSpy = Self.computeSpy(box:box,fraction:fraction,offsetY:offsetY)
        if abs(nextPad - topPad) >= 1 { topPad = nextPad }
        if nextSpy != spyTop { spyTop = nextSpy }
    }

    var body: some View {
        let _ = {
            box.groups = groups
            box.activeTop = activeTop
            box.sectionTops = sectionTops
            box.viewportHeight = viewportHeight
        }()
        ScrollView(.vertical,showsIndicators:false) {
            SubtagRail(groups:groups,totalCount:totalCount,allLabel:allLabel,selectedTop:$selectedTop,selectedSub:$selectedSub,scrollSpyTop:spyTop) {
                scroll.scrollTo(fraction:0)
            }
            .frame(width:railWidth,alignment:.leading)
            .padding(.top,topPad)
            .padding(.bottom,44)
            .suppressSystemScrollers()
        }
        .scrollIndicators(.hidden)
        .frame(width:railWidth)
        .frame(maxHeight:viewportHeight,alignment:.topLeading)
        .padding(.leading,leading)
        .onAppear {
            syncFromScroll(fraction:scroll.fraction,offsetY:scroll.offsetY)
            if listenerID == nil {
                let spyBox = box
                listenerID = scroll.addListener { frac, off in
                    let nextPad = max(28,(58 - off).rounded())
                    let nextSpy = Self.computeSpy(box:spyBox,fraction:frac,offsetY:off)
                    if abs(nextPad - topPad) >= 1 { topPad = nextPad }
                    if nextSpy != spyTop { spyTop = nextSpy }
                }
            }
        }
        .onDisappear {
            if let id = listenerID {
                scroll.removeListener(id)
                listenerID = nil
            }
        }
        .onChange(of:sectionTops) { _, _ in syncFromScroll(fraction:scroll.fraction,offsetY:scroll.offsetY) }
        .onChange(of:activeTop) { _, _ in syncFromScroll(fraction:scroll.fraction,offsetY:scroll.offsetY) }
        .onChange(of:viewportHeight) { _, _ in syncFromScroll(fraction:scroll.fraction,offsetY:scroll.offsetY) }
    }
}

struct SubtagRail: View {
    @EnvironmentObject var model: AppModel
    let groups: [SubtagGroup]
    let totalCount: Int
    let allLabel: String
    @Binding var selectedTop: String?
    @Binding var selectedSub: String?
    var scrollSpyTop: String? = nil
    var onSelectAll: (() -> Void)? = nil

    var body: some View {
        let singleParent = groups.count == 1
        let accent = model.accentColor
        VStack(alignment:.leading,spacing:3) {
            SubtagRailRow(label:allLabel,count:totalCount,active:selectedTop == nil && scrollSpyTop == nil,indented:false,accent:accent) {
                withAnimation(ACMotion.silk) {
                    selectedTop = nil
                    selectedSub = nil
                }
                onSelectAll?()
            }
            ForEach(groups) { group in
                    let isTopActive = (selectedTop == group.name && selectedSub == nil) || (selectedTop == nil && scrollSpyTop == group.name)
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
            .animation(ACMotion.gentle,value:scrollSpyTop)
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

    private var labelParts: (primary: String, secondary: String?) {
        guard let range = label.range(of:" · ") else { return (label, nil) }
        let first = String(label[..<range.lowerBound]).trimmingCharacters(in:.whitespaces)
        let second = String(label[range.upperBound...]).trimmingCharacters(in:.whitespaces)
        guard !first.isEmpty, !second.isEmpty else { return (label, nil) }
        return (first, second)
    }

    var body: some View {
        let parts = labelParts
        Button(action:action) {
            HStack(alignment:.firstTextBaseline,spacing:0) {
                if active {
                    Rectangle()
                        .fill(accent)
                        .frame(width:indented ? 7 : 10,height:1.2)
                        .offset(y:-3.5)
                        .padding(.trailing,7)
                }
                VStack(alignment:.leading,spacing:1.5) {
                    Group {
                        Text(parts.primary)
                            .font(.editorial(indented ? 12.5 : 13.5,weight:active ? .medium : .regular))
                            .foregroundStyle(active ? accent : (hovered ? Color.ink : Color.secondary.opacity(indented ? 0.68 : 0.78)))
                        + Text(" \(count)")
                            .font(.editorial(9.5,weight:.regular))
                            .baselineOffset(4)
                            .foregroundStyle(active ? accent.opacity(0.72) : Color.secondary.opacity(hovered ? 0.62 : 0.38))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    if let secondary = parts.secondary {
                        Text(secondary)
                            .font(.editorial(indented ? 10.5 : 11.5,weight:.regular))
                            .foregroundStyle(active ? accent.opacity(0.72) : Color.secondary.opacity(hovered ? 0.68 : 0.50))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                .multilineTextAlignment(.leading)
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

struct EditorialIndexRow: View {
    let title: String
    let accent: Color
    var byline: String? = nil
    var enabled: Bool = true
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
                if let byline, !byline.isEmpty {
                    Text("· \(byline)")
                        .font(.editorial(12,weight:.regular))
                        .foregroundStyle(Color.secondary.opacity(hovered ? 0.72 : 0.48))
                        .lineLimit(1)
                        .fixedSize()
                }
                Image(systemName:"arrow.up.right")
                    .font(.system(size:9,weight:.medium))
                    .foregroundStyle(accent.opacity(0.72))
                    .opacity(hovered && enabled ? 1 : 0)
                    .offset(x:hovered ? 0 : -3)
                Spacer(minLength:0)
            }
            .padding(.vertical,7.5)
            .offset(x:hovered && enabled ? 2.5 : 0)
            .animation(.easeOut(duration:0.16),value:hovered)
            .frame(maxWidth:.infinity,alignment:.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovered = $0 }
    }
}

struct AttachmentsView: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    enum Filter: String, CaseIterable, Identifiable { case all, images, videos, unused; var id: String { rawValue } }
    @State private var filter: Filter = .all
    @State private var usage: [String:[String]] = [:]
    @State private var addedDates: [String:Date] = [:]
    @State private var counted = false
    @State private var confirmingClean = false
    private let columns = [GridItem(.adaptive(minimum:150,maximum:190),spacing:16,alignment:.top)]
    private nonisolated static func addedDate(of file: VaultEntry) -> Date {
        let vals = try? file.url.resourceValues(forKeys:[.addedToDirectoryDateKey,.creationDateKey,.contentModificationDateKey])
        return vals?.addedToDirectoryDate ?? vals?.creationDate ?? vals?.contentModificationDate ?? file.modified ?? .distantPast
    }
    private static func isProtectedSubfolder(_ relativePath: String) -> Bool {
        relativePath.hasPrefix(StickerStore.folderPath + "/") || relativePath.hasPrefix(BookStore.folderPath + "/")
    }
    var body: some View {
        let prefix = module.folder + "/"
        let rawMedia: [VaultEntry] = model.memo("rawMedia:" + module.folder) {
            (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && MediaKinds.isMedia($0.ext) }
        }
        let media: [VaultEntry] = rawMedia.sorted { a, b in
            let da = addedDates[a.relativePath] ?? a.modified ?? .distantPast
            let db = addedDates[b.relativePath] ?? b.modified ?? .distantPast
            if da != db { return da > db }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        let totalBytes: Int64 = model.memo("mediaBytes:" + module.folder) {
            Int64(rawMedia.reduce(0) { $0 + $1.size })
        }
        let stickerFiles = Set(model.stickers.map(\.file))
        let isProtected: (String) -> Bool = { path in
            Self.isProtectedSubfolder(path) || stickerFiles.contains(path)
        }
        let unusedFiles: [VaultEntry] = (counted && model.allPagesSearched)
            ? media.filter { usage[$0.relativePath] == nil && !isProtected($0.relativePath) }
            : []
        let shown = media.filter { file in
            switch filter {
            case .all: return true
            case .images: return MediaKinds.images.contains(file.ext)
            case .videos: return MediaKinds.videos.contains(file.ext)
            case .unused: return counted && model.allPagesSearched && usage[file.relativePath] == nil && !isProtected(file.relativePath)
            }
        }
        let accent = ModuleStyle.accentColor(module.color)
        BookScrollView(accent:accent,inset:22,trailing:6) {
            VStack(alignment:.leading,spacing:18) {
                HStack(alignment:.firstTextBaseline,spacing:12) {
                    Text(module.name).font(.editorial(32,weight:.bold)).tracking(-0.3)
                    Text(ByteCountFormatter.string(fromByteCount:totalBytes,countStyle:.file)).font(.editorial(13)).foregroundStyle(.secondary)
                    Spacer()
                }
                HStack(spacing:12) {
                    SettingsSegments(options:Filter.allCases,selection:filter,title:{ title($0) },choose:{ filter = $0 },accent:accent).frame(maxWidth:360)
                    Spacer()
                    if !unusedFiles.isEmpty {
                        Button {
                            confirmingClean = true
                        } label: {
                            HStack(spacing:5) {
                                Image(systemName:"trash").font(.system(size:11,weight:.medium))
                                Text("\(model.localized("清除未使用")) (\(unusedFiles.count))").font(.system(size:11.5,weight:.medium))
                            }
                            .foregroundStyle(Color.acPink)
                            .padding(.horizontal,11).padding(.vertical,6)
                            .background(Color.acPink.opacity(0.11),in:Capsule())
                            .overlay(Capsule().strokeBorder(Color.acPink.opacity(0.24),lineWidth:0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                LazyVGrid(columns:columns,spacing:18) {
                    ForEach(shown) { file in
                        AttachmentCard(file:file,pages:usage[file.relativePath] ?? [],counted:counted,protected:isProtected(file.relativePath))
                    }
                }
                .padding(.top,4)
                if shown.isEmpty { Text(model.localized("没有找到匹配的文件")).font(.system(size:12)).foregroundStyle(.tertiary).frame(maxWidth:.infinity).padding(.top,40) }
            }
            .padding(.horizontal,48)
            .padding(.vertical,44)
            .frame(maxWidth:960,alignment:.leading)
            .frame(maxWidth:.infinity,alignment:.top)
        }
        .background(Color.clear)
        .confirmationDialog(
            model.localized("清除未使用"),
            isPresented:$confirmingClean,
            titleVisibility:.visible
        ) {
            Button(role:.destructive) {
                model.deleteBatch(unusedFiles)
            } label: {
                let bytes = Int64(unusedFiles.reduce(0) { $0 + $1.size })
                let sizeStr = ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
                Text("\(model.localized("移到垃圾桶")) (\(unusedFiles.count) · \(sizeStr))")
            }
            Button(model.localized("取消"),role:.cancel) {}
        }
        .task(id:"\(model.indexGeneration)-\(module.folder)") { await loadAddedDates() }
        .task(id:"\(model.index?.files.count ?? 0)-\(model.searchedPageCount)-\(module.folder)") { await countUsage() }
    }
    private func title(_ filter: Filter) -> String {
        switch filter { case .all: return model.localized("全部"); case .images: return model.localized("图片"); case .videos: return model.localized("视频"); case .unused: return model.localized("未被引用") }
    }
    private func loadAddedDates() async {
        let prefix = module.folder + "/"
        let items = (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && MediaKinds.isMedia($0.ext) }
        let dates = await Task.detached(priority:.utility) {
            var map: [String:Date] = [:]
            map.reserveCapacity(items.count)
            for item in items {
                if Task.isCancelled { return [String:Date]() }
                map[item.relativePath] = Self.addedDate(of:item)
            }
            return map
        }.value
        guard !Task.isCancelled else { return }
        addedDates = dates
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
    var protected: Bool = false
    @State private var thumbnail: NSImage?
    @State private var hovering = false
    @State private var renaming = false
    @State private var draftName = ""
    @FocusState private var nameFocused: Bool

    private func beginRename() {
        draftName = (file.name as NSString).deletingPathExtension
        renaming = true
        DispatchQueue.main.async { nameFocused = true }
    }

    private func commitRename() {
        guard renaming else { return }
        renaming = false
        let trimmed = draftName.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let finalName: String
        if !file.ext.isEmpty && !trimmed.lowercased().hasSuffix("." + file.ext) {
            finalName = trimmed + "." + file.ext
        } else {
            finalName = trimmed
        }
        guard finalName != file.name else { return }
        model.renamingPath = file.relativePath
        model.finishRenaming(file.relativePath,to:finalName)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Button { model.open(file) } label: {
                Color.wash.frame(height:118).frame(maxWidth:.infinity)
                .overlay {
                    if let thumbnail { Image(nsImage:thumbnail).resizable().scaledToFill() }
                    else { Image(systemName:MediaKinds.videos.contains(file.ext) ? "film" : "photo").font(.system(size:24,weight:.light)).foregroundStyle(.tertiary) }
                }
                .overlay { if MediaKinds.videos.contains(file.ext) { Image(systemName:"play.circle.fill").font(.system(size:26)).foregroundStyle(.white.opacity(0.9)).shadow(radius:3) } }
                .overlay(alignment:.topTrailing) {
                    if counted && !protected && pages.isEmpty {
                        Circle()
                            .fill(model.accentColor)
                            .frame(width:6.5,height:6.5)
                            .padding(6)
                            .help(model.localized("未被引用"))
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius:9,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(hovering ? model.accentColor.opacity(0.7) : Color.faint))
            }
            .buttonStyle(.plain)

            if renaming {
                TextField("",text:$draftName)
                    .textFieldStyle(.plain)
                    .font(.system(size:11,weight:.medium))
                    .padding(.horizontal,5).padding(.vertical,2)
                    .background(Color.wash,in:RoundedRectangle(cornerRadius:4,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:4,style:.continuous).strokeBorder(model.accentColor.opacity(0.7),lineWidth:1))
                    .focused($nameFocused)
                    .onSubmit { commitRename() }
                    .onExitCommand { renaming = false }
                    .onChange(of:nameFocused) { _, focused in if !focused { commitRename() } }
            } else {
                Text(file.name)
                    .font(.system(size:11,weight:.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count:2) { beginRename() }
                    .onTapGesture(count:1) { model.open(file) }
            }
        }
        .contentShape(Rectangle())
        .help(file.relativePath)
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
            Button { beginRename() } label: { Label(model.localized("重命名"),systemImage:"pencil") }
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            Divider()
            Button(role:.destructive) { model.delete(file) } label: { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
        }
        .task(id:file.relativePath) { thumbnail = await AttachmentThumbnails.image(for:file) }
    }
}

enum AttachmentThumbnails {
    private static let cache: NSCache<NSString,NSImage> = {
        let c = NSCache<NSString,NSImage>()
        c.countLimit = 60
        c.totalCostLimit = 24 * 1024 * 1024
        return c
    }()
    static func image(for file: VaultEntry) async -> NSImage? {
        let key = "\(file.url.path)|\(file.modified?.timeIntervalSince1970 ?? 0)" as NSString
        if let cached = cache.object(forKey:key) { return cached }
        let request = QLThumbnailGenerator.Request(fileAt:file.url,size:CGSize(width:240,height:150),scale:2,representationTypes:.thumbnail)
        guard let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:request).nsImage else { return nil }
        let cost = Int(image.size.width * image.size.height * 4)
        cache.setObject(image,forKey:key,cost:max(1,cost))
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
                        .frame(width:14,height:min(geo.size.height - 80,720))
                        .contentShape(Rectangle())
                        .overlay(alignment:.leading) {
                            Capsule()
                                .fill(model.accentColor.opacity(open ? 0 : 0.34))
                                .frame(width:2.5,height:42)
                                .padding(.leading,3)
                                .animation(ACMotion.gentle,value:open)
                        }
                        .onHover { inside in
                            guard model.activeOverlay == nil else { return }
                            if inside { openWheel() } else { scheduleClose() }
                        }
                        .onChange(of:model.activeOverlay != nil) { _, hasOverlay in
                            if hasOverlay && open {
                                closeTask?.cancel()
                                withAnimation(ACMotion.gentle) { open = false; hoveredID = nil }
                            }
                        }
                    if open {
                        LinearGradient(
                            stops:[
                                .init(color:Color.canvas.opacity(0.96),location:0),
                                .init(color:Color.canvas.opacity(0.88),location:0.58),
                                .init(color:Color.canvas.opacity(0.42),location:0.82),
                                .init(color:Color.canvas.opacity(0),location:1)
                            ],
                            startPoint:.leading,
                            endPoint:.trailing
                        )
                        .frame(width:radius - inset + 320)
                        .frame(maxHeight:.infinity)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        ZStack(alignment:.leading) {
                            PaperSurface()
                                .frame(width:radius * 2,height:radius * 2)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(Color.ink.opacity(0.11),lineWidth:0.8))
                                .overlay(Circle().inset(by:5).strokeBorder(Color.ink.opacity(0.05),lineWidth:0.6))
                                .shadow(color:.black.opacity(0.16),radius:28,x:8,y:0)
                                .offset(x:-(radius + inset))
                            Circle()
                                .strokeBorder(Color.ink.opacity(0.065),lineWidth:0.7)
                                .frame(width:radius * 1.56,height:radius * 1.56)
                                .offset(x:-(radius * 0.78 + inset))
                            Circle()
                                .strokeBorder(Color.ink.opacity(0.06),style:StrokeStyle(lineWidth:0.7,dash:[2,5]))
                                .frame(width:radius * 1.08,height:radius * 1.08)
                                .offset(x:-(radius * 0.54 + inset))
                            VStack(alignment:.leading,spacing:6) {
                                Text(model.localized("模块目录"))
                                    .font(.editorial(15,weight:.semibold))
                                    .foregroundStyle(Color.ink.opacity(0.76))
                                HStack(spacing:4) {
                                    Rectangle()
                                        .fill(model.accentColor.opacity(0.75))
                                        .frame(width:3.5,height:3.5)
                                        .rotationEffect(.degrees(45))
                                    Rectangle()
                                        .fill(model.accentColor.opacity(0.45))
                                        .frame(width:16,height:0.9)
                                }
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
                                .overlay {
                                    RightClickCatcher {
                                        closeWheelImmediately()
                                        editingModule = .edit(mod)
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

private struct RightClickCatcher: NSViewRepresentable {
    let action: () -> Void
    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.action = action
        return view
    }
    func updateNSView(_ nsView: CatcherView, context: Context) { nsView.action = action }
    final class CatcherView: NSView {
        var action: () -> Void = {}
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, event.type == .rightMouseDown || event.type == .rightMouseUp else { return nil }
            return super.hitTest(point)
        }
        override func rightMouseDown(with event: NSEvent) { action() }
    }
}
