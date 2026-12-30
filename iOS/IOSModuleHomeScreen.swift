import SwiftUI
import UIKit

struct IOSLauncherView: View {
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    var searching: Binding<Bool>? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showHidden = false
    @State private var pullTriggered = false
    @State private var searchNames: [VaultEntry] = []
    @State private var searchHits: [AppModel.SearchHit] = []
    @FocusState private var searchFocused: Bool

    private var isSearching: Bool {
        searching?.wrappedValue ?? false
    }

    var body: some View {
        let isCompact = sizeClass == .compact
        let columns = [GridItem(.adaptive(minimum:220,maximum:380),spacing:14,alignment:.top)]
        let present = model.presentModules
        let hidden = present.filter(\.hidden)
        let shown = present.filter { !$0.hidden || showHidden }
        let hasQuery = isSearching && !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        ZStack {
            PaperSurface()
            ScrollView {
                ZStack(alignment:.top) {
                    if searching != nil && !isSearching {
                        GeometryReader { geo in
                            let y = max(0,geo.frame(in:.named("launcherScroll")).minY)
                            let p = min(1,max(0,(y - 6) / 48))
                            let ready = p > 0.9
                            VStack(spacing:6) {
                                Image(systemName:"magnifyingglass")
                                    .font(.system(size:16,weight:.semibold))
                                    .foregroundStyle(ready ? Color.acPink : Color.ink.opacity(0.58))
                                    .scaleEffect(0.84 + p * 0.22)
                                ACBrushUnderlineView(height:5,animatedDraw:false,seed:0x5A3F19C2)
                                    .frame(width:88)
                                    .scaleEffect(x:max(0.08,p),y:1,anchor:.center)
                            }
                            .frame(maxWidth:.infinity)
                            .opacity(Double(min(1,p * 1.4)))
                            .offset(y:-32)
                            .allowsHitTesting(false)
                            .onChange(of:y > 54) { _, crossed in
                                if crossed && !pullTriggered {
                                    pullTriggered = true
                                    UIImpactFeedbackGenerator(style:.medium).impactOccurred()
                                    openSearch()
                                } else if !crossed && y < 10 {
                                    pullTriggered = false
                                }
                            }
                        }
                        .frame(height:0)
                    }

                    VStack(alignment:.leading,spacing:0) {
                        if isSearching {
                            launcherSearchBar
                                .padding(.bottom,16)
                                .transition(.opacity.combined(with:.move(edge:.top)))
                        }

                        VStack(alignment:.leading,spacing:isCompact ? 18 : 26) {
                            if hasQuery {
                                launcherSearchResults
                            } else if isCompact {
                                compactLauncherBody(present:present,hidden:hidden)
                            } else {
                                launcherMasthead(isCompact:false)

                                LazyVGrid(columns:columns,alignment:.leading,spacing:14) {
                                    ForEach(shown) { module in
                                        regularModuleCard(module:module)
                                    }

                                    addModuleTile(height:78)
                                }

                                if !hidden.isEmpty {
                                    Button {
                                        withAnimation(.easeInOut(duration:0.16)) { showHidden.toggle() }
                                    } label: {
                                        HStack(spacing:5) {
                                            Image(systemName:showHidden ? "eye.slash" : "eye")
                                            Text(model.language.number(hidden.count))
                                        }
                                        .font(ACFont.tech(11,weight:.medium))
                                        .foregroundStyle(Color.ink.opacity(0.50))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal,isCompact ? 20 : 32)
                    .padding(.vertical,isCompact ? 14 : 38)
                    .frame(maxWidth:820,alignment:.leading)
                    .frame(maxWidth:.infinity)
                }
            }
            .coordinateSpace(name:"launcherScroll")
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.spring(response:0.32,dampingFraction:0.88),value:isSearching)
        .task(id:"\(isSearching)|\(model.query)|\(model.indexGeneration)|\(model.searchedPageCount)") {
            let trimmed = model.query.trimmingCharacters(in:.whitespacesAndNewlines)
            guard isSearching, !trimmed.isEmpty else {
                searchNames = []
                searchHits = []
                return
            }
            try? await Task.sleep(for:.milliseconds(80))
            guard !Task.isCancelled else { return }
            let grouped = model.sidebarSearchResults()
            searchNames = grouped.names
            searchHits = grouped.content
        }
        .onChange(of:isSearching) { _, active in
            if active {
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.06) { searchFocused = true }
            } else {
                searchFocused = false
                pullTriggered = false
            }
        }
    }

    private func launcherMasthead(isCompact: Bool) -> some View {
        HStack(alignment:.center,spacing:14) {
            ACTotemPlaque(kind:.portal,size:46)
            ACPosterTitle(text:"ACdian",size:isCompact ? 34 : 38)
            Spacer(minLength:8)
        }
    }

    private func addModuleTile(height: CGFloat) -> some View {
        Button { sheet = .module(nil) } label: {
            Image(systemName:"plus")
                .font(.system(size:19,weight:.medium))
                .foregroundStyle(Color.ink.opacity(0.42))
                .frame(maxWidth:.infinity,minHeight:height,maxHeight:height)
                .background(
                    RoundedRectangle(cornerRadius:13,style:.continuous)
                        .fill(Color.ink.opacity(0.02))
                )
                .overlay(
                    RoundedRectangle(cornerRadius:13,style:.continuous)
                        .strokeBorder(Color.ink.opacity(0.16),style:StrokeStyle(lineWidth:1.0,dash:[5,5]))
                )
                .contentShape(RoundedRectangle(cornerRadius:13,style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.5))
        .accessibilityLabel(model.localized("新建模块"))
        .accessibilityIdentifier("newModule")
    }

    private func regularModuleCard(module: PageModule) -> some View {
        let isActive = model.activeModuleID == module.id
        let totem = ACTotemKind.forModule(folder:module.folder,icon:module.icon)
        return Button {
            model.enterModule(module.id)
        } label: {
            HStack(spacing:14) {
                ACTotemMark(kind:totem,size:26,color:ACPalette.mineralIndigo)
                    .frame(width:38,height:38)
                    .background(
                        RoundedRectangle(cornerRadius:10,style:.continuous)
                            .fill(Color.ink.opacity(0.04))
                    )
                Text(module.name)
                    .font(.editorial(17,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength:0)
                if isActive {
                    Circle()
                        .fill(Color.acPink)
                        .frame(width:6,height:6)
                }
            }
            .padding(.horizontal,16)
            .frame(height:78)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(
                RoundedRectangle(cornerRadius:13,style:.continuous)
                    .fill(ACPalette.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius:13,style:.continuous)
                    .strokeBorder(isActive ? Color.acPink.opacity(0.38) : Color.ink.opacity(0.08),lineWidth:0.85)
            )
            .shadow(color:.black.opacity(0.035),radius:10,y:3)
            .contentShape(RoundedRectangle(cornerRadius:13,style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
        .opacity(module.hidden ? 0.45 : 1)
        .contextMenu { moduleContextMenu(module) }
        .accessibilityIdentifier("module-" + module.folder)
    }

    @ViewBuilder
    private func compactLauncherBody(present: [PageModule], hidden: [PageModule]) -> some View {
        let visible = present.filter { !$0.hidden || showHidden }
        let featured = pickFeatured(from:visible)
        let featuredIDs = Set(featured.map(\.id))
        let remaining = visible.filter { !featuredIDs.contains($0.id) }
        let knowledge = remaining.filter { $0.kind == .pages && !$0.readOnly }
        let utility = remaining.filter { $0.kind != .pages || $0.readOnly }

        VStack(alignment:.leading,spacing:14) {
            launcherMasthead(isCompact:true)
                .padding(.bottom,4)

            if !featured.isEmpty {
                HStack(spacing:10) {
                    ForEach(featured) { module in
                        compactFeaturedCard(module)
                    }
                }
            }

            if !knowledge.isEmpty {
                compactModuleGroup(knowledge,includeAddTile:utility.isEmpty)
            }

            if !utility.isEmpty {
                compactModuleGroup(utility,includeAddTile:true)
            }

            if knowledge.isEmpty && utility.isEmpty {
                compactModuleGroup([],includeAddTile:true)
            }

            if !hidden.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration:0.16)) { showHidden.toggle() }
                } label: {
                    HStack(spacing:5) {
                        Image(systemName:showHidden ? "eye.slash" : "eye")
                        Text(model.language.number(hidden.count))
                    }
                    .font(ACFont.tech(11,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.50))
                    .padding(.leading,2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom,72)
    }

    private func pickFeatured(from visible: [PageModule]) -> [PageModule] {
        var result: [PageModule] = []
        if let inbox = visible.first(where: { $0.folder.lowercased() == "wandering-wondering" })
            ?? visible.first(where: { $0.kind == .pages && !$0.readOnly }) {
            result.append(inbox)
        }
        if let books = visible.first(where: { m in m.kind == .books && !result.contains(where: { $0.id == m.id }) }) {
            result.append(books)
        } else if let second = visible.first(where: { m in m.kind == .pages && !m.readOnly && !result.contains(where: { $0.id == m.id }) }) {
            result.append(second)
        }
        return result
    }

    private func compactFeaturedCard(_ module: PageModule) -> some View {
        let isActive = model.activeModuleID == module.id
        let totem = ACTotemKind.forModule(folder:module.folder,icon:module.icon)
        return Button {
            model.enterModule(module.id)
        } label: {
            VStack(alignment:.leading,spacing:10) {
                HStack(spacing:6) {
                    ACTotemMark(kind:totem,size:26,color:ACPalette.mineralIndigo)
                    Spacer(minLength:4)
                    if isActive {
                        Circle()
                            .fill(Color.acPink)
                            .frame(width:5.5,height:5.5)
                    }
                }
                Text(module.name)
                    .font(.editorial(16,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
            .padding(.horizontal,14)
            .padding(.vertical,12)
            .frame(maxWidth:.infinity,minHeight:84,maxHeight:84,alignment:.topLeading)
            .background(
                RoundedRectangle(cornerRadius:13,style:.continuous)
                    .fill(ACPalette.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius:13,style:.continuous)
                    .strokeBorder(isActive ? Color.acPink.opacity(0.38) : Color.ink.opacity(0.08),lineWidth:0.85)
            )
            .shadow(color:.black.opacity(0.035),radius:10,y:3)
            .contentShape(RoundedRectangle(cornerRadius:13,style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
        .opacity(module.hidden ? 0.45 : 1)
        .contextMenu { moduleContextMenu(module) }
        .accessibilityIdentifier("module-" + module.folder)
    }

    private func compactModuleGroup(_ modules: [PageModule], includeAddTile: Bool = false) -> some View {
        let gridColumns = [
            GridItem(.flexible(),spacing:10,alignment:.top),
            GridItem(.flexible(),spacing:10,alignment:.top)
        ]
        return LazyVGrid(columns:gridColumns,spacing:10) {
            ForEach(modules) { module in
                let isActive = model.activeModuleID == module.id
                let totem = ACTotemKind.forModule(folder:module.folder,icon:module.icon)
                Button {
                    model.enterModule(module.id)
                } label: {
                    VStack(alignment:.leading,spacing:8) {
                        HStack(spacing:5) {
                            ACTotemMark(kind:totem,size:24,color:ACPalette.mineralIndigo)
                            Spacer(minLength:4)
                            if isActive {
                                Circle()
                                    .fill(Color.acPink)
                                    .frame(width:5,height:5)
                            }
                        }
                        Text(module.name)
                            .font(.editorial(15,weight:.semibold))
                            .foregroundStyle(Color.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.86)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength:0)
                    }
                    .padding(.horizontal,13)
                    .padding(.vertical,11)
                    .frame(maxWidth:.infinity,minHeight:84,maxHeight:84,alignment:.topLeading)
                    .background(
                        RoundedRectangle(cornerRadius:13,style:.continuous)
                            .fill(ACPalette.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:13,style:.continuous)
                            .strokeBorder(isActive ? Color.acPink.opacity(0.38) : Color.ink.opacity(0.08),lineWidth:0.85)
                    )
                    .shadow(color:.black.opacity(0.03),radius:8,y:2)
                    .contentShape(RoundedRectangle(cornerRadius:13,style:.continuous))
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .opacity(module.hidden ? 0.45 : 1)
                .contextMenu { moduleContextMenu(module) }
                .accessibilityIdentifier("module-" + module.folder)
            }
            if includeAddTile {
                addModuleTile(height:84)
            }
        }
    }

    @ViewBuilder
    private func moduleContextMenu(_ module: PageModule) -> some View {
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

    private var launcherSearchBar: some View {
        HStack(spacing:10) {
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass")
                    .font(.system(size:13.5,weight:.medium))
                    .foregroundStyle(searchFocused ? ACPalette.mineralIndigo : Color.ink.opacity(0.50))
                TextField(model.localized("搜索"),text:$model.query)
                    .font(.editorial(15,weight:.regular))
                    .foregroundStyle(Color.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        Image(systemName:"xmark.circle.fill")
                            .font(.system(size:14))
                            .foregroundStyle(Color.ink.opacity(0.42))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal,14)
            .frame(minHeight:44)
            .background(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .fill(ACPalette.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .strokeBorder(searchFocused ? ACPalette.mineralIndigo.opacity(0.45) : Color.ink.opacity(0.08),lineWidth:0.85)
            )

            if isSearching {
                Button { closeSearch() } label: {
                    Image(systemName:"xmark")
                        .font(.system(size:12.5,weight:.semibold))
                        .foregroundStyle(Color.ink.opacity(0.72))
                        .frame(width:44,height:44)
                        .background(
                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                .fill(ACPalette.surfaceCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                        )
                        .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .accessibilityLabel(model.localized("取消"))
            }
        }
    }

    private var launcherSearchResults: some View {
        VStack(alignment:.leading,spacing:20) {
            if !searchNames.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    Text(model.localized("文件名"))
                        .font(ACFont.tech(11,weight:.semibold))
                        .tracking(0.4)
                        .foregroundStyle(ACPalette.mineralIndigo)
                    VStack(spacing:0) {
                        ForEach(Array(searchNames.enumerated()),id:\.element.id) { idx, item in
                            let name = AppModel.editableName(item)
                            let parent = (item.relativePath as NSString).deletingLastPathComponent
                            Button {
                                closeSearch()
                                model.open(item)
                            } label: {
                                VStack(alignment:.leading,spacing:2) {
                                    Text(name)
                                        .font(.editorial(15,weight:.medium))
                                        .foregroundStyle(Color.ink)
                                        .lineLimit(1)
                                        .frame(maxWidth:.infinity,alignment:.leading)
                                    if !parent.isEmpty {
                                        Text(parent)
                                            .font(ACFont.tech(10.5))
                                            .foregroundStyle(Color.ink.opacity(0.46))
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal,14)
                                .padding(.vertical,11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < searchNames.count - 1 {
                                Rectangle().fill(Color.ink.opacity(0.06)).frame(height:0.75).padding(.leading,14)
                            }
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .fill(ACPalette.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                    )
                }
            }

            if !searchHits.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    Text(model.localized("正文提到"))
                        .font(ACFont.tech(11,weight:.semibold))
                        .tracking(0.4)
                        .foregroundStyle(ACPalette.mineralIndigo)
                    VStack(spacing:0) {
                        ForEach(Array(searchHits.enumerated()),id:\.element.id) { idx, hit in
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
                                            .font(.editorial(14.5,weight:.medium))
                                            .foregroundStyle(Color.ink.opacity(0.92))
                                            .lineLimit(1)
                                        Spacer(minLength:4)
                                        if !topModule.isEmpty {
                                            Text(topModule)
                                                .font(ACFont.tech(10))
                                                .foregroundStyle(Color.ink.opacity(0.45))
                                                .lineLimit(1)
                                        }
                                    }
                                    if !cleanSnippet.isEmpty {
                                        Text(cleanSnippet)
                                            .font(.caption)
                                            .foregroundStyle(Color.ink.opacity(0.58))
                                            .lineLimit(2)
                                    }
                                }
                                .padding(.horizontal,14)
                                .padding(.vertical,11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < searchHits.count - 1 {
                                Rectangle().fill(Color.ink.opacity(0.06)).frame(height:0.75).padding(.leading,14)
                            }
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .fill(ACPalette.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                    )
                }
            }

            if searchNames.isEmpty && searchHits.isEmpty {
                ACSpotIllustration(kind:.archiveCrane,height:84)
                    .frame(maxWidth:.infinity)
                    .padding(.top,44)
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
        pullTriggered = false
    }
}

struct IOSFeaturedExcerptCard: View {
    @ObservedObject var model: AppModel
    let entry: VaultEntry?
    let title: String
    var meta: String? = nil
    let isCompact: Bool
    let action: () -> Void
    @State private var asyncExcerpt: String?

    private var resolvedExcerpt: String? {
        if let path = entry?.relativePath,
           let cached = model.cachedExcerpt(for:path),
           !cached.isEmpty {
            return cached
        }
        if let asyncExcerpt, !asyncExcerpt.isEmpty {
            return asyncExcerpt
        }
        return nil
    }

    var body: some View {
        Button(action:action) {
            VStack(alignment:.leading,spacing:7) {
                if let meta, !meta.isEmpty {
                    Text(meta)
                        .font(ACFont.tech(10.5,weight:.medium))
                        .foregroundStyle(ACPalette.mineralIndigo.opacity(0.85))
                        .lineLimit(1)
                }
                Text(title)
                    .font(.editorial(16.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let excerpt = resolvedExcerpt {
                    Text(excerpt)
                        .font(.editorial(13.5,weight:.regular))
                        .foregroundStyle(Color.ink.opacity(0.58))
                        .lineSpacing(2)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength:0)
            }
            .padding(15)
            .frame(maxWidth:.infinity,minHeight:isCompact ? 86 : 114,alignment:.topLeading)
            .background(
                RoundedRectangle(cornerRadius:13,style:.continuous)
                    .fill(ACPalette.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius:13,style:.continuous)
                    .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
            )
            .shadow(color:.black.opacity(0.035),radius:10,y:3)
            .contentShape(RoundedRectangle(cornerRadius:13,style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
        .task(id:entry?.id) {
            asyncExcerpt = nil
            guard let entry, entry.ext == "md" else { return }
            if let cached = model.cachedExcerpt(for:entry.relativePath), !cached.isEmpty {
                return
            }
            let url = entry.url
            let loaded = await Task.detached(priority:.utility) {
                AppModel.loadHeadExcerpt(at:url,maxChars:136)
            }.value
            if !Task.isCancelled {
                asyncExcerpt = loaded
            }
        }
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
        let activeGroup = activeTop.flatMap { top in groups.first { $0.name == top } }
        let activeSub = activeGroup.flatMap { grp in
            selectedSub.flatMap { sub in grp.children.contains { $0.name == sub } ? sub : nil }
        }
        let visible = sorted.filter { page in
            guard let activeTop else { return true }
            let parts = pageParts(page,prefix:prefix)
            guard parts.first == activeTop else { return false }
            guard let activeSub else { return true }
            return parts.count > 1 && parts.dropFirst().joined(separator:" / ") == activeSub
        }
        let totem = ACTotemKind.forModule(folder:module.folder,icon:module.icon)

        return GeometryReader { viewport in
            let vw = viewport.size.width
            let vh = viewport.size.height
            let isCompact = sizeClass == .compact || vw < 680
            let colWidth: CGFloat = isCompact ? max(240,vw - 40) : min(max(340,vw - 88),760)
            let textLeft: CGFloat = isCompact ? 20 : max(36,((vw - colWidth) / 2).rounded(.down))
            let maxFeatured = isCompact ? 2 : (colWidth >= 660 ? 3 : 2)
            let featuredPages = Array(visible.prefix(maxFeatured))
            let featuredIDs = Set(featuredPages.map(\.id))
            let remainingPages = visible.filter { !featuredIDs.contains($0.id) }

            ZStack(alignment:.topLeading) {
                PaperSurface()

                ScrollView {
                    VStack(alignment:.leading,spacing:isCompact ? 20 : 26) {
                        HStack(alignment:.center,spacing:14) {
                            ACTotemPlaque(kind:totem,size:46)
                            ACPosterTitle(text:activeSub ?? activeTop ?? module.name,size:isCompact ? 32 : 36)
                            Spacer(minLength:8)
                        }

                        if hasFilter {
                            VStack(alignment:.leading,spacing:8) {
                                ScrollView(.horizontal,showsIndicators:false) {
                                    HStack(spacing:8) {
                                        filterPill(title:model.localized("全部"),active:activeTop == nil) {
                                            withAnimation(ACMotion.silk) { selectedTop = nil; selectedSub = nil }
                                        }
                                        ForEach(groups) { grp in
                                            filterPill(title:grp.name,active:activeTop == grp.name) {
                                                withAnimation(ACMotion.silk) {
                                                    if activeTop == grp.name && activeSub == nil {
                                                        selectedTop = nil
                                                        selectedSub = nil
                                                    } else {
                                                        selectedTop = grp.name
                                                        selectedSub = nil
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .padding(.vertical,2)
                                }
                                .scrollClipDisabled()

                                if let grp = activeGroup, !grp.children.isEmpty {
                                    ScrollView(.horizontal,showsIndicators:false) {
                                        HStack(spacing:7) {
                                            filterPill(title:model.localized("全部"),active:activeSub == nil,compact:true) {
                                                withAnimation(ACMotion.silk) { selectedSub = nil }
                                            }
                                            ForEach(grp.children) { child in
                                                filterPill(title:child.name,active:activeSub == child.name,compact:true) {
                                                    withAnimation(ACMotion.silk) {
                                                        selectedSub = activeSub == child.name ? nil : child.name
                                                    }
                                                }
                                            }
                                        }
                                        .padding(.vertical,2)
                                    }
                                    .scrollClipDisabled()
                                }
                            }
                        }

                        if visible.isEmpty {
                            if !module.readOnly {
                                ACHandEmptyPageView { model.newPageFromEditor() }
                                    .frame(maxWidth:.infinity)
                                    .padding(.top,28)
                                    .accessibilityLabel(model.localized("新建页面"))
                            } else {
                                ACSpotIllustration(kind:.emptyPage,height:96)
                                    .frame(maxWidth:.infinity)
                                    .padding(.top,28)
                            }
                        } else {
                            if !featuredPages.isEmpty {
                                if isCompact {
                                    VStack(spacing:10) {
                                        ForEach(featuredPages) { page in
                                            featuredCard(for:page,prefix:prefix,isCompact:true)
                                        }
                                    }
                                } else {
                                    HStack(alignment:.top,spacing:12) {
                                        ForEach(featuredPages) { page in
                                            featuredCard(for:page,prefix:prefix,isCompact:false)
                                        }
                                    }
                                }
                            }

                            if !remainingPages.isEmpty {
                                let sections = buildSections(remainingPages,prefix:prefix,activeTop:activeTop,activeSub:activeSub)
                                VStack(alignment:.leading,spacing:24) {
                                    ForEach(sections) { section in
                                        VStack(alignment:.leading,spacing:4) {
                                            if let heading = section.heading {
                                                Button {
                                                    withAnimation(ACMotion.silk) {
                                                        if activeTop == nil { selectedTop = heading; selectedSub = nil }
                                                        else { selectedSub = heading }
                                                    }
                                                } label: {
                                                    sectionHeader(heading:heading)
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                            }

                                            let twoCol = !isCompact && colWidth >= 560 && isCompactGrid(section.pages.map { AppModel.editableName($0) })
                                            if twoCol {
                                                LazyVGrid(columns:[GridItem(.flexible(),spacing:28,alignment:.leading),GridItem(.flexible(),spacing:28,alignment:.leading)],alignment:.leading,spacing:0) {
                                                    ForEach(section.pages) { page in
                                                        modulePageRow(page,accent:accent)
                                                    }
                                                }
                                            } else {
                                                LazyVStack(alignment:.leading,spacing:0) {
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
                                stickers:model.stickerState.stickers.filter { $0.module == module.folder && $0.page == nil },
                                root:root,
                                contentLeft:textLeft,
                                contentWidth:colWidth,
                                leftReserve:0,
                                viewportWidth:vw,
                                viewportHeight:vh
                            )
                        }
                    }
                }
            }
        }
        .onChange(of:module.id) { _, _ in
            selectedTop = nil
            selectedSub = nil
        }
    }

    private func featuredCard(for page: VaultEntry, prefix: String, isCompact: Bool) -> some View {
        let parts = pageParts(page,prefix:prefix)
        let subtag = parts.isEmpty ? nil : parts.joined(separator:" / ")
        let author = page.ext == "md" ? model.author(for:page.relativePath) : nil
        let meta = subtag ?? author
        let readOnly = model.isReadOnly(page.relativePath)
        return IOSFeaturedExcerptCard(
            model:model,
            entry:page,
            title:AppModel.editableName(page),
            meta:meta,
            isCompact:isCompact
        ) {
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

    private func sectionHeader(heading: String) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:6) {
            Text(heading)
                .font(ACFont.tech(12,weight:.semibold))
                .tracking(0.3)
                .foregroundStyle(ACPalette.mineralIndigo)
            Spacer(minLength:6)
        }
        .padding(.top,4)
        .padding(.bottom,4)
    }

    private func filterPill(title: String, active: Bool, compact: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(title)
                .font(.system(size:compact ? 12 : 13,weight:active ? .semibold : .medium))
                .foregroundStyle(active ? ACPalette.rawCotton : Color.ink.opacity(0.72))
                .padding(.horizontal,compact ? 11 : 14)
                .padding(.vertical,compact ? 5.5 : 7)
                .background(
                    Capsule(style:.continuous)
                        .fill(active ? ACPalette.mineralIndigoField : Color.ink.opacity(0.05))
                )
                .contentShape(Capsule(style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.2,haptic:nil))
    }

    private func modulePageRow(_ page: VaultEntry, accent: Color) -> some View {
        let author: String? = page.ext == "md" ? model.author(for:page.relativePath) : nil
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
        if order.isEmpty || (order.count == 1 && rootPages.isEmpty) {
            return [PageSection(id:"flat",heading:nil,pages:pages)]
        }
        var res: [PageSection] = []
        if !rootPages.isEmpty {
            res.append(PageSection(id:"root",heading:nil,pages:rootPages))
        }
        for key in order {
            if let list = buckets[key] {
                res.append(PageSection(id:"s:" + key,heading:key,pages:list))
            }
        }
        return res
    }

    private func isCompactGrid(_ titles: [String]) -> Bool {
        guard titles.count >= 4 else { return false }
        let shortCount = titles.filter { $0.count <= 14 }.count
        return Double(shortCount) / Double(titles.count) >= 0.7
    }
}

struct IOSEditorialIndexRow: View {
    let title: String
    var byline: String? = nil
    let accent: Color
    let onOpen: () -> Void

    var body: some View {
        Button(action:onOpen) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Text(title)
                    .font(.editorial(15.5,weight:.regular))
                    .foregroundStyle(Color.ink.opacity(0.90))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                if let byline, !byline.isEmpty {
                    Text(byline)
                        .font(ACFont.tech(11))
                        .foregroundStyle(Color.ink.opacity(0.42))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength:0)
            }
            .padding(.vertical,8.5)
            .frame(maxWidth:.infinity,alignment:.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
    }
}

struct IOSHomepageStickerOverlay: View {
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
                        IOSStickerImage(url:root.appendingPathComponent(item.file),size:size,multiply:item.multiply)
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
    let multiply: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                if multiply {
                    if colorScheme == .dark {
                        Image(uiImage:image)
                            .resizable()
                            .scaledToFit()
                            .frame(width:size,height:size)
                            .colorInvert()
                            .blendMode(.screen)
                    } else {
                        Image(uiImage:image)
                            .resizable()
                            .scaledToFit()
                            .frame(width:size,height:size)
                            .blendMode(.multiply)
                    }
                } else {
                    Image(uiImage:image)
                        .resizable()
                        .scaledToFit()
                        .frame(width:size,height:size)
                        .shadow(color:.black.opacity(0.08),radius:6,y:2)
                }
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
    @State private var showUnlinked = true

    var body: some View {
        let result = model.backlinks(for:path)
        let linkedTitle = model.localized("已链接")
        let unlinkedTitle = model.localized("未链接")
        ZStack {
            PaperSurface()
            VStack(spacing:0) {
                ACPrintSheetHeader(code:"",title:model.localized("反向链接"),collage:.paperclip,onClose:close)

                if result.linked.isEmpty && result.unlinked.isEmpty {
                    VStack(spacing:12) {
                        Spacer()
                        ACSignalArtwork(kind:.hands,height:88)
                        Spacer()
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:18) {
                            if !result.linked.isEmpty {
                                VStack(alignment:.leading,spacing:10) {
                                    HStack(spacing:6) {
                                        Image(systemName:"link")
                                            .font(.system(size:10.5,weight:.semibold))
                                            .foregroundStyle(ACPalette.mineralIndigo)
                                        Text(linkedTitle)
                                            .font(ACFont.tech(11,weight:.semibold))
                                            .tracking(0.4)
                                            .foregroundStyle(ACPalette.mineralIndigo)
                                        Spacer()
                                    }
                                    ForEach(result.linked) { item in
                                        IOSBacklinkCard(model:model,item:item,linkAction:nil)
                                    }
                                }
                            }

                            if !result.linked.isEmpty && !result.unlinked.isEmpty {
                                Rectangle()
                                    .fill(Color.ink.opacity(0.08))
                                    .frame(height:0.8)
                            }

                            if !result.unlinked.isEmpty {
                                VStack(alignment:.leading,spacing:10) {
                                    Button {
                                        withAnimation(.easeOut(duration:0.15)) { showUnlinked.toggle() }
                                    } label: {
                                        HStack(spacing:6) {
                                            Image(systemName:showUnlinked ? "chevron.down" : "chevron.right")
                                                .font(.system(size:9.5,weight:.semibold))
                                                .foregroundStyle(Color.ink.opacity(0.48))
                                            Image(systemName:"link.badge.plus")
                                                .font(.system(size:10.5,weight:.semibold))
                                                .foregroundStyle(ACPalette.mineralIndigo)
                                            Text(unlinkedTitle)
                                                .font(ACFont.tech(11,weight:.semibold))
                                                .tracking(0.4)
                                                .foregroundStyle(ACPalette.mineralIndigo)
                                            Spacer()
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if showUnlinked {
                                        ForEach(result.unlinked) { item in
                                            IOSBacklinkCard(model:model,item:item) {
                                                model.linkUnlinkedMention(item,to:path)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
        }
    }
}

private struct IOSBacklinkCard: View {
    @ObservedObject var model: AppModel
    let item: AppModel.BacklinkItem
    let linkAction: (() -> Void)?
    @State private var justLinked = false

    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Button {
                    model.openHit(item.entry,text:item.jumpText,offset:item.rangeLocation)
                } label: {
                    HStack(spacing:7) {
                        Circle()
                            .fill(Color.acPink)
                            .frame(width:5,height:5)
                        Text(AppModel.editableName(item.entry))
                            .font(.editorial(14,weight:.semibold))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let linkAction {
                    Button {
                        guard !justLinked else { return }
                        UIImpactFeedbackGenerator(style:.light).impactOccurred()
                        withAnimation(ACPaperMotion.stampPress) { justLinked = true }
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.34) {
                            linkAction()
                        }
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.65) {
                            justLinked = false
                        }
                    } label: {
                        Group {
                            if justLinked {
                                ACBrushCheckView(size:14,animated:true)
                            } else {
                                Image(systemName:"link")
                                    .font(.system(size:12,weight:.semibold))
                                    .foregroundStyle(ACPalette.onAccent)
                            }
                        }
                        .frame(width:30,height:28)
                        .background(
                            RoundedRectangle(cornerRadius:8,style:.continuous)
                                .fill(justLinked ? Color.ink.opacity(0.06) : ACPalette.accentFill)
                        )
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2,haptic:nil))
                    .fixedSize()
                    .layoutPriority(1)
                    .accessibilityLabel(model.localized("转为双向链接"))
                }
            }
            if !item.snippet.isEmpty {
                Button {
                    model.openHit(item.entry,text:item.jumpText,offset:item.rangeLocation)
                } label: {
                    Text(item.snippet)
                        .font(.editorial(12.5))
                        .foregroundStyle(Color.ink.opacity(0.62))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(.leading,12)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading,13)
        .padding(.trailing,linkAction != nil ? 4 : 13)
        .padding(.top,linkAction != nil ? 6 : 12)
        .padding(.bottom,(linkAction != nil && item.snippet.isEmpty) ? 6 : 12)
        .background(
            RoundedRectangle(cornerRadius:11,style:.continuous)
                .fill(ACPalette.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius:11,style:.continuous)
                .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
        )
    }
}
