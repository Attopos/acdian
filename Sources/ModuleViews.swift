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
            if active {
                ZStack {
                    Rectangle().fill(Color.ink)
                    ACWornInkOverlay(seed:0x4E72C109,opacity:0.13)
                }
                .overlay(alignment:.bottom) {
                    Rectangle().fill(Color.acPink).frame(height:2.5)
                }
            } else {
                Rectangle()
                    .fill(hovering ? Color.wash : Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(hovering ? 0.78 : 0.30),lineWidth:hovering ? 1.4 : 1))
            }
            Image(systemName:ModuleStyle.symbol(icon))
                .font(.system(size:size * 0.42,weight:active ? .semibold : .regular))
                .foregroundStyle(active ? Color.acPink : (hovering ? Color.ink : Color.ink.opacity(0.76)))
        }
        .frame(width:size,height:size)
        .background {
            if active || hovering {
                Rectangle()
                    .fill(Color.acPink)
                    .offset(x:2.5,y:2.5)
            }
        }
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
                    HStack(alignment:.bottom,spacing:14) {
                        ACPosterTitle(text:"ACdian",size:48)
                        Spacer()
                        ACSpriteLoopView(kind:.leap,height:82,fps:5.5)
                    }
                    ACDoubleRule()
                }
                LazyVGrid(columns:columns,alignment:.leading,spacing:14) {
                    ForEach(shown) { module in
                        ModuleTile(module:module) { editing = .edit(module) }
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
                        ACHandIcon(kind:.plus,size:20,lineWidth:1.75,strokeColor:addHovering ? Color.acPink : Color.ink.opacity(0.48))
                            .frame(height:84)
                            .frame(maxWidth:.infinity)
                            .overlay(
                                Rectangle()
                                    .strokeBorder(addHovering ? Color.acPink.opacity(0.75) : Color.ink.opacity(0.26),style:StrokeStyle(lineWidth:1.2,dash:[4,4]))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { addHovering = $0 }
                    .animation(ACMotion.gentle,value:addHovering)
                    .help(model.localized("新建模块"))
                    .accessibilityLabel(model.localized("新建模块"))
                    .accessibilityIdentifier("newModule")
                }
                if !hidden.isEmpty {
                    Button { withAnimation(.easeInOut(duration:0.15)) { showHidden.toggle() } } label: {
                        HStack(spacing:5) {
                            Image(systemName:showHidden ? "eye.slash" : "eye")
                                .font(.system(size:11.5,weight:.medium))
                            Text("\(hidden.count)")
                                .font(ACFont.tech(11,weight:.medium))
                                .monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.ink.opacity(0.55))
                    .help(showHidden ? model.localized("收起已隐藏的模块") : model.localized("显示已隐藏的模块 (%@)",model.language.number(hidden.count)))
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
    let edit: () -> Void
    @State private var hovering = false

    private var seed: UInt32 {
        var h: UInt32 = 2166136261
        for byte in module.id.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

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
                    Image(systemName:ModuleStyle.symbol(module.icon))
                        .font(.system(size:19,weight:.medium))
                        .foregroundStyle(hovering ? Color.acPink : (isActive ? Color.acPink : Color.ink.opacity(0.84)))
                }
                .frame(width:isActive ? 53 : 58)
                .frame(maxHeight:.infinity)
                Rectangle()
                    .fill(hovering ? Color.canvas.opacity(0.22) : Color.ink.opacity(0.18))
                    .frame(width:1)
                    .padding(.vertical,12)
                HStack(alignment:.center,spacing:6) {
                    Text(module.name)
                        .font(.editorial(18,weight:.bold))
                        .foregroundStyle(hovering ? Color.canvas : Color.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength:4)
                    if hovering {
                        ACCollageCutout(kind:.arrowScrap,height:26,shadow:false)
                            .rotationEffect(.degrees(-4))
                            .transition(.scale(scale:0.8).combined(with:.opacity))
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
                        ACWornInkOverlay(seed:seed,opacity:0.12)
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
    @State private var hoveredIcon: String?
    @State private var cancelHovered = false
    @State private var deleteHovered = false
    @State private var submitHovered = false
    private var isNew: Bool { if case .new = target { return true }; return false }
    private var canCommit: Bool { !name.trimmingCharacters(in:.whitespaces).isEmpty }

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            ACPrintSheetHeader(
                code:"",
                title:isNew ? model.localized("新建模块") : model.localized("编辑模块"),
                collage:.pressGears,
                onClose:{ dismiss() }
            )

            VStack(alignment:.leading,spacing:16) {
                HStack(spacing:12) {
                    ModuleTileIcon(icon:icon,color:color,size:40,active:true)
                    TextField(model.localized("模块名称"),text:$name)
                        .textFieldStyle(.plain)
                        .font(.editorial(16,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal,12)
                        .padding(.vertical,9)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
                        .onSubmit(commit)
                }

                BookScrollView(accent:.acPink,inset:8,trailing:2) {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:10),spacing:6) {
                        ForEach(ModuleStyle.availableIcons,id:\.self) { symbol in
                            let selected = icon == symbol
                            let hovered = hoveredIcon == symbol && !selected
                            Button { icon = symbol } label: {
                                ZStack {
                                    if selected {
                                        ZStack {
                                            Rectangle().fill(Color.ink)
                                            ACWornInkOverlay(seed:0x6B2C841F,opacity:0.13)
                                        }
                                        .overlay(alignment:.bottom) {
                                            Rectangle().fill(Color.acPink).frame(height:2.5)
                                        }
                                    } else {
                                        Rectangle()
                                            .fill(hovered ? Color.wash : Color.canvas)
                                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(hovered ? 0.72 : 0.22),lineWidth:1))
                                    }
                                    Image(systemName:symbol)
                                        .font(.system(size:14,weight:selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? Color.acPink : (hovered ? Color.ink : Color.ink.opacity(0.72)))
                                }
                                .frame(maxWidth:.infinity)
                                .frame(height:32)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.2))
                            .onHover { hoveredIcon = $0 ? symbol : (hoveredIcon == symbol ? nil : hoveredIcon) }
                        }
                    }
                    .padding(.vertical,8)
                    .padding(.leading,8)
                    .padding(.trailing,14)
                }
                .frame(height:186)
                .background(Color.rail.opacity(0.32))
                .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1.2))
            }
            .padding(20)

            HStack(spacing:10) {
                if case .edit(let module) = target, module.kind == .pages {
                    Button(role:.destructive) {
                        dismiss()
                        DispatchQueue.main.async { model.confirmDeleteModule(module.id) }
                    } label: {
                        Image(systemName:"trash")
                            .font(.system(size:12,weight:.bold))
                            .foregroundStyle(deleteHovered ? ACPalette.onAccent : Color.acPink)
                            .frame(width:32,height:30)
                            .background(deleteHovered ? ACPalette.accentFill : Color.clear)
                            .overlay(Rectangle().strokeBorder(Color.acPink,lineWidth:1.2))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .onHover { deleteHovered = $0 }
                    .help(model.localized("删除模块…"))
                    .accessibilityLabel(model.localized("删除模块…"))
                }
                Spacer()
                Button { dismiss() } label: {
                    Text(model.localized("取消"))
                        .font(ACFont.tech(11,weight:.bold))
                        .tracking(0.5)
                        .foregroundStyle(cancelHovered ? Color.canvas : Color.ink)
                        .padding(.horizontal,13)
                        .padding(.vertical,7)
                        .background(cancelHovered ? Color.ink : Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.3))
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .onHover { cancelHovered = $0 }
                .keyboardShortcut(.cancelAction)

                Button(action:commit) {
                    Text(isNew ? model.localized("创建") : model.localized("保存"))
                        .font(ACFont.tech(11,weight:.bold))
                        .tracking(0.6)
                        .foregroundStyle(ACPalette.onAccent)
                        .padding(.horizontal,16)
                        .padding(.vertical,7.5)
                        .background {
                            ZStack {
                                ACChamferedShape(chamfer:7).fill(ACPalette.accentFill)
                                ACWornInkOverlay(seed:0x43A8F192,opacity:0.11)
                                    .clipShape(ACChamferedShape(chamfer:7))
                            }
                        }
                        .background {
                            ACChamferedShape(chamfer:7)
                                .fill(Color.ink)
                                .offset(x:submitHovered && canCommit ? 3 : 2,y:submitHovered && canCommit ? 3 : 2)
                        }
                        .offset(x:submitHovered && canCommit ? -1 : 0,y:submitHovered && canCommit ? -1 : 0)
                        .animation(ACMotion.gentle,value:submitHovered)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.8))
                .onHover { submitHovered = $0 }
                .keyboardShortcut(.defaultAction)
                .disabled(!canCommit)
                .opacity(canCommit ? 1 : 0.42)
            }
            .padding(.horizontal,20)
            .padding(.vertical,13)
            .overlay(alignment:.top) {
                Rectangle().fill(Color.ink.opacity(0.22)).frame(height:1)
            }
        }
        .frame(width:460)
        .background(PaperSurface())
        .tint(.acPink)
        .onAppear { if case .edit(let module) = target { name = module.name; icon = module.icon; color = module.color } }
    }
    private func commit() {
        guard canCommit else { return }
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
                        HStack(alignment:.bottom,spacing:16) {
                            ACPosterTitle(text:activeSub ?? activeTop ?? module.name,size:44)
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
        let activePath = model.selected?.relativePath ?? model.lastReadPage(in: module)?.relativePath
        return EditorialIndexRow(
            title:AppModel.editableName(page),
            accent:accent,
            byline:author,
            active:page.relativePath == activePath,
            onOpen:{ model.open(page) }
        )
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
            .padding(.horizontal,14)
            .padding(.top,topPad)
            .padding(.bottom,44)
            .suppressSystemScrollers()
        }
        .scrollIndicators(.hidden)
        .frame(width:railWidth + 28)
        .frame(maxHeight:viewportHeight,alignment:.topLeading)
        .padding(.leading,max(8,leading - 14))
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
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false

    private var seed: UInt32 {
        var h: UInt32 = 2166136261
        for byte in label.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    private var labelParts: (primary: String, secondary: String?) {
        guard let range = label.range(of:" · ") else { return (label, nil) }
        let first = String(label[..<range.lowerBound]).trimmingCharacters(in:.whitespaces)
        let second = String(label[range.upperBound...]).trimmingCharacters(in:.whitespaces)
        guard !first.isEmpty, !second.isEmpty else { return (label, nil) }
        return (first, second)
    }

    var body: some View {
        let parts = labelParts
        let dark = colorScheme == .dark
        let activeFG = dark ? ACPalette.pureCarbon : ACPalette.rawCotton
        Button(action:action) {
            HStack(alignment:.center,spacing:7) {
                Group {
                    if active {
                        Rectangle()
                            .fill(accent)
                            .frame(width:5,height:5)
                    } else if hovered {
                        Rectangle()
                            .strokeBorder(Color.ink.opacity(0.75),lineWidth:1.1)
                            .frame(width:4.5,height:4.5)
                    } else {
                        Color.clear
                            .frame(width:5,height:5)
                    }
                }
                .frame(width:5,height:5)
                VStack(alignment:.leading,spacing:1.5) {
                    Text(parts.primary)
                        .font(.editorial(indented ? 12.5 : 13.5,weight:active ? .bold : (hovered ? .medium : .regular)))
                        .foregroundStyle(active ? activeFG : (hovered ? Color.ink : Color.ink.opacity(indented ? 0.68 : 0.78)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let secondary = parts.secondary {
                        Text(secondary)
                            .font(.editorial(indented ? 10.5 : 11.5,weight:.regular))
                            .foregroundStyle(active ? activeFG.opacity(0.72) : Color.ink.opacity(hovered ? 0.72 : 0.48))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength:4)
            }
            .padding(.horizontal,10)
            .padding(.vertical,indented ? 5.5 : 6.5)
            .background {
                if active {
                    ACTornPaperBackground(fill:Color.ink,stripStyle:dark ? .light : .dark,seed:seed,animatedTear:false)
                }
            }
            .overlay(alignment:.bottom) {
                if !active && hovered {
                    Rectangle().fill(Color.ink.opacity(0.78)).frame(height:1.25)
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
    let title: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let ticketWidth: CGFloat = 240
        let ticketHeight: CGFloat = 38
        let splitRatio: CGFloat = 0.78
        let splitX = (ticketWidth * splitRatio).rounded()
        let resolvedRatio = splitX / ticketWidth
        let ticketShape = ACScallopedTicketShape(cornerNotch:4,splitNotch:4.5,splitRatio:resolvedRatio)
        Button(action:action) {
            ZStack(alignment:.leading) {
                ticketShape
                    .fill(Color.ink)
                    .offset(x:hovered ? 3 : 2,y:hovered ? 3 : 2)
                ticketShape
                    .fill(Color.canvas)
                ticketShape
                    .fill(ACPalette.accentFill)
                    .mask {
                        Path(CGRect(x:splitX,y:0,width:ticketWidth - splitX,height:ticketHeight))
                    }
                ACWornInkOverlay(seed:0x62E91C45,opacity:0.13)
                    .clipShape(ticketShape)
                    .mask {
                        Path(CGRect(x:splitX,y:0,width:ticketWidth - splitX,height:ticketHeight))
                    }
                ticketShape
                    .stroke(Color.ink,lineWidth:1.2)

                Text(title)
                    .font(.editorial(13,weight:.bold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading,13)
                    .padding(.trailing,10)
                    .frame(width:splitX,height:ticketHeight,alignment:.leading)

                Text("↗")
                    .font(ACFont.tech(12,weight:.bold))
                    .foregroundStyle(ACPalette.onAccent)
                    .frame(width:ticketWidth - splitX,height:ticketHeight)
                    .offset(x:splitX)

                ACPerforation(axis:.vertical,color:Color.ink,opacity:0.46)
                    .frame(width:2,height:ticketHeight - 10)
                    .offset(x:splitX - 1)
            }
            .frame(width:ticketWidth,height:ticketHeight,alignment:.leading)
            .animation(ACMotion.gentle,value:hovered)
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
                    ACCropMark(size:8,color:hovered ? accent : Color.ink,opacity:hovered ? 0.90 : 0.50)
                    Text(title)
                        .font(.editorial(15,weight:.bold))
                        .foregroundStyle(hovered ? accent : Color.ink)
                    Spacer(minLength:0)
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
    var active: Bool = false
    var enabled: Bool = true
    let onOpen: () -> Void
    @State private var hovered = false

    var body: some View {
        let lit = hovered && enabled
        let iconColor: Color? = active ? Color.acPink : (lit ? Color.ink : nil)
        let ruleColor: Color = active ? Color.acPink : (lit ? Color.ink.opacity(0.78) : Color.faint)
        let ruleHeight: CGFloat = active ? 1.5 : (lit ? 1.25 : 0.75)
        Button(action:onOpen) {
            HStack(spacing:10) {
                ACHandIcon(kind:.pageDoc,size:14.5,lineWidth:active ? 1.7 : 1.5,active:false,hovered:false,strokeColor:iconColor)
                    .frame(width:16,alignment:.center)
                Text(title)
                    .font(.editorial(15,weight:active ? .bold : (lit ? .medium : .regular)))
                    .foregroundStyle(active || lit ? Color.ink : Color.ink.opacity(0.84))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let byline, !byline.isEmpty {
                    Text("· \(byline)")
                        .font(ACFont.tech(10.5))
                        .foregroundStyle(Color.ink.opacity(active ? 0.64 : (lit ? 0.66 : 0.44)))
                        .lineLimit(1)
                        .fixedSize()
                }
                Spacer(minLength:8)
                if active {
                    Rectangle()
                        .fill(Color.acPink)
                        .frame(width:4.5,height:4.5)
                }
            }
            .padding(.vertical,9)
            .padding(.horizontal,4)
            .background(Color.clear)
            .overlay(alignment:.bottom) {
                Rectangle()
                    .fill(ruleColor)
                    .frame(height:ruleHeight)
            }
            .animation(ACMotion.gentle,value:lit)
            .animation(ACMotion.gentle,value:active)
            .frame(maxWidth:.infinity,alignment:.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5))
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
                    HStack(alignment:.lastTextBaseline,spacing:14) {
                        ACPosterTitle(text:module.name,size:40)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount:totalBytes,countStyle:.file).uppercased())
                            .font(ACFont.tech(10.5,weight:.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.ink.opacity(0.56))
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
                            HStack(spacing:5) {
                                Image(systemName:"trash")
                                    .font(.system(size:10.5,weight:.bold))
                                Text("\(unusedFiles.count)")
                                    .font(ACFont.tech(11,weight:.bold))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(ACPalette.onAccent)
                            .padding(.horizontal,12)
                            .padding(.vertical,8)
                            .background {
                                ZStack {
                                    ACChamferedShape(chamfer:8).fill(ACPalette.accentFill)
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
                        .help(model.localized("清除未使用"))
                    }
                }
                LazyVGrid(columns:columns,spacing:18) {
                    ForEach(shown) { file in
                        AttachmentCard(file:file,pages:usage[file.relativePath] ?? [],counted:counted,protected:isProtected(file.relativePath))
                    }
                }
                .padding(.top,4)
                if shown.isEmpty {
                    ACSignalArtwork(kind:.stack,height:108)
                        .frame(maxWidth:.infinity)
                        .padding(.vertical,44)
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
                            Circle()
                                .fill(Color.acPink)
                                .frame(width:6,height:6)
                                .overlay(Circle().strokeBorder(Color.canvas,lineWidth:1))
                                .padding(7)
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
                Text(ByteCountFormatter.string(fromByteCount:Int64(file.size),countStyle:.file))
                    .font(ACFont.tech(9))
                    .foregroundStyle(Color.ink.opacity(0.48))
                    .lineLimit(1)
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

struct ModuleDrawerOverlay: View {
    var topInset: CGFloat = TabStrip.height
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var open = false
    @State private var mounted = false
    @State private var openProgress: CGFloat = 0
    @State private var foldToken = UUID()
    @State private var hoverEdge = false
    @State private var hoverPanel = false
    @State private var hoveredID: String?
    @State private var closeTask: DispatchWorkItem?
    @State private var openWork: DispatchWorkItem?
    @State private var editingModule: ModuleEditorTarget?

    private func stableSeed(_ text: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for byte in text.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    @ViewBuilder
    private func drawerSheet(modules: [PageModule], panelW: CGFloat) -> some View {
        let dark = colorScheme == .dark
        ZStack(alignment:.trailing) {
            ZStack(alignment:.trailing) {
                HStack(spacing:0) {
                    PaperSurface()
                        .frame(width:panelW - 14)
                        .clipped()
                    Color.clear
                        .frame(width:44)
                }
                ACTornVerticalEdgeView(flippedHorizontal:false,invertedY:false,castShadow:false)
                    .frame(width:56)
            }
            .compositingGroup()
            .shadow(color:.black.opacity(dark ? 0.65 : 0.24),radius:14,x:6,y:0)

            BookScrollView(accent:Color.acPink,inset:10,trailing:44) {
                moduleRows(modules:modules)
            }
            .overlay(alignment:.leading) {
                FolioSpineStitch()
                    .frame(width:16)
                    .padding(.vertical,16)
                    .padding(.leading,4)
                    .allowsHitTesting(false)
            }
        }
        .frame(width:panelW + 30)
        .frame(maxHeight:.infinity,alignment:.leading)
    }

    private func moduleRows(modules: [PageModule]) -> some View {
        VStack(alignment:.leading,spacing:6) {
            ForEach(modules) { mod in
                let isHover = hoveredID == mod.id
                let isActive = model.activeModuleID == mod.id
                FolioSlipNode(
                    module:mod,
                    seed:stableSeed(mod.id),
                    rowHeight:40,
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
                    hoveredID = inside ? mod.id : (hoveredID == mod.id ? nil : hoveredID)
                }
                .zIndex(isActive ? 4 : (isHover ? 3 : 1))
            }
        }
        .padding(.leading,28)
        .padding(.trailing,52)
        .padding(.vertical,18)
    }

    var body: some View {
        let modules = model.presentModules.filter { !$0.hidden }
        if !modules.isEmpty {
            let panelW: CGFloat = ACLayout.drawerWidth
            VStack(spacing:0) {
                if topInset > 0 {
                    Color.clear
                        .frame(height:topInset)
                        .allowsHitTesting(false)
                }
                GeometryReader { geo in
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
                        if mounted {
                            LinearGradient(
                                stops:[
                                    .init(color:Color.black.opacity(colorScheme == .dark ? 0.56 : 0.18),location:0),
                                    .init(color:Color.black.opacity(colorScheme == .dark ? 0.24 : 0.06),location:0.65),
                                    .init(color:.clear,location:1)
                                ],
                                startPoint:.leading,
                                endPoint:.trailing
                            )
                            .frame(width:panelW + 130)
                            .frame(maxHeight:.infinity)
                            .opacity(Double(openProgress))
                            .allowsHitTesting(false)

                            ACPaperPullOutDrawer(
                                progress:openProgress,
                                edge:.leading,
                                bodyWidth:panelW,
                                tornOverhang:30,
                                height:geo.size.height
                            ) {
                                drawerSheet(modules:modules,panelW:panelW)
                            }
                            .frame(width:panelW + 30,height:geo.size.height,alignment:.leading)
                            .contentShape(Rectangle())
                            .allowsHitTesting(open)
                            .onHover { inside in
                                hoverPanel = inside
                                syncHover()
                            }
                        }
                    }
                    .frame(maxHeight:.infinity,alignment:.leading)
                }
            }
            .ignoresSafeArea(.container,edges:.top)
            .onChange(of:open) { _, isOpen in
                    let token = UUID()
                    foldToken = token
                    openWork?.cancel()
                    openWork = nil
                    if isOpen {
                        mounted = true
                        let work = DispatchWorkItem {
                            guard foldToken == token, open else { return }
                            withAnimation(ACPaperMotion.sheetPull) {
                                openProgress = 1
                            }
                        }
                        openWork = work
                        DispatchQueue.main.async(execute:work)
                    } else {
                        withAnimation(ACPaperMotion.sheetPull) {
                            openProgress = 0
                        } completion: {
                            if foldToken == token && !open {
                                mounted = false
                            }
                        }
                    }
                }
                .onChange(of:model.activeOverlay != nil || model.editingStickers) { _, blocked in
                    if blocked && open {
                        closeImmediately()
                    }
                }
                .onDisappear {
                    cancelClose()
                    openWork?.cancel()
                    openWork = nil
                    open = false
                    mounted = false
                    openProgress = 0
                    hoverEdge = false
                    hoverPanel = false
                    hoveredID = nil
                }
                .sheet(item:$editingModule) { target in ModuleEditor(target:target).environmentObject(model) }
        }
    }

    private func syncHover() {
        if hoverEdge || hoverPanel {
            guard model.activeOverlay == nil && !model.editingStickers else { return }
            cancelClose()
            if !open { open = true }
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
            openWork?.cancel()
            openWork = nil
            open = false
            hoveredID = nil
        }
        closeTask = task
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.24,execute:task)
    }

    private func closeImmediately() {
        cancelClose()
        openWork?.cancel()
        openWork = nil
        hoverEdge = false
        hoverPanel = false
        open = false
        hoveredID = nil
    }
}

private struct FolioSpineStitch: View {
    var body: some View {
        Canvas { ctx, size in
            let x = size.width * 0.5
            var stitch = Path()
            stitch.move(to:CGPoint(x:x,y:8))
            stitch.addLine(to:CGPoint(x:x,y:size.height - 8))
            ctx.stroke(stitch,with:.color(Color.ink.opacity(0.24)),style:StrokeStyle(lineWidth:1,dash:[4,5]))

            for frac in [0.22, 0.78] as [CGFloat] {
                let y = size.height * frac
                var staple = Path()
                staple.move(to:CGPoint(x:x - 1,y:y - 8))
                staple.addLine(to:CGPoint(x:x - 1,y:y + 8))
                ctx.stroke(staple,with:.color(Color.ink.opacity(0.75)),style:StrokeStyle(lineWidth:2.2,lineCap:.round))
            }
        }
    }
}

private struct FolioSlipNode: View {
    let module: PageModule
    let seed: UInt32
    let rowHeight: CGFloat
    let active: Bool
    let hovered: Bool
    let action: () -> Void

    var body: some View {
        let isHover = hovered && !active
        Button(action:action) {
            HStack(spacing:10) {
                Image(systemName:ModuleStyle.symbol(module.icon))
                    .font(.system(size:12,weight:active ? .bold : (isHover ? .semibold : .medium)))
                    .foregroundStyle(active ? ACPalette.onAccent : (isHover ? Color.ink : Color.ink.opacity(0.50)))
                    .frame(width:18,alignment:.center)
                Text(module.name)
                    .font(.editorial(14.5,weight:active ? .bold : (isHover ? .semibold : .medium)))
                    .foregroundStyle(active ? ACPalette.onAccent : (isHover ? Color.ink : Color.ink.opacity(0.84)))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength:4)
            }
            .padding(.horizontal,12)
            .padding(.vertical,8)
            .frame(maxWidth:.infinity,minHeight:rowHeight,alignment:.leading)
            .background {
                if active {
                    ACTornPaperBackground(fill:ACPalette.accentFill,stripStyle:.pink,seed:seed,animatedTear:false)
                }
            }
            .overlay(alignment:.bottom) {
                if !active {
                    Rectangle()
                        .fill(isHover ? Color.ink.opacity(0.76) : Color.faint)
                        .frame(height:isHover ? 1.25 : 0.75)
                }
            }
            .animation(ACMotion.gentle,value:isHover)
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
