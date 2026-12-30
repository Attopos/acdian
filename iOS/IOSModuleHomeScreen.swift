import SwiftUI
import UIKit

struct IOSLauncherView: View {
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    var searching: Binding<Bool>? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showHidden = false
    @State private var pullTriggered = false
    @State private var localSearching = false
    @State private var searchNames: [VaultEntry] = []
    @State private var searchHits: [AppModel.SearchHit] = []
    @FocusState private var searchFocused: Bool

    private var isSearching: Bool {
        searching?.wrappedValue ?? localSearching
    }

    var body: some View {
        let isCompact = sizeClass == .compact
        let present = model.presentModules
        let hidden = present.filter(\.hidden)
        let shown = present.filter { !$0.hidden || showHidden }
        let hasQuery = isSearching && !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        ZStack {
            PaperSurface()
            ScrollView {
                ZStack(alignment:.top) {
                    if !isSearching {
                        GeometryReader { geo in
                            let y = max(0,geo.frame(in:.named("launcherScroll")).minY)
                            let p = min(1,max(0,(y - 6) / 48))
                            let ready = p > 0.9
                            VStack(spacing:6) {
                                ACCharcoalIcon(glyph:.search,size:17,active:ready,tint:ready ? .rose : .muted)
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

                        VStack(alignment:.leading,spacing:isCompact ? 20 : 26) {
                            if hasQuery {
                                launcherSearchResults
                            } else {
                                frontispieceBody(shown:shown,hidden:hidden,isCompact:isCompact)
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
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { _ in
            guard model.selected == nil, model.activeModule == nil, !model.showingTrash else { return }
            openSearch()
        }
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

    private func frontispieceDateString(locale: Locale) -> String {
        let now = Date()
        let lang = locale.identifier.lowercased()
        let weekdayFmt = DateFormatter()
        weekdayFmt.locale = locale
        weekdayFmt.dateFormat = "EEEE"
        let weekday = weekdayFmt.string(from:now)
        let dateFmt = DateFormatter()
        if lang.hasPrefix("zh") {
            dateFmt.locale = Locale(identifier:"en_US_POSIX")
            dateFmt.dateFormat = "yyyy.MM.dd"
            return "\(dateFmt.string(from:now)) · \(weekday)"
        } else if lang.hasPrefix("es") {
            dateFmt.locale = locale
            dateFmt.dateFormat = "d MMM yyyy"
            return "\(dateFmt.string(from:now)) · \(weekday)".replacingOccurrences(of:".",with:"").uppercased()
        } else {
            dateFmt.locale = Locale(identifier:"en_US_POSIX")
            dateFmt.dateFormat = "MMM d, yyyy"
            return "\(dateFmt.string(from:now)) · \(weekday)".uppercased()
        }
    }

    private func launcherMasthead(isCompact: Bool) -> some View {
        VStack(alignment:.leading,spacing:isCompact ? 8 : 10) {
            HStack(spacing:7) {
                Rectangle()
                    .fill(Color.acPink)
                    .frame(width:4.5,height:4.5)
                Text(frontispieceDateString(locale:model.language.locale))
                    .font(ACFont.mono(10.5,weight:.medium))
                    .tracking(1.2)
                    .foregroundStyle(Color.ink.opacity(0.46))
            }

            Text("ACdian")
                .font(.editorial(isCompact ? 34 : 38,weight:.regular))
                .tracking(-0.7)
                .foregroundStyle(Color.ink)

            Rectangle()
                .fill(Color.ink.opacity(0.10))
                .frame(height:0.8)
                .padding(.top,4)
        }
    }

    @ViewBuilder
    private func frontispieceBody(shown: [PageModule], hidden: [PageModule], isCompact: Bool) -> some View {
        let featuredModules = Array(shown.filter { $0.kind == .pages && !$0.readOnly }.prefix(min(2,shown.count >= 3 ? 2 : 0)))
        let featuredIDs = Set(featuredModules.map(\.id))
        let directoryModules = shown.filter { !featuredIDs.contains($0.id) }
        let featuredColumns = [
            GridItem(.flexible(),spacing:14,alignment:.top),
            GridItem(.flexible(),spacing:14,alignment:.top)
        ]
        let directoryColumns = [
            GridItem(.flexible(),spacing:26),
            GridItem(.flexible(),spacing:26)
        ]

        VStack(alignment:.leading,spacing:isCompact ? 20 : 26) {
            launcherMasthead(isCompact:isCompact)

            if !featuredModules.isEmpty {
                if isCompact {
                    VStack(spacing:12) {
                        ForEach(Array(featuredModules.enumerated()),id:\.element.id) { idx, module in
                            IOSFeaturedDeskCard(
                                model:model,
                                module:module,
                                slotIndex:idx,
                                isCompact:true
                            ) {
                                moduleContextMenu(module)
                            }
                        }
                    }
                } else {
                    LazyVGrid(columns:featuredColumns,alignment:.leading,spacing:14) {
                        ForEach(Array(featuredModules.enumerated()),id:\.element.id) { idx, module in
                            IOSFeaturedDeskCard(
                                model:model,
                                module:module,
                                slotIndex:idx,
                                isCompact:false
                            ) {
                                moduleContextMenu(module)
                            }
                        }
                    }
                }
            }

            if !directoryModules.isEmpty {
                if isCompact {
                    VStack(spacing:0) {
                        ForEach(Array(directoryModules.enumerated()),id:\.element.id) { idx, module in
                            IOSFramelessDirectoryRow(
                                model:model,
                                module:module,
                                isCompact:true,
                                showTopRule:idx == 0 && !featuredModules.isEmpty
                            ) {
                                moduleContextMenu(module)
                            }
                        }
                    }
                } else {
                    LazyVGrid(columns:directoryColumns,alignment:.leading,spacing:0) {
                        ForEach(Array(directoryModules.enumerated()),id:\.element.id) { idx, module in
                            IOSFramelessDirectoryRow(
                                model:model,
                                module:module,
                                isCompact:false,
                                showTopRule:idx < 2 && !featuredModules.isEmpty
                            ) {
                                moduleContextMenu(module)
                            }
                        }
                    }
                }
            }

            frontispieceFooter(hasHidden:!hidden.isEmpty)
        }
        .padding(.bottom,isCompact ? 72 : 0)
    }

    private func frontispieceFooter(hasHidden: Bool) -> some View {
        let hiddenLabel = showHidden
            ? model.localized("收起已隐藏的模块")
            : model.localized("显示已隐藏的模块 (%@)","").replacingOccurrences(of:" ()",with:"")
        return HStack(alignment:.center,spacing:20) {
            Button { sheet = .module(nil) } label: {
                HStack(spacing:6) {
                    ACCharcoalIcon(glyph:.plus,size:14)
                    Text(model.localized("新建模块"))
                        .font(.editorial(14,weight:.regular))
                        .foregroundStyle(Color.ink.opacity(0.60))
                        .lineLimit(1)
                }
                .padding(.vertical,6)
                .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth:1.0,haptic:.light))
            .accessibilityLabel(model.localized("新建模块"))
            .accessibilityIdentifier("newModule")

            if hasHidden {
                Button {
                    withAnimation(.easeInOut(duration:0.16)) { showHidden.toggle() }
                } label: {
                    HStack(spacing:6) {
                        ACCharcoalIcon(glyph:showHidden ? .eyeOff : .eye,size:14,tint:.muted)
                        Text(hiddenLabel)
                            .font(.editorial(14,weight:.regular))
                            .foregroundStyle(Color.ink.opacity(0.56))
                            .lineLimit(1)
                    }
                    .padding(.vertical,6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.0,haptic:.light))
                .accessibilityLabel(hiddenLabel)
            }

            Spacer(minLength:0)
        }
        .padding(.top,2)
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
                ACCharcoalIcon(glyph:.search,size:15,active:searchFocused,tint:searchFocused ? .rose : .muted)
                TextField(model.localized("搜索"),text:$model.query)
                    .font(.editorial(15,weight:.regular))
                    .foregroundStyle(Color.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        ACCharcoalIcon(glyph:.close,size:11.5,tint:.muted)
                            .frame(width:24,height:24)
                            .background(Circle().fill(Color.ink.opacity(0.06)))
                            .contentShape(Circle())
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
                    ACCharcoalIcon(glyph:.close,size:13.5)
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
        if let searching {
            searching.wrappedValue = true
        } else {
            localSearching = true
        }
    }

    private func closeSearch() {
        searchFocused = false
        model.query = ""
        if let searching {
            searching.wrappedValue = false
        } else {
            localSearching = false
        }
        pullTriggered = false
    }
}

private struct IOSFeaturedDeskCard<MenuContent: View>: View {
    @ObservedObject var model: AppModel
    let module: PageModule
    let slotIndex: Int
    let isCompact: Bool
    @ViewBuilder let contextMenuContent: () -> MenuContent

    private func moduleKindString(_ module: PageModule) -> String {
        module.kind == .books ? "books" : (module.kind == .attachments ? "attachments" : "pages")
    }

    var body: some View {
        let isActive = !model.showingTrash && model.activeModuleID == module.id
        let spec = ACCutoutMotif.forModule(
            folder:module.folder,
            icon:module.icon,
            kindString:moduleKindString(module),
            index:slotIndex
        )
        let deskEntries = model.moduleDeskEntries(for:module,limit:isCompact ? 2 : 3)
        let cardShape = RoundedRectangle(cornerRadius:12,style:.continuous)
        let artShape = RoundedRectangle(cornerRadius:10,style:.continuous)

        VStack(alignment:.leading,spacing:11) {
            Button {
                model.enterModule(module.id)
            } label: {
                HStack(alignment:.center,spacing:12) {
                    ACCutoutArtView(motif:spec.motif,polarity:spec.polarity,cornerRadius:10,zoom:1.34)
                        .frame(width:40,height:40)
                        .overlay(artShape.strokeBorder(Color.ink.opacity(0.08),lineWidth:0.75))

                    Text(module.name)
                        .font(.editorial(isCompact ? 17 : 18,weight:.medium))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength:6)

                    ACCharcoalIcon(glyph:.arrowUpRight,size:13.5,tint:.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
            .accessibilityIdentifier("module-" + module.folder)

            Rectangle()
                .fill(Color.ink.opacity(0.075))
                .frame(height:0.65)

            VStack(alignment:.leading,spacing:2) {
                if deskEntries.isEmpty {
                    Button {
                        model.enterModule(module.id)
                    } label: {
                        HStack(spacing:6) {
                            Text(model.localized("打开"))
                                .font(.editorial(13.5,weight:.regular))
                                .foregroundStyle(Color.ink.opacity(0.40))
                            Spacer(minLength:0)
                        }
                        .frame(minHeight:32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(deskEntries) { item in
                        Button {
                            model.openModuleDeskEntry(item)
                        } label: {
                            HStack(alignment:.firstTextBaseline,spacing:8) {
                                Text(item.title)
                                    .font(.editorial(14,weight:.regular))
                                    .foregroundStyle(Color.ink.opacity(0.88))
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                Spacer(minLength:6)

                                if let meta = item.meta, !meta.isEmpty {
                                    Text(meta)
                                        .font(ACFont.tech(11))
                                        .foregroundStyle(Color.ink.opacity(0.42))
                                        .lineLimit(1)
                                        .fixedSize(horizontal:true,vertical:false)
                                }
                            }
                            .frame(minHeight:32)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.0,haptic:.light))
                    }
                }
            }
            .frame(minHeight:isCompact ? 32 : 96,alignment:.topLeading)
        }
        .padding(isCompact ? 15 : 17)
        .frame(maxWidth:.infinity,alignment:.topLeading)
        .background(cardShape.fill(ACPalette.surfaceCard))
        .overlay(
            cardShape.strokeBorder(
                isActive ? Color.acPink.opacity(0.42) : Color.ink.opacity(0.085),
                lineWidth:0.85
            )
        )
        .shadow(color:.black.opacity(0.02),radius:6,y:2)
        .opacity(module.hidden ? 0.45 : 1)
        .contextMenu { contextMenuContent() }
    }
}

private struct IOSFramelessDirectoryRow<MenuContent: View>: View {
    @ObservedObject var model: AppModel
    let module: PageModule
    let isCompact: Bool
    var showTopRule: Bool = false
    @ViewBuilder let contextMenuContent: () -> MenuContent

    private func moduleKindString(_ module: PageModule) -> String {
        module.kind == .books ? "books" : (module.kind == .attachments ? "attachments" : "pages")
    }

    var body: some View {
        let isActive = !model.showingTrash && model.activeModuleID == module.id
        let glyph = ACCharcoalGlyph.forModule(
            folder:module.folder,
            icon:module.icon,
            kindString:moduleKindString(module)
        )
        let preview = model.moduleLatestPreview(for:module)

        Button {
            model.enterModule(module.id)
        } label: {
            HStack(alignment:.center,spacing:11) {
                ACCharcoalIcon(glyph:glyph,size:16.5,active:isActive)
                    .frame(width:20,alignment:.center)

                Text(module.name)
                    .font(.editorial(15.5,weight:.medium))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .layoutPriority(1)

                Spacer(minLength:8)

                if let preview, !preview.isEmpty {
                    Text(preview)
                        .font(.system(size:12))
                        .foregroundStyle(Color.ink.opacity(0.42))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if isCompact {
                    ACCharcoalIcon(glyph:.chevronRight,size:11.5,tint:.muted)
                }
            }
            .frame(minHeight:48)
            .frame(maxWidth:.infinity,alignment:.leading)
            .overlay(alignment:.top) {
                if showTopRule {
                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height:0.65)
                }
            }
            .overlay(alignment:.bottom) {
                Rectangle()
                    .fill(Color.ink.opacity(0.08))
                    .frame(height:0.65)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.0,haptic:.light))
        .opacity(module.hidden ? 0.45 : 1)
        .contextMenu { contextMenuContent() }
        .accessibilityIdentifier("module-" + module.folder)
    }
}

struct IOSModuleHomeView: View {
    @ObservedObject var model: AppModel
    let module: PageModule
    @Binding var sheet: EditorSheet?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showFindBar = false
    @State private var findQuery = ""
    @FocusState private var findFocused: Bool

    private static let rowDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.dateFormat = "MMM d"
        return f
    }()

    private struct FolderSection: Identifiable {
        let name: String
        let nextPath: String
        let pages: [VaultEntry]
        var id: String { nextPath }
    }

    private func openFindBar() {
        withAnimation(ACMotion.silk) { showFindBar = true }
        DispatchQueue.main.async { findFocused = true }
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            findQuery = ""
        }
        findFocused = false
    }

    var body: some View {
        let prefix = module.folder + "/"
        let moduleSpec = ACCutoutMotif.forModule(folder:module.folder,icon:module.icon,kindString:"pages")
        let sorted: [VaultEntry] = model.memo("ios.sorted:" + module.folder) {
            (model.index?.files ?? [])
                .filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" }
                .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        }
        let validFolders: Set<String> = model.memo("ios.folders:\(module.folder):\(model.indexGeneration)") {
            buildValidFolders(pages:sorted,prefix:prefix)
        }
        let activeSection: String? = {
            guard let raw = model.activeSectionPath?.trimmingCharacters(in:CharacterSet(charactersIn:"/ ")),
                  !raw.isEmpty,
                  validFolders.contains(raw) else {
                return nil
            }
            return raw
        }()
        let sectionParts = activeSection?.split(separator:"/").map(String.init) ?? []
        let mastheadTitle = sectionParts.last ?? module.name
        let mastheadBreadcrumb: String? = sectionParts.isEmpty
            ? nil
            : ([module.name] + sectionParts.dropLast()).joined(separator:" / ")
        let parentSectionPath: String? = sectionParts.count > 1
            ? sectionParts.dropLast().joined(separator:"/")
            : nil
        let topSections = model.moduleFirstLevelSections(for:module)
        let scopeFolder = activeSection.map { module.folder + "/" + $0 } ?? module.folder
        let scopePrefix = scopeFolder + "/"
        let explicitFolderOrder: [String]? = model.memo("ios.folderOrder:" + scopeFolder) {
            guard let root = model.index?.root else { return nil }
            return PageOrganizer.loadOrder(root:root)[scopeFolder]
        }
        let findNeedle = showFindBar ? AppModel.searchFold(findQuery.trimmingCharacters(in:.whitespacesAndNewlines)) : ""
        let scopedPages = sorted.filter { $0.relativePath.hasPrefix(scopePrefix) }
        let visible = findNeedle.isEmpty
            ? scopedPages
            : scopedPages.filter {
                AppModel.searchFold(AppModel.editableName($0)).contains(findNeedle)
                    || AppModel.searchFold($0.relativePath).contains(findNeedle)
            }
        let grouped = groupVisiblePages(
            visible,
            scopePrefix:scopePrefix,
            activeSection:activeSection,
            explicitOrder:explicitFolderOrder
        )

        return GeometryReader { viewport in
            let vw = viewport.size.width
            let vh = viewport.size.height
            let isCompact = sizeClass == .compact || vw < 680
            let colWidth: CGFloat = isCompact ? max(240,vw - 40) : min(max(340,vw - 88),780)
            let textLeft: CGFloat = isCompact ? 20 : max(36,((vw - colWidth) / 2).rounded(.down))

            ZStack(alignment:.topLeading) {
                PaperSurface()

                ScrollView {
                    VStack(alignment:.leading,spacing:isCompact ? 20 : 26) {
                        ACEditorialMasthead(
                            title:mastheadTitle,
                            breadcrumb:mastheadBreadcrumb,
                            motif:moduleSpec.motif,
                            compact:isCompact,
                            onClearBreadcrumb:{
                                withAnimation(ACMotion.silk) { model.activeSectionPath = parentSectionPath }
                            }
                        )

                        if visible.isEmpty {
                            if findNeedle.isEmpty && !module.readOnly {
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
                            VStack(alignment:.leading,spacing:isCompact ? 22 : 26) {
                                if !grouped.direct.isEmpty {
                                    LazyVStack(alignment:.leading,spacing:0) {
                                        ForEach(grouped.direct) { page in
                                            journalPageRow(page)
                                        }
                                    }
                                }

                                ForEach(grouped.sections) { section in
                                    VStack(alignment:.leading,spacing:4) {
                                        sectionHeader(section)
                                        LazyVStack(alignment:.leading,spacing:0) {
                                            ForEach(section.pages) { page in
                                                journalPageRow(page)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(width:colWidth,alignment:.leading)
                    .padding(.leading,textLeft)
                    .padding(.top,(isCompact ? 18 : 38) + (showFindBar ? 54 : 0))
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
                .scrollDismissesKeyboard(.interactively)
            }
            .overlay(alignment:isCompact ? .top : .topTrailing) {
                if showFindBar {
                    ACFloatingFindBar(
                        query:$findQuery,
                        placeholder:model.localized("在页面中查找"),
                        matchCount:visible.count,
                        isFocused:$findFocused,
                        onSubmit:{
                            if let first = visible.first { model.open(first) }
                        },
                        onClose:closeFindBar
                    )
                    .padding(.top,isCompact ? 10 : 14)
                    .padding(.horizontal,20)
                    .transition(.move(edge:.top).combined(with:.opacity))
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement:.topBarTrailing) {
                if !topSections.isEmpty {
                    Menu {
                        Button {
                            withAnimation(ACMotion.silk) { model.activeSectionPath = nil }
                        } label: {
                            if activeSection == nil {
                                Label(model.localized("全部"),systemImage:"checkmark")
                            } else {
                                Text(model.localized("全部"))
                            }
                        }
                        Divider()
                        ForEach(topSections) { sec in
                            let isCurrent = activeSection == sec.key || activeSection?.hasPrefix(sec.key + "/") == true
                            Button {
                                withAnimation(ACMotion.silk) { model.activeSectionPath = sec.key }
                            } label: {
                                if isCurrent {
                                    Label(sec.title,systemImage:"checkmark")
                                } else {
                                    Text(sec.title)
                                }
                            }
                        }
                    } label: {
                        ACCharcoalIcon(
                            glyph:.outline,
                            size:16.5,
                            active:activeSection != nil,
                            tint:activeSection != nil ? .rose : .ink
                        )
                    }
                    .accessibilityLabel(model.localized("筛选"))
                    .accessibilityIdentifier("moduleSectionMenu")
                }

                Button {
                    if showFindBar { closeFindBar() } else { openFindBar() }
                } label: {
                    ACCharcoalIcon(glyph:.search,size:16.5,active:showFindBar,tint:showFindBar ? .rose : .ink)
                }
                .accessibilityLabel(model.localized("在页面中查找"))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { _ in
            guard model.selected == nil,
                  !model.showingTrash,
                  model.activeModule?.id == module.id,
                  model.activeModule?.home == nil else { return }
            openFindBar()
        }
        .onChange(of:module.id) { _, _ in
            showFindBar = false
            findQuery = ""
            findFocused = false
        }
    }

    private func sectionHeader(_ section: FolderSection) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(ACMotion.silk) {
                model.activeSectionPath = section.nextPath
            }
        } label: {
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text(section.name)
                    .font(.editorial(13,weight:.semibold))
                    .foregroundStyle(Color.acPink)
                Spacer(minLength:6)
            }
            .padding(.top,4)
            .padding(.bottom,4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func journalPageRow(_ page: VaultEntry) -> some View {
        let author = page.ext == "md" ? model.author(for:page.relativePath) : nil
        let cleanAuthor = (author?.isEmpty == false) ? author : nil
        let meta = cleanAuthor ?? page.modified.map { Self.rowDateFormatter.string(from:$0) }
        let readOnly = model.isReadOnly(page.relativePath)
        return IOSEditorialJournalRow(
            model:model,
            entry:page,
            title:AppModel.editableName(page),
            meta:meta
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

    private func groupVisiblePages(
        _ pages: [VaultEntry],
        scopePrefix: String,
        activeSection: String?,
        explicitOrder: [String]?
    ) -> (direct: [VaultEntry], sections: [FolderSection]) {
        var direct: [VaultEntry] = []
        var order: [String] = []
        var buckets: [String:[VaultEntry]] = [:]

        for page in pages {
            guard page.relativePath.hasPrefix(scopePrefix) else { continue }
            let tail = String(page.relativePath.dropFirst(scopePrefix.count))
            let comps = tail.split(separator:"/").map(String.init)
            if comps.count <= 1 {
                direct.append(page)
            } else {
                let child = comps[0]
                if buckets[child] == nil {
                    order.append(child)
                }
                buckets[child,default:[]].append(page)
            }
        }

        let orderedFolders = PageOrganizer.arrange(order,names:explicitOrder,name:{ $0 })
        let sections: [FolderSection] = orderedFolders.compactMap { child in
            guard let list = buckets[child], !list.isEmpty else { return nil }
            let nextPath = activeSection.map { $0 + "/" + child } ?? child
            return FolderSection(name:child,nextPath:nextPath,pages:list)
        }
        return (direct, sections)
    }

    private func buildValidFolders(pages: [VaultEntry], prefix: String) -> Set<String> {
        var result = Set<String>()
        for page in pages where page.relativePath.hasPrefix(prefix) {
            let tail = String(page.relativePath.dropFirst(prefix.count))
            let parts = tail.split(separator:"/").dropLast().map(String.init)
            var acc = ""
            for part in parts {
                acc = acc.isEmpty ? part : acc + "/" + part
                result.insert(acc)
            }
        }
        func collectDirectories(_ entries: [VaultEntry]) {
            for entry in entries where entry.isDirectory {
                if entry.relativePath.hasPrefix(prefix) {
                    let sub = String(entry.relativePath.dropFirst(prefix.count))
                    if !sub.isEmpty { result.insert(sub) }
                }
                if entry.relativePath == module.folder || entry.relativePath.hasPrefix(prefix),
                   let kids = entry.children {
                    collectDirectories(kids)
                }
            }
        }
        if let entries = model.index?.entries {
            collectDirectories(entries)
        }
        return result
    }
}

struct IOSEditorialJournalRow: View {
    @ObservedObject var model: AppModel
    let entry: VaultEntry
    let title: String
    var meta: String? = nil
    let onOpen: () -> Void
    @State private var asyncTLDR: String?
    @State private var checkedKey: String?

    private var taskKey: String {
        "\(entry.id)|\(entry.modified?.timeIntervalSince1970 ?? 0)"
    }

    private var resolvedTLDR: String? {
        if let cached = model.cachedExplicitTLDR(for:entry.relativePath), !cached.isEmpty {
            return cached
        }
        if checkedKey == taskKey, let asyncTLDR, !asyncTLDR.isEmpty {
            return asyncTLDR
        }
        return nil
    }

    var body: some View {
        let tldr = resolvedTLDR
        Button(action:onOpen) {
            VStack(alignment:.leading,spacing:4) {
                HStack(alignment:.firstTextBaseline,spacing:12) {
                    Text(title)
                        .font(.editorial(15.5,weight:tldr != nil ? .medium : .regular))
                        .foregroundStyle(Color.ink.opacity(0.92))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength:8)
                    if let meta, !meta.isEmpty {
                        Text(meta)
                            .font(.system(size:12,weight:.regular))
                            .foregroundStyle(Color.ink.opacity(0.44))
                            .lineLimit(1)
                            .fixedSize(horizontal:true,vertical:false)
                    }
                }
                if let tldr {
                    Text(tldr)
                        .font(.system(size:12.5,weight:.regular))
                        .foregroundStyle(Color.ink.opacity(0.52))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.vertical,11)
            .frame(maxWidth:.infinity,alignment:.leading)
            .overlay(alignment:.bottom) {
                Rectangle()
                    .fill(Color.ink.opacity(0.075))
                    .frame(height:0.65)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
        .task(id:taskKey) {
            let key = taskKey
            guard entry.ext == "md" else {
                asyncTLDR = nil
                checkedKey = key
                return
            }
            if let cached = model.cachedExplicitTLDR(for:entry.relativePath) {
                asyncTLDR = cached
                checkedKey = key
                return
            }
            let url = entry.url
            let loaded = await Task.detached(priority:.utility) {
                AppModel.loadExplicitTLDR(at:url)
            }.value
            guard !Task.isCancelled else { return }
            asyncTLDR = loaded
            checkedKey = key
        }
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
                                        ACCharcoalIcon(glyph:.link,size:13,tint:.rose)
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
                                            ACCharcoalIcon(glyph:showUnlinked ? .chevronDown : .chevronRight,size:11.5,tint:.muted)
                                            ACCharcoalIcon(glyph:.link,size:13,tint:.rose)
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
                                ACCharcoalIcon(glyph:.link,size:13.5,tint:.onAccent)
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
