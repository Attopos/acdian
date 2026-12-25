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
            PaperSurface()
            ScrollView {
                ZStack(alignment:.top) {
                    if !books.isEmpty && !showingSearch {
                        GeometryReader { geo in
                            let y = max(0,geo.frame(in:.named("bookLibraryScroll")).minY)
                            let p = min(1,max(0,(y - 6) / 46))
                            HStack(spacing:8) {
                                ACCropMark(size:8,opacity:p > 0.9 ? 0.85 : 0.45)
                                Image(systemName:"magnifyingglass")
                                    .font(.system(size:13,weight:.semibold))
                                    .foregroundStyle(p > 0.9 ? Color.acPink : Color.ink.opacity(0.62))
                                Text(model.localized("搜索书名或作者…"))
                                    .font(ACFont.tech(12,weight:.medium))
                                    .foregroundStyle(Color.ink.opacity(0.54))
                                Spacer(minLength:0)
                            }
                            .padding(.horizontal,12)
                            .padding(.vertical,9)
                            .background(Color.canvas)
                            .overlay(
                                Rectangle()
                                    .strokeBorder(p > 0.9 ? Color.acPink : Color.ink.opacity(0.32),lineWidth:1.2)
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

                        VStack(alignment:.leading,spacing:10) {
                            HStack(spacing:7) {
                                ACCropMark(size:8,opacity:0.55)
                                Text("LIBRARY // POCKET STACK")
                                    .font(ACFont.tech(10,weight:.semibold))
                                    .tracking(1.3)
                                    .foregroundStyle(Color.ink.opacity(0.56))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Spacer(minLength:8)
                                ACKnockoutStamp(text:String(format:"%02d VOLS",books.count),accent:false,size:9.5)
                            }
                            Text(model.localized("书库"))
                                .font(.editorial(34,weight:.bold))
                                .tracking(-0.9)
                                .foregroundStyle(Color.ink)
                            ACDoubleRule()
                        }
                        .padding(.bottom,20)

                        if loading && books.isEmpty && !isImporting {
                            ProgressView()
                                .frame(maxWidth:.infinity)
                                .padding(.top,72)
                        } else if books.isEmpty && !isImporting {
                            VStack(spacing:18) {
                                ACSpotIllustration(kind:.emptyLibrary,height:104)
                                Button { importing = true } label: {
                                    HStack(spacing:0) {
                                        Text("+")
                                            .font(ACFont.tech(14,weight:.bold))
                                            .foregroundStyle(ACPalette.pureCarbon)
                                            .padding(.leading,14)
                                            .padding(.trailing,9)
                                        ACPerforation(axis:.vertical,color:ACPalette.pureCarbon,opacity:0.45)
                                            .padding(.vertical,6)
                                        Text("IMPORT BOOK")
                                            .font(ACFont.tech(11,weight:.bold))
                                            .tracking(1.1)
                                            .foregroundStyle(ACPalette.pureCarbon)
                                            .padding(.horizontal,14)
                                    }
                                    .frame(height:40)
                                    .background {
                                        ZStack {
                                            ACChamferedShape(chamfer:9).fill(Color.acPink)
                                            ACWornInkOverlay(seed:0x58B2E411,opacity:0.12)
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
                                .buttonStyle(ACStampPressStyle())
                                .disabled(isImporting)
                            }
                            .frame(maxWidth:.infinity)
                            .padding(.top,44)
                        } else if filtered.isEmpty && !isImporting {
                            VStack(spacing:12) {
                                ACSpotIllustration(kind:.archiveCrane,height:84)
                                HStack(spacing:6) {
                                    ACCropMark(size:8,opacity:0.45)
                                    Text("NO MATCHING VOLUMES")
                                        .font(ACFont.tech(10,weight:.semibold))
                                        .tracking(1.1)
                                        .foregroundStyle(Color.ink.opacity(0.50))
                                }
                            }
                            .frame(maxWidth:.infinity)
                            .padding(.top,52)
                        } else {
                            LazyVGrid(columns:columns,alignment:.leading,spacing:26) {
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
                    .padding(.bottom,28)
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
                Button(model.localized("取消")) { closeSearch() }
                    .font(ACFont.tech(12,weight:.bold))
                    .foregroundStyle(Color.acPink)
                    .buttonStyle(ACStampPressStyle(depth:1.5))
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

private struct IOSPosterBinderClip: View {
    var body: some View {
        ZStack(alignment:.top) {
            Capsule()
                .strokeBorder(Color.ink.opacity(0.76),lineWidth:1.1)
                .frame(width:10,height:10)
            Rectangle()
                .fill(Color.ink)
                .frame(width:16,height:7)
                .overlay(alignment:.top) {
                    Rectangle()
                        .fill(Color.canvas.opacity(0.32))
                        .frame(height:0.9)
                        .padding(.top,1.2)
                        .padding(.horizontal,1.5)
                }
                .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:0.9))
                .shadow(color:.black.opacity(0.22),radius:1.5,y:1.2)
                .padding(.top,7)
        }
        .frame(width:18,height:15)
        .allowsHitTesting(false)
    }
}

private struct IOSPosterFoldCrease: View {
    let seed: UInt32

    var body: some View {
        Canvas { ctx, size in
            var s = seed == 0 ? 0x9E3779B9 : seed
            let foldY = size.height * (0.48 + CGFloat(s & 0x1F) / 31.0 * 0.04)
            var shadow = Path()
            shadow.move(to:CGPoint(x:0,y:foldY))
            shadow.addLine(to:CGPoint(x:size.width,y:foldY))
            ctx.stroke(shadow,with:.color(Color.black.opacity(0.11)),lineWidth:1.0)

            var highlight = Path()
            highlight.move(to:CGPoint(x:0,y:foldY + 1.0))
            highlight.addLine(to:CGPoint(x:size.width,y:foldY + 1.0))
            ctx.stroke(highlight,with:.color(ACPalette.rawCotton.opacity(0.24)),lineWidth:0.8)

            for _ in 0..<28 {
                s = s &* 1664525 &+ 1013904223
                let rx = CGFloat(s & 0xFFFF) / 65535.0 * size.width
                s = s &* 1664525 &+ 1013904223
                let ry = CGFloat(s & 0xFFFF) / 65535.0 * size.height
                s = s &* 1664525 &+ 1013904223
                let rw = 0.6 + CGFloat(s & 0xFF) / 255.0 * 0.9
                let lightSpeck = ((s >> 8) & 1) == 0
                ctx.fill(
                    Path(CGRect(x:rx,y:ry,width:rw,height:rw)),
                    with:.color(lightSpeck ? ACPalette.rawCotton.opacity(0.15) : Color.black.opacity(0.08))
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct IOSBookGridCell: View {
    let book: BookItem
    let progressPercent: Int
    let accent: Color
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            IOSBookCoverTile(book:book,progressPercent:progressPercent,accent:accent,model:model)
            VStack(alignment:.leading,spacing:4) {
                Text(book.title)
                    .font(.editorial(13.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                if !book.author.isEmpty || progressPercent > 0 {
                    HStack(spacing:6) {
                        if !book.author.isEmpty {
                            Text(book.author)
                                .font(ACFont.tech(10))
                                .foregroundStyle(Color.ink.opacity(0.56))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if progressPercent > 0 {
                            ACKnockoutStamp(text:"\(progressPercent)%",accent:true,size:8.5)
                                .fixedSize()
                        }
                    }
                }
            }
        }
        .frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct IOSBookCoverTile: View {
    let book: BookItem
    let progressPercent: Int
    let accent: Color
    @ObservedObject var model: AppModel
    @State private var cover: UIImage?

    init(book: BookItem, progressPercent: Int, accent: Color, model: AppModel) {
        self.book = book
        self.progressPercent = progressPercent
        self.accent = accent
        self.model = model
        _cover = State(initialValue:BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath))
    }

    private var seed: UInt32 {
        var h: UInt32 = 2166136261
        for byte in book.bookID.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    private var restAngle: Double {
        let angles: [Double] = [-1.1, 0.85, -0.65, 1.05, -0.9, 0.55, -1.0, 1.1]
        return angles[Int(seed % UInt32(angles.count))]
    }

    var body: some View {
        let displayedCover = cover ?? BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath)
        Button {
            model.openBook(book.relativePath)
        } label: {
            ZStack(alignment:.top) {
                Color.clear
                    .aspectRatio(0.68,contentMode:.fit)
                    .overlay {
                        ZStack {
                            ACPalette.rawCotton
                            GeometryReader { geo in
                                let w = max(1,geo.size.width - 7)
                                let h = max(1,geo.size.height - 7)
                                ZStack(alignment:.bottom) {
                                    Group {
                                        if let displayedCover {
                                            Image(uiImage:displayedCover)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width:w,height:h)
                                                .clipped()
                                                .saturation(0.90)
                                                .contrast(1.03)
                                                .overlay {
                                                    Rectangle()
                                                        .fill(ACPalette.rawCotton.opacity(0.09))
                                                        .blendMode(.multiply)
                                                }
                                        } else {
                                            fallbackCover
                                                .frame(width:w,height:h)
                                        }
                                    }
                                    IOSPosterFoldCrease(seed:seed)
                                    if progressPercent > 0 {
                                        ZStack(alignment:.leading) {
                                            Rectangle().fill(Color.black.opacity(0.34))
                                            Rectangle()
                                                .fill(Color.acPink)
                                                .frame(width:w * CGFloat(min(100,max(0,progressPercent))) / 100.0)
                                        }
                                        .frame(height:2.5)
                                    }
                                }
                                .frame(width:w,height:h)
                                .clipped()
                                .position(x:geo.size.width / 2,y:geo.size.height / 2)
                            }
                            LinearGradient(
                                colors:[.clear,Color.black.opacity(0.08)],
                                startPoint:UnitPoint(x:0.5,y:0.84),
                                endPoint:.bottom
                            )
                            .allowsHitTesting(false)
                        }
                    }
                    .clipShape(Rectangle())
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.38),lineWidth:1))
                    .shadow(color:.black.opacity(0.18),radius:6,x:1,y:4)
                    .padding(.top,10)
                    .rotationEffect(.degrees(restAngle),anchor:.top)

                IOSPosterBinderClip()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5))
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
            let loaded = await BookCovers.loadAsync(for:book)
            if !Task.isCancelled {
                cover = loaded
            }
        }
    }

    private var fallbackCover: some View {
        ZStack(alignment:.topLeading) {
            Color.rail
            HStack(spacing:0) {
                Rectangle()
                    .fill(Color.ink.opacity(0.88))
                    .frame(width:4)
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

private struct IOSBookImportingCell: View {
    let accent: Color
    @State private var pulse = false

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            ZStack(alignment:.top) {
                Color.clear
                    .aspectRatio(0.68,contentMode:.fit)
                    .overlay {
                        Rectangle()
                            .fill(Color.canvas.opacity(0.6))
                            .overlay {
                                VStack(spacing:6) {
                                    Text("++")
                                        .font(ACFont.tech(16,weight:.bold))
                                        .foregroundStyle(Color.acPink.opacity(pulse ? 0.95 : 0.42))
                                    Text("IMPORTING")
                                        .font(ACFont.tech(8.5,weight:.bold))
                                        .tracking(1.0)
                                        .foregroundStyle(Color.ink.opacity(pulse ? 0.72 : 0.36))
                                }
                            }
                            .overlay(
                                Rectangle()
                                    .strokeBorder(Color.ink.opacity(pulse ? 0.65 : 0.28),style:StrokeStyle(lineWidth:1.1,dash:[4,3]))
                            )
                    }
                    .padding(.top,10)
                IOSPosterBinderClip()
            }
            Rectangle()
                .fill(Color.ink.opacity(pulse ? 0.20 : 0.10))
                .frame(height:10)
                .frame(maxWidth:92)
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
