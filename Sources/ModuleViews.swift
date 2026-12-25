import SwiftUI
import AppKit
import AVKit
import QuickLookThumbnailing

enum ModuleStyle {
    static func tile(_ name: String) -> Color {
        Color.ink
    }
    static func accentColor(_ name: String) -> Color {
        .acPink
    }
    static func accentHex(_ name: String, dark: Bool = false) -> String {
        ModuleStore.accentHex(name,dark:dark)
    }
    static func glyph(_ name: String, active: Bool) -> LinearGradient {
        let base: Color = active ? .acPink : Color.ink.opacity(0.84)
        return LinearGradient(colors:[base,base],startPoint:.topLeading,endPoint:.bottomTrailing)
    }
    static let frost = Color.rail
    static let frostEdge = Color.faint
    static let lit = Color.canvas
    static let litEdge = Color.acPink.opacity(0.45)
    static let dark = Color.ink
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
    var accentColor: Color { .acPink }
    func accentHex(dark: Bool) -> String { ModuleStore.accentHex("pink",dark:dark) }
}

struct ModuleTileIcon: View {
    let icon: String
    let color: String
    var size: CGFloat = 44
    var active = false
    var hovering = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:ACRadius.control,style:.continuous)
                .fill(Color.acPink.opacity(active ? 0.24 : (hovering ? 0.14 : 0)))
                .frame(width:size * 0.62,height:size * 0.62)
                .offset(x:active || hovering ? 3 : 0,y:active || hovering ? 3 : 0)
            Image(systemName:ModuleStyle.symbol(icon))
                .font(.system(size:size * 0.42,weight:.light))
                .foregroundStyle(active ? Color.acPink : (hovering ? Color.ink : Color.ink.opacity(0.74)))
        }
        .frame(width:size,height:size)
        .animation(ACMotion.gentle,value:active)
        .animation(ACMotion.gentle,value:hovering)
    }
}

