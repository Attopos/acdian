import SwiftUI
import AppKit

struct PaletteKeyHandler: NSViewRepresentable {
    var isActive: Bool = true
    let onDown: () -> Void
    let onUp: () -> Void
    let onReturn: () -> Void
    let onEscape: () -> Void
    var onTab: (() -> Void)? = nil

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
        view.setActive(isActive)
    }

    final class Probe: NSView {
        var onDown: (() -> Void)?
        var onUp: (() -> Void)?
        var onReturn: (() -> Void)?
        var onEscape: (() -> Void)?
        var onTab: (() -> Void)?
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
                    self.onDown?()
                    return nil
                case 126:
                    self.onUp?()
                    return nil
                case 36, 76:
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
            value[range].backgroundColor = Color.acPink.opacity(opacity)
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
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment:.top) {
            Color.black.opacity(appeared ? (scheme == .dark ? 0.45 : 0.16) : 0).ignoresSafeArea().onTapGesture { onClose() }
            VStack(spacing:0) { content() }
                .frame(width:width)
                .background(Color.rail,in:RoundedRectangle(cornerRadius:16,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(model.accentColor,lineWidth:1))
                .scaleEffect(appeared ? 1 : 0.975,anchor:.top)
                .opacity(appeared ? 1 : 0)
                .offset(y:appeared ? 0 : -8)
                .padding(.top,84)
                .frame(maxWidth:.infinity,alignment:.top)
        }
        .onAppear { withAnimation(ACMotion.overlay) { appeared = true } }
        .onExitCommand { onClose() }
    }
}

struct QuickJumpView: View {
    @EnvironmentObject var model: AppModel
    @State private var text: String
    @State private var everywhere = true
    @State private var selection = 0
    @State private var results: (titles: [VaultEntry], body: [VaultEntry]) = ([],[])
    @FocusState private var focused: Bool
    private var vaultKey: String { "\(model.indexGeneration)|\(model.searchRevision)" }
    init(text: String = "") { _text = State(initialValue:text) }
    var body: some View {
        let all = results.titles + results.body
        PaletteOverlay(onClose:close) {
            field
            Rectangle().fill(Color.faint).frame(height:1)
            ScrollViewReader { proxy in
                BookScrollView(accent:model.accentColor,inset:12,trailing:4) {
                    VStack(alignment:.leading,spacing:0) {
                        ForEach(Array(results.titles.enumerated()),id:\.element.id) { i,entry in
                            JumpRow(entry:entry,query:text,chain:true,selected:i == selection).id(i).onTapGesture { open(entry,split:false) }
                        }
                        if !results.body.isEmpty {
                            Text(model.localized("正文提到")).font(.system(size:11,weight:.semibold)).foregroundStyle(Color.secondary.opacity(0.7))
                                .padding(.horizontal,18).padding(.top,12).padding(.bottom,4)
                            ForEach(Array(results.body.enumerated()),id:\.element.id) { i,entry in
                                let n = results.titles.count + i
                                JumpRow(entry:entry,query:"",chain:false,selected:n == selection).id(n).onTapGesture { open(entry,split:false) }
                            }
                        }
                        if all.isEmpty { Text(model.localized("没有找到匹配的文件")).font(.system(size:12)).foregroundStyle(.tertiary).padding(18) }
                    }.padding(.vertical,6)
                }
                .frame(maxHeight:520).fixedSize(horizontal:false,vertical:true)
                .onChange(of:selection) { _,value in proxy.scrollTo(value) }
            }
        }
        .onAppear {
            model.refreshSilently(force:true)
            results = model.jumpResults(text,everywhere:everywhere || model.activeModule == nil)
            DispatchQueue.main.async { focused = true }
        }
        .onChange(of:text) { _,_ in
            selection = 0
            results = model.jumpResults(text,everywhere:everywhere || model.activeModule == nil)
        }
        .onChange(of:everywhere) { _,_ in
            selection = 0
            results = model.jumpResults(text,everywhere:everywhere || model.activeModule == nil)
        }
        .onChange(of:vaultKey) { _,_ in
            let next = model.jumpResults(text,everywhere:everywhere || model.activeModule == nil)
            results = next
            let count = next.titles.count + next.body.count
            if selection >= count { selection = max(count - 1,0) }
        }
        .background(PaletteKeyHandler(
            isActive: model.showingJump,
            onDown: { selection = min(selection + 1,max(all.count - 1,0)) },
            onUp: { selection = max(selection - 1,0) },
            onReturn: {
                guard all.indices.contains(selection) else { return }
                open(all[selection],split:NSEvent.modifierFlags.contains(.option))
            },
            onEscape: { close() },
            onTab: model.activeModule != nil ? { everywhere.toggle() } : nil
        ).allowsHitTesting(false))
    }
    private var field: some View {
        HStack(spacing:10) {
            Image(systemName:"magnifyingglass").font(.system(size:16)).foregroundStyle(.secondary)
            TextField(model.localized("跳转到页面"),text:$text).textFieldStyle(.plain).font(.system(size:18)).focused($focused)
                .onSubmit {
                    let results = model.jumpResults(text,everywhere:everywhere || model.activeModule == nil)
                    let all = results.titles + results.body
                    if all.indices.contains(selection) { open(all[selection],split:NSEvent.modifierFlags.contains(.option)) }
                }
                .onExitCommand { close() }
            if let module = model.activeModule {
                HStack(spacing:6) {
                    ScopeChip(title:model.localized("全部模块"),on:everywhere) { everywhere = true }
                    ScopeChip(title:module.name,on:!everywhere) { everywhere = false }
                }
            }
        }.padding(.horizontal,18).frame(height:58)
    }
    private func open(_ entry: VaultEntry, split: Bool) {
        close()
        if split { model.openInSplit(entry) } else { model.open(entry) }
    }
    private func close() { model.showingJump = false }
}

