import SwiftUI
#if os(macOS)
import AppKit
typealias PlatformBookImage = NSImage
#else
import UIKit
typealias PlatformBookImage = UIImage
#endif
import PDFKit
import UniformTypeIdentifiers

struct BookItem: Identifiable, Equatable {
    let relativePath: String
    let url: URL
    let ext: String
    let title: String
    let author: String
    let publisher: String
    let descriptionText: String
    let coverEntryPath: String?
    let fileSize: Int64
    let modified: Date
    var id: String { relativePath }
}

struct BookReadingProgress: Codable, Equatable {
    var chapterIndex: Int
    var scrollFraction: Double
    var chapterCount: Int
    var lastReadAt: Date

    var overallFraction: Double {
        guard chapterCount > 0 else { return 0 }
        let raw = (Double(max(0,min(chapterCount - 1,chapterIndex))) + min(1,max(0,scrollFraction))) / Double(chapterCount)
        return min(1,max(0,raw))
    }
}

enum BookStore {
    static let folderPath = "Attachments/books"
    static let bookExtensions: Set<String> = ["epub","pdf"]
    private static let progressPrefix = "acdian.bookProgress."
    private static let progressFileName = ".acdian-reading-progress.json"
    private static let titlesFileName = ".acdian-book-titles.json"
    private static let metaLock = NSLock()
    private static var metaCache: [String:(stamp: String, item: BookItem)] = [:]
    private static var progressRoot: URL?
    private static var pendingProgressWrite: DispatchWorkItem?

    private static func progressFileURL(root: URL) -> URL {
        root.appendingPathComponent(folderPath,isDirectory:true).appendingPathComponent(progressFileName)
    }

    static func syncProgressFromVault(root: URL) {
        metaLock.lock()
        progressRoot = root
        metaLock.unlock()
        let url = progressFileURL(root:root)
        guard let data = try? Data(contentsOf:url),
              let map = try? JSONDecoder().decode([String:BookReadingProgress].self,from:data) else { return }
        for (rel, remote) in map {
            let local = progress(for:rel)
            if local == nil || remote.lastReadAt > local!.lastReadAt {
                if let encoded = try? JSONEncoder().encode(remote) {
                    UserDefaults.standard.set(encoded,forKey:progressPrefix + rel)
                }
            }
        }
    }

    static func progress(for relativePath: String) -> BookReadingProgress? {
        guard let data = UserDefaults.standard.data(forKey:progressPrefix + relativePath) else { return nil }
        return try? JSONDecoder().decode(BookReadingProgress.self,from:data)
    }