struct LauncherView: View {
    @EnvironmentObject var model: AppModel
    @State private var editing: ModuleEditorTarget?
    @State private var showHidden = false
    @State private var dragging: String?
    @State private var addHovering = false
    private let columns = [GridItem(.flexible(),spacing:16,alignment:.top),GridItem(.flexible(),spacing:16,alignment:.top)]
    var body: some View {
        let present = model.presentModules
        let hidden = present.filter(\.hidden)
        let shown = present.filter { !$0.hidden || showHidden }
        BookScrollView(accent:Color.acPink,inset:18,trailing:6) {
            VStack(alignment:.leading,spacing:28) {
                VStack(alignment:.leading,spacing:14) {
                    HStack(spacing:8) {
                        ACCropMark(size:9,opacity:0.55)
                        Text("ACDIAN // ARCHIVE CATALOGUE")
                            .font(ACFont.tech(10.5,weight:.semibold))
                            .tracking(1.4)
                            .foregroundStyle(Color.ink.opacity(0.56))
                        Spacer()
                        ACKnockoutStamp(text:"VOL.26",accent:false,size:10)
                        ACKnockoutStamp(text:String(format:"%02d ISSUES",shown.count),accent:true,size:10)
                    }
                    HStack(alignment:.lastTextBaseline,spacing:14) {
                        Text(model.localized("模块"))
                            .font(.editorial(48,weight:.bold))
                            .tracking(-1.4)
                            .foregroundStyle(Color.ink)
                        Spacer()
                        Text("INDEX")
                            .font(ACFont.tech(11,weight:.bold))
                            .tracking(2.0)
                            .foregroundStyle(Color.ink.opacity(0.36))
                    }
                    ACDoubleRule()
                }
                LazyVGrid(columns:columns,alignment:.leading,spacing:14) {
                    ForEach(Array(shown.enumerated()),id:\.element.id) { idx, module in
                        ModuleTile(module:module,index:idx + 1) { editing = .edit(module) }
                            .opacity(module.hidden ? 0.42 : 1)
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
                        HStack(spacing:0) {
                            Text("++")
                                .font(ACFont.tech(20,weight:.bold))
                                .foregroundStyle(addHovering ? Color(red:0.067,green:0.063,blue:0.063) : Color.ink.opacity(0.38))
                                .frame(width:62,alignment:.center)
                                .frame(maxHeight:.infinity)
                                .background(addHovering ? Color.acPink : .clear)
                            ACPerforation(axis:.vertical,color:Color.ink,opacity:addHovering ? 0.55 : 0.25)
                            VStack(alignment:.leading,spacing:3) {
                                Text(model.localized("新建模块"))
                                    .font(.editorial(17,weight:.semibold))
                                    .foregroundStyle(addHovering ? Color.canvas : Color.ink.opacity(0.58))
                                Text("NEW VOLUME")
                                    .font(ACFont.tech(9.5,weight:.medium))
                                    .tracking(1.1)
                                    .foregroundStyle(addHovering ? Color.canvas.opacity(0.65) : Color.ink.opacity(0.34))
                            }
                            .padding(.horizontal,16)
                            Spacer(minLength:0)
                        }
                        .frame(height:84)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .background(addHovering ? Color.ink : .clear)
                        .overlay(
                            Rectangle()
                                .strokeBorder(Color.ink.opacity(addHovering ? 1 : 0.30),style:addHovering ? StrokeStyle(lineWidth:1.5) : StrokeStyle(lineWidth:1.2,dash:[4,4]))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { addHovering = $0 }
                    .animation(ACMotion.gentle,value:addHovering)
                    .accessibilityIdentifier("newModule")
                }
                if !hidden.isEmpty {
                    Button { withAnimation(.easeInOut(duration:0.15)) { showHidden.toggle() } } label: {
                        Label(showHidden ? model.localized("收起已隐藏的模块") : model.localized("显示已隐藏的模块 (%@)",model.language.number(hidden.count)),systemImage:showHidden ? "eye.slash" : "eye")
                            .font(ACFont.tech(11,weight:.medium))
                    }.buttonStyle(.plain).foregroundStyle(Color.ink.opacity(0.55))
                }
            }.padding(.horizontal,48).padding(.vertical,44).frame(maxWidth:ACLayout.contentWidth + 96,alignment:.leading).frame(maxWidth:.infinity)
        }
        .background(Color.clear)
        .sheet(item:$editing) { target in ModuleEditor(target:target).environmentObject(model) }
    }
}

struct ModuleTile: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    var index: Int = 1
    let edit: () -> Void
    @State private var hovering = false
    var body: some View {
        let isActive = model.activeModuleID == module.id
        Button { model.enterModule(module.id) } label: {
            HStack(spacing:0) {
                if isActive {
                    Rectangle()
                        .fill(Color.acPink)
                        .frame(width:5)
                }
                ZStack {
                    Text(String(format:"%02d",index))
                        .font(ACFont.tech(24,weight:.bold))
                        .tracking(-1)
                        .foregroundStyle(hovering ? Color.acPink : (isActive ? Color.acPink : Color.ink.opacity(0.84)))
                }
                .frame(width:isActive ? 57 : 62)
                .frame(maxHeight:.infinity)
                Rectangle()
                    .fill(hovering ? Color.canvas.opacity(0.22) : Color.ink.opacity(0.18))
                    .frame(width:1)
                    .padding(.vertical,12)
                VStack(alignment:.leading,spacing:4) {
                    HStack(alignment:.center,spacing:6) {
                        Text(module.name)
                            .font(.editorial(18,weight:.bold))
                            .foregroundStyle(hovering ? Color.canvas : Color.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength:4)
                        if isActive && !hovering {
                            ACKnockoutStamp(text:"NOW",accent:true,size:9)
                        } else if hovering {
                            Image(systemName:"arrow.up.right")
                                .font(.system(size:10.5,weight:.bold))
                                .foregroundStyle(Color(red:0.067,green:0.063,blue:0.063))
                                .frame(width:20,height:20)
                                .background(Color.acPink)
                        }
                    }
                    HStack(spacing:6) {
                        Image(systemName:ModuleStyle.symbol(module.icon))
                            .font(.system(size:10.5,weight:.medium))
                            .foregroundStyle(hovering ? Color.canvas.opacity(0.65) : Color.ink.opacity(0.42))
                        Text(module.folder.uppercased())
                            .font(ACFont.tech(9.5,weight:.medium))
                            .tracking(0.9)
                            .foregroundStyle(hovering ? Color.canvas.opacity(0.65) : Color.ink.opacity(0.42))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .padding(.horizontal,16)
            }
            .frame(height:84)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background {
                if hovering {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:UInt32(0x104129 &+ index * 997),opacity:0.12)
                    }
                } else {
                    Color.canvas
                }
            }
            .overlay(
                Rectangle()
                    .strokeBorder(hovering || isActive ? Color.ink : Color.ink.opacity(0.28),lineWidth:hovering || isActive ? 1.5 : 1)
            )
            .overlay(alignment:.bottomTrailing) {
                ACDogEarCorner(size:13,curled:hovering,accentFlip:true)
            }
            .acStackedSheet(layers:1,step:3)
            .background {
                if hovering {
                    Rectangle()
                        .fill(Color.acPink)
                        .offset(x:5.5,y:5.5)
                }
            }
            .offset(x:hovering ? -1.5 : 0,y:hovering ? -1.5 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2)).help(module.folder)
        .onHover { hover in withAnimation(ACMotion.gentle) { hovering = hover } }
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
            HStack(spacing:12) {
                ModuleTileIcon(icon:icon,color:color,size:40,active:true)
                Text(isNew ? model.localized("新建模块") : model.localized("编辑模块")).font(.editorial(18,weight:.semibold))
            }
            TextField(model.localized("模块名称"),text:$name).textFieldStyle(.roundedBorder).onSubmit(commit)
            Text(model.localized("图标")).font(ACFont.tech(10.5)).foregroundStyle(Color.ink.opacity(0.48))
            BookScrollView(accent:.acPink,inset:8,trailing:2) {
                LazyVGrid(columns:Array(repeating:GridItem(.fixed(34),spacing:6),count:10),spacing:6) {
                    ForEach(ModuleStyle.availableIcons,id:\.self) { symbol in
                        Button { icon = symbol } label: {
                            Image(systemName:symbol).font(.system(size:14,weight:.light)).frame(width:34,height:30)
                                .foregroundStyle(icon == symbol ? Color.acPink : Color.ink.opacity(0.72))
                                .background(icon == symbol ? Color.acPink.opacity(0.14) : Color.wash,in:RoundedRectangle(cornerRadius:ACRadius.control,style:.continuous))
                                .overlay(RoundedRectangle(cornerRadius:ACRadius.control,style:.continuous).strokeBorder(icon == symbol ? Color.acPink : .clear,lineWidth:1))
                        }.buttonStyle(.plain)
                    }
                }.padding(1).padding(.trailing,14)
            }.frame(height:180)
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
                    VStack(alignment:.leading,spacing:14) {
                        HStack(spacing:8) {
                            ACCropMark(size:9,opacity:0.55)
                            Text("MODULE // \(module.folder.uppercased())")
                                .font(ACFont.tech(10.5,weight:.semibold))
                                .tracking(1.3)
                                .foregroundStyle(Color.ink.opacity(0.54))
                            Spacer()
                            ACKnockoutStamp(text:String(format:"%02d SHEETS",visible.count),accent:false,size:10)
                        }
                        HStack(alignment:.bottom,spacing:16) {
                            Text(activeSub ?? activeTop ?? module.name)
                                .font(.editorial(44,weight:.bold))
                                .tracking(-1.2)
                                .foregroundStyle(Color.ink)
                            Spacer(minLength:12)
                            if activeTop == nil, let resume = model.lastReadPage(in:module) {
                                ContinueReadingRow(title:AppModel.editableName(resume)) { model.open(resume) }
                            }
                        }
                        ACDoubleRule()
                    }
                    if visible.isEmpty {
                        ACHandEmptyPageView { model.newPageFromEditor() }
                            .help(model.localized("新建页面 ⌘N"))
                            .padding(.top,28)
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
            HStack(alignment:.center,spacing:7) {
                if active {
                    Rectangle()
                        .fill(accent)
                        .frame(width:5,height:5)
                }
                VStack(alignment:.leading,spacing:1.5) {
                    Text(parts.primary)
                        .font(.editorial(indented ? 12.5 : 13.5,weight:active ? .bold : .regular))
                        .foregroundStyle(active ? Color.canvas : (hovered ? Color.ink : Color.ink.opacity(indented ? 0.68 : 0.78)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let secondary = parts.secondary {
                        Text(secondary)
                            .font(.editorial(indented ? 10.5 : 11.5,weight:.regular))
                            .foregroundStyle(active ? Color.canvas.opacity(0.72) : Color.ink.opacity(hovered ? 0.68 : 0.48))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength:4)
                Text(String(format:"%02d",count))
                    .font(ACFont.tech(9.5,weight:active ? .bold : .regular))
                    .foregroundStyle(active ? accent : Color.ink.opacity(hovered ? 0.65 : 0.36))
            }
            .padding(.horizontal,active ? 8 : 2)
            .padding(.vertical,indented ? 5 : 6)
            .background(active ? Color.ink : (hovered ? Color.wash : .clear))
            .overlay(alignment:.bottom) {
                if !active && hovered {
                    Rectangle().fill(Color.ink.opacity(0.45)).frame(height:1)
                }
            }
            .animation(ACMotion.gentle,value:hovered)
            .animation(ACMotion.gentle,value:active)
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
        let ticketWidth: CGFloat = 290
        let ticketHeight: CGFloat = 44
        let splitRatio: CGFloat = 0.66
        let splitX = (ticketWidth * splitRatio).rounded()
        let resolvedRatio = splitX / ticketWidth
        let pad: CGFloat = 6
        let boxW = ticketWidth + pad * 2
        let boxH = ticketHeight + pad * 2
        let ticketShape = ACScallopedTicketShape(cornerNotch:4,splitNotch:4.5,splitRatio:resolvedRatio)
        let anchorX = (pad + splitX) / boxW
        let anchorY = (pad + ticketHeight) / boxH
        Button(action:action) {
            ZStack(alignment:.topLeading) {
                ZStack(alignment:.leading) {
                    ticketShape
                        .fill(Color.ink)
                        .offset(x:2,y:2)
                    ticketShape
                        .fill(Color.canvas)
                    ticketShape
                        .stroke(Color.ink,lineWidth:1.2)
                    VStack(alignment:.leading,spacing:1.5) {
                        Text(model.localized("继续阅读"))
                            .font(ACFont.tech(9,weight:.semibold))
                            .tracking(0.6)
                            .foregroundStyle(Color.ink.opacity(0.56))
                        Text(title)
                            .font(.editorial(13,weight:.bold))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.leading,13)
                    .padding(.trailing,10)
                    .frame(width:splitX,height:ticketHeight,alignment:.leading)
                    .frame(maxWidth:195,alignment:.leading)
                }
                .frame(width:ticketWidth,height:ticketHeight)
                .padding(pad)
                .frame(width:boxW,height:boxH)
                .mask {
                    Path(CGRect(x:0,y:0,width:pad + splitX,height:boxH))
                }
                .offset(x:-pad,y:-pad)

                ZStack(alignment:.leading) {
                    ticketShape
                        .fill(Color.ink)
                        .offset(x:hovered ? 3 : 2,y:hovered ? 3 : 2)
                    ticketShape
                        .fill(Color.acPink)
                    ACWornInkOverlay(seed:0x62E91C45,opacity:0.13)
                        .clipShape(ticketShape)
                    ticketShape
                        .stroke(Color.ink,lineWidth:1.2)
                    HStack(spacing:4) {
                        Text("RESUME")
                            .font(ACFont.tech(10,weight:.bold))
                            .tracking(0.9)
                        Text("↗")
                            .font(ACFont.tech(11,weight:.bold))
                    }
                    .foregroundStyle(ACPalette.pureCarbon)
                    .frame(width:ticketWidth - splitX,height:ticketHeight)
                    .offset(x:splitX)
                }
                .frame(width:ticketWidth,height:ticketHeight)
                .padding(pad)
                .frame(width:boxW,height:boxH)
                .mask {
                    Path(CGRect(x:pad + splitX,y:0,width:ticketWidth - splitX + pad,height:boxH))
                }
                .rotationEffect(.degrees(hovered ? -2 : 0),anchor:UnitPoint(x:anchorX,y:anchorY))
                .offset(x:-pad + (hovered ? 3.5 : 0),y:-pad + (hovered ? -1 : 0))
                .animation(ACPaperMotion.ticketTug,value:hovered)

                ACPerforation(axis:.vertical,color:Color.ink,opacity:0.46)
                    .frame(width:2,height:ticketHeight - 10)
                    .offset(x:splitX - 1,y:5)
                    .zIndex(2)
            }
            .frame(width:ticketWidth,height:ticketHeight,alignment:.topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2))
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
        VStack(alignment:.leading,spacing:8) {
            Button(action:action) {
                HStack(alignment:.center,spacing:8) {
                    Text(title)
                        .font(.editorial(15,weight:.bold))
                        .foregroundStyle(hovered ? accent : Color.ink)
                    Spacer(minLength:0)
                    ACKnockoutStamp(text:String(format:"%02d",count),accent:hovered,size:10)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            Rectangle()
                .fill(hovered ? accent : Color.ink.opacity(0.75))
                .frame(height:1.5)
                .animation(ACMotion.gentle,value:hovered)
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
            HStack(spacing:10) {
                ACHandIcon(kind:.pageDoc,size:14.5,lineWidth:1.5,active:hovered && enabled,hovered:hovered && enabled)
                    .frame(width:16,alignment:.center)
                Text(title)
                    .font(.editorial(15,weight:hovered ? .semibold : .regular))
                    .foregroundStyle(hovered ? Color.ink : Color.ink.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let byline, !byline.isEmpty {
                    Text("// \(byline)")
                        .font(ACFont.tech(10.5))
                        .foregroundStyle(Color.ink.opacity(hovered ? 0.68 : 0.44))
                        .lineLimit(1)
                        .fixedSize()
                }
                Spacer(minLength:8)
                if hovered && enabled {
                    Text("↗")
                        .font(ACFont.tech(10.5,weight:.bold))
                        .foregroundStyle(Color(red:0.067,green:0.063,blue:0.063))
                        .frame(width:20,height:18)
                        .background(accent)
                        .transition(.opacity.combined(with:.scale(scale:0.88)))
                }
            }
            .padding(.vertical,9)
            .padding(.horizontal,hovered && enabled ? 6 : 0)
            .background(hovered && enabled ? Color.wash : .clear)
            .overlay(alignment:.bottom) {
                Rectangle()
                    .fill(hovered && enabled ? Color.ink.opacity(0.45) : Color.faint)
                    .frame(height:0.75)
            }
            .animation(ACMotion.gentle,value:hovered)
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
    @State private var cleanHovering = false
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
            VStack(alignment:.leading,spacing:22) {
                VStack(alignment:.leading,spacing:14) {
                    HStack(spacing:8) {
                        ACCropMark(size:9,opacity:0.55)
                        Text("ARCHIVE // ATTACHMENTS")
                            .font(ACFont.tech(10.5,weight:.semibold))
                            .tracking(1.3)
                            .foregroundStyle(Color.ink.opacity(0.54))
                        Spacer()
                        ACKnockoutStamp(
                            text:ByteCountFormatter.string(fromByteCount:totalBytes,countStyle:.file).uppercased(),
                            accent:false,
                            size:10
                        )
                    }
                    HStack(alignment:.lastTextBaseline,spacing:14) {
                        Text(module.name)
                            .font(.editorial(44,weight:.bold))
                            .tracking(-1.2)
                            .foregroundStyle(Color.ink)
                        Spacer()
                        Text(String(format:"%02d ITEMS",shown.count))
                            .font(ACFont.tech(10.5,weight:.bold))
                            .tracking(1.4)
                            .foregroundStyle(Color.ink.opacity(0.42))
                    }
                    ACDoubleRule()
                }
                HStack(spacing:12) {
                    SettingsSegments(options:Filter.allCases,selection:filter,title:{ title($0) },choose:{ filter = $0 },accent:accent).frame(maxWidth:360)
                    Spacer()
                    if !unusedFiles.isEmpty {
                        Button {
                            confirmingClean = true
                        } label: {
                            HStack(spacing:6) {
                                Image(systemName:"trash")
                                    .font(.system(size:10.5,weight:.bold))
                                Text("\(model.localized("清除未使用")) (\(unusedFiles.count))")
                                    .font(ACFont.tech(11,weight:.bold))
                                    .tracking(0.5)
                            }
                            .foregroundStyle(Color(red:0.067,green:0.063,blue:0.063))
                            .padding(.horizontal,14)
                            .padding(.vertical,8)
                            .background {
                                ZStack {
                                    ACChamferedShape(chamfer:8).fill(Color.acPink)
                                    ACWornInkOverlay(seed:0x89D1A237,opacity:0.13)
                                        .clipShape(ACChamferedShape(chamfer:8))
                                }
                            }
                            .background {
                                ACChamferedShape(chamfer:8)
                                    .fill(Color.ink)
                                    .offset(x:cleanHovering ? 3.5 : 2,y:cleanHovering ? 3.5 : 2)
                            }
                            .offset(x:cleanHovering ? -1.5 : 0,y:cleanHovering ? -1.5 : 0)
                            .animation(ACMotion.gentle,value:cleanHovering)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { cleanHovering = $0 }
                    }
                }
                LazyVGrid(columns:columns,spacing:18) {
                    ForEach(shown) { file in
                        AttachmentCard(file:file,pages:usage[file.relativePath] ?? [],counted:counted,protected:isProtected(file.relativePath))
                    }
                }
                .padding(.top,4)
                if shown.isEmpty {
                    VStack(spacing:10) {
                        ACKnockoutStamp(text:"00 ITEMS",accent:false,size:10)
                        Text(model.localized("没有找到匹配的文件"))
                            .font(ACFont.tech(11.5,weight:.medium))
                            .foregroundStyle(Color.ink.opacity(0.52))
                    }
                    .frame(maxWidth:.infinity)
                    .padding(.vertical,44)
                    .overlay(
                        Rectangle()
                            .strokeBorder(Color.ink.opacity(0.24),style:StrokeStyle(lineWidth:1,dash:[4,4]))
                    )
                    .padding(.top,16)
                }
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
        let unused = counted && !protected && pages.isEmpty
        VStack(alignment:.leading,spacing:0) {
            Button { model.open(file) } label: {
                Color.wash
                    .frame(maxWidth:.infinity)
                    .aspectRatio(1,contentMode:.fit)
                    .overlay {
                        if let thumbnail {
                            Image(nsImage:thumbnail).resizable().scaledToFill()
                        } else {
                            Image(systemName:MediaKinds.videos.contains(file.ext) ? "film" : "photo")
                                .font(.system(size:22,weight:.light))
                                .foregroundStyle(Color.ink.opacity(0.28))
                        }
                    }
                    .overlay {
                        if MediaKinds.videos.contains(file.ext) {
                            Image(systemName:"play.fill")
                                .font(.system(size:12,weight:.bold))
                                .foregroundStyle(Color.canvas)
                                .frame(width:28,height:28)
                                .background(Color.ink)
                                .overlay(Rectangle().strokeBorder(Color.acPink,lineWidth:1.5))
                        }
                    }
                    .overlay(alignment:.topTrailing) {
                        if unused {
                            ACKnockoutStamp(text:"UNUSED",accent:true,size:8.5)
                                .padding(6)
                                .help(model.localized("未被引用"))
                        }
                    }
                    .clipped()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(hovering ? Color.ink : Color.ink.opacity(0.20))
                .frame(height:1)

            VStack(alignment:.leading,spacing:4) {
                if renaming {
                    TextField("",text:$draftName)
                        .textFieldStyle(.plain)
                        .font(ACFont.tech(10.5,weight:.medium))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal,5)
                        .padding(.vertical,2)
                        .background(Color.wash)
                        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
                        .focused($nameFocused)
                        .onSubmit { commitRename() }
                        .onExitCommand { renaming = false }
                        .onChange(of:nameFocused) { _, focused in if !focused { commitRename() } }
                } else {
                    Text(file.name)
                        .font(ACFont.tech(10.5,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count:2) { beginRename() }
                        .onTapGesture(count:1) { model.open(file) }
                }
                HStack(spacing:4) {
                    Text(file.ext.uppercased())
                        .font(ACFont.tech(9,weight:.bold))
                        .foregroundStyle(Color.ink.opacity(0.62))
                    Text("·")
                        .font(ACFont.tech(9))
                        .foregroundStyle(Color.ink.opacity(0.32))
                    Text(ByteCountFormatter.string(fromByteCount:Int64(file.size),countStyle:.file))
                        .font(ACFont.tech(9))
                        .foregroundStyle(Color.ink.opacity(0.48))
                        .lineLimit(1)
                    Spacer(minLength:4)
                    if counted {
                        if !pages.isEmpty {
                            Text(String(format:"%02d REF",pages.count))
                                .font(ACFont.tech(9,weight:.bold))
                                .foregroundStyle(Color.ink.opacity(0.74))
                                .fixedSize()
                        } else if protected {
                            Text("SYS")
                                .font(ACFont.tech(9,weight:.bold))
                                .foregroundStyle(Color.ink.opacity(0.42))
                                .fixedSize()
                        } else {
                            Text("00 REF")
                                .font(ACFont.tech(9,weight:.bold))
                                .foregroundStyle(Color.acPink)
                                .fixedSize()
                        }
                    }
                }
            }
            .padding(.horizontal,8)
            .padding(.vertical,7)
        }
        .background(Color.canvas)
        .overlay(
            Rectangle()
                .strokeBorder(hovering ? Color.ink : Color.ink.opacity(0.24),lineWidth:hovering ? 1.5 : 1)
        )
        .background {
            if hovering {
                Rectangle()
                    .fill(Color.acPink)
                    .offset(x:3,y:3)
            }
        }
        .offset(x:hovering ? -1.5 : 0,y:hovering ? -1.5 : 0)
        .animation(ACMotion.gentle,value:hovering)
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

private struct DrumRollModifier: ViewModifier {
    let degrees: Double
    let scale: CGFloat
    let offsetX: CGFloat
    let opacity: Double
    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(degrees),anchor:.leading)
            .scaleEffect(scale,anchor:.leading)
            .offset(x:offsetX)
            .opacity(opacity)
    }
}

struct ModuleDrawerOverlay: View {
    @EnvironmentObject var model: AppModel
    @State private var open = false
    @State private var hoverEdge = false
    @State private var hoverPanel = false
    @State private var hoveredID: String?
    @State private var pageIndex = 0
    @State private var closeTask: DispatchWorkItem?
    @State private var editingModule: ModuleEditorTarget?

    private func stableSeed(_ text: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for byte in text.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    var body: some View {
        let modules = model.presentModules.filter { !$0.hidden }
        if !modules.isEmpty {
            GeometryReader { geo in
                let maxVisible = max(7,Int((geo.size.height - 170) / 50))
                let pageCount = max(1,Int(ceil(Double(modules.count) / Double(maxVisible))))
                let safePage = min(pageIndex,pageCount - 1)
                let startIdx = safePage * maxVisible
                let endIdx = min(modules.count,startIdx + maxVisible)
                let shown = Array(modules[startIdx..<endIdx])
                let stepY: CGFloat = min(54,max(44,(geo.size.height - 190) / CGFloat(max(1,shown.count))))
                let halfH = CGFloat(max(0,shown.count - 1)) * stepY / 2
                let radius: CGFloat = max(254,halfH / 0.80)
                let inset: CGFloat = 44
                let totalHeight = min(geo.size.height - 28,radius * 2 + 40)
                let pointerTargetIndex: Int? = {
                    if let hid = hoveredID, let idx = shown.firstIndex(where: { $0.id == hid }) { return idx }
                    if let aid = model.activeModuleID, let idx = shown.firstIndex(where: { $0.id == aid }) { return idx }
                    return nil
                }()
                let pointerAngle: Double? = pointerTargetIndex.map { idx in
                    let py = -halfH + CGFloat(idx) * stepY
                    let px = sqrt(max(1,radius * radius - py * py))
                    return atan2(Double(py),Double(px))
                }
                ZStack(alignment:.leading) {
                    Color.clear
                        .frame(width:ACLayout.edgeTriggerWidth,height:min(max(120,geo.size.height - 80),720))
                        .contentShape(Rectangle())
                        .overlay(alignment:.leading) {
                            HStack(spacing:1.5) {
                                Rectangle()
                                    .fill(Color.acPink.opacity(open ? 0 : 0.85))
                                    .frame(width:3,height:48)
                                Rectangle()
                                    .fill(Color.ink.opacity(open ? 0 : 0.32))
                                    .frame(width:1,height:32)
                            }
                            .padding(.leading,2)
                            .animation(ACMotion.gentle,value:open)
                        }
                        .onHover { inside in
                            hoverEdge = inside
                            syncHover()
                        }
                    if open {
                        LinearGradient(
                            stops:[
                                .init(color:Color.canvas.opacity(0.96),location:0),
                                .init(color:Color.canvas.opacity(0.84),location:0.54),
                                .init(color:Color.canvas.opacity(0.32),location:0.82),
                                .init(color:Color.canvas.opacity(0),location:1)
                            ],
                            startPoint:.leading,
                            endPoint:.trailing
                        )
                        .frame(width:radius - inset + 330)
                        .frame(maxHeight:.infinity)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        ZStack(alignment:.leading) {
                            PaperSurface()
                                .frame(width:radius * 2,height:radius * 2)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(Color.ink,lineWidth:2))
                                .overlay(Circle().inset(by:7).strokeBorder(Color.ink.opacity(0.28),lineWidth:0.8))
                                .shadow(color:.black.opacity(0.20),radius:26,x:8,y:0)
                                .offset(x:-(radius + inset))
                            PressDialScaleCanvas(radius:radius,inset:inset,pointerAngle:pointerAngle)
                                .frame(width:radius - inset + 20,height:totalHeight)
                                .allowsHitTesting(false)
                            Circle()
                                .strokeBorder(Color.ink.opacity(0.26),style:StrokeStyle(lineWidth:1,dash:[3,4]))
                                .frame(width:radius * 1.54,height:radius * 1.54)
                                .offset(x:-(radius * 0.77 + inset))
                                .allowsHitTesting(false)
                            Circle()
                                .strokeBorder(Color.ink.opacity(0.14),lineWidth:0.8)
                                .frame(width:radius * 1.06,height:radius * 1.06)
                                .offset(x:-(radius * 0.53 + inset))
                                .allowsHitTesting(false)
                            VStack(alignment:.leading,spacing:0) {
                                VStack(alignment:.leading,spacing:2) {
                                    HStack(spacing:6) {
                                        Text("INDEX")
                                            .font(ACFont.tech(12,weight:.bold))
                                            .tracking(1.6)
                                            .foregroundStyle(Color.canvas)
                                        ACKnockoutStamp(text:String(format:"%02d",modules.count),accent:true,size:10)
                                    }
                                    Text(model.localized("模块目录"))
                                        .font(.editorial(12,weight:.medium))
                                        .foregroundStyle(Color.canvas.opacity(0.76))
                                }
                                .padding(.horizontal,11)
                                .padding(.vertical,9)
                                .background {
                                    ZStack {
                                        Color.ink
                                        ACWornInkOverlay(seed:0x37B4E219,opacity:0.13)
                                    }
                                }
                                Rectangle()
                                    .fill(Color.acPink)
                                    .frame(width:108,height:2.5)
                                if pageCount > 1 {
                                    HStack(spacing:6) {
                                        Button { withAnimation(ACMotion.silk) { pageIndex = (safePage - 1 + pageCount) % pageCount } } label: {
                                            Image(systemName:"chevron.up").font(.system(size:9.5,weight:.bold)).frame(width:20,height:20).background(Color.canvas).overlay(Rectangle().strokeBorder(Color.ink.opacity(0.45),lineWidth:1)).contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                        Text(String(format:"%02d/%02d",safePage + 1,pageCount))
                                            .font(ACFont.tech(10,weight:.semibold))
                                            .foregroundStyle(Color.ink.opacity(0.65))
                                        Button { withAnimation(ACMotion.silk) { pageIndex = (safePage + 1) % pageCount } } label: {
                                            Image(systemName:"chevron.down").font(.system(size:9.5,weight:.bold)).frame(width:20,height:20).background(Color.canvas).overlay(Rectangle().strokeBorder(Color.ink.opacity(0.45),lineWidth:1)).contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                    }
                                    .foregroundStyle(Color.ink)
                                    .padding(.top,8)
                                }
                                HStack(spacing:5) {
                                    ACCropMark(size:7,opacity:0.55)
                                    Text("DIAL // L")
                                        .font(ACFont.tech(9,weight:.semibold))
                                        .tracking(1.0)
                                        .foregroundStyle(Color.ink.opacity(0.46))
                                }
                                .padding(.top,8)
                            }
                            .padding(.leading,16)
                            ForEach(Array(shown.enumerated()),id:\.element.id) { index, mod in
                                let globalIndex = startIdx + index + 1
                                let y = -halfH + CGFloat(index) * stepY
                                let isHover = hoveredID == mod.id
                                let isActive = model.activeModuleID == mod.id
                                let arcX = sqrt(max(0,radius * radius - y * y))
                                let x = arcX - inset - 16 + (isHover || isActive ? 5 : 0)
                                PressDialNode(
                                    module:mod,
                                    index:globalIndex,
                                    seed:stableSeed(mod.id),
                                    rowHeight:stepY,
                                    active:isActive,
                                    hovered:isHover
                                ) {
                                    model.splitFocused = false
                                    model.showModuleHome(mod.id)
                                    closeImmediately()
                                }
                                .overlay {
                                    RightClickCatcher {
                                        closeImmediately()
                                        editingModule = .edit(mod)
                                    }
                                }
                                .onHover { inside in
                                    withAnimation(ACMotion.gentle) {
                                        hoveredID = inside ? mod.id : (hoveredID == mod.id ? nil : hoveredID)
                                    }
                                }
                                .offset(x:x,y:y)
                                .zIndex(isActive ? 4 : (isHover ? 3 : 1))
                            }
                        }
                        .frame(width:radius - inset + 265,height:totalHeight,alignment:.leading)
                        .contentShape(Rectangle())
                        .onHover { inside in
                            hoverPanel = inside
                            syncHover()
                        }
                        .transition(.asymmetric(
                            insertion:.modifier(
                                active:DrumRollModifier(degrees:-10,scale:0.88,offsetX:-30,opacity:0),
                                identity:DrumRollModifier(degrees:0,scale:1,offsetX:0,opacity:1)
                            ),
                            removal:.modifier(
                                active:DrumRollModifier(degrees:-6,scale:0.92,offsetX:-20,opacity:0),
                                identity:DrumRollModifier(degrees:0,scale:1,offsetX:0,opacity:1)
                            )
                        ))
                    }
                }
                .frame(maxHeight:.infinity,alignment:.leading)
                .animation(ACPaperMotion.flapUnfold,value:open)
                .onChange(of:model.activeOverlay != nil || model.editingStickers) { _, blocked in
                    if blocked && open {
                        closeImmediately()
                    }
                }
                .onDisappear {
                    cancelClose()
                    open = false
                    hoverEdge = false
                    hoverPanel = false
                    hoveredID = nil
                }
                .sheet(item:$editingModule) { target in ModuleEditor(target:target).environmentObject(model) }
            }
        }
    }

    private func syncHover() {
        if hoverEdge || hoverPanel {
            guard model.activeOverlay == nil && !model.editingStickers else { return }
            cancelClose()
            if !open {
                withAnimation(ACPaperMotion.flapUnfold) { open = true }
            }
        } else {
            scheduleClose()
        }
    }

    private func cancelClose() {
        closeTask?.cancel()
        closeTask = nil
    }

    private func scheduleClose() {
        cancelClose()
        let task = DispatchWorkItem {
            guard !hoverEdge && !hoverPanel else { return }
            withAnimation(ACPaperMotion.flapUnfold) {
                open = false
                hoveredID = nil
            }
        }
        closeTask = task
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.24,execute:task)
    }

    private func closeImmediately() {
        cancelClose()
        hoverEdge = false
        hoverPanel = false
        withAnimation(ACPaperMotion.flapUnfold) {
            open = false
            hoveredID = nil
        }
    }
}

private struct PressDialNeedle: View, Animatable {
    let radius: CGFloat
    let inset: CGFloat
    var angle: Double

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let cx = -inset
            let cy = size.height / 2
            let innerR = max(radius * 0.66,inset + 132)
            let tipR = radius - 20
            let cosA = cos(angle)
            let sinA = sin(angle)
            let p0 = CGPoint(x:cx + cosA * innerR,y:cy + sinA * innerR)
            let p1 = CGPoint(x:cx + cosA * tipR,y:cy + sinA * tipR)
            let px = -sinA
            let py = cosA
            let baseHalf: CGFloat = 3.0
            let tipHalf: CGFloat = 0.75
            var needle = Path()
            needle.move(to:CGPoint(x:p0.x + px * baseHalf,y:p0.y + py * baseHalf))
            needle.addLine(to:CGPoint(x:p1.x + px * tipHalf,y:p1.y + py * tipHalf))
            needle.addLine(to:CGPoint(x:p1.x - px * tipHalf,y:p1.y - py * tipHalf))
            needle.addLine(to:CGPoint(x:p0.x - px * baseHalf,y:p0.y - py * baseHalf))
            needle.closeSubpath()
            ctx.fill(needle,with:.color(Color.acPink))
            ctx.stroke(needle,with:.color(Color.ink),style:StrokeStyle(lineWidth:1.3,lineJoin:.miter))
            let bossRect = CGRect(x:p0.x - 5,y:p0.y - 5,width:10,height:10)
            ctx.fill(Path(ellipseIn:bossRect),with:.color(Color.acPink))
            ctx.stroke(Path(ellipseIn:bossRect),with:.color(Color.ink),lineWidth:1.6)
            let rivetRect = CGRect(x:p0.x - 1.5,y:p0.y - 1.5,width:3,height:3)
            ctx.fill(Path(ellipseIn:rivetRect),with:.color(Color.canvas))
        }
    }
}

private struct PressDialScaleCanvas: View {
    let radius: CGFloat
    let inset: CGFloat
    let pointerAngle: Double?
    @State private var lastAngle: Double = 0

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let cx = -inset
                let cy = size.height / 2
                let outerR = radius - 9
                for deg in stride(from:-66,through:66,by:3) {
                    let rad = Double(deg) * .pi / 180.0
                    let major = deg % 15 == 0
                    let tickLen: CGFloat = major ? 10 : 4.5
                    let r1 = outerR
                    let r0 = outerR - tickLen
                    var tick = Path()
                    tick.move(to:CGPoint(x:cx + cos(rad) * r0,y:cy + sin(rad) * r0))
                    tick.addLine(to:CGPoint(x:cx + cos(rad) * r1,y:cy + sin(rad) * r1))
                    ctx.stroke(tick,with:.color(Color.ink.opacity(major ? 0.52 : 0.24)),lineWidth:major ? 1.15 : 0.75)
                }
            }
            PressDialNeedle(radius:radius,inset:inset,angle:pointerAngle ?? lastAngle)
                .opacity(pointerAngle == nil ? 0 : 1)
                .animation(ACPaperMotion.flapUnfold,value:pointerAngle ?? lastAngle)
                .animation(ACMotion.gentle,value:pointerAngle == nil)
        }
        .onAppear {
            if let pointerAngle { lastAngle = pointerAngle }
        }
        .onChange(of:pointerAngle) { _, next in
            if let next { lastAngle = next }
        }
    }
}

private struct PressDialNode: View {
    let module: PageModule
    let index: Int
    let seed: UInt32
    let rowHeight: CGFloat
    let active: Bool
    let hovered: Bool
    let action: () -> Void

    var body: some View {
        let pureInk = Color(red:0.067,green:0.063,blue:0.063)
        let knocked = hovered && !active
        Button(action:action) {
            HStack(spacing:10) {
                ZStack {
                    if active {
                        Circle()
                            .fill(Color.acPink)
                        Circle()
                            .strokeBorder(Color.ink,lineWidth:1.6)
                    } else if knocked {
                        Circle()
                            .fill(Color.ink)
                        Circle()
                            .strokeBorder(Color.acPink,lineWidth:1.4)
                    } else {
                        Circle()
                            .fill(Color.canvas)
                        Circle()
                            .strokeBorder(Color.ink.opacity(0.75),lineWidth:1.4)
                    }
                    Text(String(format:"%02d",index))
                        .font(ACFont.tech(10.5,weight:.bold))
                        .foregroundStyle(active ? pureInk : (knocked ? Color.acPink : Color.ink))
                }
                .frame(width:32,height:32)
                .shadow(color:.black.opacity(active || knocked ? 0.20 : 0.08),radius:active || knocked ? 5 : 2,y:1.5)

                if active {
                    HStack(spacing:7) {
                        Text("■")
                            .font(ACFont.tech(7.5))
                            .foregroundStyle(pureInk)
                        Text(module.name)
                            .font(.editorial(14.5,weight:.bold))
                            .foregroundStyle(pureInk)
                            .lineLimit(1)
                    }
                    .padding(.leading,11)
                    .padding(.trailing,18)
                    .padding(.vertical,6.5)
                    .background {
                        ACTornPaperBackground(fill:Color.acPink,seed:seed,tearRight:true,tearLeft:true,showDeckleFiber:true)
                    }
                    .rotationEffect(.degrees(-1.1))
                } else if knocked {
                    HStack(spacing:7) {
                        Text(module.name)
                            .font(.editorial(14.5,weight:.semibold))
                            .foregroundStyle(Color.canvas)
                            .lineLimit(1)
                        Text("↗")
                            .font(ACFont.tech(10,weight:.bold))
                            .foregroundStyle(Color.acPink)
                    }
                    .padding(.leading,10)
                    .padding(.trailing,16)
                    .padding(.vertical,5.5)
                    .background {
                        ACTornPaperBackground(fill:Color.ink,seed:seed ^ 0x22A1B307,tearRight:true,tearLeft:false,showDeckleFiber:false)
                    }
                } else {
                    Text(module.name)
                        .font(.editorial(14,weight:.medium))
                        .foregroundStyle(Color.ink.opacity(0.86))
                        .lineLimit(1)
                        .padding(.horizontal,9)
                        .padding(.vertical,4)
                        .background(Color.canvas.opacity(0.88))
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.24),lineWidth:0.9))
                }
            }
            .scaleEffect(hovered && !active ? 1.03 : 1,anchor:.leading)
            .frame(minHeight:rowHeight,alignment:.leading)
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
