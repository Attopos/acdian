import SwiftUI
import AppKit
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
    private static let metaLock = NSLock()
    private static var metaCache: [String:(stamp: String, item: BookItem)] = [:]

    static func progress(for relativePath: String) -> BookReadingProgress? {
        guard let data = UserDefaults.standard.data(forKey:progressPrefix + relativePath) else { return nil }
        return try? JSONDecoder().decode(BookReadingProgress.self,from:data)
    }

    static func saveProgress(_ progress: BookReadingProgress, for relativePath: String) {
        if let data = try? JSONEncoder().encode(progress) {
            UserDefaults.standard.set(data,forKey:progressPrefix + relativePath)
        }
    }

    static func libraryBooks(root: URL) -> [BookItem] {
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
            let item: BookItem
            if ext == "epub", let meta = EPUBParser.quickMetadata(at:url) {
                item = BookItem(
                    relativePath:rel,
                    url:url,
                    ext:ext,
                    title:meta.title.isEmpty ? fallbackTitle : meta.title,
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
                    title:fallbackTitle,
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
    private static let cache: NSCache<NSString,NSImage> = {
        let c = NSCache<NSString,NSImage>()
        c.countLimit = 48
        return c
    }()

    static func cached(for relativePath: String) -> NSImage? {
        cache.object(forKey:relativePath as NSString)
    }

    static func invalidate(relativePath: String) {
        cache.removeObject(forKey:relativePath as NSString)
    }

    static func loadAsync(for book: BookItem) async -> NSImage? {
        if let hit = cached(for:book.relativePath) { return hit }
        let img = await Task.detached(priority:.userInitiated) { () -> NSImage? in
            if book.ext == "epub" {
                guard let coverEntry = book.coverEntryPath,
                      let data = EPUBParser.extractEntryData(epubURL:book.url,entryPath:coverEntry),
                      let image = NSImage(data:data) else { return nil }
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

struct BookLibraryButton: View {
    @EnvironmentObject var model: AppModel
    @State private var hovering = false
    var body: some View {
        Button { model.showingBookLibrary.toggle() } label: {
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

struct BookLibraryOverlay: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false
    @State private var dropTargeted = false
    @State private var books: [BookItem] = []
    private let columns = [GridItem(.adaptive(minimum:136,maximum:162),spacing:28,alignment:.top)]

    var body: some View {
        let root = model.index?.root
        let accent = model.accentColor
        ZStack {
            Color.black.opacity(appeared ? (scheme == .dark ? 0.50 : 0.16) : 0)
                .ignoresSafeArea()
                .onTapGesture { close() }
            VStack(spacing:0) {
                HStack(alignment:.center,spacing:10) {
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Text(model.localized("书库"))
                            .font(.editorial(21,weight:.semibold))
                            .foregroundStyle(Color.ink)
                        if !books.isEmpty {
                            Text("\(books.count)")
                                .font(.editorial(12))
                                .foregroundStyle(Color.secondary.opacity(0.55))
                        }
                    }
                    Spacer()
                    Button { model.pickBooksForLibrary() } label: {
                        HStack(spacing:5) {
                            Image(systemName:"plus")
                                .font(.system(size:10.5,weight:.semibold))
                            Text(model.localized("导入书籍"))
                                .font(.system(size:12,weight:.medium))
                        }
                        .foregroundStyle(accent)
                        .padding(.horizontal,11)
                        .padding(.vertical,5.5)
                        .background(accent.opacity(0.11),in:Capsule())
                    }
                    .buttonStyle(.plain)
                    Button { close() } label: {
                        Image(systemName:"xmark")
                            .font(.system(size:11,weight:.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width:26,height:26)
                            .background(Color.wash,in:Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Esc")
                }
                .padding(.horizontal,24)
                .padding(.top,18)
                .padding(.bottom,14)

                Rectangle().fill(Color.faint).frame(height:1)

                if let root {
                    if books.isEmpty {
                        VStack(spacing:12) {
                            Image(systemName:"books.vertical")
                                .font(.system(size:34,weight:.ultraLight))
                                .foregroundStyle(accent.opacity(0.55))
                            Text(model.localized("把 EPUB 或 PDF 电子书拖到这里"))
                                .font(.editorial(14.5))
                                .foregroundStyle(Color.ink.opacity(0.75))
                            Text(model.localized("书籍会保存在 Attachments/books，支持直接打开阅读并记住进度"))
                                .font(.system(size:11.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                        .padding(32)
                    } else {
                        BookScrollView(accent:accent,inset:14,trailing:5) {
                            LazyVGrid(columns:columns,spacing:30) {
                                ForEach(books) { book in
                                    BookShelfCard(
                                        book:book,
                                        progress:BookStore.progress(for:book.relativePath),
                                        accent:accent,
                                        onOpen:{ open(book) },
                                        onReveal:{ model.services.reveal(root.appendingPathComponent(book.relativePath)) },
                                        onDelete:{ model.deleteBookFromLibrary(book.relativePath) }
                                    )
                                }
                            }
                            .padding(.horizontal,30)
                            .padding(.vertical,28)
                        }
                    }
                }
            }
            .frame(width:740,height:540)
            .background(PaperSurface())
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(
                RoundedRectangle(cornerRadius:16,style:.continuous)
                    .strokeBorder(
                        dropTargeted ? accent.opacity(0.65) : Color.faint,
                        style:dropTargeted ? StrokeStyle(lineWidth:1.8,dash:[6,5]) : StrokeStyle(lineWidth:1)
                    )
            )
            .shadow(color:.black.opacity(scheme == .dark ? 0.50 : 0.16),radius:30,y:12)
            .scaleEffect(appeared ? 1 : 0.965)
            .opacity(appeared ? 1 : 0)
            .onDrop(of:[.fileURL],isTargeted:$dropTargeted) { providers in
                handleDrop(providers)
            }
        }
        .onAppear { withAnimation(ACMotion.overlay) { appeared = true } }
        .onExitCommand { close() }
        .task(id:model.bookLibraryRevision) {
            guard let root = model.index?.root else { books = []; return }
            books = await Task.detached(priority:.userInitiated) { BookStore.libraryBooks(root:root) }.value
        }
    }

    private func close() {
        model.showingBookLibrary = false
    }

    private func open(_ book: BookItem) {
        guard model.showingBookLibrary else { return }
        close()
        model.openBook(book.relativePath)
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

private struct BookShelfCard: View {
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

    private var coverWidth: CGFloat { 132 }
    private var coverHeight: CGFloat { 192 }

    var body: some View {
        Button(action:onOpen) {
            VStack(alignment:.leading,spacing:10) {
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
                                Color.black.opacity(0.20),
                                Color.white.opacity(0.14),
                                Color.black.opacity(0.06),
                                Color.clear
                            ],
                            startPoint:.leading,
                            endPoint:.trailing
                        )
                        .frame(width:12)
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
                .clipShape(RoundedRectangle(cornerRadius:5,style:.continuous))
                .overlay(
                    RoundedRectangle(cornerRadius:5,style:.continuous)
                        .strokeBorder(scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.10),lineWidth:0.8)
                )
                .shadow(
                    color:.black.opacity(hovering ? (scheme == .dark ? 0.56 : 0.24) : (scheme == .dark ? 0.40 : 0.14)),
                    radius:hovering ? 14 : 6,
                    x:hovering ? 0 : 1,
                    y:hovering ? 8 : 3
                )
                .scaleEffect(hovering ? 1.03 : 1)
                .offset(y:hovering ? -4 : 0)
                .animation(ACMotion.overlay,value:hovering)

                VStack(alignment:.leading,spacing:3) {
                    Text(book.title)
                        .font(.editorial(13,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing:6) {
                        if !book.author.isEmpty {
                            Text(book.author)
                                .font(.system(size:11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let progress, progress.overallFraction > 0.005 {
                            Text("\(Int((progress.overallFraction * 100).rounded()))%")
                                .font(.system(size:10.5).monospacedDigit())
                                .foregroundStyle(accent.opacity(0.85))
                        }
                    }
                }
                .frame(width:coverWidth,alignment:.leading)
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