private struct ScopeChip: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action:action) {
            Text(title).font(.system(size:11.5,weight:on ? .semibold : .regular)).lineLimit(1)
                .foregroundStyle(on ? Color(white:0.09) : Color.secondary)
                .padding(.horizontal,9).frame(height:24)
                .background(on ? Color.acPink : Color.wash,in:Capsule())
        }.buttonStyle(.plain)
    }
}

private struct JumpRow: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    let query: String
    let chain: Bool
    let selected: Bool
    var body: some View {
        let name = AppModel.editableName(entry)
        let facts = model.linkFacts[entry.relativePath]
        HStack(alignment:.top,spacing:12) {
            Image(systemName:FileRow.symbol(ext:entry.ext)).font(.system(size:14)).foregroundStyle(model.accentColor).frame(width:16).padding(.top,2)
            VStack(alignment:.leading,spacing:7) {
                HStack(spacing:5) {
                    ForEach(AppModel.titleTags(name).tags,id:\.self) { tag in TaggedTitle(name:"【\(tag)】",size:14) }
                    Text.highlighted(AppModel.titleTags(name).tags.isEmpty ? name : AppModel.titleTags(name).title,needle:query).font(.system(size:14,weight:chain ? .semibold : .regular)).lineLimit(1)
                }
                if chain, facts?.from != nil || facts?.to != nil {
                    HStack(spacing:6) {
                        if let from = facts?.from { pill(from,main:false); arrow }
                        pill(name,main:true)
                        if let to = facts?.to { arrow; pill(to,main:false) }
                    }
                }
            }
            Spacer(minLength:0)
        }
        .padding(.horizontal,18).padding(.vertical,chain ? 10 : 7)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(selected ? model.accentColor.opacity(0.14) : .clear)
        .contentShape(Rectangle())
    }
    private var arrow: some View { Image(systemName:"arrow.right").font(.system(size:10,weight:.semibold)).foregroundStyle(.tertiary) }
    private func pill(_ name: String, main: Bool) -> some View {
        let stripped = AppModel.titleTags(name).title, title = stripped.isEmpty ? name : stripped
        return Text(title.count > 22 ? title.prefix(21) + "…" : title).font(.system(size:11.5,weight:main ? .semibold : .regular)).lineLimit(1).fixedSize()
            .foregroundStyle(main ? Color(white:0.09) : Color.secondary)
            .padding(.horizontal,8).frame(height:22)
            .background(main ? Color.acPink : Color.wash,in:RoundedRectangle(cornerRadius:6,style:.continuous))
    }
}