    static func saveProgress(_ progress: BookReadingProgress, for relativePath: String, root: URL? = nil) {
        if let data = try? JSONEncoder().encode(progress) {
            UserDefaults.standard.set(data,forKey:progressPrefix + relativePath)
        }
        metaLock.lock()
        if let root { progressRoot = root }
        let targetRoot = root ?? progressRoot
        pendingProgressWrite?.cancel()
        guard let targetRoot else {
            metaLock.unlock()
            return
        }
        let work = DispatchWorkItem {
            let dir = targetRoot.appendingPathComponent(folderPath,isDirectory:true)
            let url = progressFileURL(root:targetRoot)
            var merged: [String:BookReadingProgress] = [:]
            if let existingData = try? Data(contentsOf:url),
               let decoded = try? JSONDecoder().decode([String:BookReadingProgress].self,from:existingData) {
                merged = decoded
            }
            if let prev = merged[relativePath], prev.lastReadAt > progress.lastReadAt {
                return
            }
            merged[relativePath] = progress
            try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted,.sortedKeys]
            if let out = try? enc.encode(merged) {
                try? out.write(to:url,options:.atomic)
            }
        }
        pendingProgressWrite = work
        metaLock.unlock()
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now() + 0.8,execute:work)
    }

    private static func titlesFileURL(root: URL) -> URL {
        root.appendingPathComponent(folderPath,isDirectory:true).appendingPathComponent(titlesFileName)
    }

    static func customTitles(root: URL) -> [String:String] {
        guard let data = try? Data(contentsOf:titlesFileURL(root:root)),
              let decoded = try? JSONDecoder().decode([String:String].self,from:data) else { return [:] }
        return decoded
    }

    static func customTitle(for relativePath: String, root: URL) -> String? {
        let t = customTitles(root:root)[relativePath]?.trimmingCharacters(in:.whitespacesAndNewlines)
        return (t?.isEmpty == false) ? t : nil
    }

    static func setCustomTitle(_ title: String, for relativePath: String, root: URL) {
        let trimmed = title.trimmingCharacters(in:.whitespacesAndNewlines)
        var map = customTitles(root:root)
        if trimmed.isEmpty {
            map.removeValue(forKey:relativePath)
        } else {
            map[relativePath] = trimmed
        }
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted,.sortedKeys]
        if let data = try? enc.encode(map) {
            try? data.write(to:titlesFileURL(root:root),options:.atomic)
        }
        metaLock.lock()
        metaCache.removeValue(forKey:relativePath)
        metaLock.unlock()
    }

    static func libraryBooks(root: URL) -> [BookItem] {
        syncProgressFromVault(root:root)
        let customTitleMap = customTitles(root:root)
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at:dir,
            includingPropertiesForKeys:[.isRegularFileKey,.contentModificationDateKey,.fileSizeKey],
            options:[.skipsHiddenFiles]
        ) else { return [] }
        let items: [BookItem] = entries.compactMap { url in
            let ext = url.pathExtension.lowercased()
            guard bookExtensions.contains(ext) else { return nil }
            let vals = try? url.resourceValues(forKeys:[.isRegularFileKey,.contentModificationDateKey,.fileSizeKey])
            guard vals?.isRegularFile == true else { return nil }
            let rel = "\(folderPath)/\(url.lastPathComponent)"
            let mod = vals?.contentModificationDate ?? .distantPast
            let size = Int64(vals?.fileSize ?? 0)
            let stamp = "\(size)|\(mod.timeIntervalSinceReferenceDate)"
            metaLock.lock()
            if let hit = metaCache[rel], hit.stamp == stamp {
                metaLock.unlock()
                return hit.item
            }
            metaLock.unlock()

            let fallbackTitle = cleanFilenameTitle(url.deletingPathExtension().lastPathComponent)
            let overrideTitle = customTitleMap[rel]?.trimmingCharacters(in:.whitespacesAndNewlines)
            let item: BookItem
            if ext == "epub", let meta = EPUBParser.quickMetadata(at:url) {
                let rawTitle = meta.title.isEmpty ? fallbackTitle : meta.title
                item = BookItem(
                    relativePath:rel,
                    url:url,
                    ext:ext,
                    title:(overrideTitle?.isEmpty == false) ? overrideTitle! : rawTitle,
                    author:meta.author,
                    publisher:meta.publisher,
                    descriptionText:meta.descriptionText,
                    coverEntryPath:meta.coverEntryPath,
                    fileSize:size,
                    modified:mod
                )
            } else {
                item = BookItem(
                    relativePath:rel,
                    url:url,
                    ext:ext,
                    title:(overrideTitle?.isEmpty == false) ? overrideTitle! : fallbackTitle,
                    author:"",
                    publisher:"",
                    descriptionText:"",
                    coverEntryPath:nil,
                    fileSize:size,
                    modified:mod
                )
            }
            metaLock.lock()
            if metaCache.count > 256 { metaCache.removeAll() }
            metaCache[rel] = (stamp,item)
            metaLock.unlock()
            return item
        }
        return items.sorted { lhs, rhs in
            let lRead = progress(for:lhs.relativePath)?.lastReadAt
            let rRead = progress(for:rhs.relativePath)?.lastReadAt
            if let lRead, let rRead, lRead != rRead { return lRead > rRead }
            if lRead != nil && rRead == nil { return true }
            if lRead == nil && rRead != nil { return false }
            return lhs.modified > rhs.modified
        }
    }

    static func cleanFilenameTitle(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of:"_",with:" ")
            .replacingOccurrences(of:#"\s*\([^)]*z-lib[^)]*\)"#,with:"",options:[.regularExpression,.caseInsensitive])
            .trimmingCharacters(in:.whitespacesAndNewlines)
        if s.isEmpty { s = raw }
        return s
    }

    static func importBook(from source: URL, root: URL) -> String? {
        let ext = source.pathExtension.lowercased()
        guard bookExtensions.contains(ext) else { return nil }
        let rawBase = source.deletingPathExtension().lastPathComponent
        let cleanBase = String(rawBase.map { "[]|#^/:\\".contains($0) || $0.isNewline ? "-" : $0 }).trimmingCharacters(in:.whitespacesAndNewlines)
        let stem = cleanBase.isEmpty ? UUID().uuidString.lowercased() : cleanBase
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            var candidate = "\(stem).\(ext)"
            var dest = dir.appendingPathComponent(candidate)
            var n = 2
            while FileManager.default.fileExists(atPath:dest.path) {
                candidate = "\(stem)-\(n).\(ext)"
                dest = dir.appendingPathComponent(candidate)
                n += 1
            }
            try FileManager.default.copyItem(at:source,to:dest)
            return "\(folderPath)/\(candidate)"
        } catch {
            return nil
        }
    }

    static func importBooks(from sources: [URL], root: URL) -> [String] {
        sources.compactMap { importBook(from:$0,root:root) }
    }

    static func deleteFromLibrary(relativePath: String, root: URL) {
        let url = root.appendingPathComponent(relativePath)
        if (try? FileManager.default.trashItem(at:url,resultingItemURL:nil)) == nil {
            try? FileManager.default.removeItem(at:url)
        }
        UserDefaults.standard.removeObject(forKey:progressPrefix + relativePath)
        metaLock.lock()
        metaCache.removeValue(forKey:relativePath)
        metaLock.unlock()
        BookCovers.invalidate(relativePath:relativePath)
    }
}

