import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct PaletteKeyHandler: NSViewRepresentable {
    var isActive: Bool = true
    let onDown: (() -> Void)?
    let onUp: (() -> Void)?
    let onReturn: () -> Void
    let onEscape: () -> Void
    var onTab: (() -> Void)? = nil
    var submitOnPlainReturnOnly: Bool = false

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        updateHandlers(view)
        return view
    }

    func updateNSView(_ nsView: Probe, context: Context) {
        updateHandlers(nsView)
    }

    static func dismantleNSView(_ nsView: Probe, coordinator: ()) {
        nsView.remove()
    }

    private func updateHandlers(_ view: Probe) {
        view.onDown = onDown
        view.onUp = onUp
        view.onReturn = onReturn
        view.onEscape = onEscape
        view.onTab = onTab
        view.submitOnPlainReturnOnly = submitOnPlainReturnOnly
        view.setActive(isActive)
    }

    final class Probe: NSView {
        var onDown: (() -> Void)?
        var onUp: (() -> Void)?
        var onReturn: (() -> Void)?
        var onEscape: (() -> Void)?
        var onTab: (() -> Void)?
        var submitOnPlainReturnOnly = false
        private var active = true
        private var monitor: Any?

        func setActive(_ value: Bool) {
            active = value
            if active && window != nil { install() }
            else if !active { remove() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil && active { install() } else { remove() }
        }

        private func install() {
            guard monitor == nil, active else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self, self.active, self.window?.isKeyWindow == true else { return event }
                if let tv = self.window?.firstResponder as? NSTextView, tv.hasMarkedText() { return event }
                let mods = event.modifierFlags.intersection([.command,.control])
                guard mods.isEmpty else { return event }
                switch event.keyCode {
                case 125:
                    if let onDown = self.onDown {
                        onDown()
                        return nil
                    }
                    return event
                case 126:
                    if let onUp = self.onUp {
                        onUp()
                        return nil
                    }
                    return event
                case 36, 76:
                    if self.submitOnPlainReturnOnly,
                       !event.modifierFlags.intersection([.shift,.option]).isEmpty {
                        return event
                    }
                    self.onReturn?()
                    return nil
                case 53:
                    self.onEscape?()
                    return nil
                case 48:
                    if let onTab = self.onTab {
                        onTab()
                        return nil
                    }
                    return event
                default:
                    return event
                }
            }
        }

        func remove() {
            if let m = monitor { NSEvent.removeMonitor(m) }
            monitor = nil
        }

        deinit { remove() }
    }
}

extension Text {
    static func highlighted(_ text: String, needle: String, opacity: Double = 0.28, foreground: Color? = nil) -> Text {
        var value = AttributedString(text)
        let clean = needle.trimmingCharacters(in:.whitespacesAndNewlines)
        if !clean.isEmpty, let range = value.range(of:clean,options:[.caseInsensitive,.diacriticInsensitive]) {
            value[range].backgroundColor = (foreground != nil ? ACPalette.accentFill : Color.acPink).opacity(opacity)
            if let foreground { value[range].foregroundColor = foreground }
        }
        return Text(value)
    }
}

struct PaletteOverlay<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false
    var width: CGFloat = 680
    var showPaperclip: Bool = false
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geo in
            let resolvedWidth = min(width,max(320,geo.size.width - 36))
            let topPad = min(84,max(24,geo.size.height * 0.11))
            ZStack(alignment:.top) {
                Color.black.opacity(appeared ? (scheme == .dark ? 0.50 : 0.20) : 0).ignoresSafeArea().onTapGesture { onClose() }
                VStack(spacing:0) { content() }
                    .frame(width:resolvedWidth)
                    .background { PaperSurface() }
                    .clipShape(Rectangle())
                    .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:2))
                    .overlay(alignment:.topTrailing) {
                        if showPaperclip {
                            ACCollageCutout(kind:.paperclip,height:34,shadow:true)
                                .rotationEffect(.degrees(9))
                                .offset(x:-54,y:-14)
                                .allowsHitTesting(false)
                        }
                    }
                    .acStackedSheet(layers:2,step:4)
                    .shadow(color:.black.opacity(scheme == .dark ? 0.56 : 0.24),radius:22,x:6,y:8)
                    .scaleEffect(appeared ? 1 : 0.975,anchor:.top)
                    .rotation3DEffect(.degrees(appeared ? 0 : 4.5),axis:(x:1,y:0,z:0),anchor:.top,perspective:0.45)
                    .opacity(appeared ? 1 : 0)
                    .offset(y:appeared ? 0 : -10)
                    .padding(.top,topPad)
                    .padding(.bottom,24)
                    .frame(maxWidth:.infinity,alignment:.top)
            }
        }
        .onAppear { withAnimation(ACPaperMotion.sheetTurn) { appeared = true } }
        .onExitCommand { onClose() }
    }
}

