import SwiftUI
import UIKit

struct IOSLauncherView: View {
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    var searching: Binding<Bool>? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showHidden = false
    @State private var pullTriggered = false
    @State private var pullOffset: CGFloat = 0
    @FocusState private var searchFocused: Bool

    private var isSearching: Bool {
        searching?.wrappedValue ?? false
    }

    private var revealProgress: CGFloat {
        guard searching != nil else { return 0 }
        if isSearching { return 1 }
        let raw = min(1,max(0,(pullOffset - 8) / 48))
        return 1 - pow(1 - raw,2)
    }

    var body: some View {
        let isCompact = sizeClass == .compact
        let columns = isCompact
            ? [GridItem(.adaptive(minimum:92,maximum:118),spacing:14,alignment:.top)]
            : [GridItem(.adaptive(minimum:104,maximum:136),spacing:18,alignment:.top)]
        let tileSize: CGFloat = isCompact ? 64 : 72
        let present = model.presentModules
        let hidden = present.filter(\.hidden)
        let hasQuery = isSearching && !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        ZStack {
            PaperSurface()
            ScrollView {
                GeometryReader { geo in
                    Color.clear
                        .onChange(of:geo.frame(in:.named("launcherScroll")).minY) { _, y in
                            guard searching != nil, !isSearching else { pullOffset = 0; return }
                            pullOffset = max(0,y)
                            if y > 52 && !pullTriggered {
                                pullTriggered = true
                                UIImpactFeedbackGenerator(style:.light).impactOccurred()
                                openSearch()
                            } else if y < 10 && pullTriggered {
                                pullTriggered = false
                            }
                        }
                }
                .frame(height:0)
                VStack(alignment:.leading,spacing:0) {
                    if searching != nil {
                        launcherSearchBar
                            .frame(height:44 * revealProgress,alignment:.center)
                            .scaleEffect(0.95 + 0.05 * revealProgress,anchor:.top)
                            .offset(y:(1 - revealProgress) * -6)
                            .opacity(Double(revealProgress))
                            .allowsHitTesting(isSearching)
                            .padding(.bottom,16 * revealProgress)
                    }

                    VStack(alignment:.leading,spacing:isCompact ? 18 : 26) {
                        if hasQuery {
                            launcherSearchResults
                        } else {
                            Text(model.localized("模块"))
                                .font(.editorial(isCompact ? 28 : 30,weight:.bold))
                                .foregroundStyle(Color.ink)

                        LazyVGrid(columns:columns,alignment:.leading,spacing:isCompact ? 20 : 24) {
                            ForEach(present.filter { !$0.hidden || showHidden }) { module in
                                Button {
                                    model.enterModule(module.id)
                                } label: {
                                    VStack(spacing:9) {
                                        ModuleTileIcon(icon:module.icon,color:module.color,size:tileSize)
                                        Text(module.name)
                                            .font(.system(size:12.5,weight:.medium))
                                            .foregroundStyle(Color.ink)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    .frame(maxWidth:.infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .opacity(module.hidden ? 0.45 : 1)
                                .contextMenu {
                                    Button { sheet = .module(module) } label: { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
                                    Button { model.setModuleHidden(module.id,!module.hidden) } label: {
                                        Label(module.hidden ? model.localized("取消隐藏") : model.localized("隐藏"),systemImage:module.hidden ? "eye" : "eye.slash")
                                    }
                                    Button(role:.destructive) { model.removeModule(module.id) } label: {
                                        Label(model.localized("从模块中移除（保留文件夹）"),systemImage:"minus.circle")
                                    }
                                    if module.kind == .pages && !module.readOnly {
                                        Button(role:.destructive) { model.confirmDeleteModule(module.id) } label: {
                                            Label(model.localized("删除模块…"),systemImage:"trash")
                                        }
                                    }
                                }
                                .accessibilityIdentifier("module-" + module.folder)
                            }

                            if !isCompact {
                                Button { sheet = .module(nil) } label: {
                                    VStack(spacing:9) {
                                        RoundedRectangle(cornerRadius:tileSize * 0.24,style:.continuous)
                                            .strokeBorder(Color.secondary.opacity(0.32),style:StrokeStyle(lineWidth:1.4,dash:[5,4]))
                                            .overlay {
                                                Image(systemName:"plus")
                                                    .font(.system(size:isCompact ? 22 : 24,weight:.light))
                                                    .foregroundStyle(.secondary)
                                            }
                                            .frame(width:(tileSize * 1.3).rounded(),height:tileSize)
                                        Text(model.localized("新建模块"))
                                            .font(.system(size:12))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth:.infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("newModule")
                            }
                        }

                        if !hidden.isEmpty {
                            Button {
                                withAnimation(.easeInOut(duration:0.16)) { showHidden.toggle() }
                            } label: {
                                HStack(spacing:5) {
                                    Image(systemName:showHidden ? "eye.slash" : "eye")
                                    Text(model.language.number(hidden.count))
                                }
                                .font(.system(size:12))
                                .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    }
                }
                .padding(.horizontal,isCompact ? 20 : 32)
                .padding(.vertical,isCompact ? 14 : 36)
                .frame(maxWidth:820,alignment:.leading)
                .frame(maxWidth:.infinity)
            }
            .coordinateSpace(name:"launcherScroll")
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.spring(response:0.38,dampingFraction:0.86,blendDuration:0.12),value:isSearching)
        .onChange(of:isSearching) { _, active in
            if active {
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.06) { searchFocused = true }
            } else {
                searchFocused = false
                pullOffset = 0
                pullTriggered = false
            }
        }
    }

    private var launcherSearchBar: some View {
        HStack(spacing:10) {
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass")
                    .font(.system(size:13.5,weight:.medium))
                    .foregroundStyle(searchFocused ? Color.acPink : .secondary)
                TextField(model.localized("搜索"),text:$model.query)
                    .font(.system(size:15))
                    .foregroundStyle(Color.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        Image(systemName:"xmark.circle.fill")
                            .font(.system(size:14))
                            .foregroundStyle(.secondary.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal,12)
            .padding(.vertical,9)
            .background(Color.wash,in:RoundedRectangle(cornerRadius:12,style:.continuous))
            .overlay(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .strokeBorder(searchFocused ? Color.acPink.opacity(0.42) : Color.faint,lineWidth:0.8)
            )

            if isSearching {
                Button(model.localized("取消")) { closeSearch() }
                    .font(.system(size:14.5,weight:.medium))
                    .foregroundStyle(Color.acPink)
                    .buttonStyle(.plain)
            }
        }
    }

    private var launcherSearchResults: some View {
        let grouped = model.sidebarSearchResults()
        return VStack(alignment:.leading,spacing:18) {
            if !grouped.names.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    Text(model.localized("文件名"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    VStack(spacing:0) {
                        ForEach(Array(grouped.names.enumerated()),id:\.element.id) { idx, item in
                            let name = AppModel.editableName(item)
                            let parent = (item.relativePath as NSString).deletingLastPathComponent
                            Button {
                                closeSearch()
                                model.open(item)
                            } label: {
                                VStack(alignment:.leading,spacing:2) {
                                    HStack(spacing:7) {
                                        Image(systemName:"doc.text")
                                            .font(.system(size:11.5))
                                            .foregroundStyle(Color.acPink)
                                        Text(name)
                                            .font(.editorial(14.5,weight:.medium))
                                            .foregroundStyle(Color.ink)
                                            .lineLimit(1)
                                        Spacer(minLength:0)
                                    }
                                    if !parent.isEmpty {
                                        Text(parent)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .padding(.leading,18)
                                    }
                                }
                                .padding(.horizontal,12)
                                .padding(.vertical,10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < grouped.names.count - 1 {
                                Divider().overlay(Color.faint).padding(.leading,12)
                            }
                        }
                    }
                    .background(Color.wash,in:RoundedRectangle(cornerRadius:12,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(Color.faint,lineWidth:0.8))
                }
            }

            if !grouped.content.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    Text(model.localized("正文提到"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    VStack(spacing:0) {
                        ForEach(Array(grouped.content.enumerated()),id:\.element.id) { idx, hit in
                            let name = AppModel.editableName(hit.entry)
                            let topModule = hit.entry.relativePath.split(separator:"/").first.map(String.init) ?? ""
                            let cleanSnippet = hit.snippet
                                .replacingOccurrences(of:"`",with:"")
                                .replacingOccurrences(of:"**",with:"")
                                .replacingOccurrences(of:"|",with:" ")
                                .replacingOccurrences(of:"\n",with:" ")
                            Button {
                                let q = model.query
                                closeSearch()
                                model.openHit(hit.entry,text:q)
                            } label: {
                                VStack(alignment:.leading,spacing:3) {
                                    HStack(spacing:6) {
                                        Text(name)
                                            .font(.editorial(14,weight:.medium))
                                            .foregroundStyle(Color.ink.opacity(0.92))
                                            .lineLimit(1)
                                        Spacer(minLength:4)
                                        if !topModule.isEmpty {
                                            Text(topModule)
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                        }
                                    }
                                    if !cleanSnippet.isEmpty {
                                        Text(cleanSnippet)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                .padding(.horizontal,12)
                                .padding(.vertical,10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < grouped.content.count - 1 {
                                Divider().overlay(Color.faint).padding(.leading,12)
                            }
                        }
                    }
                    .background(Color.wash,in:RoundedRectangle(cornerRadius:12,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(Color.faint,lineWidth:0.8))
                }
            }

            if grouped.names.isEmpty && grouped.content.isEmpty {
                VStack(spacing:10) {
                    Image(systemName:"magnifyingglass")
                        .font(.system(size:26,weight:.ultraLight))
                        .foregroundStyle(.secondary.opacity(0.5))
                }
                .frame(maxWidth:.infinity)
                .padding(.top,56)
            }
        }
    }

    private func openSearch() {
        searching?.wrappedValue = true
    }

    private func closeSearch() {
        searchFocused = false
        model.query = ""
        searching?.wrappedValue = false
        pullOffset = 0
        pullTriggered = false
    }
}

struct IOSModuleHomeView: View {
    @ObservedObject var model: AppModel
    let module: PageModule
    @Binding var sheet: EditorSheet?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedTop: String?
    @State private var selectedSub: String?

    private struct SubtagChild: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    private struct SubtagGroup: Identifiable {
        let name: String
        let count: Int
        let children: [SubtagChild]
        var id: String { name }
    }

    private struct PageSection: Identifiable {
        let id: String
        let heading: String?
        let pages: [VaultEntry]
    }

    var body: some View {
        let prefix = module.folder + "/"
        let accent = ModuleStyle.accentColor(module.color)
        let pages: [VaultEntry] = model.memo("ios.pages:" + module.folder) {
            (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" }
        }
        let sorted: [VaultEntry] = model.memo("ios.sorted:" + module.folder) {
            Array(pages.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }.prefix(240))
        }
        let groups: [SubtagGroup] = model.memo("ios.subtags:" + module.folder) { buildSubtagGroups(sorted,prefix:prefix) }
        let hasRoot: Bool = model.memo("ios.hasRoot:" + module.folder) { sorted.contains { pageParts($0,prefix:prefix).isEmpty } }
        let hasFilter = groups.count > 1 || (groups.count == 1 && (!groups[0].children.isEmpty || hasRoot))
        let activeTop = selectedTop.flatMap { top in groups.contains { $0.name == top } ? top : nil }
        let activeSub = activeTop.flatMap { top in
            selectedSub.flatMap { sub in groups.first { $0.name == top }?.children.contains { $0.name == sub } == true ? sub : nil }
        }
        let visible = sorted.filter { page in
            guard let activeTop else { return true }
            let parts = pageParts(page,prefix:prefix)
            guard parts.first == activeTop else { return false }
            guard let activeSub else { return true }
            return parts.count > 1 && parts.dropFirst().joined(separator:" / ") == activeSub
        }

        return GeometryReader { viewport in
            let vw = viewport.size.width
            let vh = viewport.size.height
            let isCompact = sizeClass == .compact || vw < 680
            let colWidth: CGFloat = isCompact ? max(240,vw - 40) : min(max(340,vw - 88),760)
            let showRail = !isCompact && hasFilter && vw >= 980
            let shift: CGFloat = showRail ? 76 : 0
            let textLeft: CGFloat = isCompact ? 20 : max(36,((vw - colWidth) / 2 + shift).rounded(.down))
            let railWidth = min(176,max(0,textLeft - 48))

            ZStack(alignment:.topLeading) {
                PaperSurface()

                ScrollView {
                    VStack(alignment:.leading,spacing:22) {
                        VStack(alignment:.leading,spacing:8) {
                            HStack(alignment:.firstTextBaseline,spacing:10) {
                                Text(activeSub ?? activeTop ?? module.name)
                                    .font(.editorial(isCompact ? 28 : 32,weight:.bold))
                                    .foregroundStyle(Color.ink)
                                    .tracking(-0.3)
                                if activeTop != nil {
                                    Text("\(visible.count)")
                                        .font(.editorial(13,weight:.regular))
                                        .foregroundStyle(Color.secondary.opacity(0.55))
                                }
                            }
                            if activeTop == nil, let resume = model.lastReadPage(in:module) {
                                Button {
                                    model.open(resume)
                                } label: {
                                    HStack(spacing:7) {
                                        Image(systemName:"book")
                                            .font(.system(size:11,weight:.medium))
                                            .foregroundStyle(accent.opacity(0.85))
                                        Text(AppModel.editableName(resume))
                                            .font(.editorial(13,weight:.medium))
                                            .foregroundStyle(Color.ink.opacity(0.88))
                                            .lineLimit(1)
                                    }
                                    .padding(.top,2)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if hasFilter && !showRail {
                            ScrollView(.horizontal,showsIndicators:false) {
                                HStack(spacing:8) {
                                    filterPill(title:model.localized("全部"),count:sorted.count,active:activeTop == nil,accent:accent) {
                                        withAnimation(ACMotion.silk) { selectedTop = nil; selectedSub = nil }
                                    }
                                    ForEach(groups) { grp in
                                        filterPill(title:grp.name,count:grp.count,active:activeTop == grp.name,accent:accent) {
                                            withAnimation(ACMotion.silk) {
                                                if activeTop == grp.name { selectedTop = nil; selectedSub = nil }
                                                else { selectedTop = grp.name; selectedSub = nil }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        if visible.isEmpty {
                            Image(systemName:"magnifyingglass")
                                .font(.system(size:28,weight:.ultraLight))
                                .foregroundStyle(.secondary.opacity(0.55))
                                .frame(maxWidth:.infinity)
                                .padding(.top,44)
                        } else {
                            let sections = buildSections(visible,prefix:prefix,activeTop:activeTop,activeSub:activeSub)
                            VStack(alignment:.leading,spacing:26) {
                                ForEach(sections) { section in
                                    VStack(alignment:.leading,spacing:8) {
                                        if let heading = section.heading {
                                            Button {
                                                withAnimation(ACMotion.silk) {
                                                    if activeTop == nil { selectedTop = heading; selectedSub = nil }
                                                    else { selectedSub = heading }
                                                }
                                            } label: {
                                                VStack(alignment:.leading,spacing:7) {
                                                    HStack(alignment:.firstTextBaseline,spacing:4) {
                                                        Text(heading)
                                                            .font(.editorial(13.5,weight:.medium))
                                                            .foregroundStyle(Color.secondary.opacity(0.82))
                                                        Text("\(section.pages.count)")
                                                            .font(.system(size:9.5,weight:.medium).monospacedDigit())
                                                            .foregroundStyle(Color.secondary.opacity(0.5))
                                                            .baselineOffset(4)
                                                        Spacer()
                                                    }
                                                    Rectangle().fill(Color.faint).frame(height:0.8)
                                                }
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        let twoCol = !isCompact && colWidth >= 560 && isCompactGrid(section.pages.map { AppModel.editableName($0) })
                                        if twoCol {
                                            LazyVGrid(columns:[GridItem(.flexible(),spacing:28,alignment:.leading),GridItem(.flexible(),spacing:28,alignment:.leading)],alignment:.leading,spacing:2) {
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
                        }
                    }
                    .frame(width:colWidth,alignment:.leading)
                    .padding(.leading,textLeft)
                    .padding(.top,isCompact ? 20 : 38)
                    .padding(.bottom,96)
                    .frame(width:vw,alignment:.topLeading)
                    .frame(minHeight:vh,alignment:.topLeading)
                    .overlay {
                        if !isCompact, let root = model.index?.root {
                            IOSHomepageStickerOverlay(
                                stickers:model.stickerState.stickers.filter { $0.module == module.folder },
                                root:root,
                                contentLeft:textLeft,
                                contentWidth:colWidth,
                                leftReserve:showRail ? railWidth + 36 : 0,
                                viewportWidth:vw,
                                viewportHeight:vh
                            )
                        }
                    }
                }

                if showRail {
                    VStack(alignment:.leading,spacing:10) {
                        railButton(title:model.localized("全部"),count:sorted.count,active:activeTop == nil,accent:accent,indent:false) {
                            withAnimation(ACMotion.silk) { selectedTop = nil; selectedSub = nil }
                        }
                        ForEach(groups) { grp in
                            railButton(title:grp.name,count:grp.count,active:activeTop == grp.name && activeSub == nil,accent:accent,indent:false) {
                                withAnimation(ACMotion.silk) {
                                    if activeTop == grp.name && activeSub == nil { selectedTop = nil }
                                    else { selectedTop = grp.name; selectedSub = nil }
                                }
                            }
                            if activeTop == grp.name {
                                ForEach(grp.children) { child in
                                    railButton(title:child.name,count:child.count,active:activeSub == child.name,accent:accent,indent:true) {
                                        withAnimation(ACMotion.silk) {
                                            selectedSub = activeSub == child.name ? nil : child.name
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(width:railWidth,alignment:.leading)
                    .padding(.leading,max(20,textLeft - railWidth - 36))
                    .padding(.top,46)
                }
            }
        }
        .onChange(of:module.id) { _, _ in
            selectedTop = nil
            selectedSub = nil
        }
    }

    private func filterPill(title: String, count: Int, active: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:4) {
                Text(title)
                    .font(.editorial(12.5,weight:active ? .semibold : .regular))
                Text("\(count)")
                    .font(.system(size:10.5,weight:.medium).monospacedDigit())
                    .opacity(0.65)
            }
            .foregroundStyle(active ? accent : Color.secondary)
            .padding(.horizontal,11)
            .padding(.vertical,6)
            .background(active ? accent.opacity(0.12) : Color.wash,in:Capsule())
            .overlay(Capsule().strokeBorder(active ? accent.opacity(0.32) : Color.faint,lineWidth:0.8))
        }
        .buttonStyle(.plain)
    }

    private func railButton(title: String, count: Int, active: Bool, accent: Color, indent: Bool, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(alignment:.firstTextBaseline,spacing:4) {
                if active {
                    Text("—")
                        .font(.system(size:11,weight:.medium))
                        .foregroundStyle(accent)
                }
                Text(title)
                    .font(.editorial(indent ? 12 : 12.5,weight:active ? .semibold : .regular))
                    .foregroundStyle(active ? accent : Color.secondary.opacity(0.78))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(count)")
                    .font(.system(size:9.5).monospacedDigit())
                    .foregroundStyle(active ? accent.opacity(0.75) : Color.secondary.opacity(0.45))
                    .baselineOffset(3)
            }
            .padding(.leading,indent ? 12 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func modulePageRow(_ page: VaultEntry, accent: Color) -> some View {
        let author: String? = model.memo("author:" + page.relativePath) {
            page.ext == "md" ? MarkdownKnowledge.frontmatterAuthor(at:page.url) : nil
        }
        let readOnly = model.isReadOnly(page.relativePath)
        return IOSEditorialIndexRow(title:AppModel.editableName(page),byline:author,accent:accent) {
            model.open(page)
        }
        .contextMenu {
            if sizeClass != .compact {
                Button { model.openInSplit(page) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
            }
            if !readOnly {
                Button { sheet = .rename(page) } label: { Label(model.localized("重命名"),systemImage:"pencil") }
                Button { sheet = .move(page) } label: { Label(model.localized("移动到"),systemImage:"folder") }
                Divider()
                Button(role:.destructive) { model.delete(page) } label: { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
            }
        }
    }

    private func pageParts(_ page: VaultEntry, prefix: String) -> [String] {
        guard page.relativePath.hasPrefix(prefix) else { return [] }
        let tail = String(page.relativePath.dropFirst(prefix.count))
        let comps = tail.split(separator:"/").map(String.init)
        return comps.count > 1 ? Array(comps.dropLast()) : []
    }

    private func buildSubtagGroups(_ pages: [VaultEntry], prefix: String) -> [SubtagGroup] {
        var topOrder: [String] = []
        var topCounts: [String:Int] = [:]
        var subOrders: [String:[String]] = [:]
        var subCounts: [String:[String:Int]] = [:]
        for page in pages {
            let parts = pageParts(page,prefix:prefix)
            guard let top = parts.first else { continue }
            if topCounts[top] == nil { topOrder.append(top) }
            topCounts[top,default:0] += 1
            if parts.count > 1 {
                let sub = parts.dropFirst().joined(separator:" / ")
                if subCounts[top]?[sub] == nil { subOrders[top,default:[]].append(sub) }
                subCounts[top,default:[:]][sub,default:0] += 1
            }
        }
        return topOrder.map { top in
            let children = (subOrders[top] ?? []).map { sub in SubtagChild(name:sub,count:subCounts[top]?[sub] ?? 0) }
            return SubtagGroup(name:top,count:topCounts[top] ?? 0,children:children)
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
            let key: String? = activeTop == nil ? parts.first : (parts.count > 1 ? parts.dropFirst().joined(separator:" / ") : nil)
            if let key, !key.isEmpty {
                if buckets[key] == nil { order.append(key) }
                buckets[key,default:[]].append(page)
            } else {
                rootPages.append(page)
            }
        }
        var res: [PageSection] = []
        if !rootPages.isEmpty {
            res.append(PageSection(id:"__root__",heading:order.isEmpty ? nil : model.localized("综合"),pages:rootPages))
        }
        for key in order {
            if let list = buckets[key] {
                res.append(PageSection(id:key,heading:key,pages:list))
            }
        }
        return res
    }

    private func isCompactGrid(_ titles: [String]) -> Bool {
        guard titles.count >= 4 else { return false }
        let maxLen = titles.map(\.count).max() ?? 0
        return maxLen <= 22
    }
}

struct IOSEditorialIndexRow: View {
    let title: String
    var byline: String? = nil
    let accent: Color
    let onOpen: () -> Void

    var body: some View {
        Button(action:onOpen) {
            HStack(spacing:9) {
                Image(systemName:"doc.text")
                    .font(.system(size:11.5,weight:.light))
                    .foregroundStyle(Color.secondary.opacity(0.42))
                    .frame(width:14,alignment:.center)
                Text(title)
                    .font(.editorial(15,weight:.regular))
                    .foregroundStyle(Color.ink.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let byline, !byline.isEmpty {
                    Text("· \(byline)")
                        .font(.editorial(12,weight:.regular))
                        .foregroundStyle(Color.secondary.opacity(0.55))
                        .lineLimit(1)
                        .fixedSize()
                }
                Spacer(minLength:0)
            }
            .padding(.vertical,9)
            .frame(maxWidth:.infinity,alignment:.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct IOSHomepageStickerOverlay: View {
    let stickers: [HomepageSticker]
    let root: URL
    let contentLeft: CGFloat
    let contentWidth: CGFloat
    let leftReserve: CGFloat
    let viewportWidth: CGFloat
    let viewportHeight: CGFloat

    var body: some View {
        let rightMarginW = max(0,viewportWidth - contentLeft - contentWidth)
        let leftMarginW = max(0,contentLeft - leftReserve)
        if !stickers.isEmpty && (rightMarginW >= 80 || leftMarginW >= 72) {
            GeometryReader { geo in
                ForEach(stickers) { item in
                    let isLeft = item.side == .left
                    let sideW = isLeft ? leftMarginW : rightMarginW
                    if sideW >= 68 {
                        let rawSize: CGFloat = item.size <= 2.5 ? rightMarginW * CGFloat(item.size) : CGFloat(item.size)
                        let size = min(max(42,sideW * 0.62),max(42,rawSize))
                        let half = size / 2
                        let minX: CGFloat = isLeft ? (14 + half) : (geo.size.width - rightMarginW + 10 + half)
                        let maxX: CGFloat = isLeft ? max(minX,leftMarginW - 10 - half) : max(minX,geo.size.width - 14 - half)
                        let cx = minX + CGFloat(min(1,max(0,item.relX))) * (maxX - minX)
                        let cy = min(max(half + 16,CGFloat(item.relY) * max(1,viewportHeight)),max(half + 16,geo.size.height - half - 16))
                        IOSStickerImage(url:root.appendingPathComponent(item.file),size:size)
                            .rotationEffect(.degrees(item.rotation))
                            .position(x:cx,y:cy)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

private struct IOSStickerImage: View {
    let url: URL
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage:image)
                    .resizable()
                    .scaledToFit()
                    .frame(width:size,height:size)
                    .shadow(color:.black.opacity(0.10),radius:4,y:2)
            } else {
                Color.clear.frame(width:size,height:size)
            }
        }
        .task(id:url) {
            guard let data = try? await ReaderFiles.data(url) else { return }
            image = await Task.detached {
                UIImage(data:data)?.preparingThumbnail(of:CGSize(width:320,height:320)) ?? UIImage(data:data)
            }.value
        }
    }
}

struct IOSBacklinksDrawer: View {
    @ObservedObject var model: AppModel
    let path: String
    let close: () -> Void
    @State private var showUnlinked = false

    var body: some View {
        let result = model.backlinks(for:path)
        let accent = model.accentColor
        VStack(spacing:0) {
            HStack(spacing:8) {
                Image(systemName:"arrow.turn.up.left")
                    .font(.system(size:12,weight:.semibold))
                    .foregroundStyle(accent)
                Text(model.localized("反向链接"))
                    .font(.system(size:13.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                Spacer()
                Button(action:close) {
                    Image(systemName:"xmark")
                        .font(.system(size:12,weight:.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width:28,height:28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal,16)
            .padding(.vertical,10)
            .background(Color.wash)

            Rectangle().fill(Color.faint).frame(height:1)

            if result.linked.isEmpty && result.unlinked.isEmpty {
                VStack {
                    Spacer()
                    Image(systemName:"link")
                        .font(.system(size:28,weight:.ultraLight))
                        .foregroundStyle(.secondary.opacity(0.55))
                    Spacer()
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:16) {
                        if !result.linked.isEmpty {
                            VStack(alignment:.leading,spacing:8) {
                                HStack(spacing:6) {
                                    Text(model.localized("已链接提及"))
                                        .font(.system(size:11.5,weight:.semibold))
                                        .foregroundStyle(.secondary)
                                    Text("\(result.linked.count)")
                                        .font(.system(size:11,weight:.medium).monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                }
                                ForEach(result.linked) { item in
                                    backlinkCard(item:item,accent:accent,linkAction:nil)
                                }
                            }
                        }

                        if !result.linked.isEmpty && !result.unlinked.isEmpty {
                            Divider()
                        }

                        if !result.unlinked.isEmpty {
                            VStack(alignment:.leading,spacing:8) {
                                Button {
                                    withAnimation(.easeOut(duration:0.15)) { showUnlinked.toggle() }
                                } label: {
                                    HStack(spacing:6) {
                                        Image(systemName:showUnlinked ? "chevron.down" : "chevron.right")
                                            .font(.system(size:9.5,weight:.semibold))
                                            .foregroundStyle(.tertiary)
                                        Text(model.localized("未链接提及"))
                                            .font(.system(size:11.5,weight:.semibold))
                                            .foregroundStyle(.secondary)
                                        Text("\(result.unlinked.count)")
                                            .font(.system(size:11,weight:.medium).monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if showUnlinked {
                                    ForEach(result.unlinked) { item in
                                        backlinkCard(item:item,accent:accent) {
                                            model.linkUnlinkedMention(item,to:path)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .background(Color.canvas)
    }

    private func backlinkCard(item: AppModel.BacklinkItem, accent: Color, linkAction: (() -> Void)?) -> some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Button {
                    model.openHit(item.entry,text:item.matchText)
                } label: {
                    HStack(spacing:5) {
                        Image(systemName:"doc.text")
                            .font(.system(size:11))
                            .foregroundStyle(accent)
                        Text(AppModel.editableName(item.entry))
                            .font(.editorial(13.5,weight:.medium))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength:4)

                if let linkAction {
                    Button(action:linkAction) {
                        Text(model.localized("链接"))
                            .font(.system(size:11,weight:.medium))
                            .foregroundStyle(accent)
                            .padding(.horizontal,8)
                            .padding(.vertical,3)
                            .background(accent.opacity(0.12),in:Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if !item.snippet.isEmpty {
                Button {
                    model.openHit(item.entry,text:item.matchText)
                } label: {
                    Text(item.snippet)
                        .font(.system(size:12))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Color.wash,in:RoundedRectangle(cornerRadius:10,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.faint,lineWidth:0.8))
    }
}