enum BookCovers {
    private static let cache: NSCache<NSString,PlatformBookImage> = {
        let c = NSCache<NSString,PlatformBookImage>()
        c.countLimit = 48
        return c
    }()

    static func cached(for relativePath: String) -> PlatformBookImage? {
        cache.object(forKey:relativePath as NSString)
    }

    static func invalidate(relativePath: String) {
        cache.removeObject(forKey:relativePath as NSString)
    }

    static func loadAsync(for book: BookItem) async -> PlatformBookImage? {
        if let hit = cached(for:book.relativePath) { return hit }
        let img = await Task.detached(priority:.userInitiated) { () -> PlatformBookImage? in
            if book.ext == "epub" {
                guard let coverEntry = book.coverEntryPath,
                      let data = EPUBParser.extractEntryData(epubURL:book.url,entryPath:coverEntry),
                      let image = PlatformBookImage(data:data) else { return nil }
                return image
            } else if book.ext == "pdf" {
                guard let doc = PDFDocument(url:book.url), let page = doc.page(at:0) else { return nil }
                return page.thumbnail(of:CGSize(width:320,height:480),for:.mediaBox)
            }
            return nil
        }.value
        if let img {
            cache.setObject(img,forKey:book.relativePath as NSString)
        }
        return img
    }
}

