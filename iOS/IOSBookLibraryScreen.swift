import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct IOSBookLibraryScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var books: [BookItem] = []
    @State private var query = ""
    @State private var loading = false
    @State private var importing = false
    @State private var isImporting = false
    @State private var showingSearch = false
    @State private var pullProgress: CGFloat = 0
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
        let colCount = sizeClass == .compact ? 2 : 5
        let columns = Array(repeating:GridItem(.flexible(),spacing:18,alignment:.top),count:colCount)
        ZStack(alignment:.top) {
            Color.canvas.ignoresSafeArea()
            ScrollView {
                GeometryReader { geo in
                    Color.clear
                        .onChange(of:geo.frame(in:.named("bookLibraryScroll")).minY) { _, y in
                            guard !showingSearch else { pullProgress = 0; return }
                            pullProgress = min(1,max(0,y / 56))
                            if y > 56 && !pullTriggered {
                                pullTriggered = true
                                UIImpactFeedbackGenerator(style:.light).impactOccurred()
                                openSearch()
                            } else if y < 10 && pullTriggered {
                                pullTriggered = false
                            }
                        }
                }
                .frame(height:0)
                VStack(alignment:.leading,spacing:20) {
                    if showingSearch {
                        librarySearchBar
                            .transition(.move(edge:.top).combined(with:.opacity))
                    }
                    if loading && books.isEmpty {
                        ProgressView()
                            .frame(maxWidth:.infinity)
                            .padding(.top,80)
                    } else if books.isEmpty {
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
                    } else if filtered.isEmpty {
                        VStack(spacing:10) {
                            Image(systemName:"magnifyingglass")
                                .font(.system(size:26,weight:.ultraLight))
                                .foregroundStyle(.secondary.opacity(0.5))
                        }
                        .frame(maxWidth:.infinity)
                        .padding(.top,72)
                    } else {
                        LazyVGrid(columns:columns,alignment:.leading,spacing:24) {
                            ForEach(filtered) { book in
                                IOSBookGridCell(book:book,accent:model.accentColor,model:model)
                            }
                        }
                    }
                }
                .padding(.horizontal,20)
                .padding(.vertical,16)
            }
            .coordinateSpace(name:"bookLibraryScroll")
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment:.top) {
                if !showingSearch && pullProgress > 0.12 {
                    HStack(spacing:8) {
                        Image(systemName:"magnifyingglass")
                            .font(.system(size:13.5,weight:.medium))
                            .foregroundStyle(Color.acPink.opacity(0.45 + 0.55 * pullProgress))
                        Text(model.localized("搜索书名或作者…"))
                            .font(.system(size:14.5))
                            .foregroundStyle(.secondary.opacity(0.75))
                        Spacer(minLength:0)
                    }
                    .padding(.horizontal,12)
                    .padding(.vertical,9)
                    .background(Color.wash,in:RoundedRectangle(cornerRadius:12,style:.continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .strokeBorder(pullProgress >= 0.95 ? Color.acPink.opacity(0.45) : Color.faint,lineWidth:0.8)
                    )
                    .padding(.horizontal,20)
                    .padding(.top,8)
                    .opacity(Double(min(1,(pullProgress - 0.12) / 0.65)))
                    .offset(y:(pullProgress - 1) * 14)
                    .allowsHitTesting(false)
                }
            }
        }
        .animation(.spring(response:0.28,dampingFraction:0.86),value:showingSearch)
        .navigationTitle(model.localized("书库"))
        .navigationBarTitleDisplayMode(.large)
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
                isImporting = true
                model.importBooksToLibraryAsync(urls:urls) { _ in
                    isImporting = false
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

            Button(model.localized("取消")) { closeSearch() }
                .font(.system(size:14.5,weight:.medium))
                .foregroundStyle(Color.acPink)
                .buttonStyle(.plain)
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
        pullProgress = 0
        pullTriggered = false
    }

    private func reload() async {
        guard let root = model.index?.root else { books = []; return }
        loading = true
        let found = await Task.detached(priority:.userInitiated) {
            BookStore.libraryBooks(root:root)
        }.value
        books = found
        loading = false
    }

}

private struct IOSBookGridCell: View {
    let book: BookItem
    let accent: Color
    @ObservedObject var model: AppModel

    var body: some View {
        let prog = BookStore.progress(for:book.bookID,legacyRelativePath:book.relativePath,root:model.index?.root)
        let pct = prog.map { Int(($0.overallFraction * 100).rounded()) } ?? 0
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
                    if pct > 0 {
                        Text("\(pct)%")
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

    var body: some View {
        Button {
            model.openBook(book.relativePath)
        } label: {
            Color.clear
                .aspectRatio(0.68,contentMode:.fit)
                .overlay {
                    if let cover {
                        Image(uiImage:cover)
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
