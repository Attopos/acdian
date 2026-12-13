import SwiftUI
import UniformTypeIdentifiers

struct IOSBookLibraryScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var books: [BookItem] = []
    @State private var query = ""
    @State private var loading = false
    @State private var importing = false

    private var filtered: [BookItem] {
        let needle = query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return books }
        return books.filter {
            $0.title.lowercased().contains(needle)
                || $0.author.lowercased().contains(needle)
        }
    }

    var body: some View {
        let perRow = sizeClass == .compact ? 3 : 5
        let rows = chunked(filtered,size:perRow)
        ScrollView {
            VStack(alignment:.leading,spacing:24) {
                if loading && books.isEmpty {
                    ProgressView()
                        .frame(maxWidth:.infinity)
                        .padding(.top,80)
                } else if books.isEmpty {
                    VStack(spacing:14) {
                        Image(systemName:"books.vertical")
                            .font(.system(size:42,weight:.ultraLight))
                            .foregroundStyle(model.accentColor)
                        Text(model.localized("书架还是空的"))
                            .font(.headline)
                        Text(model.localized("导入 .epub 或 .pdf 书籍，随 iCloud 同步，支持直接阅读。"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button { importing = true } label: {
                            Label(model.localized("导入书籍"),systemImage:"plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(model.accentColor)
                    }
                    .frame(maxWidth:.infinity)
                    .padding(.top,80)
                    .padding(.horizontal,32)
                } else {
                    ForEach(Array(rows.enumerated()),id:\.offset) { _, rowBooks in
                        IOSShelfRow(
                            books:rowBooks,
                            perRow:perRow,
                            isDark:scheme == .dark,
                            accent:model.accentColor,
                            model:model
                        )
                    }
                }
            }
            .padding(.horizontal,16)
            .padding(.vertical,16)
        }
        .background(Color.canvas)
        .navigationTitle(model.localized("书库"))
        .navigationBarTitleDisplayMode(.large)
        .searchable(text:$query,prompt:model.localized("搜索书名或作者…"))
        .toolbar {
            ToolbarItem(placement:.topBarTrailing) {
                Button { importing = true } label: {
                    Image(systemName:"plus")
                }
            }
        }
        .refreshable { await reload() }
        .fileImporter(
            isPresented:$importing,
            allowedContentTypes:[UTType(filenameExtension:"epub"),.pdf].compactMap { $0 },
            allowsMultipleSelection:true
        ) { result in
            if case .success(let urls) = result {
                let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
                model.importBooksToLibrary(urls:urls)
                scoped.forEach { $0.stopAccessingSecurityScopedResource() }
                Task { await reload() }
            }
        }
        .task(id:model.bookLibraryRevision) { await reload() }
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

    private func chunked(_ list: [BookItem], size: Int) -> [[BookItem]] {
        guard size > 0, !list.isEmpty else { return [] }
        return stride(from:0,to:list.count,by:size).map { i in
            Array(list[i..<min(i + size,list.count)])
        }
    }
}

private struct IOSShelfRow: View {
    let books: [BookItem]
    let perRow: Int
    let isDark: Bool
    let accent: Color
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing:0) {
            HStack(alignment:.bottom,spacing:14) {
                ForEach(books) { book in
                    IOSBookCoverTile(book:book,accent:accent,model:model)
                        .frame(maxWidth:.infinity)
                }
                if books.count < perRow {
                    ForEach(0..<(perRow - books.count),id:\.self) { _ in
                        Color.clear.frame(maxWidth:.infinity).frame(height:1)
                    }
                }
            }
            .padding(.horizontal,8)

            ZStack(alignment:.top) {
                RoundedRectangle(cornerRadius:3,style:.continuous)
                    .fill(
                        LinearGradient(
                            colors:isDark
                                ? [Color(white:0.20),Color(white:0.14),Color(white:0.10)]
                                : [Color(red:0.93,green:0.90,blue:0.84),Color(red:0.86,green:0.82,blue:0.75),Color(red:0.80,green:0.75,blue:0.68)],
                            startPoint:.top,
                            endPoint:.bottom
                        )
                    )
                    .frame(height:10)
                    .shadow(color:.black.opacity(isDark ? 0.36 : 0.12),radius:4,y:3)
                Rectangle()
                    .fill(Color.white.opacity(isDark ? 0.08 : 0.55))
                    .frame(height:0.8)
            }
            .padding(.top,2)

            HStack(alignment:.top,spacing:14) {
                ForEach(books) { book in
                    let prog = BookStore.progress(for:book.relativePath)
                    let pct = prog.map { Int(($0.chapterCount == 1000 ? $0.scrollFraction : $0.overallFraction) * 100) } ?? 0
                    VStack(alignment:.leading,spacing:2) {
                        Text(book.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.ink)
                            .lineLimit(2)
                        HStack(spacing:4) {
                            if !book.author.isEmpty {
                                Text(book.author)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if pct > 0 {
                                Text("\(pct)%")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(accent)
                            }
                        }
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
                if books.count < perRow {
                    ForEach(0..<(perRow - books.count),id:\.self) { _ in
                        Color.clear.frame(maxWidth:.infinity).frame(height:1)
                    }
                }
            }
            .padding(.horizontal,8)
            .padding(.top,8)
        }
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
            ZStack {
                if let cover {
                    Image(uiImage:cover)
                        .resizable()
                        .aspectRatio(contentMode:.fill)
                } else {
                    LinearGradient(
                        colors:[Color(red:0.22,green:0.24,blue:0.30),Color(red:0.14,green:0.15,blue:0.20)],
                        startPoint:.topLeading,
                        endPoint:.bottomTrailing
                    )
                    .overlay(alignment:.leading) {
                        VStack(alignment:.leading,spacing:4) {
                            Text(book.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(3)
                            if !book.author.isEmpty {
                                Text(book.author)
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.7))
                                    .lineLimit(1)
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .aspectRatio(0.68,contentMode:.fit)
            .clipShape(RoundedRectangle(cornerRadius:5,style:.continuous))
            .overlay(alignment:.leading) {
                LinearGradient(
                    colors:[.black.opacity(0.24),.white.opacity(0.14),.clear],
                    startPoint:.leading,
                    endPoint:.trailing
                )
                .frame(width:6)
                .clipShape(RoundedRectangle(cornerRadius:5,style:.continuous))
            }
            .overlay(RoundedRectangle(cornerRadius:5,style:.continuous).strokeBorder(Color.black.opacity(0.14),lineWidth:0.6))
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
            if let hit = BookCovers.cached(for:book.relativePath) {
                cover = hit
                return
            }
            try? await ReaderFiles.materialize(book.url)
            cover = await BookCovers.loadAsync(for:book)
        }
    }
}
