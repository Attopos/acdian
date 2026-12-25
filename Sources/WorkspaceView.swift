import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    @State private var query = ""
    @State private var showFindBar = false
    @State private var selectedDomain: String?
    @State private var selectedSub: String?
    @StateObject private var scroll = BookScrollState()
    @State private var sectionTops: [String:CGFloat] = [:]
    @FocusState private var findFocused: Bool

    private var document: WorkspaceDocument? {
        model.memo("ws:" + file.relativePath) {
            WorkspaceDocument.read(file.url)?.mergingUnlisted(from:model.index?.files ?? [])
        }
    }

    private typealias EntryItem = WorkspaceEntryItem

    var body: some View {
        if let doc = document {
            let needle = showFindBar ? AppModel.searchFold(query.trimmingCharacters(in:.whitespaces)) : ""
            let accent = ModuleStyle.accentColor(model.moduleColor(for:file))
            let allItems = doc.unifiedItems(for:file,model:model,needle:needle)
            let groups = buildDomainGroups(allItems)
            let hasRoot = allItems.contains { $0.domain.isEmpty }
            let hasRail = groups.count > 1 || (groups.count == 1 && hasRoot)
            let activeDomain = selectedDomain.flatMap { top in groups.contains { $0.name == top } ? top : nil }
            let items = activeDomain == nil ? allItems : allItems.filter { $0.domain == activeDomain }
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
                                Text("WORKSPACE // \(doc.title.uppercased())")
                                    .font(ACFont.tech(10.5,weight:.semibold))
                                    .tracking(1.3)
                                    .foregroundStyle(Color.ink.opacity(0.54))
                                Spacer()
                            }
                            HStack(alignment:.bottom,spacing:16) {
                                Text(activeDomain ?? doc.title)
                                    .font(.editorial(44,weight:.bold))
                                    .tracking(-1.2)
                                    .foregroundStyle(Color.ink)
                                Spacer(minLength:12)
                                if activeDomain == nil, let mod = model.activeModule, let resume = model.lastReadPage(in:mod) {
                                    ContinueReadingRow(title:AppModel.editableName(resume)) { model.open(resume) }
                                }
                            }
                            ACDoubleRule()
                        }
                        if items.isEmpty {
                            emptyState
                        } else {
                            let sections = buildSections(items,activeDomain:activeDomain)
                            let filterKey = activeDomain ?? ""
                            VStack(alignment:.leading,spacing:28) {
                                ForEach(sections) { section in
                                    VStack(alignment:.leading,spacing:10) {
                                        if let heading = section.heading {
                                            EditorialSectionHeader(title:heading,count:section.items.count,accent:accent) {
                                                withAnimation(ACMotion.silk) { selectedDomain = heading }
                                            }
                                            .background(GeometryReader { g in
                                                Color.clear.preference(key:SectionTopKey.self,value:[heading:g.frame(in:.named("homeContent")).minY])
                                            })
                                        }
                                        let compact = isCompactGrid(section.items.map(\.title))
                                        if compact {
                                            LazyVGrid(columns:[GridItem(.flexible(),spacing:32,alignment:.leading),GridItem(.flexible(),spacing:32,alignment:.leading)],alignment:.leading,spacing:2) {
                                                ForEach(section.items) { item in
                                                    workspaceItemRow(item,accent:accent)
                                                }
                                            }
                                        } else {
                                            LazyVStack(alignment:.leading,spacing:2) {
                                                ForEach(section.items) { item in
                                                    workspaceItemRow(item,accent:accent)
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
                        let folder = file.relativePath.components(separatedBy:"/").first ?? model.activeModule?.folder ?? ""
                        if !folder.isEmpty {
                            HomepageStickerCanvas(moduleFolder:folder,contentLeft:textLeft,contentWidth:colWidth,leftReserve:showRail ? railWidth + 44 : 0,viewportHeight:viewport.size.height)
                        }
                    }
                }
                .background(Color.clear)
                .overlay(alignment:.topLeading) {
                    if showRail {
                        StickySubtagRailOverlay(
                            scroll:scroll,
                            groups:groups,
                            totalCount:allItems.count,
                            allLabel:model.localized("全部"),
                            selectedTop:$selectedDomain,
                            selectedSub:$selectedSub,
                            activeTop:activeDomain,
                            sectionTops:sectionTops,
                            railWidth:railWidth,
                            viewportHeight:viewport.size.height,
                            leading:max(24,textLeft - railWidth - 44)
                        )
                    }
                }
            .contextMenu {
                if model.activeModule != nil {
                    Button { model.openStickerLibrary() } label: { Label(model.localized("贴纸库…"),systemImage:"sparkles.rectangle.stack") }
                    Button { model.editingStickers.toggle() } label: {
                        Label(model.localized(model.editingStickers ? "完成贴纸编辑" : "编辑贴纸"),systemImage:model.editingStickers ? "checkmark.circle" : "slider.horizontal.below.square.and.square.filled")
                    }
                }
            }
            .overlay(alignment:.topTrailing) {
                if showFindBar {
                    findBar(matchCount:items.count,hasQuery:!needle.isEmpty)
                        .padding(.top,14)
                        .padding(.trailing,20)
                        .transition(.move(edge:.top).combined(with:.opacity))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { note in
                let isSplitFind = (note.userInfo?["split"] as? Bool) == true
                let thisIsSplit = model.splitEntry?.relativePath == file.relativePath && model.selected != nil
                guard isSplitFind == thisIsSplit else { return }
                withAnimation(ACMotion.silk) { showFindBar = true }
                DispatchQueue.main.async { findFocused = true }
            }
            .onChange(of:file.id) { _, _ in
                showFindBar = false
                query = ""
                selectedDomain = nil
                selectedSub = nil
            }
            }
        } else {
            VStack(spacing:14) {
                ACCollageCutout(kind:.loupe,height:84,animateEntry:true)
                ACKnockoutStamp(text:"ERR // WORKSPACE",accent:true,size:10)
                Text(model.localized("无法读取这个组件。"))
                    .font(.editorial(14.5,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.72))
            }
            .padding(28)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(PaperSurface())
        }
    }

    private struct ItemSection: Identifiable {
        let id: String
        let heading: String?
        let items: [EntryItem]
    }

    private func workspaceItemRow(_ item: EntryItem, accent: Color) -> some View {
        EditorialIndexRow(title:item.title,accent:accent,enabled:!(item.page ?? "").isEmpty) {
            if let page = item.page, !page.isEmpty { openPath(page) }
        }
        .contextMenu {
            if let raw = item.page, let entry = resolveEntry(raw) {
                Button { model.openInSplit(entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                Button { model.services.reveal(entry.url) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
                if !model.isReadOnly(entry.relativePath) {
                    MoveToMenu(entry:entry)
                    Divider()
                    Button(role:.destructive) { model.delete(entry) } label: { Label(model.localized("删除"),systemImage:"trash") }
                }
            }
        }
    }

    private func buildSections(_ items: [EntryItem], activeDomain: String?) -> [ItemSection] {
        if activeDomain != nil {
            return [ItemSection(id:"flat",heading:nil,items:items)]
        }
        var order: [String] = []
        var buckets: [String:[EntryItem]] = [:]
        var rootItems: [EntryItem] = []
        for item in items {
            if !item.domain.isEmpty {
                if buckets[item.domain] == nil { order.append(item.domain) }
                buckets[item.domain,default:[]].append(item)
            } else {
                rootItems.append(item)
            }
        }
        if order.isEmpty || (order.count == 1 && rootItems.isEmpty) {
            return [ItemSection(id:"flat",heading:nil,items:items)]
        }
        var result: [ItemSection] = []
        if !rootItems.isEmpty {
            result.append(ItemSection(id:"root",heading:nil,items:rootItems))
        }
        for key in order {
            if let list = buckets[key] {
                result.append(ItemSection(id:"s:" + key,heading:key,items:list))
            }
        }
        return result
    }

    private func isCompactGrid(_ titles: [String]) -> Bool {
        guard titles.count >= 4 else { return false }
        let shortCount = titles.filter { $0.count <= 14 }.count
        return Double(shortCount) / Double(titles.count) >= 0.7
    }

    private func findBar(matchCount: Int, hasQuery: Bool) -> some View {
        HStack(spacing:8) {
            ACCropMark(size:8,opacity:0.55)
            Image(systemName:"magnifyingglass")
                .font(.system(size:11.5,weight:.bold))
                .foregroundStyle(Color.ink.opacity(0.62))
            TextField(model.localized("在页面中查找"),text:$query)
                .textFieldStyle(.plain)
                .font(ACFont.tech(12))
                .foregroundStyle(Color.ink)
                .focused($findFocused)
                .frame(width:190)
                .onExitCommand { closeFindBar() }
            if hasQuery {
                Text("\(matchCount)")
                    .font(ACFont.tech(10.5,weight:.bold))
                    .monospacedDigit()
                    .foregroundStyle(matchCount == 0 ? ACPalette.pureCarbon : Color.ink.opacity(0.76))
                    .padding(.horizontal,6)
                    .frame(height:18)
                    .background(matchCount == 0 ? Color.acPink : Color.wash)
                    .overlay(Rectangle().strokeBorder(matchCount == 0 ? Color.acPink : Color.ink.opacity(0.24),lineWidth:1))
            }
            Button { closeFindBar() } label: {
                Image(systemName:"xmark")
                    .font(.system(size:10,weight:.bold))
                    .foregroundStyle(Color.ink)
                    .frame(width:22,height:22)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth:1.2))
            .keyboardShortcut(.escape,modifiers:[])
        }
        .padding(.horizontal,12)
        .frame(height:36)
        .background(PaperSurface().clipped())
        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
        .overlay(alignment:.top) { Rectangle().fill(Color.acPink).frame(height:2) }
        .background {
            Rectangle()
                .fill(Color.ink)
                .offset(x:3,y:3)
        }
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            query = ""
        }
        findFocused = false
    }

    private var emptyState: some View {
        VStack(spacing:12) {
            ACSpotIllustration(kind:.archiveCrane,height:96)
            Text(model.localized("没有匹配的项目"))
                .font(ACFont.tech(11.5,weight:.medium))
                .tracking(0.6)
                .foregroundStyle(Color.ink.opacity(0.56))
        }
        .frame(maxWidth:.infinity)
        .padding(.vertical,48)
    }

    private func buildDomainGroups(_ items: [EntryItem]) -> [SubtagGroup] {
        var order: [String] = []
        var counts: [String:Int] = [:]
        for item in items where !item.domain.isEmpty {
            if counts[item.domain] == nil { order.append(item.domain) }
            counts[item.domain,default:0] += 1
        }
        return order.map { SubtagGroup(name:$0,count:counts[$0] ?? 0,children:[]) }
    }

    private func resolveEntry(_ raw: String) -> VaultEntry? {
        WorkspaceDocument.resolveEntry(raw,in:model.index?.files)
    }

    private func openPath(_ raw: String) {
        if let match = resolveEntry(raw) { model.open(match) }
    }
}
