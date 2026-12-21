import SwiftUI
import UIKit
import UniformTypeIdentifiers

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
    @FocusState private var searchFocused: Bool

    private var filtered: [BookItem] {
        let needle = query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return books }
        return books.filter {
            $0.title.lowercased().contains(needle)
                || $0.author.lowercased().contains(needle)
        }
    }

    var body: some View {
        let columns: [GridItem] = sizeClass == .compact
            ? Array(repeating:GridItem(.flexible(),spacing:18,alignment:.top),count:2)
            : [GridItem(.adaptive(minimum:120,maximum:168),spacing:18,alignment:.top)]
        ZStack(alignment:.top) {
            Color.canvas.ignoresSafeArea()
            ScrollView {
                ZStack(alignment:.top) {
                    if !books.isEmpty && !showingSearch {
                        GeometryReader { geo in
                            let y = max(0,geo.frame(in:.named("bookLibraryScroll")).minY)
                            let p = min(1,max(0,(y - 6) / 46))
                            HStack(spacing:8) {
                                Image(systemName:"magnifyingglass")
                                    .font(.system(size:13.5,weight:.medium))
                                    .foregroundStyle(p > 0.9 ? Color.acPink : .secondary)
                                Text(model.localized("搜索书名或作者…"))
                                    .font(.system(size:15))
                                    .foregroundStyle(.secondary.opacity(0.65))
                                Spacer(minLength:0)
                            }
                            .padding(.horizontal,12)
                            .padding(.vertical,9)
                            .background(Color.wash,in:RoundedRectangle(cornerRadius:12,style:.continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .strokeBorder(p > 0.9 ? Color.acPink.opacity(0.42) : Color.faint,lineWidth:0.8)
                            )
                            .padding(.horizontal,20)
                            .scaleEffect(0.94 + 0.06 * p,anchor:.center)
                            .opacity(Double(p))
                            .offset(y:min(0,y - 54))
                            .allowsHitTesting(false)
                            .onChange(of:y > 54) { _, crossed in
                                if crossed && !pullTriggered {
                                    pullTriggered = true
                                    UIImpactFeedbackGenerator(style:.light).impactOccurred()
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
                        if loading && books.isEmpty && !isImporting {
                        ProgressView()
                            .frame(maxWidth:.infinity)
                            .padding(.top,80)
                    } else if books.isEmpty && !isImporting {
                        VStack(spacing:16) {
                            Image(systemName:"books.vertical")
                                .font(.system(size:34,weight:.ultraLight))
                                .foregroundStyle(.secondary.opacity(0.55))
                            Button { importing = true } label: {
                                Label(model.localized("导入书籍"),systemImage:"plus")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(model.accentColor)
                            .disabled(isImporting)
                        }
                        .frame(maxWidth:.infinity)
                        .padding(.top,80)
                    } else if filtered.isEmpty && !isImporting {
                        VStack(spacing:10) {
                            Image(systemName:"magnifyingglass")
                                .font(.system(size:26,weight:.ultraLight))
                                .foregroundStyle(.secondary.opacity(0.5))
                        }
                        .frame(maxWidth:.infinity)
                        .padding(.top,72)
                    } else {
                        LazyVGrid(columns:columns,alignment:.leading,spacing:24) {
                            if isImporting {
                                IOSBookImportingCell(accent:model.accentColor)
                                    .transition(.scale(scale:0.9).combined(with:.opacity))
                            }
                            ForEach(filtered) { book in
                                IOSBookGridCell(book:book,progressPercent:progressByBookID[book.bookID] ?? 0,accent:model.accentColor,model:model)
                                    .transition(.scale(scale:0.9).combined(with:.opacity))
                            }
                        }
                        .animation(.spring(response:0.36,dampingFraction:0.82),value:filtered.map(\.id))
                        .animation(.spring(response:0.32,dampingFraction:0.84),value:isImporting)
                    }
                }
                .padding(.horizontal,20)
                .padding(.top,12)
                .padding(.bottom,20)
                }
            }
            .coordinateSpace(name:"bookLibraryScroll")
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.spring(response:0.32,dampingFraction:0.88),value:showingSearch)
        .navigationTitle(model.localized("书库"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.topBarTrailing) {
                if isImporting {
                    ProgressView()
                } else {
                    Button { importing = true } label: {
                        Image(systemName:"plus")
                    }
                }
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
                    .foregroundStyle(searchFocused ? Color.acPink : .secondary)
                TextField(model.localized("搜索书名或作者…"),text:$query)
                    .font(.system(size:15))
                    .foregroundStyle(Color.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: {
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

            if showingSearch {
                Button(model.localized("取消")) { closeSearch() }
                    .font(.system(size:14.5,weight:.medium))
                    .foregroundStyle(Color.acPink)
                    .buttonStyle(.plain)
            }
        }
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

private struct IOSBookGridCell: View {
    let book: BookItem
    let progressPercent: Int
    let accent: Color
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            IOSBookCoverTile(book:book,accent:accent,model:model)
            VStack(alignment:.leading,spacing:2) {
                Text(book.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                HStack(spacing:4) {
                    if !book.author.isEmpty {
                        Text(book.author)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if progressPercent > 0 {
                        Text("\(progressPercent)%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(accent)
                    }
                }
            }
        }
        .frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct IOSBookCoverTile: View {
    let book: BookItem
    let accent: Color
    @ObservedObject var model: AppModel
    @State private var cover: UIImage?

    init(book: BookItem, accent: Color, model: AppModel) {
        self.book = book
        self.accent = accent
        self.model = model
        _cover = State(initialValue:BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath))
    }

    var body: some View {
        let displayedCover = cover ?? BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath)
        Button {
            model.openBook(book.relativePath)
        } label: {
            Color.clear
                .aspectRatio(0.68,contentMode:.fit)
                .overlay {
                    if let displayedCover {
                        Image(uiImage:displayedCover)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors:[Color(red:0.22,green:0.24,blue:0.30),Color(red:0.14,green:0.15,blue:0.20)],
                            startPoint:.topLeading,
                            endPoint:.bottomTrailing
                        )
                        .overlay {
                            Image(systemName:"book.closed")
                                .font(.system(size:26,weight:.ultraLight))
                                .foregroundStyle(.white.opacity(0.42))
                        }
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                .overlay(alignment:.leading) {
                    LinearGradient(
                        colors:[.black.opacity(0.24),.white.opacity(0.14),.clear],
                        startPoint:.leading,
                        endPoint:.trailing
                    )
                    .frame(width:6)
                    .clipShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                }
                .overlay(RoundedRectangle(cornerRadius:6,style:.continuous).strokeBorder(Color.black.opacity(0.14),lineWidth:0.6))
                .shadow(color:.black.opacity(0.22),radius:6,y:3)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { model.openBook(book.relativePath) } label: {
                Label(model.localized("打开"),systemImage:"book")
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
            if let hit = BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath) {
                cover = hit
                return
            }
            cover = nil
            try? await ReaderFiles.materialize(book.url)
            let loaded = await BookCovers.loadAsync(for:book)
            if !Task.isCancelled {
                cover = loaded
            }
        }
    }
}

private struct IOSBookImportingCell: View {
    let accent: Color
    @State private var pulse = false

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Color.clear
                .aspectRatio(0.68,contentMode:.fit)
                .overlay {
                    RoundedRectangle(cornerRadius:6,style:.continuous)
                        .fill(Color.wash)
                        .overlay {
                            Image(systemName:"book.closed")
                                .font(.system(size:24,weight:.ultraLight))
                                .foregroundStyle(accent.opacity(pulse ? 0.85 : 0.35))
                                .scaleEffect(pulse ? 1.06 : 0.96)
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius:6,style:.continuous)
                                .strokeBorder(accent.opacity(pulse ? 0.45 : 0.16),lineWidth:1)
                        )
                }
            RoundedRectangle(cornerRadius:4,style:.continuous)
                .fill(Color.wash)
                .frame(height:12)
                .frame(maxWidth:96)
                .opacity(pulse ? 0.85 : 0.45)
        }
        .frame(maxWidth:.infinity,alignment:.leading)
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
