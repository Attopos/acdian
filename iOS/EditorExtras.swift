import SwiftUI
import QuickLookThumbnailing
import UIKit

private func extrasStableSeed(_ text: String) -> UInt32 {
    var h: UInt32 = 2166136261
    for byte in text.utf8 {
        h ^= UInt32(byte)
        h = h &* 16777619
    }
    return h
}

struct ModuleSheet: View {
    @ObservedObject var model: AppModel
    let module: PageModule?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "sparkles"
    @State private var color = "pink"
    private static let charcoalSymbolPresets: [String] = [
        "sparkles", "paperplane", "flag", "character.bubble", "graduationcap",
        "paintbrush.pointed", "terminal", "map", "doc.text.magnifyingglass",
        "book.closed", "photo.on.rectangle.angled", "lock.shield", "folder"
    ]

    var body: some View {
        let canSave = !name.trimmingCharacters(in:.whitespaces).isEmpty
        let currentGlyph = ACCharcoalGlyph.forSymbol(icon)
        NavigationStack {
            ZStack {
                PaperSurface()
                VStack(spacing:0) {
                    ACPrintSheetHeader(
                        code:"",
                        title:module == nil ? model.localized("新建模块") : model.localized("编辑模块"),
                        collage:.scissors
                    ) {
                        dismiss()
                    }

                    ScrollView {
                        VStack(alignment:.leading,spacing:20) {
                            HStack {
                                Spacer()
                                ZStack {
                                    RoundedRectangle(cornerRadius:16,style:.continuous)
                                        .fill(ACPalette.mineralIndigoField)
                                    RoundedRectangle(cornerRadius:16,style:.continuous)
                                        .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                                    ACCharcoalIcon(glyph:currentGlyph,size:28,tint:.onAccent)
                                }
                                .frame(width:64,height:64)
                                Spacer()
                            }
                            .padding(.top,8)

                            TextField(model.localized("模块名称"),text:$name)
                                .font(.editorial(16,weight:.medium))
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal,14)
                                .padding(.vertical,12)
                                .background(
                                    RoundedRectangle(cornerRadius:12,style:.continuous)
                                        .fill(ACPalette.surfaceCard)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius:12,style:.continuous)
                                        .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                                )
                                .accessibilityIdentifier("moduleName")

                            VStack(alignment:.leading,spacing:10) {
                                Text(model.localized("图标"))
                                    .font(ACFont.tech(11.5,weight:.semibold))
                                    .tracking(0.3)
                                    .foregroundStyle(ACPalette.mineralIndigo)
                                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:6),spacing:8) {
                                    ForEach(Self.charcoalSymbolPresets,id:\.self) { symbol in
                                        let glyph = ACCharcoalGlyph.forSymbol(symbol)
                                        let active = glyph == currentGlyph
                                        Button {
                                            UISelectionFeedbackGenerator().selectionChanged()
                                            icon = symbol
                                        } label: {
                                            ACCharcoalIcon(glyph:glyph,size:19,tint:active ? .onAccent : .ink)
                                                .frame(maxWidth:.infinity)
                                                .frame(height:44)
                                                .background(
                                                    RoundedRectangle(cornerRadius:10,style:.continuous)
                                                        .fill(active ? ACPalette.mineralIndigoField : ACPalette.surfaceCard)
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius:10,style:.continuous)
                                                        .strokeBorder(Color.ink.opacity(active ? 0 : 0.08),lineWidth:0.85)
                                                )
                                                .contentShape(RoundedRectangle(cornerRadius:10,style:.continuous))
                                        }
                                        .buttonStyle(ACStampPressStyle(depth:1.2,haptic:nil))
                                    }
                                }
                            }

                            Button {
                                if let module {
                                    model.updateModule(module.id,name:name,icon:icon,color:color)
                                    dismiss()
                                } else if model.createModule(name:name,icon:icon,color:color) {
                                    dismiss()
                                }
                            } label: {
                                Text(module == nil ? model.localized("创建") : model.localized("保存"))
                                    .font(ACFont.tech(12.5,weight:.semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(ACPalette.onAccent)
                                    .frame(maxWidth:.infinity)
                                    .padding(.vertical,13)
                                    .background(
                                        RoundedRectangle(cornerRadius:12,style:.continuous)
                                            .fill(ACPalette.accentFill)
                                    )
                                    .shadow(color:.black.opacity(0.08),radius:12,y:4)
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.medium))
                            .disabled(!canSave)
                            .opacity(canSave ? 1 : 0.45)
                            .padding(.top,4)
                            .accessibilityIdentifier("moduleDone")
                        }
                        .padding(16)
                        .padding(.bottom,20)
                    }
                }
            }
            .toolbar(.hidden,for:.navigationBar)
        }
        .onAppear { if let module { name = module.name; icon = module.icon; color = module.color } }
    }
}

struct EditableCardIndex: View {
    @ObservedObject var model: AppModel
    let file: VaultEntry
    @State private var instance: ComponentInstance?
    @State private var group: String?
    @State private var query = ""
    @State private var debouncedNeedle = ""
    @State private var showFindBar = false
    @State private var cards: [Card] = []
    @State private var byKey: [String:Card] = [:]
    @State private var cardGroups: [String] = [Self.all, Self.starred]
    @State private var notes: [String:String] = [:]
    @State private var foldedNotes: [String:String] = [:]
    @FocusState private var findFocused: Bool
    nonisolated private static let all = "\u{2217}all", starred = "\u{2217}saved"
    private struct Card: Identifiable { let page: VaultEntry; let name: String; let foldedName: String; let key: String; let group: String; var id: String { page.relativePath } }

