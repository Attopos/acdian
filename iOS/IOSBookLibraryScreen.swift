import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum BookShelfSlot: Identifiable {
    case importing
    case book(BookItem)
    case add
    var id: String {
        switch self {
        case .importing: return "__importing__"
        case .book(let item): return item.id
        case .add: return "__add__"
        }
    }
}

struct IOSBookLibraryScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var books: [BookItem] = []
    @State private var progressByBookID: [String: Int] = [:]
    @State private var query = ""
    @State private var loading = false
    @State private var importing = false
    @State private var isImporting = false
    @State private var showingSearch = false
    @State private var pullTriggered = false
    @State private var dropTargeted = false
    @State private var renamingBook: BookItem?
    @State private var renameDraft = ""
    @FocusState private var searchFocused: Bool

    private var filtered: [BookItem] {
        let needle = query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return books }
        return books.filter {
            $0.title.lowercased().contains(needle)
                || $0.author.lowercased().contains(needle)
        }
    }

    private func chunkedRows(cols: Int) -> [[BookShelfSlot]] {
        var slots: [BookShelfSlot] = []
        if isImporting { slots.append(.importing) }
        slots.append(contentsOf:filtered.map { .book($0) })
        let isFiltering = !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        if !books.isEmpty && !isFiltering {
            slots.append(.add)
        }
        let step = max(1,cols)
        var result: [[BookShelfSlot]] = []
        var idx = 0
        while idx < slots.count {
            let end = min(slots.count,idx + step)
            result.append(Array(slots[idx..<end]))
            idx = end
        }
        return result
    }

    var body: some View {
        ZStack(alignment:.top) {
            PaperSurface()
            GeometryReader { viewport in
                let availW = max(240,viewport.size.width - 40)
                let cols = sizeClass == .compact ? 2 : max(3,min(6,Int((availW + 18) / 148)))
                let rows = chunkedRows(cols:cols)

                ScrollView {
                    ZStack(alignment:.top) {
                        if !books.isEmpty && !showingSearch {
                            GeometryReader { geo in
                                let y = max(0,geo.frame(in:.named("bookLibraryScroll")).minY)
                                let p = min(1,max(0,(y - 6) / 48))
                                let ready = p > 0.9
                                HStack(spacing:8) {
                                    ACCropMark(size:8,color:ready ? ACPalette.onAccent : Color.ink,opacity:ready ? 0.90 : 0.48)
                                    Image(systemName:"magnifyingglass")
                                        .font(.system(size:13,weight:.bold))
                                        .foregroundStyle(ready ? ACPalette.onAccent : Color.acPink)
                                    Text(model.localized("搜索书名或作者…"))
                                        .font(ACFont.tech(12,weight:.bold))
                                        .tracking(0.6)
                                        .foregroundStyle(ready ? ACPalette.onAccent : Color.ink.opacity(0.76))
                                    Spacer(minLength:0)
                                }
                                .padding(.horizontal,13)
                                .padding(.vertical,10)
                                .background {
                                    if ready {
                                        ACTornPaperBackground(fill:ACPalette.accentFill,stripStyle:.pink,seed:0x3C71E2A9,animatedTear:false)
                                    } else {
                                        ZStack {
                                            Color.canvas
                                            ACWornInkOverlay(seed:0x3C71E2A9,opacity:0.08)
                                        }
                                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.42),lineWidth:1.2))
                                    }
                                }
                                .overlay(alignment:.bottom) {
                                    ACBrushUnderlineView(height:5.5,animatedDraw:false,seed:0x3C71E2A9)
                                        .scaleEffect(x:max(0.06,p),y:1,anchor:.leading)
                                        .opacity(ready ? 0 : 0.95)
                                        .padding(.horizontal,6)
                                        .padding(.bottom,1)
                                }
                                .clipShape(ACPaperTearClipShape(progress:max(0.06,p),seed:0x3C71E2A9))
                                .padding(.horizontal,20)
                                .opacity(Double(min(1,p * 1.4)))
                                .offset(y:-48)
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
                            if showingSearch && !books.isEmpty {
                                librarySearchBar
                                    .padding(.bottom,14)
                                    .transition(.opacity.combined(with:.move(edge:.top)))
                            }

                            VStack(alignment:.leading,spacing:10) {
                                ACPosterTitle(text:model.localized("书库"),size:38)
                                ACDoubleRule()
                            }
                            .padding(.bottom,22)

                            if loading && books.isEmpty && !isImporting {
                                ACPressSpinner(label:model.localized("加载中"),size:16)
                                    .frame(maxWidth:.infinity)
                                    .padding(.top,72)
                            } else if books.isEmpty && !isImporting {
                                VStack(spacing:18) {
                                    ACSpotIllustration(kind:.emptyLibrary,height:104)
                                    Button { importing = true } label: {
                                        Image(systemName:"plus")
                                            .font(.system(size:18,weight:.bold))
                                            .foregroundStyle(ACPalette.onAccent)
                                            .frame(width:48,height:42)
                                            .background {
                                                ZStack {
                                                    ACChamferedShape(chamfer:9).fill(ACPalette.accentFill)
                                                    ACWornInkOverlay(seed:0x58B2E411,opacity:0.10)
                                                        .clipShape(ACChamferedShape(chamfer:9))
                                                }
                                            }
                                            .background {
                                                ACChamferedShape(chamfer:9)
                                                    .fill(Color.ink)
                                                    .offset(x:3,y:3)
                                            }
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:2,haptic:.rigid))
                                    .disabled(isImporting)
                                    .accessibilityLabel(model.localized("导入电子书"))
                                }
                                .frame(maxWidth:.infinity)
                                .padding(.top,44)
                            } else if filtered.isEmpty && !isImporting {
                                ACSignalArtwork(kind:.stack,height:94)
                                    .frame(maxWidth:.infinity)
                                    .padding(.top,52)
                            } else {
                                LazyVStack(alignment:.leading,spacing:28) {
                                    ForEach(Array(rows.enumerated()),id:\.offset) { _, row in
                                        IOSBookShelfRow(
                                            slots:row,
                                            cols:cols,
                                            progressByBookID:progressByBookID,
                                            accent:model.accentColor,
                                            model:model,
                                            onAdd:{ importing = true },
                                            onRename:{ book in
                                                renameDraft = book.title
                                                renamingBook = book
                                            }
                                        )
                                    }
                                }
                                .animation(.spring(response:0.36,dampingFraction:0.82),value:filtered.map(\.id))
                                .animation(.spring(response:0.32,dampingFraction:0.84),value:isImporting)
                            }
                        }
                        .padding(.horizontal,20)
                        .padding(.top,12)
                        .padding(.bottom,32)
                    }
                }
                .coordinateSpace(name:"bookLibraryScroll")
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .overlay {
            if dropTargeted {
                ZStack {
                    Color.canvas.opacity(0.76)
                    Rectangle()
                        .strokeBorder(Color.acPink,style:StrokeStyle(lineWidth:2,dash:[8,6]))
                        .padding(16)
                    VStack(spacing:12) {
                        ACSpriteLoopView(kind:.pages,height:88,fps:6.0)
                        Image(systemName:"plus")
                            .font(.system(size:18,weight:.bold))
                            .foregroundStyle(Color.acPink)
                    }
                    .padding(.horizontal,32)
                    .padding(.vertical,24)
                    .background(PaperSurface().clipped())
                    .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.8))
                    .overlay(alignment:.topLeading) { ACCropMark(size:9,opacity:0.65).padding(8) }
                    .overlay(alignment:.topTrailing) { ACCropMark(size:9,opacity:0.65).padding(8) }
                    .overlay(alignment:.bottomLeading) { ACCropMark(size:9,opacity:0.65).padding(8) }
                    .overlay(alignment:.bottomTrailing) { ACCropMark(size:9,opacity:0.65).padding(8) }
                    .background {
                        Rectangle()
                            .fill(Color.ink)
                            .offset(x:4,y:4)
                    }
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .animation(ACPaperMotion.flapUnfold,value:dropTargeted)
        .onDrop(of:[.fileURL,.epub,.pdf],isTargeted:$dropTargeted) { providers in
            handleDrop(providers)
        }
        .animation(.spring(response:0.32,dampingFraction:0.88),value:showingSearch)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.topBarTrailing) {
                if isImporting {
                    ACPressSpinner(size:15)
                } else {
                    Button { importing = true } label: {
                        ACHandIcon(kind:.plus,size:17)
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                    .accessibilityLabel(model.localized("导入电子书"))
                }
            }
        }
        .alert(
            model.localized("重命名"),
            isPresented:Binding(
                get:{ renamingBook != nil },
                set:{ if !$0 { renamingBook = nil } }
            ),
            presenting:renamingBook
        ) { book in
            TextField("",text:$renameDraft)
            Button(model.localized("取消"),role:.cancel) {
                renamingBook = nil
            }
            Button(model.localized("保存")) {
                if let root = model.index?.root {
                    let trimmed = renameDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !trimmed.isEmpty && trimmed != book.title {
                        BookStore.setCustomTitle(trimmed,for:book.bookID,root:root)
                        model.bookLibraryRevision += 1
                    }
                }
                renamingBook = nil
            }
        }
        .sheet(isPresented:$importing) {
            BookDocumentPicker { urls in
                importing = false
                guard !urls.isEmpty else { return }
                withAnimation(.spring(response:0.32,dampingFraction:0.84)) {
                    isImporting = true
                }
                model.importBooksToLibraryAsync(urls:urls) { _ in
                    withAnimation(.spring(response:0.34,dampingFraction:0.84)) {
                        isImporting = false
                    }
                }
            }
            .ignoresSafeArea()
        }
        .task(id:model.bookLibraryRevision) { await reload() }
    }

    private var librarySearchBar: some View {
        HStack(spacing:10) {
            HStack(spacing:8) {
                ACCropMark(size:8,opacity:searchFocused ? 0.85 : 0.45)
                Image(systemName:"magnifyingglass")
                    .font(.system(size:13,weight:.semibold))
                    .foregroundStyle(searchFocused ? Color.acPink : Color.ink.opacity(0.60))
                TextField(model.localized("搜索书名或作者…"),text:$query)
                    .font(.editorial(15,weight:.medium))
                    .foregroundStyle(Color.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName:"xmark.circle.fill")
                            .font(.system(size:14))
                            .foregroundStyle(Color.ink.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal,12)
            .padding(.vertical,9)
            .background(Color.canvas)
            .overlay(
                Rectangle()
                    .strokeBorder(searchFocused ? Color.acPink : Color.ink.opacity(0.32),lineWidth:1.2)
            )

            if showingSearch {
                Button { closeSearch() } label: {
                    Image(systemName:"xmark")
                        .font(.system(size:13,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width:32,height:32)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .padding(-6)
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("取消"))
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let supportedTypes: [UTType] = [.epub, .pdf, .fileURL]
        let matching = providers.filter { provider in
            supportedTypes.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
        }
        guard !matching.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        var tempFiles: [URL] = []

        for provider in matching {
            if let fileType = [UTType.epub, UTType.pdf].first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) {
                group.enter()
                provider.loadFileRepresentation(forTypeIdentifier:fileType.identifier) { tempURL, _ in
                    if let tempURL {
                        let ext = tempURL.pathExtension.isEmpty ? (fileType == .pdf ? "pdf" : "epub") : tempURL.pathExtension.lowercased()
                        let rawBase = tempURL.deletingPathExtension().lastPathComponent.trimmingCharacters(in:.whitespacesAndNewlines)
                        let baseName = (rawBase.isEmpty || rawBase == ".") ? "book" : rawBase
                        let stageDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
                        let stagedURL = stageDir.appendingPathComponent("\(baseName).\(ext)")
                        do {
                            try FileManager.default.createDirectory(at:stageDir,withIntermediateDirectories:true)
                            try FileManager.default.copyItem(at:tempURL,to:stagedURL)
                            lock.lock()
                            urls.append(stagedURL)
                            tempFiles.append(stageDir)
                            lock.unlock()
                        } catch {
                        }
                    }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                _ = provider.loadObject(ofClass:URL.self) { url, _ in
                    if let url, url.isFileURL, BookStore.bookExtensions.contains(url.pathExtension.lowercased()) {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        let ext = url.pathExtension.lowercased()
                        let rawBase = url.deletingPathExtension().lastPathComponent.trimmingCharacters(in:.whitespacesAndNewlines)
                        let baseName = (rawBase.isEmpty || rawBase == ".") ? "book" : rawBase
                        let stageDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
                        let stagedURL = stageDir.appendingPathComponent("\(baseName).\(ext)")
                        do {
                            try FileManager.default.createDirectory(at:stageDir,withIntermediateDirectories:true)
                            try FileManager.default.copyItem(at:url,to:stagedURL)
                            lock.lock()
                            urls.append(stagedURL)
                            tempFiles.append(stageDir)
                            lock.unlock()
                        } catch {
                        }
                    }
                    group.leave()
                }
            }
        }

        group.notify(queue:.main) {
            let cleanup = {
                for dir in tempFiles {
                    try? FileManager.default.removeItem(at:dir)
                }
            }
            guard !urls.isEmpty else {
                cleanup()
                return
            }
            withAnimation(.spring(response:0.32,dampingFraction:0.84)) {
                isImporting = true
            }
            model.importBooksToLibraryAsync(urls:urls) { _ in
                cleanup()
                withAnimation(.spring(response:0.34,dampingFraction:0.84)) {
                    isImporting = false
                }
            }
        }
        return true
    }

    private func openSearch() {
        showingSearch = true
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.06) { searchFocused = true }
    }

    private func closeSearch() {
        searchFocused = false
        query = ""
        showingSearch = false
        pullTriggered = false
    }

    private func reload() async {
        guard let root = model.index?.root else {
            books = []
            progressByBookID = [:]
            return
        }
        let hadBooks = !books.isEmpty
        if !hadBooks { loading = true }
        let (found, progressMap) = await Task.detached(priority:.userInitiated) {
            let list = BookStore.libraryBooks(root:root)
            var map: [String: Int] = [:]
            for item in list {
                if let prog = BookStore.progress(for:item.bookID,legacyRelativePath:item.relativePath,root:root) {
                    let pct = Int((prog.overallFraction * 100).rounded())
                    if pct > 0 { map[item.bookID] = pct }
                }
            }
            return (list, map)
        }.value
        withAnimation(.spring(response:0.36,dampingFraction:0.82)) {
            books = found
            progressByBookID = progressMap
            if found.isEmpty && showingSearch { closeSearch() }
            loading = false
        }
    }

}

private struct IOSBookSpineGroove: View {
    var width: CGFloat = 7

    var body: some View {
        HStack(spacing:0) {
            LinearGradient(
                colors:[Color.black.opacity(0.24),Color.black.opacity(0.04)],
                startPoint:.leading,
                endPoint:.trailing
            )
            .frame(width:max(3,width - 2))
            Rectangle()
                .fill(Color.black.opacity(0.32))
                .frame(width:1.0)
            Rectangle()
                .fill(Color.white.opacity(0.20))
                .frame(width:0.8)
        }
        .frame(width:width)
        .allowsHitTesting(false)
    }
}

private struct IOSBookPageBlockEdge: View {
    var thickness: CGFloat = 5

    var body: some View {
        ZStack(alignment:.leading) {
            Rectangle()
                .fill(ACPalette.rawCotton)
            LinearGradient(
                colors:[Color.black.opacity(0.22),Color.clear],
                startPoint:.leading,
                endPoint:.trailing
            )
            .frame(width:2)
            Canvas { ctx, size in
                for x in stride(from:1.8,to:size.width - 0.6,by:1.5) {
                    var p = Path()
                    p.move(to:CGPoint(x:x,y:1))
                    p.addLine(to:CGPoint(x:x,y:size.height - 1))
                    ctx.stroke(p,with:.color(ACPalette.pureCarbon.opacity(0.18)),lineWidth:0.45)
                }
            }
        }
        .frame(width:thickness)
        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.60),lineWidth:0.75))
        .allowsHitTesting(false)
    }
}