struct VaultSearchView: View {
    @EnvironmentObject var model: AppModel
    @State private var text = ""
    @State private var settledQuery = ""
    @State private var hits: [AppModel.SearchHit] = []
    @State private var selection = 0
    @State private var searchWork: DispatchWorkItem?
    @FocusState private var focused: Bool
    private var vaultKey: String { "\(model.indexGeneration)|\(model.searchRevision)" }
    var body: some View {
        let hasQuery = !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        PaletteOverlay(onClose:{ model.showingSearch = false }) {
            HStack(spacing:10) {
                Image(systemName:"magnifyingglass").font(.system(size:16)).foregroundStyle(.secondary)
                TextField(model.localized("搜索全部页面"),text:$text).textFieldStyle(.plain).font(.system(size:18)).focused($focused)
                    .onSubmit { openSelected() }
                    .onExitCommand { model.showingSearch = false }
            }.padding(.horizontal,18).frame(height:58)
            if hasQuery {
                Rectangle().fill(Color.faint).frame(height:1)
                if hits.isEmpty {
                    Text(model.localized("没有找到匹配的文件")).font(.system(size:12)).foregroundStyle(.tertiary).frame(maxWidth:.infinity,alignment:.leading).padding(18)
                } else {
                    let titleHits = hits.filter(\.titleMatch)
                    let bodyHits = hits.filter { !$0.titleMatch }
                    let showHeaders = !titleHits.isEmpty && !bodyHits.isEmpty
                    let sectionOverhead = showHeaders ? 73 : 0
                    ScrollViewReader { proxy in
                        BookScrollView(accent:model.accentColor,inset:12,trailing:4) {
                            LazyVStack(alignment:.leading,spacing:0) {
                                if !titleHits.isEmpty {
                                    if showHeaders {
                                        SearchSectionHeader(title:model.localized("标题匹配"),count:titleHits.count,icon:"doc.text.fill",tint:model.accentColor,prominent:true)
                                    }
                                    ForEach(Array(titleHits.enumerated()),id:\.element.id) { i,hit in
                                        SearchHitRow(hit:hit,query:settledQuery,selected:i == selection,accent:model.accentColor)
                                            .equatable()
                                            .id(i)
                                            .onTapGesture { model.openHit(hit.entry,text:text) }
                                    }
                                }
                                if showHeaders {
                                    Rectangle().fill(Color.faint).frame(height:1).padding(.horizontal,18).padding(.vertical,6)
                                }
                                if !bodyHits.isEmpty {
                                    if showHeaders {
                                        SearchSectionHeader(title:model.localized("正文提到"),count:bodyHits.count,icon:"text.alignleft",tint:.secondary,prominent:false)
                                    }
                                    ForEach(Array(bodyHits.enumerated()),id:\.element.id) { i,hit in
                                        let idx = titleHits.count + i
                                        SearchHitRow(hit:hit,query:settledQuery,selected:idx == selection,accent:model.accentColor)
                                            .equatable()
                                            .id(idx)
                                            .onTapGesture { model.openHit(hit.entry,text:text) }
                                    }
                                }
                            }.padding(.vertical,6)
                        }
                        .frame(height:min(CGFloat(hits.count) * 62 + CGFloat(sectionOverhead) + 12,520))
                        .onChange(of:selection) { _,value in proxy.scrollTo(value) }
                    }
                }
            }
        }
        .onAppear {
            model.refreshSilently(force:true)
            DispatchQueue.main.async { focused = true }
        }
        .onDisappear { searchWork?.cancel(); searchWork = nil }
        .onChange(of:text) { _,_ in
            selection = 0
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
        if settledQuery == text, hits.indices.contains(selection) {
            model.openHit(hits[selection].entry,text:text)
        } else {
            let syncHits = model.searchVault(text)
            let idx = syncHits.indices.contains(selection) ? selection : 0
            if syncHits.indices.contains(idx) { model.openHit(syncHits[idx].entry,text:text) }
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
            return
        }
        let work = DispatchWorkItem {
            model.searchVaultAsync(current,limit:40) { result in
                hits = result
                settledQuery = current
                if selection >= result.count { selection = max(result.count - 1,0) }
            }
        }
        searchWork = work
        if immediate {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.035,execute:work)
        }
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
            Image(systemName:icon).font(.system(size:10.5,weight:.semibold)).foregroundStyle(prominent ? tint : .secondary)
            Text(title).font(.system(size:11,weight:.semibold)).foregroundStyle(prominent ? tint : .secondary)
            Text("\(count)").font(.system(size:10,weight:.semibold).monospacedDigit())
                .foregroundStyle(prominent ? tint : .secondary)
                .padding(.horizontal,6).padding(.vertical,1.5)
                .background(prominent ? tint.opacity(0.14) : Color.wash,in:Capsule())
            Spacer(minLength:0)
        }
        .padding(.horizontal,18).padding(.top,8).padding(.bottom,4)
    }
}