    private func openFindBar() {
        withAnimation(ACMotion.silk) { showFindBar = true }
        DispatchQueue.main.async { findFocused = true }
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            query = ""
            debouncedNeedle = ""
        }
        findFocused = false
    }

    var body: some View {
        ZStack {
            PaperSurface()
            if let instance {
                let prefix = instance.source + "/"
                let current = group.flatMap { cardGroups.contains($0) ? $0 : nil } ?? Self.starred
                let needle = showFindBar ? debouncedNeedle : ""
                let shown: [Card] = !needle.isEmpty ? cards.filter { $0.foldedName.contains(needle) || (foldedNotes[$0.id] ?? "").contains(needle) }
                    : current == Self.all ? cards : current == Self.starred ? instance.saved.compactMap { byKey[$0] } : cards.filter { $0.group == current }
                let perRow = min(max(instance.columns,2),6)
                let headerTitle = model.activeModule?.name ?? (file.name as NSString).deletingPathExtension
                let totem = ACTotemKind.forModule(folder:instance.source,icon:model.activeModule?.icon ?? "")
                VStack(spacing:14) {
                    HStack(alignment:.center,spacing:12) {
                        ACTotemPlaque(kind:totem,size:42)
                        ACPosterTitle(text:headerTitle,size:30)
                            .lineLimit(1)
                        Spacer(minLength:8)
                        Picker("",selection:Binding(get:{ current },set:{ group = $0 })) {
                            ForEach(cardGroups,id:\.self) { Text($0 == Self.all ? model.localized("全部") : $0 == Self.starred ? "★" : $0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .padding(.horizontal,10)
                        .frame(minHeight:40)
                        .background(
                            RoundedRectangle(cornerRadius:11,style:.continuous)
                                .fill(ACPalette.surfaceCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius:11,style:.continuous)
                                .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                        )
                        .accessibilityIdentifier("cardGroup")

                        HStack(spacing:0) {
                            Button {
                                change { $0.columns = $1 }(max(2,perRow - 1))
                            } label: {
                                ACCharcoalIcon(glyph:.minus,size:13.5)
                                    .frame(width:40,height:40)
                                    .contentShape(Rectangle())
                            }
                            .disabled(perRow <= 2)
                            .opacity(perRow <= 2 ? 0.35 : 1)
                            Rectangle().fill(Color.ink.opacity(0.09)).frame(width:0.8,height:20)
                            HStack(spacing:4) {
                                ACCharcoalIcon(glyph:.split,size:13,tint:.muted)
                                Text(model.language.number(perRow))
                                    .font(ACFont.tech(11.5,weight:.semibold))
                                    .monospacedDigit()
                            }
                            .frame(minWidth:44,minHeight:40)
                            Rectangle().fill(Color.ink.opacity(0.09)).frame(width:0.8,height:20)
                            Button {
                                change { $0.columns = $1 }(min(6,perRow + 1))
                            } label: {
                                ACCharcoalIcon(glyph:.plus,size:13.5)
                                    .frame(width:40,height:40)
                                    .contentShape(Rectangle())
                            }
                            .disabled(perRow >= 6)
                            .opacity(perRow >= 6 ? 0.35 : 1)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.ink)
                        .background(
                            RoundedRectangle(cornerRadius:11,style:.continuous)
                                .fill(ACPalette.surfaceCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius:11,style:.continuous)
                                .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                        )
                        .accessibilityIdentifier("cardColumns")
                    }
                    .padding(.horizontal,16)
                    .padding(.top,14 + (showFindBar ? 52 : 0))

                    ScrollView {
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12,alignment:.top),count:perRow),spacing:12) {
                            ForEach(shown) { card in
                                let saved = instance.saved.contains(card.key)
                                ZStack(alignment:.topTrailing) {
                                    Button { model.open(card.page) } label: {
                                        VStack(alignment:.leading,spacing:6) {
                                            Text(card.name)
                                                .font(.editorial(17,weight:.semibold))
                                                .foregroundStyle(saved ? Color.acPink : Color.ink)
                                                .lineLimit(2)
                                                .minimumScaleFactor(0.72)
                                                .padding(.trailing,28)
                                            Text(notes[card.id] ?? "")
                                                .font(.editorial(12.5))
                                                .foregroundStyle(Color.ink.opacity(0.58))
                                                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                                        }
                                        .padding(14)
                                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                                        .aspectRatio(1,contentMode:.fit)
                                        .background(
                                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                                .fill(ACPalette.surfaceCard)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                                .strokeBorder(saved ? Color.acPink.opacity(0.38) : Color.ink.opacity(0.09),lineWidth:0.85)
                                        )
                                        .shadow(color:.black.opacity(0.035),radius:10,y:3)
                                        .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))

                                    Button {
                                        change { instance,_ in instance.saved = ComponentInstance.toggled(card.key,in:instance.saved) }(0)
                                    } label: {
                                        ACCharcoalIcon(glyph:.sparkStar,size:15.5,active:saved,tint:saved ? .rose : .muted)
                                            .frame(width:44,height:44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                    .accessibilityLabel(model.localized(saved ? "取消收藏" : "收藏"))
                                    .accessibilityIdentifier("star-" + card.name)
                                }
                            }
                        }
                        .padding(.horizontal,16)
                        .padding(.vertical,4)
                        .padding(.bottom,24)

                        if shown.isEmpty {
                            ACSpotIllustration(kind:.emptyPage,height:96)
                                .frame(maxWidth:.infinity)
                                .padding(.top,48)
                        }
                    }
                }
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .overlay(alignment:.topTrailing) {
                    if showFindBar {
                        ACFloatingFindBar(
                            query:$query,
                            placeholder:model.localized("在页面中查找"),
                            matchCount:shown.count,
                            isFocused:$findFocused,
                            onSubmit:{
                                if let first = shown.first {
                                    model.open(first.page)
                                }
                            },
                            onClose:closeFindBar
                        )
                        .padding(.top,12)
                        .padding(.horizontal,16)
                        .transition(.move(edge:.top).combined(with:.opacity))
                    }
                }
                .toolbar {
                    ToolbarItem(placement:.topBarTrailing) {
                        Button {
                            if showFindBar { closeFindBar() } else { openFindBar() }
                        } label: {
                            ACCharcoalIcon(glyph:.search,size:16.5,active:showFindBar,tint:showFindBar ? .rose : .ink)
                        }
                        .accessibilityLabel(model.localized("在页面中查找"))
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { note in
                    let isSplitFind = (note.userInfo?["split"] as? Bool) == true
                    let thisIsSplit = model.splitEntry?.relativePath == file.relativePath && model.selected != nil
                    guard isSplitFind == thisIsSplit else { return }
                    openFindBar()
                }
                .onChange(of:file.id) { _, _ in
                    showFindBar = false
                    query = ""
                    debouncedNeedle = ""
                    findFocused = false
                }
                .task(id:"\(instance.source)-\(model.indexGeneration)") {
                    let files = model.index?.files ?? []
                    let built = await Task.detached(priority:.userInitiated) {
                        let list: [Card] = files.filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" }.map { page in
                            let name = String(page.name.dropLast(3))
                            let first = name.prefix(1).uppercased()
                            let grp = (first.count == 1 && first.unicodeScalars.first.map { $0.value >= 65 && $0.value <= 90 } == true) ? first : "#"
                            return Card(page:page,name:name,foldedName:AppModel.searchFold(name),key:String(page.relativePath.dropFirst(prefix.count).dropLast(3)),group:grp)
                        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                        let map = Dictionary(list.map { ($0.key,$0) },uniquingKeysWith: { first,_ in first })
                        let groups = [Self.all,Self.starred] + Array(Set(list.map(\.group))).sorted()
                        return (list, map, groups)
                    }.value
                    guard !Task.isCancelled else { return }
                    cards = built.0
                    byKey = built.1
                    cardGroups = built.2
                }
                .task(id:query) {
                    let trimmed = query.trimmingCharacters(in:.whitespaces)
                    if trimmed.isEmpty {
                        debouncedNeedle = ""
                        return
                    }
                    try? await Task.sleep(for:.milliseconds(100))
                    guard !Task.isCancelled else { return }
                    debouncedNeedle = AppModel.searchFold(trimmed)
                }
                .task(id:"\(instance.source)-\(model.searchedPageCount)") {
                    let pages = model.searchedPages.filter { $0.path.hasPrefix(prefix) }
                    let computed = await Task.detached {
                        var rawNotes: [String:String] = [:]
                        var folded: [String:String] = [:]
                        rawNotes.reserveCapacity(pages.count)
                        folded.reserveCapacity(pages.count)
                        for p in pages {
                            if rawNotes[p.path] == nil {
                                let note = ComponentStore.cardNote(p.text)
                                rawNotes[p.path] = note
                                folded[p.path] = AppModel.searchFold(note)
                            }
                        }
                        return (rawNotes, folded)
                    }.value
                    guard !Task.isCancelled else { return }
                    notes = computed.0
                    foldedNotes = computed.1
                }
            } else {
                ACSpriteLoopView(kind:.pages,height:84,fps:5.5)
                    .task(id:file.id) { instance = try? JSONDecoder().decode(ComponentInstance.self,from:await ReaderFiles.data(file.url)) }
            }
        }
    }
    private func change(_ edit: @escaping (inout ComponentInstance, Int) -> Void) -> (Int) -> Void {
        { value in
            guard var updated = instance else { return }
            edit(&updated,value); instance = updated
            model.updateComponent(file,updated)
        }
    }
}

struct AttachmentsGrid: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case all, images, videos, unused
        var id: String { rawValue }
    }
    @ObservedObject var model: AppModel
    let module: PageModule
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var usage: [String:[String]] = [:]
    @State private var addedDates: [String:Date] = [:]
    @State private var counted = false
    @State private var confirmingClean = false
    @State private var renamingEntry: VaultEntry?
    @State private var showFindBar = false
    @State private var findQuery = ""
    @FocusState private var findFocused: Bool
    nonisolated private static func addedDate(of url: URL, modified: Date?) -> Date {
        let vals = try? url.resourceValues(forKeys:[.addedToDirectoryDateKey,.creationDateKey,.contentModificationDateKey])
        return vals?.addedToDirectoryDate ?? vals?.creationDate ?? vals?.contentModificationDate ?? modified ?? .distantPast
    }
    private static func isProtectedSubfolder(_ relativePath: String) -> Bool {
        relativePath.hasPrefix(StickerStore.folderPath + "/") || relativePath.hasPrefix(BookStore.folderPath + "/")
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
    private func scopeTitle(for filter: Filter) -> String? {
        switch filter {
        case .all: return nil
        case .images: return model.localized("图片")
        case .videos: return model.localized("视频")
        case .unused: return model.localized("未被引用")
        }
    }
    var body: some View {
        let isCompact = sizeClass == .compact
        let rawMedia: [VaultEntry] = model.memo("ios.mediaRaw:" + module.folder) {
            (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(module.folder + "/") && MediaKinds.isMedia($0.ext) }
        }
        let media = rawMedia.sorted { a, b in
            let da = addedDates[a.relativePath] ?? a.modified ?? .distantPast
            let db = addedDates[b.relativePath] ?? b.modified ?? .distantPast
            if da != db { return da > db }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        let totalBytes = media.reduce(0) { $0 + $1.size }
        let sizeText = ByteCountFormatter.string(fromByteCount:Int64(totalBytes),countStyle:.file)
        let stickerFiles = Set(model.stickers.map(\.file))
        let unusedFiles: [VaultEntry] = (counted && model.allPagesSearched)
            ? media.filter { usage[$0.relativePath] == nil && !Self.isProtectedSubfolder($0.relativePath) && !stickerFiles.contains($0.relativePath) }
            : []
        let activeFilter = Filter(rawValue:model.activeSectionPath ?? "") ?? .all
        let categoryShown: [VaultEntry] = {
            switch activeFilter {
            case .all: return media
            case .images: return media.filter { MediaKinds.images.contains($0.ext) }
            case .videos: return media.filter { MediaKinds.videos.contains($0.ext) }
            case .unused: return unusedFiles
            }
        }()
        let findNeedle = showFindBar ? AppModel.searchFold(findQuery.trimmingCharacters(in:.whitespacesAndNewlines)) : ""
        let shown: [VaultEntry] = findNeedle.isEmpty
            ? categoryShown
            : categoryShown.filter { file in
                AppModel.searchFold(file.name).contains(findNeedle)
                    || (usage[file.relativePath] ?? []).contains { AppModel.searchFold($0).contains(findNeedle) }
            }
        let activeScopeLabel = scopeTitle(for:activeFilter)
        return ZStack {
            PaperSurface()
            VStack(alignment:.leading,spacing:16) {
                VStack(alignment:.leading,spacing:12) {
                    ACEditorialMasthead(
                        title:activeScopeLabel ?? module.name,
                        breadcrumb:activeScopeLabel != nil ? module.name : nil,
                        motif:.prismFrame,
                        compact:isCompact,
                        onClearBreadcrumb:{
                            withAnimation(ACMotion.silk) { model.activeSectionPath = nil }
                        }
                    )

                    HStack(alignment:.center,spacing:8) {
                        Text(sizeText)
                            .font(ACFont.tech(11,weight:.medium))
                            .foregroundStyle(Color.ink.opacity(0.52))
                            .padding(.horizontal,9)
                            .padding(.vertical,4)
                            .background(Capsule(style:.continuous).fill(Color.ink.opacity(0.05)))
                            .fixedSize()
                        Spacer(minLength:4)
                        if !unusedFiles.isEmpty {
                            cleanUnusedButton
                        }
                    }
                }
                .padding(.horizontal,20)
                .padding(.top,(isCompact ? 14 : 28) + (showFindBar ? 54 : 0))

                if shown.isEmpty {
                    VStack(spacing:12) {
                        Spacer()
                        ACSignalArtwork(kind:.stack,height:96)
                        Spacer()
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:145,maximum:200),spacing:14)],spacing:16) {
                            ForEach(shown) { file in
                                let unused = counted && model.allPagesSearched && usage[file.relativePath] == nil && !Self.isProtectedSubfolder(file.relativePath) && !stickerFiles.contains(file.relativePath)
                                Button { model.open(file) } label: {
                                    VStack(alignment:.leading,spacing:6) {
                                        Thumbnail(file:file)
                                            .frame(height:118)
                                            .frame(maxWidth:.infinity)
                                            .overlay {
                                                if MediaKinds.videos.contains(file.ext) {
                                                    ACCharcoalIcon(glyph:.film,size:14,tint:.onAccent)
                                                        .frame(width:30,height:30)
                                                        .background(Circle().fill(Color.black.opacity(0.54)))
                                                }
                                            }
                                            .overlay(alignment:.topTrailing) {
                                                if unused {
                                                    Circle()
                                                        .fill(Color.acPink)
                                                        .frame(width:6.5,height:6.5)
                                                        .overlay(Circle().strokeBorder(Color.canvas,lineWidth:1))
                                                        .padding(8)
                                                }
                                            }
                                            .background(ACPalette.surfaceCard)
                                            .clipShape(RoundedRectangle(cornerRadius:11,style:.continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius:11,style:.continuous)
                                                    .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                                            )
                                            .shadow(color:.black.opacity(0.04),radius:8,y:2)
                                        Text(file.name)
                                            .font(ACFont.tech(10.5))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                            .foregroundStyle(Color.ink.opacity(0.76))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                                .contextMenu {
                                    Button { renamingEntry = file } label: { Label(model.localized("重命名"),systemImage:"pencil") }
                                    Button(role:.destructive) { model.delete(file) } label: { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
                                }
                            }
                        }
                        .padding(.horizontal,20)
                        .padding(.top,4)
                        .padding(.bottom,28)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
        }
        .overlay(alignment:isCompact ? .top : .topTrailing) {
            if showFindBar {
                ACFloatingFindBar(
                    query:$findQuery,
                    placeholder:model.localized("在页面中查找"),
                    matchCount:shown.count,
                    isFocused:$findFocused,
                    onSubmit:{
                        if let first = shown.first { model.open(first) }
                    },
                    onClose:closeFindBar
                )
                .padding(.top,isCompact ? 10 : 14)
                .padding(.horizontal,20)
                .transition(.move(edge:.top).combined(with:.opacity))
            }
        }
        .toolbar {
            ToolbarItemGroup(placement:.topBarTrailing) {
                Menu {
                    Button {
                        withAnimation(ACMotion.silk) { model.activeSectionPath = nil }
                    } label: {
                        if activeFilter == .all {
                            Label(model.localized("全部"),systemImage:"checkmark")
                        } else {
                            Text(model.localized("全部"))
                        }
                    }
                    Button {
                        withAnimation(ACMotion.silk) { model.activeSectionPath = "images" }
                    } label: {
                        if activeFilter == .images {
                            Label(model.localized("图片"),systemImage:"checkmark")
                        } else {
                            Text(model.localized("图片"))
                        }
                    }
                    Button {
                        withAnimation(ACMotion.silk) { model.activeSectionPath = "videos" }
                    } label: {
                        if activeFilter == .videos {
                            Label(model.localized("视频"),systemImage:"checkmark")
                        } else {
                            Text(model.localized("视频"))
                        }
                    }
                    if counted || !unusedFiles.isEmpty {
                        Button {
                            withAnimation(ACMotion.silk) { model.activeSectionPath = "unused" }
                        } label: {
                            if activeFilter == .unused {
                                Label(model.localized("未被引用"),systemImage:"checkmark")
                            } else {
                                Text(model.localized("未被引用"))
                            }
                        }
                    }
                } label: {
                    ACCharcoalIcon(
                        glyph:.outline,
                        size:17,
                        active:activeFilter != .all,
                        tint:activeFilter != .all ? .rose : .ink
                    )
                }
                .accessibilityLabel(model.localized("筛选"))
                .accessibilityIdentifier("attachmentsFilterMenu")

                Button {
                    if showFindBar { closeFindBar() } else { openFindBar() }
                } label: {
                    ACCharcoalIcon(
                        glyph:.search,
                        size:16.5,
                        active:showFindBar,
                        tint:showFindBar ? .rose : .ink
                    )
                }
                .accessibilityLabel(model.localized("在页面中查找"))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { _ in
            guard model.selected == nil,
                  !model.showingTrash,
                  model.activeModule?.id == module.id,
                  module.kind == .attachments else { return }
            openFindBar()
        }
        .onChange(of:module.id) { _, _ in
            showFindBar = false
            findQuery = ""
            findFocused = false
        }
        .sheet(item:$renamingEntry) { entry in RenameSheet(model:model,entry:entry) }
        .confirmationDialog(model.localized("清除未使用"),isPresented:$confirmingClean,titleVisibility:.visible) {
            Button(role:.destructive) {
                model.deleteBatch(unusedFiles)
            } label: {
                let bytes = Int64(unusedFiles.reduce(0) { $0 + $1.size })
                let sizeStr = ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
                Text("\(model.localized("移到垃圾桶")) (\(sizeStr))")
            }
            Button(model.localized("取消"),role:.cancel) {}
        }
        .task(id:"\(module.folder)-\(model.indexGeneration)") {
            let folderPrefix = module.folder + "/"
            let items = (model.index?.files ?? [])
                .filter { $0.relativePath.hasPrefix(folderPrefix) && MediaKinds.isMedia($0.ext) }
                .map { ($0.relativePath, $0.url, $0.modified) }
            let dates = await Task.detached(priority:.utility) {
                var result: [String:Date] = [:]
                result.reserveCapacity(items.count)
                for (path, url, modified) in items {
                    result[path] = Self.addedDate(of:url,modified:modified)
                }
                return result
            }.value
            if !Task.isCancelled { addedDates = dates }
        }
        .task(id:"\(module.folder)-\(model.searchedPageCount)") {
            guard let index = model.index else { return }
            let pages = model.searchedPages, folder = module.folder
            usage = await Task.detached { AttachmentReferences.usage(pages:pages,index:index,folder:folder) }.value
            counted = true
        }
    }

    private var cleanUnusedButton: some View {
        Button { confirmingClean = true } label: {
            HStack(spacing:5) {
                ACCharcoalIcon(glyph:.trash,size:13.5,tint:.rose)
                Text(model.localized("清除未使用"))
                    .font(ACFont.tech(11.5,weight:.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.acPink)
            .padding(.horizontal,12)
            .frame(minHeight:34)
            .background(
                Capsule(style:.continuous)
                    .fill(Color.acPink.opacity(0.09))
            )
            .overlay(
                Capsule(style:.continuous)
                    .strokeBorder(Color.acPink.opacity(0.22),lineWidth:0.8)
            )
            .contentShape(Capsule(style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.medium))
        .accessibilityLabel(model.localized("清除未使用"))
        .fixedSize()
    }
}

private struct Thumbnail: View {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()
    let file: VaultEntry
    @State private var image: UIImage?
    private var cacheKey: NSString {
        "\(file.relativePath)|\(file.size)|\(file.modified?.timeIntervalSince1970 ?? 0)" as NSString
    }
    var body: some View {
        Group {
            if let image { Image(uiImage:image).resizable().scaledToFill() }
            else { ACCharcoalIcon(glyph:MediaKinds.videos.contains(file.ext) ? .film : .photo,size:26,tint:.muted) }
        }.task(id:file.id) {
            let key = cacheKey
            if let hit = Self.cache.object(forKey:key) {
                image = hit
                return
            }
            try? await ReaderFiles.materialize(file.url)
            let req = QLThumbnailGenerator.Request(fileAt:file.url,size:CGSize(width:320,height:320),scale:UIScreen.main.scale,representationTypes:.thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:req) {
                let img = rep.uiImage
                let cost = max(1,Int(img.size.width * img.scale * img.size.height * img.scale * 4))
                Self.cache.setObject(img,forKey:key,cost:cost)
                if !Task.isCancelled { image = img }
                return
            }
            guard MediaKinds.images.contains(file.ext), let data = try? await ReaderFiles.data(file.url) else { return }
            let fallback = await Task.detached { UIImage(data:data)?.preparingThumbnail(of:CGSize(width:320,height:320)) }.value
            if let fallback {
                let cost = max(1,Int(fallback.size.width * fallback.scale * fallback.size.height * fallback.scale * 4))
                Self.cache.setObject(fallback,forKey:key,cost:cost)
            }
            if !Task.isCancelled { image = fallback }
        }
    }
}

struct OutlineList: View {
    private struct Row: Identifiable {
        let index: Int
        let title: String
        let level: Int
        var id: Int { index }
    }
    @ObservedObject var model: AppModel
    @ObservedObject var chrome: EditorChromeState
    let embedPaper: Bool
    let done: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    init(model: AppModel, embedPaper: Bool = true, done: @escaping () -> Void) {
        self.model = model
        self.chrome = model.chrome
        self.embedPaper = embedPaper
        self.done = done
    }
    private var pageTitle: String {
        if model.isDraft {
            return model.draftTitle.trimmingCharacters(in:.whitespacesAndNewlines)
        }
        guard let entry = model.selected else { return "" }
        return AppModel.editableName(entry).trimmingCharacters(in:.whitespacesAndNewlines)
    }
    private var rows: [Row] {
        guard !model.headings.isEmpty else { return [] }
        let title = pageTitle
        if !title.isEmpty {
            return [Row(index:-1,title:title,level:1)]
                + model.headings.enumerated().map { Row(index:$0.offset,title:$0.element.title,level:$0.element.level) }
        }
        return model.headings.enumerated().map { Row(index:$0.offset,title:$0.element.title,level:$0.element.level) }
    }
    var body: some View {
        ZStack {
            if embedPaper {
                PaperSurface()
                    .overlay(Color.rail.opacity(0.45))
            }
            VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    Text(model.localized("目录"))
                        .font(ACFont.tech(11.5,weight:.medium))
                        .tracking(0.3)
                        .foregroundStyle(Color.ink.opacity(0.46))
                    Spacer(minLength:4)
                    Button(action:done) {
                        ACCharcoalIcon(glyph:.close,size:12,tint:.muted)
                            .frame(width:28,height:28)
                            .background(Circle().fill(Color.ink.opacity(0.055)))
                            .frame(width:40,height:40)
                            .contentShape(Rectangle())
                    }
                    .padding(-6)
                    .buttonStyle(ACStampPressStyle(depth:1.0,haptic:.light))
                    .accessibilityLabel(model.localized("收起"))
                    .accessibilityIdentifier("sheetClose")
                }
                .padding(.horizontal,18)
                .padding(.top,14)
                .padding(.bottom,8)

                if rows.isEmpty {
                    VStack(spacing:12) {
                        Spacer()
                        ACSignalArtwork(kind:.portal,height:84)
                        Spacer()
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        VStack(alignment:.leading,spacing:0) {
                            ForEach(rows) { row in
                                let active = row.index == chrome.activeHeading
                                let indent: CGFloat = row.level <= 2 ? 0 : 11
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    model.anchor = row.index < 0 ? "#" : "#heading-index:\(row.index)"
                                    model.activeHeading = row.index
                                    if sizeClass == .compact {
                                        done()
                                    }
                                } label: {
                                    HStack(spacing:0) {
                                        Text(row.title)
                                            .font(.editorial(13.5,weight:active ? .medium : .regular))
                                            .foregroundStyle(active ? Color.ink : Color.ink.opacity(0.64))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength:4)
                                    }
                                    .padding(.leading,13 + indent)
                                    .padding(.trailing,10)
                                    .padding(.vertical,7.5)
                                    .frame(maxWidth:.infinity,minHeight:36,alignment:.leading)
                                    .overlay(alignment:.leading) {
                                        if active {
                                            Capsule(style:.continuous)
                                                .fill(Color.acPink)
                                                .frame(width:2)
                                                .padding(.vertical,4)
                                                .offset(x:-0.5)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .overlay(alignment:.leading) {
                            Rectangle()
                                .fill(Color.ink.opacity(0.09))
                                .frame(width:1)
                                .padding(.vertical,4)
                        }
                        .padding(.leading,18)
                        .padding(.trailing,12)
                        .padding(.top,4)
                        .padding(.bottom,24)
                    }
                }
            }
        }
    }
}

private struct IOSBrandGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var strokes = Path()
        strokes.move(to:CGPoint(x:196,y:742))
        strokes.addLine(to:CGPoint(x:328,y:318))
        strokes.addCurve(to:CGPoint(x:374,y:318),control1:CGPoint(x:340,y:278),control2:CGPoint(x:362,y:278))
        strokes.addLine(to:CGPoint(x:455,y:596))
        strokes.addCurve(to:CGPoint(x:672,y:790),control1:CGPoint(x:490,y:720),control2:CGPoint(x:570,y:790))
        strokes.addCurve(to:CGPoint(x:856,y:678),control1:CGPoint(x:762,y:790),control2:CGPoint(x:826,y:744))
        strokes.move(to:CGPoint(x:856,y:352))
        strokes.addCurve(to:CGPoint(x:672,y:246),control1:CGPoint(x:826,y:290),control2:CGPoint(x:762,y:246))
        strokes.addCurve(to:CGPoint(x:540,y:296),control1:CGPoint(x:618,y:246),control2:CGPoint(x:574,y:264))
        let mark = CGAffineTransform(a:1,b:0,c:tan(-5 * .pi / 180),d:1,tx:0,ty:0)
            .concatenating(CGAffineTransform(translationX:22,y:-4))
            .concatenating(CGAffineTransform(translationX:-512,y:-512))
            .concatenating(CGAffineTransform(scaleX:0.88,y:0.88))
            .concatenating(CGAffineTransform(translationX:512,y:512))
        let scale = min(rect.width,rect.height) / 914
        let fit = CGAffineTransform(translationX:-55,y:-55)
            .concatenating(CGAffineTransform(scaleX:scale,y:scale))
            .concatenating(CGAffineTransform(translationX:rect.minX,y:rect.minY))
        return strokes.strokedPath(StrokeStyle(lineWidth:112,lineCap:.round,lineJoin:.round)).applying(mark).applying(fit)
    }
}

private struct IOSBrandMark: View {
    var size: CGFloat = 24
    var style: AppIconStyle = .pink
    @Environment(\.colorScheme) private var colorScheme
    private static let tileInk = Color(.sRGB,red:0x14/255.0,green:0x12/255.0,blue:0x17/255.0,opacity:1)

    var body: some View {
        let corner = size * 211 / 914
        let tile = style == .pink ? Color.acPink : Self.tileInk
        let glyph = style == .pink ? Self.tileInk : Color.acPink
        ZStack {
            RoundedRectangle(cornerRadius:corner).fill(tile)
            IOSBrandGlyph().fill(glyph)
        }
        .overlay {
            if style == .black && colorScheme == .dark {
                RoundedRectangle(cornerRadius:corner).strokeBorder(Color.white.opacity(0.14),lineWidth:1)
            }
        }
        .frame(width:size,height:size)
    }
}

private struct IOSSettingsSubHeader<Trailing: View>: View {
    let title: String
    let backLabel: String
    var providerLogo: AIProviderKind? = nil
    let onBack: () -> Void
    @ViewBuilder let trailing: () -> Trailing

    init(title: String, backLabel: String, providerLogo: AIProviderKind? = nil, onBack: @escaping () -> Void, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.backLabel = backLabel
        self.providerLogo = providerLogo
        self.onBack = onBack
        self.trailing = trailing
    }

    var body: some View {
        VStack(spacing:12) {
            HStack(alignment:.center,spacing:10) {
                Button(action:onBack) {
                    ACCharcoalIcon(glyph:.chevronLeft,size:13)
                        .frame(width:28,height:28)
                        .background(Circle().fill(Color.ink.opacity(0.06)))
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .padding(-8)
                .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
                .accessibilityLabel(backLabel)

                if let providerLogo {
                    AIProviderLogo(provider:providerLogo,size:22)
                }

                ACPosterTitle(text:title,size:20,weight:.semibold,animateOverprint:false)
                    .lineLimit(1)

                Spacer(minLength:8)

                trailing()
            }
            Rectangle()
                .fill(Color.ink.opacity(0.08))
                .frame(height:0.8)
        }
        .padding(.horizontal,20)
        .padding(.top,16)
        .padding(.bottom,6)
    }
}

struct SettingsSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var icon = UIApplication.shared.alternateIconName == nil ? AppIconStyle.pink : .black
    @State private var apiKey = ""
    @State private var geminiKey = ""
    @State private var calendarAuthorized = CalendarCaptureEngine.calendarAuthorized()

    private static let languageButtons: [(AppLanguage, String)] = [
        (.simplifiedChinese, "中文"),
        (.english, "EN"),
        (.spanish, "ES")
    ]

    var body: some View {
        let isCloud = (model.index?.root.path ?? "").contains("/Mobile Documents/")
        NavigationStack {
            ZStack {
                PaperSurface()
                VStack(spacing:0) {
                    ACPrintSheetHeader(code:"",title:model.localized("设置"),collage:.pressGears) {
                        dismiss()
                    }

                    ScrollView {
                        VStack(alignment:.leading,spacing:20) {
                            settingsSection(title:model.localized("通用")) {
                                VStack(spacing:0) {
                                    HStack {
                                        Text(model.localized("外观"))
                                            .font(.editorial(14.5,weight:.medium))
                                            .foregroundStyle(Color.ink)
                                        Spacer()
                                        HStack(spacing:2) {
                                            ForEach(AppAppearance.allCases) { option in
                                                let selected = model.appearance == option
                                                Button {
                                                    withAnimation(.easeInOut(duration:0.18)) { model.appearance = option }
                                                } label: {
                                                    Text(model.localized(option.title))
                                                        .font(ACFont.tech(11.5,weight:selected ? .semibold : .medium))
                                                        .foregroundStyle(selected ? Color.ink : Color.ink.opacity(0.55))
                                                        .frame(minWidth:40,minHeight:32)
                                                        .padding(.horizontal,6)
                                                        .background {
                                                            if selected {
                                                                RoundedRectangle(cornerRadius:8,style:.continuous)
                                                                    .fill(ACPalette.surfaceCard)
                                                                    .overlay(
                                                                        RoundedRectangle(cornerRadius:8,style:.continuous)
                                                                            .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.75)
                                                                    )
                                                                    .shadow(color:.black.opacity(0.05),radius:4,y:1)
                                                            }
                                                        }
                                                        .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
                                                }
                                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                                .accessibilityLabel(model.localized(option.title))
                                                .accessibilityAddTraits(selected ? .isSelected : [])
                                            }
                                        }
                                        .padding(3)
                                        .background(
                                            RoundedRectangle(cornerRadius:10,style:.continuous)
                                                .fill(Color.ink.opacity(0.05))
                                        )
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,10)

                                    Rectangle().fill(Color.ink.opacity(0.07)).frame(height:0.75).padding(.horizontal,14)

                                    HStack {
                                        Text(model.localized("语言"))
                                            .font(.editorial(14.5,weight:.medium))
                                            .foregroundStyle(Color.ink)
                                        Spacer()
                                        HStack(spacing:2) {
                                            ForEach(Self.languageButtons,id:\.0.id) { item in
                                                let selected = model.language == item.0
                                                Button {
                                                    withAnimation(.easeInOut(duration:0.18)) { model.language = item.0 }
                                                } label: {
                                                    Text(item.1)
                                                        .font(ACFont.tech(11.5,weight:selected ? .semibold : .medium))
                                                        .foregroundStyle(selected ? Color.ink : Color.ink.opacity(0.55))
                                                        .frame(minWidth:42,minHeight:32)
                                                        .padding(.horizontal,4)
                                                        .background {
                                                            if selected {
                                                                RoundedRectangle(cornerRadius:8,style:.continuous)
                                                                    .fill(ACPalette.surfaceCard)
                                                                    .overlay(
                                                                        RoundedRectangle(cornerRadius:8,style:.continuous)
                                                                            .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.75)
                                                                    )
                                                                    .shadow(color:.black.opacity(0.05),radius:4,y:1)
                                                            }
                                                        }
                                                        .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
                                                }
                                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                                .accessibilityLabel(item.0.name)
                                                .accessibilityAddTraits(selected ? .isSelected : [])
                                            }
                                        }
                                        .padding(3)
                                        .background(
                                            RoundedRectangle(cornerRadius:10,style:.continuous)
                                                .fill(Color.ink.opacity(0.05))
                                        )
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,10)

                                    Rectangle().fill(Color.ink.opacity(0.07)).frame(height:0.75).padding(.horizontal,14)

                                    HStack {
                                        Text(model.localized("图标"))
                                            .font(.editorial(14.5,weight:.medium))
                                            .foregroundStyle(Color.ink)
                                        Spacer()
                                        HStack(spacing:10) {
                                            ForEach(AppIconStyle.allCases) { style in
                                                let selected = icon == style
                                                Button {
                                                    icon = style
                                                    UIApplication.shared.setAlternateIconName(style == .black ? "AppIconBlack" : nil)
                                                } label: {
                                                    IOSBrandMark(size:26,style:style)
                                                        .padding(4)
                                                        .background(
                                                            RoundedRectangle(cornerRadius:10,style:.continuous)
                                                                .fill(Color.ink.opacity(0.04))
                                                        )
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius:10,style:.continuous)
                                                                .strokeBorder(selected ? Color.acPink : Color.ink.opacity(0.10),lineWidth:selected ? 1.5 : 0.85)
                                                        )
                                                        .frame(minWidth:44,minHeight:44)
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                                .accessibilityLabel(model.localized(style.title))
                                            }
                                        }
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,8)

                                    Rectangle().fill(Color.ink.opacity(0.07)).frame(height:0.75).padding(.horizontal,14)

                                    HStack {
                                        Text(model.localized("日历"))
                                            .font(.editorial(14.5,weight:.medium))
                                            .foregroundStyle(Color.ink)
                                        Spacer()
                                        if calendarAuthorized {
                                            ACBrushCheckView(size:16,animated:false)
                                                .frame(minWidth:44,minHeight:44)
                                        } else {
                                            Button {
                                                Task {
                                                    let ok = await CalendarCaptureEngine.requestCalendarPermission()
                                                    await MainActor.run {
                                                        calendarAuthorized = ok || CalendarCaptureEngine.calendarAuthorized()
                                                        if !calendarAuthorized, let url = URL(string:UIApplication.openSettingsURLString) {
                                                            UIApplication.shared.open(url)
                                                        }
                                                    }
                                                }
                                            } label: {
                                                Text(model.localized("授权"))
                                                    .font(ACFont.tech(11.5,weight:.bold))
                                                    .foregroundStyle(Color.acPink)
                                                    .padding(.horizontal,10)
                                                    .frame(minWidth:44,minHeight:44)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                        }
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,4)
                                }
                            }

                            settingsSection(title:"AI") {
                                VStack(spacing:0) {
                                    providerLink(.deepseek,key:$apiKey)
                                    Rectangle().fill(Color.ink.opacity(0.07)).frame(height:0.75).padding(.horizontal,14)
                                    providerLink(.gemini,key:$geminiKey)
                                }
                            }

                            settingsSection(title:model.localized("提示词")) {
                                VStack(spacing:0) {
                                    ForEach(Array(AIScenario.allCases.enumerated()),id:\.element.id) { idx, scenario in
                                        if idx > 0 {
                                            Rectangle().fill(Color.ink.opacity(0.07)).frame(height:0.75).padding(.horizontal,14)
                                        }
                                        NavigationLink {
                                            IOSScenarioPromptEditorView(model:model,scenario:scenario)
                                        } label: {
                                            HStack(spacing:10) {
                                                Circle()
                                                    .fill(model.isCustomPrompt(for:scenario) ? Color.acPink : Color.ink.opacity(0.24))
                                                    .frame(width:5,height:5)
                                                Text(model.localized(scenario.title))
                                                    .font(.editorial(14.5,weight:.regular))
                                                    .foregroundStyle(Color.ink)
                                                Spacer()
                                                ACCharcoalIcon(glyph:.chevronRight,size:11.5,tint:.muted)
                                            }
                                            .padding(.horizontal,14)
                                            .padding(.vertical,12)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            settingsSection(title:model.localized("数据位置")) {
                                HStack(spacing:10) {
                                    settingsLabel(isCloud ? "iCloud" : model.localized("本机"),glyph:isCloud ? .icloud : .folder,active:isCloud)
                                    Spacer()
                                    if isCloud {
                                        ACBrushCheckView(size:15,animated:false)
                                    }
                                }
                                .padding(.horizontal,14)
                                .padding(.vertical,12)
                            }
                        }
                        .padding(16)
                        .padding(.bottom,24)
                    }
                }
            }
            .toolbar(.hidden,for:.navigationBar)
            .onAppear {
                apiKey = AIKeychain.load(vaultRoot:model.index?.root)
                geminiKey = AIKeychain.load(named:"gemini-key",vaultRoot:model.index?.root)
                calendarAuthorized = CalendarCaptureEngine.calendarAuthorized()
            }
            .onChange(of:scenePhase) { _, phase in
                if phase == .active {
                    calendarAuthorized = CalendarCaptureEngine.calendarAuthorized()
                }
            }
        }
    }

    private func settingsSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text(title)
                .font(ACFont.tech(11.5,weight:.semibold))
                .tracking(0.3)
                .foregroundStyle(ACPalette.mineralIndigo)
                .padding(.leading,2)
            content()
                .background(
                    RoundedRectangle(cornerRadius:12,style:.continuous)
                        .fill(ACPalette.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius:12,style:.continuous)
                        .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                )
        }
    }

    private func settingsLabel(_ title: String, glyph: ACCharcoalGlyph, active: Bool = false) -> some View {
        HStack(spacing:10) {
            ACCharcoalIcon(glyph:glyph,size:15.5,active:active,tint:active ? .rose : .muted)
                .frame(width:20,alignment:.center)
            Text(title)
                .font(.editorial(14.5,weight:.medium))
                .foregroundStyle(Color.ink)
        }
    }

    @ViewBuilder private func providerLink(_ provider: AIProviderKind, key: Binding<String>) -> some View {
        let rawModel = provider == .deepseek ? model.aiModel : model.geminiModel
        let trimmedModel = rawModel.trimmingCharacters(in:.whitespacesAndNewlines)
        let activeModel = trimmedModel.isEmpty ? (provider == .deepseek ? AIConfig.defaultModel : AIService.defaultGeminiModel) : trimmedModel
        NavigationLink {
            IOSAIProviderDetailView(model:model,provider:provider,apiKey:key)
        } label: {
            HStack(spacing:10) {
                AIProviderLogo(provider:provider,size:20)
                Text(provider.name)
                    .font(.editorial(14.5,weight:.medium))
                    .foregroundStyle(Color.ink)
                Spacer(minLength:8)
                Text(activeModel)
                    .font(ACFont.tech(11,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.52))
                    .lineLimit(1)
                if !key.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    ACBrushCheckView(size:15,animated:false)
                }
                ACCharcoalIcon(glyph:.chevronRight,size:11.5,tint:.muted)
            }
            .padding(.horizontal,14)
            .padding(.vertical,12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct IOSAIProviderDetailView: View {
    @ObservedObject var model: AppModel
    let provider: AIProviderKind
    @Binding var apiKey: String
    @Environment(\.dismiss) private var dismiss
    @State private var testing = false
    @State private var testOK = false
    @State private var testResult: String?

    private var keyPlaceholder: String {
        provider == .deepseek ? "API Key (sk-...)" : "API Key (AIza...)"
    }

    private var modelBinding: Binding<String> {
        provider == .deepseek ? $model.aiModel : $model.geminiModel
    }

    private var baseURLBinding: Binding<String> {
        provider == .deepseek ? $model.aiBaseURL : $model.geminiBaseURL
    }

    private var defaultModel: String {
        provider == .deepseek ? AIConfig.defaultModel : AIService.defaultGeminiModel
    }

    private var defaultBaseURL: String {
        provider == .deepseek ? AIConfig.defaultBaseURL : AIService.defaultGeminiBaseURL
    }

    var body: some View {
        let current = modelBinding.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let options = provider.presets
        let activeModel = current.isEmpty ? (provider.presets.first ?? "") : current

        ZStack {
            PaperSurface()
            VStack(spacing:0) {
                IOSSettingsSubHeader(title:provider.name,backLabel:model.localized("返回"),providerLogo:provider,onBack:{ dismiss() })

                ScrollView {
                    VStack(alignment:.leading,spacing:20) {
                        VStack(alignment:.leading,spacing:8) {
                            HStack(spacing:8) {
                                Text("API Key")
                                    .font(ACFont.tech(11.5,weight:.semibold))
                                    .tracking(0.3)
                                    .foregroundStyle(ACPalette.mineralIndigo)
                                Spacer()
                                if testResult != nil && testOK {
                                    ACBrushCheckView(size:16)
                                }
                            }
                            HStack(spacing:8) {
                                SecureField(keyPlaceholder,text:$apiKey)
                                    .font(ACFont.tech(13))
                                    .foregroundStyle(Color.ink)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .onChange(of:apiKey) { _, value in
                                        testResult = nil
                                        testOK = false
                                        if provider == .deepseek { model.saveAIKey(value) }
                                        else { model.saveGeminiKey(value) }
                                    }
                                if !apiKey.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                                    Button(action:runTest) {
                                        Group {
                                            if testing {
                                                ACPressSpinner(size:14)
                                            } else {
                                                ACCharcoalIcon(glyph:.refresh,size:13.5,tint:.onAccent)
                                                    .frame(width:34,height:28)
                                                    .background(
                                                        RoundedRectangle(cornerRadius:8,style:.continuous)
                                                            .fill(ACPalette.accentFill)
                                                    )
                                            }
                                        }
                                        .frame(minWidth:34,minHeight:28)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
                                    .disabled(testing)
                                    .accessibilityLabel(model.localized("测试"))
                                }
                            }
                            .padding(.horizontal,14)
                            .padding(.vertical,11)
                            .background(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .fill(ACPalette.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                            )

                            if let result = testResult, !testOK {
                                HStack(alignment:.top,spacing:8) {
                                    Capsule(style:.continuous).fill(Color.acPink).frame(width:2.5)
                                    Text(result)
                                        .font(ACFont.tech(10.5))
                                        .foregroundStyle(Color.acPink)
                                        .fixedSize(horizontal:false,vertical:true)
                                }
                                .fixedSize(horizontal:false,vertical:true)
                                .padding(.vertical,2)
                            }
                        }

                        VStack(alignment:.leading,spacing:8) {
                            Text(model.localized("模型"))
                                .font(ACFont.tech(11.5,weight:.semibold))
                                .tracking(0.3)
                                .foregroundStyle(ACPalette.mineralIndigo)
                            VStack(spacing:0) {
                                ForEach(Array(options.enumerated()),id:\.element) { idx, item in
                                    let on = activeModel == item
                                    if idx > 0 {
                                        Rectangle().fill(Color.ink.opacity(0.07)).frame(height:0.75).padding(.horizontal,14)
                                    }
                                    Button {
                                        modelBinding.wrappedValue = item
                                    } label: {
                                        HStack {
                                            Text(item)
                                                .font(ACFont.tech(12.5,weight:on ? .semibold : .regular))
                                                .foregroundStyle(on ? Color.acPink : Color.ink)
                                            Spacer()
                                            if on {
                                                ACBrushCheckView(size:16)
                                            }
                                        }
                                        .padding(.horizontal,14)
                                        .padding(.vertical,12)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                }
                            }
                            .background(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .fill(ACPalette.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                            )
                        }

                        VStack(alignment:.leading,spacing:8) {
                            Text(model.localized("高级"))
                                .font(ACFont.tech(11.5,weight:.semibold))
                                .tracking(0.3)
                                .foregroundStyle(ACPalette.mineralIndigo)
                            VStack(alignment:.leading,spacing:12) {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(model.localized("接口地址"))
                                        .font(ACFont.tech(10.5,weight:.medium))
                                        .foregroundStyle(Color.ink.opacity(0.58))
                                    TextField(defaultBaseURL,text:baseURLBinding)
                                        .font(ACFont.tech(12.5))
                                        .foregroundStyle(Color.ink)
                                        .autocorrectionDisabled()
                                        .textInputAutocapitalization(.never)
                                        .padding(.horizontal,11)
                                        .padding(.vertical,9)
                                        .background(
                                            RoundedRectangle(cornerRadius:10,style:.continuous)
                                                .fill(Color.ink.opacity(0.035))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius:10,style:.continuous)
                                                .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                                        )
                                }
                                TextField("\(model.localized("自定义…")) (\(defaultModel))",text:modelBinding)
                                    .font(ACFont.tech(12.5))
                                    .foregroundStyle(Color.ink)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .padding(.horizontal,11)
                                    .padding(.vertical,9)
                                    .background(
                                        RoundedRectangle(cornerRadius:10,style:.continuous)
                                            .fill(Color.ink.opacity(0.035))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius:10,style:.continuous)
                                            .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                                    )
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .fill(ACPalette.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                            )
                        }
                    }
                    .padding(16)
                    .padding(.bottom,24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .toolbar(.hidden,for:.navigationBar)
    }

    private func runTest() {
        testing = true
        testResult = nil
        testOK = false
        if provider == .deepseek {
            let config = model.aiConfig
            Task {
                do {
                    _ = try await AIService.complete(config:config,system:"Reply with OK.",user:"Ping")
                    testOK = true
                    testResult = "OK"
                } catch {
                    testOK = false
                    testResult = error.localizedDescription
                }
                testing = false
            }
        } else {
            let key = model.geminiAPIKey
            let gm = model.geminiModel
            let base = model.geminiBaseURL
            Task {
                do {
                    _ = try await AIService.pingGemini(apiKey:key,model:gm,baseURL:base)
                    testOK = true
                    testResult = "OK"
                } catch {
                    testOK = false
                    testResult = error.localizedDescription
                }
                testing = false
            }
        }
    }
}

private struct IOSScenarioPromptEditorView: View {
    @ObservedObject var model: AppModel
    let scenario: AIScenario
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            PaperSurface()
            VStack(spacing:0) {
                IOSSettingsSubHeader(title:model.localized(scenario.title),backLabel:model.localized("返回"),onBack:{ dismiss() }) {
                    if model.isCustomPrompt(for:scenario) {
                        Button(model.localized("恢复默认")) {
                            model.resetPrompt(for:scenario)
                        }
                        .font(ACFont.tech(11,weight:.bold))
                        .foregroundStyle(Color.acPink)
                        .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                    }
                }
                TextEditor(text:model.promptBinding(for:scenario))
                    .font(ACFont.tech(13))
                    .foregroundStyle(Color.ink)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .fill(ACPalette.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                    )
                    .padding(16)
            }
        }
        .toolbar(.hidden,for:.navigationBar)
    }
}