#if os(macOS)
struct BookLibraryButton: View {
    @EnvironmentObject var model: AppModel
    @State private var hovering = false
    var body: some View {
        Button {
            if model.showingBookLibrary { model.showingBookLibrary = false }
            else { model.openBookLibrary() }
        } label: {
            Image(systemName:"books.vertical")
                .font(.system(size:14.5,weight:.medium))
                .frame(width:32,height:32)
                .background(model.showingBookLibrary ? Color.acPink.opacity(0.12) : (hovering ? Color.wash : .clear),in:RoundedRectangle(cornerRadius:8,style:.continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(model.showingBookLibrary ? Color.acPink : (hovering ? Color.primary : Color.secondary))
        .onHover { hovering = $0 }
        .help(model.localized("书库"))
        .accessibilityLabel(model.localized("书库"))
    }
}

struct BookLibraryPage: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var books: [BookItem] = []
    @State private var searchText = ""
    @State private var dropTargeted = false

    private var filteredBooks: [BookItem] {
        let needle = searchText.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return books }
        return books.filter { book in
            book.title.lowercased().contains(needle) || book.author.lowercased().contains(needle)
        }
    }

    var body: some View {
        let root = model.index?.root
        let accent = model.accentColor
        GeometryReader { geo in
            let horizontalPad: CGFloat = max(36,min(84,geo.size.width * 0.06))
            let contentWidth = min(1040,max(460,geo.size.width - horizontalPad * 2))
            let perRow = max(2,min(5,Int((contentWidth + 32) / 188)))

            BookScrollView(accent:accent,inset:20,trailing:6) {
                VStack(alignment:.leading,spacing:0) {
                    headerBar(accent:accent)
                        .padding(.bottom,28)

                    if let root {
                        if filteredBooks.isEmpty && !books.isEmpty {
                            VStack(spacing:10) {
                                Image(systemName:"magnifyingglass").font(.system(size:28,weight:.ultraLight)).foregroundStyle(.tertiary)
                                Text(model.localized("没有匹配的书籍")).font(.editorial(14)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth:.infinity)
                            .padding(.vertical,96)
                        } else {
                            let rows = shelfRows(from:filteredBooks,perRow:perRow)
                            let needExtraAddRow = searchText.isEmpty && !rows.isEmpty && (rows.last?.count ?? 0) >= perRow
                            let shelfCount = max(1,rows.count + (needExtraAddRow ? 1 : 0))
                            VStack(spacing:38) {
                                ForEach(0..<shelfCount,id:\.self) { rowIndex in
                                    let rowBooks = rowIndex < rows.count ? rows[rowIndex] : []
                                    let showAddSlot = rowIndex == shelfCount - 1 && rowBooks.count < perRow && searchText.isEmpty
                                    BookshelfRow(
                                        books:rowBooks,
                                        perRow:perRow,
                                        showAddSlot:showAddSlot,
                                        root:root,
                                        accent:accent,
                                        onOpen:{ model.openBook($0.relativePath) },
                                        onAdd:{ model.pickBooksForLibrary() },
                                        onReveal:{ model.services.reveal(root.appendingPathComponent($0.relativePath)) },
                                        onDelete:{ model.deleteBookFromLibrary($0.relativePath) },
                                        onRename:{ book, newTitle in
                                            BookStore.setCustomTitle(newTitle,for:book.relativePath,root:root)
                                            model.bookLibraryRevision += 1
                                        }
                                    )
                                }
                            }
                            .padding(.bottom,64)
                        }
                    }
                }
                .frame(width:contentWidth,alignment:.leading)
                .padding(.top,42)
                .frame(maxWidth:.infinity,alignment:.center)
            }
        }
        .background(PaperSurface())
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius:14,style:.continuous)
                    .strokeBorder(model.accentColor.opacity(0.65),style:StrokeStyle(lineWidth:2,dash:[8,6]))
                    .background(model.accentColor.opacity(0.04),in:RoundedRectangle(cornerRadius:14,style:.continuous))
                    .padding(16)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of:[.fileURL],isTargeted:$dropTargeted) { providers in
            handleDrop(providers)
        }
        .task(id:model.bookLibraryRevision) {
            guard let root = model.index?.root else { books = []; return }
            books = await Task.detached(priority:.userInitiated) { BookStore.libraryBooks(root:root) }.value
        }
    }

