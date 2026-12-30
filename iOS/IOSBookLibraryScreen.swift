import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct IOSBookLibraryScreen: View {
    @ObservedObject var model: AppModel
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

    private var gridColumns: [GridItem] {
        if sizeClass == .compact {
            return [
                GridItem(.flexible(),spacing:18,alignment:.top),
                GridItem(.flexible(),spacing:18,alignment:.top)
            ]
        }
        return [
            GridItem(.adaptive(minimum:148,maximum:188),spacing:18,alignment:.top)
        ]
    }

    var body: some View {
        let isCompact = sizeClass == .compact
        ZStack(alignment:.top) {
            PaperSurface()
            ScrollView {
                ZStack(alignment:.top) {
                    if !books.isEmpty && !showingSearch {
                        GeometryReader { geo in
                            let y = max(0,geo.frame(in:.named("bookLibraryScroll")).minY)
                            let p = min(1,max(0,(y - 6) / 48))
                            let ready = p > 0.9
                            VStack(spacing:6) {
                                Image(systemName:"magnifyingglass")
                                    .font(.system(size:16,weight:.semibold))
                                    .foregroundStyle(ready ? Color.acPink : Color.ink.opacity(0.68))
                                    .scaleEffect(0.84 + p * 0.22)
                                ACBrushUnderlineView(height:5,animatedDraw:false,seed:0x3C71E2A9)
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
                        if showingSearch {
                            librarySearchBar
                                .padding(.bottom,16)
                                .transition(.opacity.combined(with:.move(edge:.top)))
                        }

                        HStack(alignment:.center,spacing:11) {
                            Text(model.localized("书库"))
                                .font(.editorial(isCompact ? 30 : 34,weight:.regular))
                                .tracking(-0.6)
                                .foregroundStyle(Color.ink)
                            Spacer(minLength:8)
                        }
                        .padding(.bottom,24)

                        if loading && books.isEmpty && !isImporting {
                            ACSpriteLoopView(kind:.pages,height:84,fps:5.5)
                                .frame(maxWidth:.infinity)
                                .padding(.top,72)
                        } else if books.isEmpty && !isImporting {
                            VStack(spacing:18) {
                                ACCutoutArtView(motif:.openSpread,polarity:.whiteOnRose,cornerRadius:18)
                                    .frame(width:104,height:104)
                                Button { importing = true } label: {
                                    Image(systemName:"plus")
                                        .font(.system(size:18,weight:.semibold))
                                        .foregroundStyle(ACPalette.onAccent)
                                        .frame(width:48,height:42)
                                        .background(
                                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                                .fill(ACPalette.accentFill)
                                        )
                                        .shadow(color:.black.opacity(0.10),radius:12,y:4)
                                        .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                                }
                                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                                .disabled(isImporting)
                                .accessibilityLabel(model.localized("导入电子书"))
                            }
                            .frame(maxWidth:.infinity)
                            .padding(.top,44)
                        } else if filtered.isEmpty && !isImporting {
                            ACCutoutArtView(motif:.specimenLoupe,polarity:.roseOnWhite,cornerRadius:18)
                                .frame(width:92,height:92)
                                .frame(maxWidth:.infinity)
                                .padding(.top,52)
                        } else {
                            LazyVGrid(columns:gridColumns,alignment:.leading,spacing:24) {
                                if isImporting {
                                    IOSBookImportingCover()
                                        .transition(.scale(scale:0.95).combined(with:.opacity))
                                }
                                ForEach(Array(filtered.enumerated()),id:\.element.id) { idx, book in
                                    let pct = progressByBookID[book.bookID] ?? 0
                                    IOSBookCoverTile(
                                        book:book,
                                        slotIndex:idx,
                                        progressPercent:pct,
                                        model:model,
                                        onRename:{
                                            renameDraft = book.title
                                            renamingBook = book
                                        }
                                    )
                                    .transition(.scale(scale:0.96).combined(with:.opacity))
                                }
                            }
                            .animation(.spring(response:0.36,dampingFraction:0.82),value:filtered.map(\.id))
                            .animation(.spring(response:0.32,dampingFraction:0.84),value:isImporting)
                        }
                    }
                    .padding(.horizontal,isCompact ? 20 : 32)
                    .padding(.top,isCompact ? 14 : 38)
                    .padding(.bottom,48)
                    .frame(maxWidth:860,alignment:.leading)
                    .frame(maxWidth:.infinity)
                }
            }
            .coordinateSpace(name:"bookLibraryScroll")
            .scrollDismissesKeyboard(.interactively)
        }
        .overlay {
            if dropTargeted {
                ZStack {
                    Color.canvas.opacity(0.76)
                        .ignoresSafeArea()
                    VStack(spacing:12) {
                        ACSpriteLoopView(kind:.pages,height:112,fps:6.0)
                        ACHandIcon(kind:.plus,size:22,strokeColor:.acPink)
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
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { _ in
            guard model.selected == nil, !model.showingTrash, model.activeModule?.kind == .books else { return }
            openSearch()
        }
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
                Image(systemName:"magnifyingglass")
                    .font(.system(size:13.5,weight:.medium))
                    .foregroundStyle(searchFocused ? Color.acPink : Color.ink.opacity(0.50))
                TextField(model.localized("搜索书名或作者…"),text:$query)
                    .font(.editorial(15,weight:.regular))
                    .foregroundStyle(Color.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName:"xmark.circle.fill")
                            .font(.system(size:14))
                            .foregroundStyle(Color.ink.opacity(0.42))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal,14)
            .frame(minHeight:42)
            .background(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .fill(ACPalette.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .strokeBorder(searchFocused ? Color.acPink.opacity(0.45) : Color.ink.opacity(0.08),lineWidth:0.85)
            )

            if showingSearch {
                Button { closeSearch() } label: {
                    Image(systemName:"xmark")
                        .font(.system(size:12.5,weight:.semibold))
                        .foregroundStyle(Color.ink.opacity(0.72))
                        .frame(width:38,height:38)
                        .background(
                            RoundedRectangle(cornerRadius:11,style:.continuous)
                                .fill(ACPalette.surfaceCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius:11,style:.continuous)
                                .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                        )
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .padding(-3)
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("取消"))
                .keyboardShortcut(.escape,modifiers:[])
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

private struct IOSBookCoverTile: View {
    let book: BookItem
    let slotIndex: Int
    let progressPercent: Int
    @ObservedObject var model: AppModel
    let onRename: () -> Void
    @State private var cover: (bookID: String, image: UIImage)?

    init(book: BookItem, slotIndex: Int, progressPercent: Int, model: AppModel, onRename: @escaping () -> Void) {
        self.book = book
        self.slotIndex = slotIndex
        self.progressPercent = progressPercent
        self.model = model
        self.onRename = onRename
        if let hit = BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath) {
            _cover = State(initialValue:(book.id, hit))
        } else {
            _cover = State(initialValue:nil)
        }
    }

    var body: some View {
        let displayedCover: UIImage? = (cover?.bookID == book.id ? cover?.image : nil)
            ?? BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath)
        let coverShape = RoundedRectangle(cornerRadius:10,style:.continuous)

        Button {
            model.openBook(book.relativePath)
        } label: {
            VStack(alignment:.leading,spacing:9) {
                Color.clear
                    .aspectRatio(2.0 / 3.0,contentMode:.fit)
                    .overlay {
                        GeometryReader { geo in
                            if let displayedCover {
                                Image(uiImage:displayedCover)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width:geo.size.width,height:geo.size.height)
                                    .clipped()
                            } else {
                                fallbackCover(size:geo.size)
                            }
                        }
                    }
                    .clipShape(coverShape)
                    .overlay(
                        coverShape
                            .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                    )
                    .shadow(color:.black.opacity(0.07),radius:8,x:0,y:3)

                VStack(alignment:.leading,spacing:4) {
                    Text(book.title)
                        .font(.editorial(13.5,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !book.author.isEmpty || progressPercent > 0 {
                        HStack(alignment:.firstTextBaseline,spacing:6) {
                            if !book.author.isEmpty {
                                Text(book.author)
                                    .font(.system(size:11.5,weight:.regular))
                                    .foregroundStyle(Color.ink.opacity(0.50))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength:2)
                            }
                            if progressPercent > 0 {
                                Text("\(progressPercent)%")
                                    .font(ACFont.tech(10.5,weight:.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.acPink)
                                    .fixedSize()
                            }
                        }
                    }

                    if progressPercent > 0 {
                        GeometryReader { barGeo in
                            let frac = CGFloat(min(100,max(0,progressPercent))) / 100.0
                            ZStack(alignment:.leading) {
                                Capsule(style:.continuous)
                                    .fill(Color.ink.opacity(0.08))
                                    .frame(height:2)
                                Capsule(style:.continuous)
                                    .fill(Color.acPink)
                                    .frame(width:max(4,barGeo.size.width * frac),height:2)
                            }
                        }
                        .frame(height:2)
                        .padding(.top,2)
                    }
                }
                .frame(maxWidth:.infinity,alignment:.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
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

    private func fallbackCover(size: CGSize) -> some View {
        let topH = (size.height * 0.56).rounded(.down)
        let botH = max(0,size.height - topH)
        let polarity: ACCutoutPolarity = slotIndex.isMultiple(of:2) ? .whiteOnRose : .roseOnWhite
        return VStack(alignment:.leading,spacing:0) {
            ACCutoutArtView(motif:.openSpread,polarity:polarity)
                .frame(width:size.width,height:topH)

            VStack(alignment:.leading,spacing:4) {
                Text(book.ext.uppercased())
                    .font(ACFont.tech(9.5,weight:.semibold))
                    .tracking(0.5)
                    .foregroundStyle(Color.ink.opacity(0.46))
                    .lineLimit(1)
                Text(book.title)
                    .font(.editorial(13,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineSpacing(1.2)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Spacer(minLength:0)
            }
            .padding(.horizontal,11)
            .padding(.top,9)
            .padding(.bottom,9)
            .frame(width:size.width,height:botH,alignment:.topLeading)
            .background(ACPalette.surfaceCard)
        }
    }
}

private struct IOSBookImportingCover: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius:10,style:.continuous)
        Color.clear
            .aspectRatio(2.0 / 3.0,contentMode:.fit)
            .background(ACPalette.surfaceCard,in:shape)
            .overlay(shape.strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85))
            .overlay {
                ACSpriteLoopView(kind:.pages,height:64,fps:6.0)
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
