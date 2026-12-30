import SwiftUI
import UIKit

struct IOSLauncherView: View {
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    var searching: Binding<Bool>? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showHidden = false
    @State private var pullTriggered = false
    @State private var commandText = ""
    @State private var clipConfirmed = false
    @State private var searchNames: [VaultEntry] = []
    @State private var searchHits: [AppModel.SearchHit] = []
    @FocusState private var searchFocused: Bool

    private var isSearching: Bool {
        searching?.wrappedValue ?? false
    }

    private func submitLauncherCommand() {
        let trimmed = commandText.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if IOSInlineCommandBar.looksLikeClipPayload(trimmed) {
            model.clipInput(trimmed,folder:ShareClipConstants.inboxFolder)
            commandText = ""
            UIImpactFeedbackGenerator(style:.light).impactOccurred()
            withAnimation(ACMotion.gentle) { clipConfirmed = true }
            DispatchQueue.main.asyncAfter(deadline:.now() + 1.2) {
                withAnimation(ACMotion.gentle) { clipConfirmed = false }
            }
            return
        }
        let needle = AppModel.searchFold(trimmed)
        let files = (model.index?.files ?? []).filter { $0.ext == "md" }
        if let hit = files
            .filter({ AppModel.searchFold(AppModel.editableName($0)).contains(needle) || AppModel.searchFold($0.relativePath).contains(needle) })
            .sorted(by:{ ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) })
            .first {
            commandText = ""
            model.open(hit)
        } else {
            model.query = trimmed
            commandText = ""
            openSearch()
        }
    }

    var body: some View {
        let isCompact = sizeClass == .compact
        let columns = [
            GridItem(.flexible(),spacing:14,alignment:.top),
            GridItem(.flexible(),spacing:14,alignment:.top),
            GridItem(.flexible(),spacing:14,alignment:.top)
        ]
        let present = model.presentModules
        let hidden = present.filter(\.hidden)
        let baseShown = present.filter { !$0.hidden || showHidden }
        let trimmedCmd = commandText.trimmingCharacters(in:.whitespacesAndNewlines)
        let cmdNeedle = IOSInlineCommandBar.looksLikeClipPayload(trimmedCmd) ? "" : AppModel.searchFold(trimmedCmd)
        let shown = cmdNeedle.isEmpty
            ? baseShown
            : baseShown.filter { AppModel.searchFold($0.name).contains(cmdNeedle) || AppModel.searchFold($0.folder).contains(cmdNeedle) }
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

                        VStack(alignment:.leading,spacing:isCompact ? 18 : 24) {
                            if hasQuery {
                                launcherSearchResults
                            } else if isCompact {
                                compactLauncherBody(shown:shown,hidden:hidden,cmdNeedle:cmdNeedle)
                            } else {
                                VStack(alignment:.leading,spacing:16) {
                                    launcherMasthead(isCompact:false)
                                    IOSInlineCommandBar(
                                        text:$commandText,
                                        placeholder:model.localized("搜索笔记，或粘贴链接剪藏…"),
                                        confirmed:clipConfirmed,
                                        onSubmit:submitLauncherCommand
                                    )
                                }

                                LazyVGrid(columns:columns,alignment:.leading,spacing:16) {
                                    ForEach(Array(shown.enumerated()),id:\.element.id) { idx, module in
                                        regularModuleCard(module:module,slotIndex:idx)
                                    }

                                    if cmdNeedle.isEmpty {
                                        addModuleTile(height:146)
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
        HStack(alignment:.center,spacing:11) {
            Text("ACdian")
                .font(.editorial(isCompact ? 32 : 36,weight:.regular))
                .tracking(-0.6)
                .foregroundStyle(Color.ink)
            ACMastheadMotif()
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

    private func regularModuleCard(module: PageModule, slotIndex: Int) -> some View {
        let isActive = model.activeModuleID == module.id
        let spec = ACCutoutMotif.forModule(folder:module.folder,icon:module.icon,index:slotIndex)
        return Button {
            model.enterModule(module.id)
        } label: {
            VStack(alignment:.leading,spacing:0) {
                ACCutoutArtView(motif:spec.motif,polarity:spec.polarity)
                    .frame(height:100)
                    .frame(maxWidth:.infinity)

                HStack(spacing:8) {
                    Text(module.name)
                        .font(.editorial(15.5,weight:.semibold))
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
                .padding(.horizontal,14)
                .frame(height:46)
                .frame(maxWidth:.infinity,alignment:.leading)
                .background(ACPalette.surfaceCard)
            }
            .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
            .overlay(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .strokeBorder(isActive ? Color.acPink.opacity(0.42) : Color.ink.opacity(0.085),lineWidth:0.85)
            )
            .shadow(color:.black.opacity(0.03),radius:8,y:2)
            .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
        .opacity(module.hidden ? 0.45 : 1)
        .contextMenu { moduleContextMenu(module) }
        .accessibilityIdentifier("module-" + module.folder)
    }

    @ViewBuilder
    private func compactLauncherBody(shown: [PageModule], hidden: [PageModule], cmdNeedle: String) -> some View {
        let gridColumns = [
            GridItem(.flexible(),spacing:12,alignment:.top),
            GridItem(.flexible(),spacing:12,alignment:.top)
        ]
        VStack(alignment:.leading,spacing:16) {
            VStack(alignment:.leading,spacing:14) {
                launcherMasthead(isCompact:true)
                IOSInlineCommandBar(
                    text:$commandText,
                    placeholder:model.localized("搜索笔记，或粘贴链接剪藏…"),
                    confirmed:clipConfirmed,
                    onSubmit:submitLauncherCommand
                )
            }

            LazyVGrid(columns:gridColumns,spacing:12) {
                ForEach(Array(shown.enumerated()),id:\.element.id) { idx, module in
                    let isActive = model.activeModuleID == module.id
                    let spec = ACCutoutMotif.forModule(folder:module.folder,icon:module.icon,index:idx)
                    Button {
                        model.enterModule(module.id)
                    } label: {
                        VStack(alignment:.leading,spacing:0) {
                            ACCutoutArtView(motif:spec.motif,polarity:spec.polarity)
                                .frame(height:82)
                                .frame(maxWidth:.infinity)

                            HStack(spacing:6) {
                                Text(module.name)
                                    .font(.editorial(14.5,weight:.semibold))
                                    .foregroundStyle(Color.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.86)
                                Spacer(minLength:2)
                                if isActive {
                                    Circle()
                                        .fill(Color.acPink)
                                        .frame(width:5.5,height:5.5)
                                }
                            }
                            .padding(.horizontal,12)
                            .frame(height:42)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background(ACPalette.surfaceCard)
                        }
                        .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                .strokeBorder(isActive ? Color.acPink.opacity(0.42) : Color.ink.opacity(0.085),lineWidth:0.85)
                        )
                        .shadow(color:.black.opacity(0.03),radius:7,y:2)
                        .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                    .opacity(module.hidden ? 0.45 : 1)
                    .contextMenu { moduleContextMenu(module) }
                    .accessibilityIdentifier("module-" + module.folder)
                }

                if cmdNeedle.isEmpty {
                    addModuleTile(height:124)
                }
            }

            if !hidden.isEmpty && cmdNeedle.isEmpty {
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

struct IOSInlineCommandBar: View {
    @Binding var text: String
    let placeholder: String
    var confirmed: Bool = false
    let onSubmit: () -> Void
    @FocusState private var focused: Bool

    static func looksLikeClipPayload(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return s.hasPrefix("http://") || s.hasPrefix("https://") || s.contains("https://mp.weixin.qq.com")
    }

    var body: some View {
        let hasText = !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        HStack(spacing:8) {
            TextField(placeholder,text:$text)
                .font(.system(size:14,weight:.regular))
                .foregroundStyle(Color.ink)
                .focused($focused)
                .submitLabel(.go)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit(onSubmit)

            if hasText {
                Button {
                    text = ""
                } label: {
                    Image(systemName:"xmark")
                        .font(.system(size:9.5,weight:.bold))
                        .foregroundStyle(Color.ink.opacity(0.46))
                        .frame(width:22,height:22)
                        .background(Circle().fill(Color.ink.opacity(0.06)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }

            if confirmed {
                ACBrushCheckView(size:18,animated:true)
                    .frame(width:29,height:29)
            } else {
                Button(action:onSubmit) {
                    Image(systemName:"arrow.up")
                        .font(.system(size:12,weight:.bold))
                        .foregroundStyle(ACPalette.onAccent)
                        .frame(width:29,height:29)
                        .background(Circle().fill(Color.acPink.opacity(hasText ? 1.0 : 0.72)))
                        .contentShape(Circle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
            }
        }
        .padding(.leading,15)
        .padding(.trailing,7)
        .frame(height:43)
        .background(Capsule(style:.continuous).fill(ACPalette.surfaceCard))
        .overlay(
            Capsule(style:.continuous)
                .strokeBorder(focused ? Color.acPink.opacity(0.42) : Color.ink.opacity(0.10),lineWidth:0.85)
        )
    }
}

struct IOSFeaturedExcerptCard: View {
    @ObservedObject var model: AppModel
    let entry: VaultEntry?
    let title: String
    var tag: String? = nil
    var dateText: String? = nil
    var byline: String? = nil
    var motif: ACCutoutMotif = .quoteFolio
    var polarity: ACCutoutPolarity = .whiteOnRose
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
        let cleanTag = (tag?.isEmpty == false) ? tag : nil
        let cleanDate = (dateText?.isEmpty == false) ? dateText : nil
        let eyebrow: String? = {
            switch (cleanTag, cleanDate) {
            case let (.some(t), .some(d)): return "\(t.uppercased()) · \(d)"
            case let (.some(t), .none): return t.uppercased()
            case let (.none, .some(d)): return d
            case (.none, .none): return nil
            }
        }()
        let footerText: String? = {
            if let b = byline, !b.isEmpty { return b }
            return resolvedExcerpt
        }()

        Button(action:action) {
            VStack(alignment:.leading,spacing:0) {
                ACCutoutArtView(motif:motif,polarity:polarity)
                    .frame(height:isCompact ? 96 : 114)
                    .frame(maxWidth:.infinity)

                VStack(alignment:.leading,spacing:5) {
                    if let eyebrow {
                        Text(eyebrow)
                            .font(.system(size:10,weight:.semibold))
                            .tracking(0.45)
                            .foregroundStyle(Color.ink.opacity(0.46))
                            .lineLimit(1)
                    }
                    Text(title)
                        .font(.editorial(isCompact ? 15 : 15.5,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .lineSpacing(1.5)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength:2)
                    if let footerText {
                        Text(footerText)
                            .font(.system(size:11.5,weight:.regular))
                            .foregroundStyle(Color.ink.opacity(0.48))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .padding(.horizontal,13)
                .padding(.top,11)
                .padding(.bottom,13)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                .background(ACPalette.surfaceCard)
            }
            .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
            .overlay(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .strokeBorder(Color.ink.opacity(0.085),lineWidth:0.85)
            )
            .shadow(color:.black.opacity(0.03),radius:8,y:2)
            .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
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
                AppModel.loadHeadExcerpt(at:url,maxChars:120)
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
    @State private var commandText = ""
    @State private var clipConfirmed = false

    private static let cardDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.dateFormat = "MMM d"
        return f
    }()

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

    private func submitModuleCommand(visible: [VaultEntry]) {
        let trimmed = commandText.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if IOSInlineCommandBar.looksLikeClipPayload(trimmed) {
            let folder = module.readOnly ? ShareClipConstants.inboxFolder : module.folder
            model.clipInput(trimmed,folder:folder)
            commandText = ""
            UIImpactFeedbackGenerator(style:.light).impactOccurred()
            withAnimation(ACMotion.gentle) { clipConfirmed = true }
            DispatchQueue.main.asyncAfter(deadline:.now() + 1.2) {
                withAnimation(ACMotion.gentle) { clipConfirmed = false }
            }
            return
        }
        if let first = visible.first {
            commandText = ""
            model.open(first)
        }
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
        let trimmedCmd = commandText.trimmingCharacters(in:.whitespacesAndNewlines)
        let cmdNeedle = IOSInlineCommandBar.looksLikeClipPayload(trimmedCmd) ? "" : AppModel.searchFold(trimmedCmd)
        let catVisible = sorted.filter { page in
            guard let activeTop else { return true }
            let parts = pageParts(page,prefix:prefix)
            guard parts.first == activeTop else { return false }
            guard let activeSub else { return true }
            return parts.count > 1 && parts.dropFirst().joined(separator:" / ") == activeSub
        }
        let visible = cmdNeedle.isEmpty
            ? catVisible
            : catVisible.filter {
                AppModel.searchFold(AppModel.editableName($0)).contains(cmdNeedle)
                    || AppModel.searchFold($0.relativePath).contains(cmdNeedle)
            }

        return GeometryReader { viewport in
            let vw = viewport.size.width
            let vh = viewport.size.height
            let isCompact = sizeClass == .compact || vw < 680
            let colWidth: CGFloat = isCompact ? max(240,vw - 40) : min(max(340,vw - 88),780)
            let textLeft: CGFloat = isCompact ? 20 : max(36,((vw - colWidth) / 2).rounded(.down))
            let maxFeatured = (cmdNeedle.isEmpty && visible.count >= 2) ? min(3, visible.count) : 0
            let featuredPages = Array(visible.prefix(maxFeatured))
            let featuredIDs = Set(featuredPages.map(\.id))
            let remainingPages = visible.filter { !featuredIDs.contains($0.id) }
            let artSpecs = resolveCardSpecs(for:featuredPages,prefix:prefix)

            ZStack(alignment:.topLeading) {
                PaperSurface()

                ScrollView {
                    VStack(alignment:.leading,spacing:isCompact ? 18 : 24) {
                        VStack(alignment:.leading,spacing:14) {
                            HStack(alignment:.center,spacing:11) {
                                Text(activeSub ?? activeTop ?? module.name)
                                    .font(.editorial(isCompact ? 30 : 34,weight:.regular))
                                    .tracking(-0.6)
                                    .foregroundStyle(Color.ink)
                                    .lineLimit(1)
                                ACMastheadMotif()
                                Spacer(minLength:8)
                            }

                            IOSInlineCommandBar(
                                text:$commandText,
                                placeholder:model.localized("搜索笔记，或粘贴链接剪藏…"),
                                confirmed:clipConfirmed
                            ) {
                                submitModuleCommand(visible:visible)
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
                        }

                        if visible.isEmpty {
                            if cmdNeedle.isEmpty && !module.readOnly {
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
                                    ScrollView(.horizontal,showsIndicators:false) {
                                        HStack(alignment:.top,spacing:12) {
                                            ForEach(Array(featuredPages.enumerated()),id:\.element.id) { idx, page in
                                                featuredCard(for:page,prefix:prefix,artSpec:artSpecs[idx],isCompact:true)
                                                    .frame(width:min(242,max(204,colWidth * 0.72)),height:196)
                                            }
                                        }
                                        .padding(.vertical,2)
                                    }
                                    .scrollClipDisabled()
                                } else {
                                    HStack(alignment:.top,spacing:14) {
                                        ForEach(Array(featuredPages.enumerated()),id:\.element.id) { idx, page in
                                            featuredCard(for:page,prefix:prefix,artSpec:artSpecs[idx],isCompact:false)
                                        }
                                    }
                                    .fixedSize(horizontal:false,vertical:true)
                                }
                            }

                            if !remainingPages.isEmpty {
                                LazyVStack(alignment:.leading,spacing:0) {
                                    ForEach(remainingPages) { page in
                                        modulePageRow(page,prefix:prefix,activeTop:activeTop,activeSub:activeSub,accent:accent)
                                    }
                                }
                            }
                        }
                    }
                    .frame(width:colWidth,alignment:.leading)
                    .padding(.leading,textLeft)
                    .padding(.top,isCompact ? 18 : 38)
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
        }
        .onChange(of:module.id) { _, _ in
            selectedTop = nil
            selectedSub = nil
            commandText = ""
        }
    }

    private func resolveCardSpecs(for pages: [VaultEntry], prefix: String) -> [(motif: ACCutoutMotif, polarity: ACCutoutPolarity)] {
        var used = Set<ACCutoutMotif>()
        return pages.enumerated().map { idx, page in
            let tag = pageParts(page,prefix:prefix).first
            return ACCutoutMotif.forFeaturedCard(path:page.relativePath,tag:tag,slot:idx,used:&used)
        }
    }

    private func featuredCard(for page: VaultEntry, prefix: String, artSpec: (motif: ACCutoutMotif, polarity: ACCutoutPolarity), isCompact: Bool) -> some View {
        let parts = pageParts(page,prefix:prefix)
        let subtag = parts.first
        let dateText = page.modified.map { Self.cardDateFormatter.string(from:$0).uppercased() }
        let author = page.ext == "md" ? model.author(for:page.relativePath) : nil
        let readOnly = model.isReadOnly(page.relativePath)
        return IOSFeaturedExcerptCard(
            model:model,
            entry:page,
            title:AppModel.editableName(page),
            tag:subtag,
            dateText:dateText,
            byline:author,
            motif:artSpec.motif,
            polarity:artSpec.polarity,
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

    private func filterPill(title: String, active: Bool, compact: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(title)
                .font(.system(size:compact ? 12 : 12.5,weight:active ? .semibold : .medium))
                .foregroundStyle(compact ? (active ? Color.acPink : Color.ink.opacity(0.68)) : (active ? Color.canvas : Color.ink.opacity(0.72)))
                .padding(.horizontal,compact ? 11 : 13.5)
                .padding(.vertical,compact ? 5.5 : 6.5)
                .background(
                    Capsule(style:.continuous)
                        .fill(compact ? (active ? Color.acPink.opacity(0.14) : Color.ink.opacity(0.04)) : (active ? Color.ink : ACPalette.surfaceCard))
                )
                .contentShape(Capsule(style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.2,haptic:nil))
    }

    private func modulePageRow(_ page: VaultEntry, prefix: String, activeTop: String?, activeSub: String?, accent: Color) -> some View {
        let parts = pageParts(page,prefix:prefix)
        let cat: String? = {
            if activeSub != nil { return nil }
            if activeTop != nil {
                return parts.count > 1 ? parts.dropFirst().joined(separator:" / ") : nil
            }
            return parts.first
        }()
        let author: String? = page.ext == "md" ? model.author(for:page.relativePath) : nil
        let meta: String? = {
            let c = (cat?.isEmpty == false) ? cat : nil
            let a = (author?.isEmpty == false) ? author : nil
            switch (c, a) {
            case let (.some(cv), .some(av)): return "\(cv) · \(av)"
            case let (.some(cv), .none): return cv
            case let (.none, .some(av)): return av
            case (.none, .none): return nil
            }
        }()
        let readOnly = model.isReadOnly(page.relativePath)
        return IOSEditorialIndexRow(title:AppModel.editableName(page),byline:meta,accent:accent) {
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
}

struct IOSEditorialIndexRow: View {
    let title: String
    var byline: String? = nil
    let accent: Color
    let onOpen: () -> Void

    var body: some View {
        Button(action:onOpen) {
            HStack(alignment:.firstTextBaseline,spacing:12) {
                Text(title)
                    .font(.editorial(15,weight:.regular))
                    .foregroundStyle(Color.ink.opacity(0.90))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength:8)
                if let byline, !byline.isEmpty {
                    Text(byline)
                        .font(.system(size:12,weight:.regular))
                        .foregroundStyle(Color.ink.opacity(0.44))
                        .lineLimit(1)
                        .fixedSize(horizontal:true,vertical:false)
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