    private func headerBar(accent: Color) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:12) {
            Text(model.localized("书库"))
                .font(.editorial(32,weight:.semibold))
                .foregroundStyle(Color.ink)
            if !books.isEmpty {
                Text(books.count == 1 ? model.localized("1 册") : model.localized("%@ 册",model.language.number(books.count)))
                    .font(.editorial(13.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing:7) {
                Image(systemName:"magnifyingglass").font(.system(size:11.5)).foregroundStyle(.tertiary)
                TextField(model.localized("搜索书名或作者…"),text:$searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size:12.5))
                    .frame(width:168)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName:"xmark.circle.fill").font(.system(size:11)).foregroundStyle(.tertiary) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal,10).padding(.vertical,6)
            .background(Color.wash,in:Capsule())
            .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))

            Button { model.pickBooksForLibrary() } label: {
                HStack(spacing:5) {
                    Image(systemName:"plus").font(.system(size:10.5,weight:.semibold))
                    Text(model.localized("导入书籍")).font(.system(size:12.5,weight:.medium))
                }
                .foregroundStyle(accent)
                .padding(.horizontal,13).padding(.vertical,6.5)
                .background(accent.opacity(0.11),in:Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom,14)
        .overlay(alignment:.bottom) {
            Rectangle().fill(Color.faint).frame(height:1)
        }
    }

    private func shelfRows(from items: [BookItem], perRow: Int) -> [[BookItem]] {
        guard !items.isEmpty else { return [] }
        var result: [[BookItem]] = []
        var i = 0
        while i < items.count {
            let end = min(items.count,i + perRow)
            result.append(Array(items[i..<end]))
            i = end
        }
        return result
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let items = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !items.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in items {
            group.enter()
            _ = provider.loadObject(ofClass:URL.self) { url, _ in
                if let url, url.isFileURL {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue:.main) {
            if !urls.isEmpty { model.importBooksToLibrary(urls:urls) }
        }
        return true
    }
}

private struct BookshelfRow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let books: [BookItem]
    let perRow: Int
    let showAddSlot: Bool
    let root: URL
    let accent: Color
    let onOpen: (BookItem) -> Void
    let onAdd: () -> Void
    let onReveal: (BookItem) -> Void
    let onDelete: (BookItem) -> Void
    let onRename: (BookItem, String) -> Void

    var body: some View {
        VStack(spacing:0) {
            HStack(alignment:.bottom,spacing:0) {
                ForEach(0..<perRow,id:\.self) { idx in
                    if idx > 0 { Spacer(minLength:24) }
                    if idx < books.count {
                        let book = books[idx]
                        BookShelfVolume(
                            book:book,
                            progress:BookStore.progress(for:book.relativePath),
                            accent:accent,
                            onOpen:{ onOpen(book) },
                            onReveal:{ onReveal(book) },
                            onDelete:{ onDelete(book) }
                        )
                    } else if idx == books.count && showAddSlot {
                        AddBookSlot(accent:accent,action:onAdd)
                    } else {
                        Color.clear.frame(width:136,height:1)
                    }
                }
            }
            .padding(.horizontal,32)
            .frame(minHeight:206,alignment:.bottom)
            .zIndex(2)

            shelfPlank
                .zIndex(1)

            if !books.isEmpty {
                HStack(alignment:.top,spacing:0) {
                    ForEach(0..<perRow,id:\.self) { idx in
                        if idx > 0 { Spacer(minLength:24) }
                        if idx < books.count {
                            let book = books[idx]
                            BookShelfCaption(
                                book:book,
                                progress:BookStore.progress(for:book.relativePath),
                                accent:accent,
                                onRename:{ newTitle in onRename(book,newTitle) }
                            )
                        } else {
                            Color.clear.frame(width:136,height:1)
                        }
                    }
                }
                .padding(.horizontal,32)
                .padding(.top,12)
            }
        }
    }

    private var shelfPlank: some View {
        VStack(spacing:0) {
            LinearGradient(
                colors:scheme == .dark
                    ? [Color(red:0.20,green:0.18,blue:0.16),Color(red:0.15,green:0.135,blue:0.12)]
                    : [Color(red:0.935,green:0.910,blue:0.862),Color(red:0.892,green:0.860,blue:0.802)],
                startPoint:.top,
                endPoint:.bottom
            )
            .frame(height:9)
            .overlay(alignment:.top) {
                Rectangle()
                    .fill(scheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.70))
                    .frame(height:1)
            }

            LinearGradient(
                colors:scheme == .dark
                    ? [Color(red:0.13,green:0.115,blue:0.10),Color(red:0.10,green:0.09,blue:0.08)]
                    : [Color(red:0.855,green:0.818,blue:0.754),Color(red:0.815,green:0.774,blue:0.706)],
                startPoint:.top,
                endPoint:.bottom
            )
            .frame(height:11)
            .clipShape(RoundedRectangle(cornerRadius:2.5,style:.continuous))
            .overlay(
                RoundedRectangle(cornerRadius:2.5,style:.continuous)
                    .strokeBorder(scheme == .dark ? Color.black.opacity(0.45) : Color.black.opacity(0.08),lineWidth:0.6)
            )
            .shadow(color:.black.opacity(scheme == .dark ? 0.55 : 0.16),radius:10,y:6)

            LinearGradient(
                colors:[
                    Color.black.opacity(scheme == .dark ? 0.28 : 0.07),
                    Color.clear
                ],
                startPoint:.top,
                endPoint:.bottom
            )
            .frame(height:12)
            .padding(.horizontal,6)
        }
    }
}