private struct SearchHitRow: View, Equatable {
    let hit: AppModel.SearchHit
    let query: String
    let selected: Bool
    let accent: Color
    static func == (lhs: SearchHitRow, rhs: SearchHitRow) -> Bool {
        lhs.hit == rhs.hit && lhs.query == rhs.query && lhs.selected == rhs.selected
    }
    var body: some View {
        let name = AppModel.editableName(hit.entry), folder = (hit.entry.relativePath as NSString).deletingLastPathComponent
        let isTitle = hit.titleMatch
        HStack(alignment:.top,spacing:12) {
            Image(systemName:isTitle ? "doc.text.fill" : "text.alignleft")
                .font(.system(size:isTitle ? 14 : 13))
                .foregroundStyle(isTitle ? accent : .secondary)
                .frame(width:16).padding(.top,2)
            VStack(alignment:.leading,spacing:3) {
                HStack(spacing:8) {
                    if isTitle {
                        Text.highlighted(name,needle:query,opacity:0.34).font(.system(size:14.5,weight:.semibold)).lineLimit(1)
                    } else {
                        Text(name).font(.system(size:13.5,weight:.medium)).foregroundStyle(.primary.opacity(0.84)).lineLimit(1)
                    }
                    Text(folder).font(.system(size:11)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                }
                if !hit.snippet.isEmpty {
                    Text.highlighted(hit.snippet,needle:query,opacity:isTitle ? 0.22 : 0.30)
                        .font(.system(size:12))
                        .foregroundStyle(Color.secondary.opacity(isTitle ? 0.85 : 1))
                        .lineLimit(2)
                }
            }
            Spacer(minLength:0)
        }
        .padding(.horizontal,18).padding(.vertical,isTitle ? 9 : 8)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(selected ? accent.opacity(0.14) : .clear)
        .overlay(alignment:.leading) {
            if isTitle {
                RoundedRectangle(cornerRadius:1.5)
                    .fill(accent.opacity(selected ? 0.9 : 0.45))
                    .frame(width:3)
                    .padding(.vertical,7)
                    .padding(.leading,6)
            }
        }
        .contentShape(Rectangle())
    }
}