struct QuickJumpView: View {
    @EnvironmentObject var model: AppModel
    @State private var text: String
    @State private var everywhere = true
    @State private var selection = 0
    @State private var results: (titles: [VaultEntry], body: [VaultEntry]) = ([],[])
    @State private var jumpTask: Task<Void, Never>?
    @FocusState private var focused: Bool
    private var vaultKey: String { "\(model.indexGeneration)|\(model.searchRevision)" }
    init(text: String = "") { _text = State(initialValue:text) }
    var body: some View {
        let all = results.titles + results.body
        GeometryReader { geo in
            let maxResultsHeight = max(160,min(460,geo.size.height - 220))
            PaletteOverlay(showPaperclip:true,onClose:close) {
            field
            Rectangle().fill(Color.ink).frame(height:1.5)
            ScrollViewReader { proxy in
                BookScrollView(accent:Color.acPink,inset:12,trailing:4) {
                    VStack(alignment:.leading,spacing:0) {
                        ForEach(Array(results.titles.enumerated()),id:\.element.id) { i,entry in
                            JumpRow(entry:entry,query:text,chain:true,selected:i == selection).id(i).onTapGesture { open(entry,split:false) }
                        }
                        if !results.body.isEmpty {
                            HStack(spacing:7) {
                                ACCropMark(size:7,opacity:0.48)
                                Text(model.localized("正文提到"))
                                    .font(ACFont.tech(10.5,weight:.bold))
                                    .tracking(0.8)
                                    .foregroundStyle(Color.ink.opacity(0.68))
                                Spacer(minLength:0)
                            }
                            .padding(.horizontal,18)
                            .padding(.top,10)
                            .padding(.bottom,6)
                            .overlay(alignment:.bottom) {
                                Rectangle().fill(Color.ink.opacity(0.22)).frame(height:0.75)
                            }
                            ForEach(Array(results.body.enumerated()),id:\.element.id) { i,entry in
                                let n = results.titles.count + i
                                JumpRow(entry:entry,query:"",chain:false,selected:n == selection).id(n).onTapGesture { open(entry,split:false) }
                            }
                        }
                        if all.isEmpty {
                            ACSignalArtwork(kind:.portal,height:96)
                                .frame(maxWidth:.infinity)
                                .padding(.vertical,24)
                        }
                    }
                }
                .frame(maxHeight:maxResultsHeight).fixedSize(horizontal:false,vertical:true)
                .onChange(of:selection) { _,value in proxy.scrollTo(value) }
            }
            }
        }
        .onAppear {
            model.refreshSilently(force:true)
            scheduleJump(immediate:true)
            DispatchQueue.main.async { focused = true }
        }
        .onDisappear {
            jumpTask?.cancel(); jumpTask = nil
        }
        .onChange(of:text) { _,_ in
            selection = 0
            scheduleJump(immediate:false)
        }
        .onChange(of:everywhere) { _,_ in
            selection = 0
            scheduleJump(immediate:true)
        }
        .onChange(of:vaultKey) { _,_ in
            scheduleJump(immediate:true)
        }
        .background(PaletteKeyHandler(
            isActive: model.showingJump,
            onDown: { selection = min(selection + 1,max(all.count - 1,0)) },
            onUp: { selection = max(selection - 1,0) },
            onReturn: { openSelected(split:NSEvent.modifierFlags.contains(.option)) },
            onEscape: { close() },
            onTab: model.activeModule != nil ? { everywhere.toggle() } : nil
        ).allowsHitTesting(false))
    }
    private var field: some View {
        HStack(spacing:10) {
            ACCropMark(size:9,opacity:0.55)
            Image(systemName:"magnifyingglass")
                .font(.system(size:14,weight:.semibold))
                .foregroundStyle(Color.ink.opacity(0.65))
            TextField(model.localized("跳转"),text:$text)
                .textFieldStyle(.plain)
                .font(.editorial(17,weight:.medium))
                .foregroundStyle(Color.ink)
                .focused($focused)
                .accessibilityLabel(model.localized("跳转到页面"))
                .onSubmit { openSelected(split:NSEvent.modifierFlags.contains(.option)) }
                .onExitCommand { close() }
            if let module = model.activeModule {
                HStack(spacing:5) {
                    ScopeChip(title:model.localized("全部模块"),on:everywhere) { everywhere = true }
                    ScopeChip(title:module.name,on:!everywhere) { everywhere = false }
                }
            }
        }.padding(.horizontal,18).frame(height:52)
    }
    private func scheduleJump(immediate: Bool) {
        jumpTask?.cancel()
        let query = text
        let scopeAll = everywhere || model.activeModule == nil
        jumpTask = Task { @MainActor in
            if !immediate {
                try? await Task.sleep(nanoseconds:60_000_000)
                guard !Task.isCancelled else { return }
            }
            guard let index = model.index else { results = ([],[]); return }
            let scope = scopeAll ? nil : model.activeModule.map { $0.folder + "/" }
            let hidden = model.modules.filter(\.hidden).map(\.folder)
            let homes = model.moduleHomes
            let incoming = model.linkFacts.mapValues(\.incoming)
            let candidates = index.files.filter { file in
                guard AppModel.kind(of:file) != nil, !homes.contains(file.relativePath) else { return false }
                if let scope { return file.relativePath.hasPrefix(scope) }
                return !hidden.contains(where: { file.relativePath.hasPrefix($0 + "/") })
            }
            let trimmed = query.trimmingCharacters(in:.whitespacesAndNewlines)
            let bodies = trimmed.isEmpty ? [] : model.searchedPages
            let computed: (titles: [VaultEntry], body: [VaultEntry]) = await Task.detached(priority:.userInitiated) {
                let needle = AppModel.searchFold(trimmed)
                func rank(_ a: VaultEntry, _ b: VaultEntry) -> Bool {
                    let x = incoming[a.relativePath] ?? 0, y = incoming[b.relativePath] ?? 0
                    return x != y ? x > y : (a.modified ?? .distantPast) > (b.modified ?? .distantPast)
                }
                if needle.isEmpty {
                    let recent = candidates.filter { $0.ext == "md" }.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
                    return (Array(recent.prefix(8)),[])
                }
                if Task.isCancelled { return ([],[]) }
                let titles = candidates.filter { AppModel.searchFold(AppModel.editableName($0)).contains(needle) }.sorted(by:rank)
                let named = Set(titles.map(\.relativePath))
                let byPath = Dictionary(candidates.compactMap { named.contains($0.relativePath) ? nil : ($0.relativePath,$0) },uniquingKeysWith:{ first,_ in first })
                var bodyHits: [VaultEntry] = []
                for (path, content) in bodies {
                    if Task.isCancelled { return ([],[]) }
                    guard let entry = byPath[path] else { continue }
                    if AppModel.searchFold(content).contains(needle) { bodyHits.append(entry) }
                }
                bodyHits.sort(by:rank)
                return (Array(titles.prefix(8)),Array(bodyHits.prefix(6)))
            }.value
            guard !Task.isCancelled else { return }
            results = computed
            let count = computed.titles.count + computed.body.count
            if selection >= count { selection = max(count - 1,0) }
        }
    }
    private func openSelected(split: Bool) {
        let pending = jumpTask
        Task { @MainActor in
            await pending?.value
            let all = results.titles + results.body
            if all.indices.contains(selection) { open(all[selection],split:split) }
        }
    }
    private func open(_ entry: VaultEntry, split: Bool) {
        close()
        if split { model.openInSplit(entry) } else { model.splitFocused = false; model.open(entry) }
    }
    private func close() { model.showingJump = false }
}