private struct AddBookSlot: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let accent: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action:action) {
            VStack(spacing:8) {
                Image(systemName:"plus")
                    .font(.system(size:18,weight:.light))
                    .foregroundStyle(hovering ? accent : .secondary)
                Text(model.localized("放一本书"))
                    .font(.editorial(12))
                    .foregroundStyle(hovering ? accent : .secondary)
            }
            .frame(width:136,height:196)
            .background(
                RoundedRectangle(cornerRadius:5,style:.continuous)
                    .fill(hovering ? accent.opacity(0.05) : Color.wash.opacity(scheme == .dark ? 0.35 : 0.5))
            )
            .overlay(
                RoundedRectangle(cornerRadius:5,style:.continuous)
                    .strokeBorder(
                        hovering ? accent.opacity(0.55) : Color.faint,
                        style:StrokeStyle(lineWidth:1.2,dash:[5,4])
                    )
            )
            .offset(y:hovering ? -3 : 0)
            .animation(ACMotion.overlay,value:hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct BookShelfCaption: View {
    let book: BookItem
    let progress: BookReadingProgress?
    let accent: Color
    let onRename: (String) -> Void
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        let pct: Int = {
            guard let progress else { return 0 }
            let frac = progress.chapterCount == 1000 ? progress.scrollFraction : progress.overallFraction
            return Int((frac * 100).rounded())
        }()
        return VStack(alignment:.leading,spacing:2.5) {
            if editing {
                TextField("",text:$draft)
                    .textFieldStyle(.plain)
                    .font(.editorial(13,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal,5)
                    .padding(.vertical,2)
                    .background(Color.wash,in:RoundedRectangle(cornerRadius:5,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:5,style:.continuous).strokeBorder(accent.opacity(0.55),lineWidth:1))
                    .focused($focused)
                    .onSubmit { commit() }
                    .onExitCommand { cancel() }
                    .onChange(of:focused) { _, isFocused in
                        if !isFocused && editing { commit() }
                    }
            } else {
                Text(book.title)
                    .font(.editorial(13,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count:2) {
                        draft = book.title
                        editing = true
                        DispatchQueue.main.async { focused = true }
                    }
            }
            HStack(spacing:6) {
                if !book.author.isEmpty {
                    Text(book.author)
                        .font(.system(size:11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if pct > 0 {
                    Text("\(pct)%")
                        .font(.system(size:10.5).monospacedDigit())
                        .foregroundStyle(accent.opacity(0.9))
                }
            }
        }
        .frame(width:136,alignment:.leading)
    }

    private func commit() {
        editing = false
        let trimmed = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != book.title {
            onRename(trimmed)
        }
    }

    private func cancel() {
        editing = false
        draft = book.title
    }
}

private struct BookShelfVolume: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let book: BookItem
    let progress: BookReadingProgress?
    let accent: Color
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void
    @State private var cover: NSImage?
    @State private var hovering = false

    private var coverWidth: CGFloat { 136 }
    private var coverHeight: CGFloat { 196 }

    var body: some View {
        Button(action:onOpen) {
            ZStack(alignment:.bottom) {
                Ellipse()
                    .fill(Color.black.opacity(scheme == .dark ? 0.60 : 0.22))
                    .frame(width:coverWidth - 10,height:8)
                    .blur(radius:hovering ? 5 : 2.5)
                    .offset(y:3)

                ZStack(alignment:.bottom) {
                    Group {
                        if let img = cover ?? BookCovers.cached(for:book.relativePath) {
                            Image(nsImage:img)
                                .resizable()
                                .scaledToFill()
                                .frame(width:coverWidth,height:coverHeight)
                                .clipped()
                        } else {
                            fallbackCover
                        }
                    }
                    .overlay(alignment:.leading) {
                        LinearGradient(
                            colors:[
                                Color.black.opacity(0.24),
                                Color.white.opacity(0.18),
                                Color.black.opacity(0.08),
                                Color.clear
                            ],
                            startPoint:.leading,
                            endPoint:.trailing
                        )
                        .frame(width:13)
                    }
                    .overlay(alignment:.trailing) {
                        Rectangle()
                            .fill(Color.white.opacity(scheme == .dark ? 0.14 : 0.45))
                            .frame(width:2)
                    }
                    .overlay(alignment:.topTrailing) {
                        if hovering {
                            Text(book.ext.uppercased())
                                .font(.system(size:9,weight:.semibold))
                                .tracking(0.5)
                                .foregroundStyle(.white)
                                .padding(.horizontal,6)
                                .padding(.vertical,2.5)
                                .background(Color.black.opacity(0.55),in:Capsule())
                                .padding(7)
                                .transition(.opacity)
                        }
                    }
                    if let progress, progress.overallFraction > 0.005 {
                        GeometryReader { geo in
                            ZStack(alignment:.leading) {
                                Rectangle().fill(Color.black.opacity(0.32))
                                Rectangle().fill(accent).frame(width:geo.size.width * progress.overallFraction)
                            }
                        }
                        .frame(height:3)
                    }
                }
                .frame(width:coverWidth,height:coverHeight)
                .clipShape(RoundedRectangle(cornerRadius:4,style:.continuous))
                .overlay(
                    RoundedRectangle(cornerRadius:4,style:.continuous)
                        .strokeBorder(scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.11),lineWidth:0.8)
                )
                .shadow(
                    color:.black.opacity(hovering ? (scheme == .dark ? 0.60 : 0.28) : (scheme == .dark ? 0.42 : 0.16)),
                    radius:hovering ? 16 : 6,
                    x:hovering ? 2 : 1,
                    y:hovering ? 10 : 3
                )
                .scaleEffect(hovering ? 1.035 : 1,anchor:.bottom)
                .offset(y:hovering ? -6 : 0)
                .animation(ACMotion.overlay,value:hovering)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(action:onOpen) { Label(model.localized("打开阅读"),systemImage:"book.pages") }
            Button(action:onReveal) { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            Divider()
            Button(role:.destructive,action:onDelete) { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
        }
        .task(id:book.relativePath) {
            if cover == nil {
                cover = await BookCovers.loadAsync(for:book)
            }
        }
    }

    private var fallbackCover: some View {
        ZStack(alignment:.topLeading) {
            LinearGradient(
                colors:scheme == .dark
                    ? [Color(white:0.18),Color(white:0.13)]
                    : [Color(red:0.93,green:0.90,blue:0.84),Color(red:0.88,green:0.84,blue:0.77)],
                startPoint:.topLeading,
                endPoint:.bottomTrailing
            )
            VStack(alignment:.leading,spacing:8) {
                Text(book.title)
                    .font(.editorial(14,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(4)
                if !book.author.isEmpty {
                    Text(book.author)
                        .font(.system(size:11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Text(book.ext.uppercased())
                    .font(.system(size:9.5,weight:.medium))
                    .tracking(1.0)
                    .foregroundStyle(.tertiary)
            }
            .padding(.leading,18)
            .padding(.trailing,12)
            .padding(.vertical,16)
        }
        .frame(width:coverWidth,height:coverHeight)
    }
}

#endif