private struct IOSBookCoverPatina: View {
    let seed: UInt32

    var body: some View {
        Canvas { ctx, size in
            var s = seed == 0 ? 0x9E3779B9 : seed
            for _ in 0..<24 {
                s = s &* 1664525 &+ 1013904223
                let rx = CGFloat(s & 0xFFFF) / 65535.0 * size.width
                s = s &* 1664525 &+ 1013904223
                let ry = CGFloat(s & 0xFFFF) / 65535.0 * size.height
                s = s &* 1664525 &+ 1013904223
                let rw = 0.6 + CGFloat(s & 0xFF) / 255.0 * 0.9
                let lightSpeck = ((s >> 8) & 1) == 0
                ctx.fill(
                    Path(CGRect(x:rx,y:ry,width:rw,height:rw)),
                    with:.color(lightSpeck ? ACPalette.rawCotton.opacity(0.13) : Color.black.opacity(0.08))
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct IOSBookSpinePressStyle: ButtonStyle {
    var depth: CGFloat = 2
    var haptic: UIImpactFeedbackGenerator.FeedbackStyle? = .rigid

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(x:configuration.isPressed ? depth : 0,y:configuration.isPressed ? depth : 0)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .rotation3DEffect(
                .degrees(configuration.isPressed ? -5.5 : 0),
                axis:(x:0,y:1,z:0),
                anchor:.leading,
                perspective:0.42
            )
            .animation(ACPaperMotion.stampPress,value:configuration.isPressed)
            .onChange(of:configuration.isPressed) { _, pressed in
                if pressed, let style = haptic {
                    UIImpactFeedbackGenerator(style:style).impactOccurred()
                }
            }
    }
}

private struct IOSBookShelfLedge: View {
    var body: some View {
        HStack(alignment:.center,spacing:6) {
            ACCropMark(size:8,opacity:0.48)
            VStack(spacing:0) {
                Rectangle()
                    .fill(Color.ink.opacity(0.92))
                    .frame(height:2.2)
                Rectangle()
                    .fill(Color.rail.opacity(0.92))
                    .frame(height:5)
                    .overlay(alignment:.bottom) {
                        Rectangle()
                            .fill(Color.ink.opacity(0.32))
                            .frame(height:0.8)
                    }
            }
            .shadow(color:.black.opacity(0.20),radius:5,x:0,y:4)
            ACCropMark(size:8,opacity:0.48)
        }
        .allowsHitTesting(false)
    }
}

private struct IOSBookShelfRow: View {
    let slots: [BookShelfSlot]
    let cols: Int
    let progressByBookID: [String: Int]
    let accent: Color
    @ObservedObject var model: AppModel
    let onAdd: () -> Void
    let onRename: (BookItem) -> Void

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(alignment:.bottom,spacing:18) {
                ForEach(0..<cols,id:\.self) { idx in
                    if idx < slots.count {
                        switch slots[idx] {
                        case .importing:
                            IOSBookImportingCover(accent:accent)
                                .frame(maxWidth:.infinity)
                                .transition(.scale(scale:0.9).combined(with:.opacity))
                                .id(slots[idx].id)
                        case .book(let book):
                            let pct = progressByBookID[book.bookID] ?? 0
                            IOSBookCoverTile(
                                book:book,
                                progressPercent:pct,
                                accent:accent,
                                model:model,
                                onRename:{ onRename(book) }
                            )
                            .frame(maxWidth:.infinity)
                            .transition(.scale(scale:0.9).combined(with:.opacity))
                            .id(slots[idx].id)
                        case .add:
                            IOSAddBookSlot(accessibilityLabel:model.localized("导入电子书"),action:onAdd)
                                .frame(maxWidth:.infinity)
                                .transition(.scale(scale:0.9).combined(with:.opacity))
                                .id(slots[idx].id)
                        }
                    } else {
                        Color.clear
                            .frame(maxWidth:.infinity)
                            .frame(height:1)
                    }
                }
            }
            .padding(.horizontal,6)
            .zIndex(2)

            IOSBookShelfLedge()
                .padding(.bottom,12)
                .zIndex(1)

            HStack(alignment:.top,spacing:18) {
                ForEach(0..<cols,id:\.self) { idx in
                    if idx < slots.count {
                        switch slots[idx] {
                        case .importing:
                            Rectangle()
                                .fill(Color.ink.opacity(0.16))
                                .frame(height:10)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        case .book(let book):
                            let pct = progressByBookID[book.bookID] ?? 0
                            VStack(alignment:.leading,spacing:4) {
                                Text(book.title)
                                    .font(.editorial(13.5,weight:.semibold))
                                    .foregroundStyle(Color.ink)
                                    .lineLimit(2)
                                if !book.author.isEmpty || pct > 0 {
                                    HStack(spacing:6) {
                                        if !book.author.isEmpty {
                                            Text(book.author)
                                                .font(ACFont.tech(10))
                                                .foregroundStyle(Color.ink.opacity(0.56))
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                        }
                                        if pct > 0 {
                                            Text("\(pct)%")
                                                .font(ACFont.tech(9.5,weight:.semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(Color.ink.opacity(0.48))
                                                .fixedSize()
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth:.infinity,alignment:.leading)
                        case .add:
                            Color.clear
                                .frame(maxWidth:.infinity)
                                .frame(height:1)
                        }
                    } else {
                        Color.clear
                            .frame(maxWidth:.infinity)
                            .frame(height:1)
                    }
                }
            }
            .padding(.horizontal,6)
        }
    }
}

private struct IOSAddBookSlot: View {
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action:action) {
            Color.clear
                .aspectRatio(0.70,contentMode:.fit)
                .overlay {
                    GeometryReader { geo in
                        let pageBlockW: CGFloat = 5
                        let coverW = max(1,geo.size.width - pageBlockW)
                        let coverH = geo.size.height
                        HStack(alignment:.bottom,spacing:0) {
                            ZStack(alignment:.leading) {
                                Color.canvas.opacity(0.38)
                                IOSBookSpineGroove(width:7)
                                    .opacity(0.32)
                                Image(systemName:"plus")
                                    .font(.system(size:20,weight:.semibold))
                                    .foregroundStyle(Color.ink.opacity(0.55))
                                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                            }
                            .frame(width:coverW,height:coverH)
                            .overlay {
                                Rectangle()
                                    .strokeBorder(Color.ink.opacity(0.42),style:StrokeStyle(lineWidth:1.25,dash:[5,4]))
                            }
                            Rectangle()
                                .fill(Color.ink.opacity(0.16))
                                .frame(width:pageBlockW,height:max(1,coverH - 5))
                                .padding(.bottom,1.5)
                        }
                        .frame(width:geo.size.width,height:coverH,alignment:.bottomLeading)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(IOSBookSpinePressStyle(depth:1.5,haptic:.light))
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct IOSBookCoverTile: View {
    let book: BookItem
    let progressPercent: Int
    let accent: Color
    @ObservedObject var model: AppModel
    let onRename: () -> Void
    @State private var cover: (bookID: String, image: UIImage)?

    init(book: BookItem, progressPercent: Int, accent: Color, model: AppModel, onRename: @escaping () -> Void) {
        self.book = book
        self.progressPercent = progressPercent
        self.accent = accent
        self.model = model
        self.onRename = onRename
        if let hit = BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath) {
            _cover = State(initialValue:(book.id, hit))
        } else {
            _cover = State(initialValue:nil)
        }
    }

    private var seed: UInt32 {
        var h: UInt32 = 2166136261
        for byte in book.bookID.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    var body: some View {
        let displayedCover: UIImage? = (cover?.bookID == book.id ? cover?.image : nil)
            ?? BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath)
        let ribbonH: CGFloat = 10 + CGFloat(min(100,max(0,progressPercent))) / 100.0 * 6
        Button {
            model.openBook(book.relativePath)
        } label: {
            ZStack(alignment:.bottomTrailing) {
                if progressPercent > 0 {
                    ACBookmarkRibbonShape(notchDepth:4)
                        .fill(Color.acPink)
                        .overlay(ACBookmarkRibbonShape(notchDepth:4).stroke(ACPalette.pureCarbon.opacity(0.70),lineWidth:0.75))
                        .frame(width:6,height:ribbonH)
                        .shadow(color:.black.opacity(0.24),radius:1.5,x:1,y:1.5)
                        .offset(x:-14,y:ribbonH - 5)
                        .zIndex(0)
                }

                Color.clear
                    .aspectRatio(0.70,contentMode:.fit)
                    .overlay {
                        GeometryReader { geo in
                            let pageBlockW: CGFloat = 5
                            let coverW = max(1,geo.size.width - pageBlockW)
                            let coverH = geo.size.height
                            HStack(alignment:.bottom,spacing:0) {
                                ZStack(alignment:.leading) {
                                    Group {
                                        if let displayedCover {
                                            Image(uiImage:displayedCover)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width:coverW,height:coverH)
                                                .clipped()
                                                .saturation(0.92)
                                                .contrast(1.03)
                                                .overlay {
                                                    Rectangle()
                                                        .fill(ACPalette.rawCotton.opacity(0.08))
                                                        .blendMode(.multiply)
                                                }
                                        } else {
                                            fallbackCover
                                                .frame(width:coverW,height:coverH)
                                        }
                                    }
                                    IOSBookSpineGroove(width:7)
                                    IOSBookCoverPatina(seed:seed)
                                    LinearGradient(
                                        colors:[.clear,Color.black.opacity(0.14)],
                                        startPoint:UnitPoint(x:0.5,y:0.82),
                                        endPoint:.bottom
                                    )
                                    .allowsHitTesting(false)
                                }
                                .frame(width:coverW,height:coverH)
                                .clipShape(Rectangle())
                                .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.55),lineWidth:1))
                                .zIndex(2)

                                IOSBookPageBlockEdge(thickness:pageBlockW)
                                    .frame(height:max(1,coverH - 5))
                                    .padding(.bottom,1.5)
                                    .zIndex(1)
                            }
                            .frame(width:geo.size.width,height:coverH,alignment:.bottomLeading)
                        }
                    }
                    .shadow(color:.black.opacity(0.22),radius:5,x:2,y:3)
                    .zIndex(2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(IOSBookSpinePressStyle(depth:2,haptic:.rigid))
        .contextMenu {
            Button { model.openBook(book.relativePath) } label: {
                Label(model.localized("打开"),systemImage:"book")
            }
            Button(action:onRename) {
                Label(model.localized("重命名"),systemImage:"pencil")
            }
            if book.ext == "epub" {
                Button {
                    model.openBookNotes(bookTitle:book.title,bookRelativePath:book.relativePath,author:book.author)
                } label: {
                    Label(model.localized("打开书摘笔记"),systemImage:"highlighter")
                }
            }
            Button(role:.destructive) {
                model.deleteBookFromLibrary(book.relativePath)
            } label: {
                Label(model.localized("删除"),systemImage:"trash")
            }
        }
        .task(id:book.id) {
            let targetID = book.id
            if let hit = BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath) {
                cover = (targetID, hit)
                return
            }
            cover = nil
            let loaded = await BookCovers.loadAsync(for:book)
            if !Task.isCancelled, let loaded {
                cover = (targetID, loaded)
            }
        }
    }

    private var fallbackCover: some View {
        ZStack(alignment:.topLeading) {
            Color.rail
            HStack(spacing:0) {
                Rectangle()
                    .fill(Color.ink.opacity(0.88))
                    .frame(width:7)
                VStack(alignment:.leading,spacing:6) {
                    HStack {
                        Spacer()
                        ACCropMark(size:7,opacity:0.42)
                    }
                    Text(book.title)
                        .font(.editorial(13,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(4)
                    if !book.author.isEmpty {
                        Text(book.author)
                            .font(ACFont.tech(9))
                            .foregroundStyle(Color.ink.opacity(0.56))
                            .lineLimit(2)
                    }
                    Spacer(minLength:4)
                    Rectangle()
                        .fill(Color.ink.opacity(0.22))
                        .frame(height:1)
                    ACKnockoutStamp(text:book.ext.uppercased(),accent:false,size:8)
                }
                .padding(.horizontal,8)
                .padding(.vertical,9)
            }
        }
    }
}

private struct IOSBookImportingCover: View {
    let accent: Color
    @State private var pulse = false

    var body: some View {
        Color.clear
            .aspectRatio(0.70,contentMode:.fit)
            .overlay {
                GeometryReader { geo in
                    let pageBlockW: CGFloat = 5
                    let coverW = max(1,geo.size.width - pageBlockW)
                    let coverH = geo.size.height
                    HStack(alignment:.bottom,spacing:0) {
                        Rectangle()
                            .fill(Color.canvas.opacity(0.6))
                            .frame(width:coverW,height:coverH)
                            .overlay {
                                ACSpriteLoopView(kind:.pages,height:58,fps:6.0)
                            }
                            .overlay {
                                ACWildChalkFrame(color:pulse ? Color.acPink : Color.ink.opacity(0.38),seed:0x7B2E19A4,lineWidth:1.2,overshoot:3)
                            }
                        Rectangle()
                            .fill(Color.ink.opacity(0.16))
                            .frame(width:pageBlockW,height:max(1,coverH - 5))
                            .padding(.bottom,1.5)
                    }
                }
            }
            .onAppear {
                withAnimation(.easeInOut(duration:0.85).repeatForever(autoreverses:true)) {
                    pulse = true
                }
            }
    }
}

private struct BookDocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick:onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [UTType.epub, UTType(filenameExtension:"epub"), .pdf].compactMap { $0 }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes:types,asCopy:true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick([])
        }
    }
}