private struct ScopeChip: View {
    let title: String
    let on: Bool
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action:action) {
            Text(title)
                .font(.system(size:11,weight:on ? .bold : .medium))
                .lineLimit(1)
                .foregroundStyle(on ? ACPalette.onAccent : (hovered ? Color.ink : Color.ink.opacity(0.68)))
                .padding(.horizontal,9)
                .frame(height:24)
                .background(on ? ACPalette.accentFill : (hovered ? Color.wash : Color.clear))
                .overlay(Rectangle().strokeBorder(on ? ACPalette.accentFill : Color.ink.opacity(hovered ? 0.65 : 0.28),lineWidth:1))
                .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5))
        .onHover { hovered = $0 }
    }
}

private struct JumpRow: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    let query: String
    let chain: Bool
    let selected: Bool
    @State private var hovered = false
    var body: some View {
        let name = AppModel.editableName(entry)
        let folder = (entry.relativePath as NSString).deletingLastPathComponent
        let facts = model.linkFacts[entry.relativePath]
        HStack(alignment:.top,spacing:11) {
            if selected {
                Rectangle()
                    .fill(Color.acPink)
                    .frame(width:5,height:5)
                    .padding(.top,6)
            } else {
                Image(systemName:FileRow.symbol(ext:entry.ext))
                    .font(.system(size:12.5,weight:.medium))
                    .foregroundStyle(hovered ? Color.acPink : Color.ink.opacity(0.52))
                    .frame(width:14)
                    .padding(.top,2)
            }
            VStack(alignment:.leading,spacing:6) {
                HStack(alignment:.firstTextBaseline,spacing:8) {
                    Text.highlighted(
                        name,
                        needle:query,
                        opacity:selected ? 0.94 : 0.30,
                        foreground:selected ? ACPalette.onAccent : nil
                    )
                    .font(.editorial(14.5,weight:chain || selected ? .bold : .medium))
                    .foregroundStyle(selected ? Color.canvas : Color.ink)
                    .lineLimit(1)
                    if !folder.isEmpty {
                        Text(folder)
                            .font(ACFont.tech(10.5,weight:.regular))
                            .foregroundStyle(selected ? Color.canvas.opacity(0.65) : Color.ink.opacity(0.44))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                if chain, facts?.from != nil || facts?.to != nil {
                    HStack(spacing:5) {
                        if let from = facts?.from { pill(from,main:false); arrow }
                        pill(name,main:true)
                        if let to = facts?.to { arrow; pill(to,main:false) }
                    }
                }
            }
            Spacer(minLength:0)
        }
        .padding(.horizontal,18).padding(.vertical,chain ? 10 : 8)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
            if selected {
                ZStack {
                    Color.ink
                    ACWornInkOverlay(seed:0x2F41B8A5,opacity:0.09)
                }
            }
        }
        .overlay(alignment:.leading) {
            if !selected && hovered {
                Rectangle().fill(Color.ink.opacity(0.85)).frame(width:2.5)
            }
        }
        .overlay(alignment:.bottom) {
            if !selected {
                Rectangle()
                    .fill(hovered ? Color.ink.opacity(0.72) : Color.faint)
                    .frame(height:hovered ? 1.25 : 0.75)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
    @Environment(\.colorScheme) private var colorScheme
    private var arrow: some View {
        Text("→")
            .font(ACFont.tech(10.5,weight:.medium))
            .foregroundStyle(selected ? Color.canvas.opacity(0.48) : Color.ink.opacity(0.36))
    }
    private func pill(_ name: String, main: Bool) -> some View {
        let stripped = AppModel.titleTags(name).title, title = stripped.isEmpty ? name : stripped
        let selectedMainPink = colorScheme == .dark
            ? Color(red:ACPalette.magentaLight.0,green:ACPalette.magentaLight.1,blue:ACPalette.magentaLight.2)
            : Color(red:ACPalette.magentaDark.0,green:ACPalette.magentaDark.1,blue:ACPalette.magentaDark.2)
        return Text(title.count > 22 ? title.prefix(21) + "…" : title)
            .font(ACFont.tech(10.5,weight:main ? .bold : .regular))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(main ? (selected ? selectedMainPink : Color.acPink) : (selected ? Color.canvas.opacity(0.76) : Color.ink.opacity(0.58)))
    }
}

struct VaultSearchView: View {
    @EnvironmentObject var model: AppModel
    @State private var text = ""
    @State private var settledQuery = ""
    @State private var hits: [AppModel.SearchHit] = []
    @State private var selection = 0
    @State private var searchWork: DispatchWorkItem?
    @State private var openWhenReady = false
    @State private var aiResults: [AISearchResult] = []
    @State private var aiLoading = false
    @State private var aiError: String?
    @State private var aiSearchedQuery = ""
    @State private var aiTask: Task<Void, Never>?
    @FocusState private var focused: Bool
    private var vaultKey: String { "\(model.indexGeneration)|\(model.searchRevision)" }
    var body: some View {
        let hasQuery = !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        GeometryReader { geo in
            let maxResultsHeight = max(180,min(480,geo.size.height - 240))
            let showAI = aiLoading || !aiResults.isEmpty || aiError != nil || (!aiSearchedQuery.isEmpty && aiSearchedQuery == text && hits.isEmpty)
            let titleHits = hits.filter(\.titleMatch)
            let bodyHits = hits.filter { !$0.titleMatch }
            let showHeaders = !titleHits.isEmpty && !bodyHits.isEmpty
            let sectionOverhead = showHeaders ? 76 : 0
            let aiHeight: CGFloat = !showAI ? 0 : (aiResults.isEmpty ? (hits.isEmpty && !aiLoading && aiError == nil ? 160 : 88) : CGFloat(aiResults.count) * 62 + 40)
            let hitsHeight: CGFloat = hits.isEmpty
                ? (showAI ? 0 : 168)
                : CGFloat(hits.count) * 66 + CGFloat(sectionOverhead) + 12
            PaletteOverlay(showPaperclip:true,onClose:{ model.showingSearch = false }) {
                HStack(spacing:10) {
                    ACCropMark(size:9,opacity:0.55)
                    Image(systemName:"magnifyingglass")
                        .font(.system(size:14,weight:.semibold))
                        .foregroundStyle(Color.ink.opacity(0.65))
                    TextField(model.localized("搜索"),text:$text)
                        .textFieldStyle(.plain)
                        .font(.editorial(17,weight:.medium))
                        .foregroundStyle(Color.ink)
                        .focused($focused)
                        .accessibilityLabel(model.localized("搜索全部页面"))
                        .onSubmit { openSelected() }
                        .onExitCommand { model.showingSearch = false }
                    Button {
                        runAISearch()
                    } label: {
                        HStack(spacing:5) {
                            if aiLoading {
                                ACPressSpinner(size:11)
                            } else {
                                Image(systemName:"sparkles").font(.system(size:11,weight:.bold))
                            }
                            Text("AI").font(ACFont.tech(11,weight:.bold))
                        }
                        .foregroundStyle(hasQuery ? ACPalette.onAccent : Color.ink.opacity(0.38))
                        .padding(.horizontal,11)
                        .padding(.vertical,5.5)
                        .background {
                            if hasQuery {
                                ZStack {
                                    ACChamferedShape(chamfer:6).fill(ACPalette.accentFill)
                                    ACWornInkOverlay(seed:0x19C2A74F,opacity:0.10)
                                        .clipShape(ACChamferedShape(chamfer:6))
                                }
                            } else {
                                Rectangle().fill(Color.wash)
                            }
                        }
                        .background {
                            if hasQuery {
                                ACChamferedShape(chamfer:6)
                                    .fill(Color.ink)
                                    .offset(x:2,y:2)
                            }
                        }
                        .overlay {
                            if !hasQuery {
                                Rectangle().strokeBorder(Color.ink.opacity(0.20),lineWidth:1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .disabled(!hasQuery || aiLoading)
                    .help(model.localized("让 AI 按语义检索资料库"))
                }.padding(.horizontal,18).frame(height:52)
                if hasQuery {
                    Rectangle().fill(Color.ink).frame(height:1.5)
                    ScrollViewReader { proxy in
                        BookScrollView(accent:Color.acPink,inset:12,trailing:4) {
                            LazyVStack(alignment:.leading,spacing:0) {
                                if showAI {
                                    aiSearchSection
                                }
                                if hits.isEmpty {
                                    if aiResults.isEmpty && !aiLoading && aiError == nil && aiSearchedQuery != text {
                                        ACSpriteLoopView(kind:.leap,height:112,fps:5.0)
                                            .frame(maxWidth:.infinity)
                                            .padding(.vertical,24)
                                            .padding(.horizontal,18)
                                    }
                                } else {
                                    if !titleHits.isEmpty {
                                        if showHeaders {
                                            SearchSectionHeader(title:model.localized("标题匹配"),count:titleHits.count,icon:"doc.text.fill",tint:Color.acPink,prominent:true)
                                        }
                                        ForEach(Array(titleHits.enumerated()),id:\.element.id) { i,hit in
                                            SearchHitRow(hit:hit,query:settledQuery,selected:i == selection,accent:Color.acPink)
                                                .equatable()
                                                .id(i)
                                                .onTapGesture { model.openHit(hit.entry,text:text) }
                                        }
                                    }
                                    if showHeaders {
                                        Rectangle().fill(Color.ink.opacity(0.28)).frame(height:1)
                                    }
                                    if !bodyHits.isEmpty {
                                        if showHeaders {
                                            SearchSectionHeader(title:model.localized("正文提到"),count:bodyHits.count,icon:"text.alignleft",tint:Color.ink,prominent:false)
                                        }
                                        ForEach(Array(bodyHits.enumerated()),id:\.element.id) { i,hit in
                                            let idx = titleHits.count + i
                                            SearchHitRow(hit:hit,query:settledQuery,selected:idx == selection,accent:Color.acPink)
                                                .equatable()
                                                .id(idx)
                                                .onTapGesture { model.openHit(hit.entry,text:text) }
                                        }
                                    }
                                }
                            }
                        }
                        .frame(height:min(aiHeight + hitsHeight,maxResultsHeight))
                        .onChange(of:selection) { _,value in proxy.scrollTo(value) }
                    }
                } else {
                    Rectangle().fill(Color.ink).frame(height:1.5)
                    ACSpriteLoopView(kind:.leap,height:112,fps:5.0)
                        .frame(maxWidth:.infinity)
                        .padding(.vertical,24)
                }
            }
        }
        .onAppear {
            model.refreshSilently(force:true)
            if !model.query.isEmpty {
                text = model.query
                model.query = ""
                scheduleSearch(immediate:true)
            }
            DispatchQueue.main.async { focused = true }
        }
        .onDisappear {
            searchWork?.cancel(); searchWork = nil
            openWhenReady = false
            aiTask?.cancel(); aiTask = nil
        }
        .onChange(of:model.query) { _, next in
            guard !next.isEmpty else { return }
            text = next
            model.query = ""
            scheduleSearch(immediate:true)
        }
        .onChange(of:text) { _,_ in
            selection = 0
            openWhenReady = false
            aiTask?.cancel(); aiTask = nil
            aiLoading = false
            aiError = nil
            aiResults = []
            aiSearchedQuery = ""
            scheduleSearch(immediate:false)
        }
        .onChange(of:vaultKey) { _,_ in
            scheduleSearch(immediate:true)
        }
        .background(PaletteKeyHandler(
            isActive: model.showingSearch,
            onDown: { if !hits.isEmpty { selection = min(selection + 1,hits.count - 1) } },
            onUp: { selection = max(selection - 1,0) },
            onReturn: { openSelected() },
            onEscape: { model.showingSearch = false }
        ).allowsHitTesting(false))
    }
    private func openSelected() {
        let query = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if settledQuery == text {
            if hits.indices.contains(selection) {
                model.openHit(hits[selection].entry,text:text)
            }
        } else {
            openWhenReady = true
            scheduleSearch(immediate:true)
        }
    }
    private func scheduleSearch(immediate: Bool) {
        searchWork?.cancel()
        searchWork = nil
        let current = text
        let trimmed = current.trimmingCharacters(in:.whitespacesAndNewlines)
        if trimmed.isEmpty {
            hits = []
            settledQuery = ""
            openWhenReady = false
            return
        }
        let work = DispatchWorkItem {
            model.searchVaultAsync(current,limit:40) { result in
                guard text == current else { return }
                hits = result
                settledQuery = current
                if selection >= result.count { selection = max(result.count - 1,0) }
                if openWhenReady {
                    openWhenReady = false
                    let idx = result.indices.contains(selection) ? selection : 0
                    if result.indices.contains(idx) { model.openHit(result[idx].entry,text:current) }
                }
            }
        }
        searchWork = work
        if immediate {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.035,execute:work)
        }
    }

    @ViewBuilder private var aiSearchSection: some View {
        VStack(alignment:.leading,spacing:0) {
            if aiLoading || !aiResults.isEmpty || aiError != nil {
                SearchSectionHeader(
                    title:"AI",
                    count:aiResults.count,
                    icon:"sparkles",
                    tint:Color.acPink,
                    prominent:true
                )
            }
            if aiLoading {
                ACSpriteLoopView(kind:.eye,height:48,fps:6.5)
                    .frame(maxWidth:.infinity)
                    .padding(.horizontal,18).padding(.vertical,10)
            } else if let aiError {
                Text(aiError)
                    .font(ACFont.tech(11.5,weight:.medium))
                    .foregroundStyle(Color.acPink)
                    .padding(.horizontal,18).padding(.vertical,9)
            } else if aiResults.isEmpty {
                if hits.isEmpty {
                    ACSpriteLoopView(kind:.leap,height:112,fps:5.0)
                        .frame(maxWidth:.infinity)
                        .padding(.vertical,20)
                }
            } else {
                ForEach(aiResults) { item in
                    AISearchResultRow(result:item,accent:Color.acPink)
                        .onTapGesture { model.openHit(item.entry,text:text) }
                }
            }
            if !hits.isEmpty {
                Rectangle().fill(Color.ink.opacity(0.28)).frame(height:1)
            }
        }
    }

    private func runAISearch() {
        let trimmed = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty, let files = model.index?.files else { return }
        aiTask?.cancel()
        aiLoading = true
        aiError = nil
        aiResults = []
        aiSearchedQuery = text
        let expectedQuery = text
        let config = model.aiConfig
        let key = config.apiKey.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !key.isEmpty else {
            aiLoading = false
            aiError = model.localized("请先在设置中配置 AI API Key")
            return
        }

        var ordered: [VaultEntry] = []
        var seen = Set<String>()
        var snippets: [String:String] = [:]
        for hit in hits.prefix(16) {
            if seen.insert(hit.entry.relativePath).inserted {
                ordered.append(hit.entry)
                if !hit.snippet.isEmpty { snippets[hit.entry.relativePath] = hit.snippet }
            }
        }
        let fallbackPages = files
            .filter { $0.ext == "md" && !$0.relativePath.hasPrefix("Atlas/") && !seen.contains($0.relativePath) }
            .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        for entry in fallbackPages {
            if ordered.count >= 40 { break }
            if seen.insert(entry.relativePath).inserted { ordered.append(entry) }
        }
        var candidateMap: [String:VaultEntry] = [:]
        var corpusLines: [String] = []
        for (idx, entry) in ordered.enumerated() {
            candidateMap[entry.relativePath] = entry
            let title = AppModel.editableName(entry)
            let folder = (entry.relativePath as NSString).deletingLastPathComponent
            let rawBody = snippets[entry.relativePath] ?? model.cachedSearchText(for:entry.relativePath)
            let excerpt = rawBody
                .replacingOccurrences(of:"\n",with:" ")
                .replacingOccurrences(of:"\r",with:" ")
                .trimmingCharacters(in:.whitespacesAndNewlines)
            let clipped = excerpt.count > 220 ? String(excerpt.prefix(220)) + "…" : excerpt
            corpusLines.append("[\(idx + 1)] path=\(entry.relativePath) | title=\(title) | folder=\(folder) | excerpt=\(clipped)")
        }

        let system: String
        let user: String
        switch model.language {
        case .simplifiedChinese:
            system = """
            你是私人知识库 ACdian 的全局检索排序助手。
            任务：仅根据用户检索意图与下方真实候选文档（含 path、title、folder、excerpt），挑出最相关的 1–5 篇文档并按相关性降序排列。
            严格要求：
            1. 只输出纯净 JSON，禁止输出任何思考过程、解释文字或 Markdown 代码块。
            2. JSON 格式固定为：{"results":[{"path":"候选中的精确 path","reason":"不超过 36 字的简洁中文理由"}]}
            3. path 必须逐字来自候选列表，严禁编造或改写路径；如果没有足够相关的文档，返回 {"results":[]}。
            4. reason 只写命中的核心事实或概念关联，不要复述问题。
            """
            user = "用户检索意图：\(trimmed)\n\n候选文档（共 \(corpusLines.count) 篇）：\n" + corpusLines.joined(separator:"\n")
        case .english:
            system = """
            You are the global search reranker for the personal knowledge base ACdian.
            Task: Based solely on the user's search intent and the real candidate documents below (with path, title, folder, excerpt), select the 1-5 most relevant documents ordered by descending relevance.
            Strict rules:
            1. Output pure JSON only. Do not include any reasoning, explanation, or Markdown code fences.
            2. Use the exact JSON schema: {"results":[{"path":"exact path from candidates","reason":"concise English reason under 18 words"}]}
            3. Every path must match a candidate verbatim; never invent or alter paths. If no document is sufficiently relevant, return {"results":[]}.
            4. State only the core matching fact or conceptual link in reason; do not restate the query.
            """
            user = "User search intent: \(trimmed)\n\nCandidate documents (\(corpusLines.count) total):\n" + corpusLines.joined(separator:"\n")
        case .spanish:
            system = """
            Eres el asistente de ordenación de búsqueda global de la base de conocimiento personal ACdian.
            Tarea: Basándote únicamente en la intención de búsqueda del usuario y en los documentos candidatos reales de abajo (con path, title, folder, excerpt), elige entre 1 y 5 documentos más relevantes ordenados de mayor a menor relevancia.
            Reglas estrictas:
            1. Devuelve únicamente JSON puro, sin razonamientos, explicaciones ni bloques de código Markdown.
            2. Usa exactamente este formato JSON: {"results":[{"path":"ruta exacta de la lista","reason":"motivo conciso en español de menos de 18 palabras"}]}
            3. Cada path debe coincidir literalmente con la lista de candidatos; nunca inventes ni modifiques rutas. Si ningún documento es suficientemente relevante, devuelve {"results":[]}.
            4. En reason indica solo el hecho o vínculo conceptual coincidente; no repitas la consulta.
            """
            user = "Intención de búsqueda del usuario: \(trimmed)\n\nDocumentos candidatos (\(corpusLines.count) en total):\n" + corpusLines.joined(separator:"\n")
        }

        aiTask = Task {
            do {
                let raw = try await AIService.complete(config:config,system:system,user:user,temperature:0.1)
                guard !Task.isCancelled else { return }
                let parsed = Self.parseAISearchResults(raw,candidates:candidateMap)
                await MainActor.run {
                    guard text == expectedQuery else { return }
                    aiResults = parsed
                    aiLoading = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard text == expectedQuery else { return }
                    aiError = error.localizedDescription
                    aiLoading = false
                }
            }
        }
    }

    private static func parseAISearchResults(_ raw: String, candidates: [String:VaultEntry]) -> [AISearchResult] {
        var cleaned = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            if let nl = cleaned.firstIndex(of:"\n") { cleaned = String(cleaned[cleaned.index(after:nl)...]) }
            if let end = cleaned.range(of:"```",options:.backwards) { cleaned = String(cleaned[..<end.lowerBound]) }
            cleaned = cleaned.trimmingCharacters(in:.whitespacesAndNewlines)
        }
        if let start = cleaned.firstIndex(of:"{"), let end = cleaned.lastIndex(of:"}"), start <= end {
            cleaned = String(cleaned[start...end])
        }
        guard let data = cleaned.data(using:.utf8),
              let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let list = json["results"] as? [[String:Any]] else {
            return []
        }
        var seen = Set<String>()
        var out: [AISearchResult] = []
        for item in list {
            guard let path = (item["path"] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines),
                  let entry = candidates[path],
                  seen.insert(path).inserted else { continue }
            let rawReason = (item["reason"] as? String ?? "").replacingOccurrences(of:"\n",with:" ").trimmingCharacters(in:.whitespacesAndNewlines)
            let reason = rawReason.count > 80 ? String(rawReason.prefix(80)) + "…" : rawReason
            out.append(AISearchResult(entry:entry,reason:reason))
            if out.count >= 5 { break }
        }
        return out
    }
}

private struct AISearchResult: Identifiable {
    let entry: VaultEntry
    let reason: String
    var id: String { entry.relativePath }
}

private struct AISearchResultRow: View {
    let result: AISearchResult
    let accent: Color
    @State private var hovered = false
    var body: some View {
        let name = AppModel.editableName(result.entry)
        let folder = (result.entry.relativePath as NSString).deletingLastPathComponent
        HStack(alignment:.top,spacing:11) {
            if hovered {
                Rectangle()
                    .fill(Color.acPink)
                    .frame(width:5,height:5)
                    .padding(.top,6)
            } else {
                Image(systemName:"sparkles")
                    .font(.system(size:12,weight:.semibold))
                    .foregroundStyle(Color.acPink)
                    .frame(width:14)
                    .padding(.top,2)
            }
            VStack(alignment:.leading,spacing:3) {
                HStack(alignment:.firstTextBaseline,spacing:8) {
                    Text(name)
                        .font(.editorial(14.5,weight:.bold))
                        .foregroundStyle(hovered ? Color.canvas : Color.ink)
                        .lineLimit(1)
                    if !folder.isEmpty {
                        Text(folder)
                            .font(ACFont.tech(10.5,weight:.regular))
                            .foregroundStyle(hovered ? Color.canvas.opacity(0.65) : Color.ink.opacity(0.44))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                if !result.reason.isEmpty {
                    Text(result.reason)
                        .font(.system(size:12))
                        .foregroundStyle(hovered ? Color.canvas.opacity(0.82) : Color.ink.opacity(0.68))
                        .lineLimit(2)
                }
            }
            Spacer(minLength:0)
        }
        .padding(.horizontal,18).padding(.vertical,9)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
            if hovered {
                ZStack {
                    Color.ink
                    ACWornInkOverlay(seed:0x41B9D3E2,opacity:0.09)
                }
            }
        }
        .overlay(alignment:.bottom) {
            if !hovered {
                Rectangle().fill(Color.faint).frame(height:0.75)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}

private struct SearchSectionHeader: View {
    let title: String
    let count: Int
    let icon: String
    let tint: Color
    let prominent: Bool
    var body: some View {
        HStack(spacing:6) {
            if icon == "sparkles" {
                Image(systemName:"sparkles")
                    .font(.system(size:10.5,weight:.bold))
                    .foregroundStyle(Color.acPink)
            } else {
                ACCropMark(size:8,color:prominent ? Color.acPink : Color.ink,opacity:prominent ? 0.90 : 0.50)
                if prominent {
                    Rectangle()
                        .fill(Color.acPink)
                        .frame(width:4,height:4)
                }
            }
            Text(title.uppercased())
                .font(ACFont.tech(10.5,weight:.bold))
                .tracking(1.0)
                .foregroundStyle(Color.ink.opacity(prominent ? 0.92 : 0.65))
            Spacer(minLength:0)
        }
        .padding(.horizontal,18).padding(.top,9).padding(.bottom,6)
        .overlay(alignment:.bottom) {
            Rectangle().fill(Color.ink.opacity(0.22)).frame(height:0.75)
        }
    }
}

private struct SearchHitRow: View, Equatable {
    let hit: AppModel.SearchHit
    let query: String
    let selected: Bool
    let accent: Color
    @State private var hovered = false
    static func == (lhs: SearchHitRow, rhs: SearchHitRow) -> Bool {
        lhs.hit == rhs.hit && lhs.query == rhs.query && lhs.selected == rhs.selected
    }
    var body: some View {
        let name = AppModel.editableName(hit.entry), folder = (hit.entry.relativePath as NSString).deletingLastPathComponent
        let isTitle = hit.titleMatch
        HStack(alignment:.top,spacing:11) {
            if selected {
                Rectangle()
                    .fill(Color.acPink)
                    .frame(width:5,height:5)
                    .padding(.top,6)
            } else {
                Image(systemName:isTitle ? "doc.text.fill" : "text.alignleft")
                    .font(.system(size:isTitle ? 12.5 : 12,weight:.medium))
                    .foregroundStyle(isTitle ? Color.acPink : Color.ink.opacity(0.50))
                    .frame(width:14).padding(.top,2)
            }
            VStack(alignment:.leading,spacing:3.5) {
                HStack(alignment:.firstTextBaseline,spacing:8) {
                    if isTitle {
                        Text.highlighted(
                            name,
                            needle:query,
                            opacity:selected ? 0.94 : 0.34,
                            foreground:selected ? ACPalette.onAccent : nil
                        )
                        .font(.editorial(14.5,weight:.bold))
                        .foregroundStyle(selected ? Color.canvas : Color.ink)
                        .lineLimit(1)
                    } else {
                        Text(name)
                            .font(.editorial(13.5,weight:selected ? .bold : .medium))
                            .foregroundStyle(selected ? Color.canvas : Color.ink.opacity(0.88))
                            .lineLimit(1)
                    }
                    if !folder.isEmpty {
                        Text(folder)
                            .font(ACFont.tech(10.5,weight:.regular))
                            .foregroundStyle(selected ? Color.canvas.opacity(0.65) : Color.ink.opacity(0.44))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                if !hit.snippet.isEmpty {
                    Text.highlighted(
                        hit.snippet,
                        needle:query,
                        opacity:selected ? 0.92 : (isTitle ? 0.24 : 0.32),
                        foreground:selected ? ACPalette.onAccent : nil
                    )
                    .font(.system(size:12))
                    .foregroundStyle(selected ? Color.canvas.opacity(0.80) : Color.ink.opacity(isTitle ? 0.62 : 0.72))
                    .lineLimit(2)
                }
            }
            Spacer(minLength:0)
        }
        .padding(.horizontal,18).padding(.vertical,isTitle ? 10 : 8.5)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
            if selected {
                ZStack {
                    Color.ink
                    ACWornInkOverlay(seed:0x63A2E91C,opacity:0.09)
                }
            }
        }
        .overlay(alignment:.leading) {
            if !selected && (isTitle || hovered) {
                Rectangle()
                    .fill(isTitle ? Color.acPink.opacity(hovered ? 0.95 : 0.55) : Color.ink.opacity(0.85))
                    .frame(width:2.5)
            }
        }
        .overlay(alignment:.bottom) {
            if !selected {
                Rectangle()
                    .fill(hovered ? Color.ink.opacity(0.72) : Color.faint)
                    .frame(height:hovered ? 1.25 : 0.75)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}

struct QuickClipOverlay: View {
    @EnvironmentObject var model: AppModel
    @State private var input = ""
    @State private var targetFolder = ShareClipConstants.inboxFolder
    @State private var dropTargeted = false
    @FocusState private var focused: Bool

    private var trimmedInput: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var targetOptions: [(folder: String, title: String)] {
        let writable = model.presentModules.filter { $0.kind == .pages && !$0.readOnly && !$0.hidden }
        var list: [(folder: String, title: String)] = []
        if let inbox = writable.first(where: { $0.folder == ShareClipConstants.inboxFolder }) {
            list.append((inbox.folder, inbox.name))
        } else {
            list.append((ShareClipConstants.inboxFolder, ShareClipConstants.inboxFolder))
        }
        for mod in writable where mod.folder != ShareClipConstants.inboxFolder {
            list.append((mod.folder, mod.name))
        }
        return list
    }

    var body: some View {
        let hasInput = !trimmedInput.isEmpty
        PaletteOverlay(width: 580, showPaperclip: true, onClose: close) {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 10) {
                    ACCropMark(size: 9, opacity: 0.55)
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(dropTargeted ? Color.acPink : Color.ink.opacity(0.65))
                    TextField(model.localized("粘贴链接或文本"), text: $input, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.editorial(16, weight: .medium))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1...5)
                        .focused($focused)
                        .accessibilityLabel(model.localized("快捷剪藏"))
                        .onSubmit { submit() }
                        .onExitCommand { close() }
                    Button(action: submit) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 11, weight: .bold))
                            Image(systemName: "return")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(hasInput ? ACPalette.onAccent : Color.ink.opacity(0.38))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background {
                            if hasInput {
                                ZStack {
                                    ACChamferedShape(chamfer: 6).fill(ACPalette.accentFill)
                                    ACWornInkOverlay(seed: 0x38D4B219, opacity: 0.10)
                                        .clipShape(ACChamferedShape(chamfer: 6))
                                }
                            } else {
                                Rectangle().fill(Color.wash)
                            }
                        }
                        .background {
                            if hasInput {
                                ACChamferedShape(chamfer: 6)
                                    .fill(Color.ink)
                                    .offset(x: 2, y: 2)
                            }
                        }
                        .overlay {
                            if !hasInput {
                                Rectangle().strokeBorder(Color.ink.opacity(0.20), lineWidth: 1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth: 1.5))
                    .disabled(!hasInput)
                    .help(model.localized("快捷剪藏"))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                Rectangle().fill(Color.ink).frame(height: 1.5)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(targetOptions, id: \.folder) { option in
                            ScopeChip(title: option.title, on: targetFolder == option.folder) {
                                targetFolder = option.folder
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
            }
            .overlay {
                if dropTargeted {
                    Rectangle()
                        .strokeBorder(ACPalette.accentFill, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.url, .fileURL], isTargeted: $dropTargeted) { providers in
                handleDrop(providers)
            }
        }
        .onAppear {
            prefillFromPasteboard()
            DispatchQueue.main.async { focused = true }
        }
        .background(PaletteKeyHandler(
            isActive: model.showingClip,
            onDown: nil,
            onUp: nil,
            onReturn: { submit() },
            onEscape: { close() },
            submitOnPlainReturnOnly: true
        ).allowsHitTesting(false))
    }

    private func prefillFromPasteboard() {
        guard input.isEmpty,
              let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              !raw.contains(where: { $0.isWhitespace || $0.isNewline }),
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty else { return }
        input = raw
    }

    private func submit() {
        let value = trimmedInput
        guard !value.isEmpty else { return }
        let folder = targetFolder
        close()
        model.clipInput(value, folder: folder)
    }

    private func close() {
        model.showingClip = false
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let items = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !items.isEmpty else { return false }
        let folder = targetFolder
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in items {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            guard !urls.isEmpty else { return }
            close()
            model.clipDroppedURLs(urls, folder: folder)
        }
        return true
    }
}
