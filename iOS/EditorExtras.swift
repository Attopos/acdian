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
    private static let validIcons: [String] = ModuleStore.icons.filter { UIImage(systemName:$0) != nil }

    var body: some View {
        let canSave = !name.trimmingCharacters(in:.whitespaces).isEmpty
        NavigationStack {
            ZStack {
                PaperSurface()
                VStack(spacing:0) {
                    ACPrintSheetHeader(
                        code:module == nil ? "NEW // VOLUME" : "EDIT // VOLUME",
                        title:module == nil ? model.localized("新建模块") : model.localized("编辑模块"),
                        collage:.scissors
                    ) {
                        dismiss()
                    }

                    ScrollView {
                        VStack(alignment:.leading,spacing:20) {
                            HStack {
                                Spacer()
                                ModuleTileIcon(icon:icon,color:color,size:64,active:true)
                                Spacer()
                            }
                            .padding(.top,8)

                            VStack(alignment:.leading,spacing:8) {
                                HStack(spacing:6) {
                                    ACCropMark(size:7,opacity:0.52)
                                    Text("VOLUME TITLE")
                                        .font(ACFont.tech(9.5,weight:.bold))
                                        .tracking(1.2)
                                        .foregroundStyle(Color.ink.opacity(0.56))
                                }
                                TextField(model.localized("模块名称"),text:$name)
                                    .font(.editorial(16,weight:.semibold))
                                    .foregroundStyle(Color.ink)
                                    .padding(.horizontal,12)
                                    .padding(.vertical,11)
                                    .background(Color.canvas)
                                    .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.3))
                                    .accessibilityIdentifier("moduleName")
                            }

                            VStack(alignment:.leading,spacing:10) {
                                HStack(spacing:6) {
                                    ACCropMark(size:7,opacity:0.52)
                                    Text(model.localized("图标").uppercased())
                                        .font(ACFont.tech(9.5,weight:.bold))
                                        .tracking(1.2)
                                        .foregroundStyle(Color.ink.opacity(0.56))
                                }
                                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:6),spacing:8) {
                                    ForEach(Self.validIcons,id:\.self) { symbol in
                                        let active = icon == symbol
                                        Button {
                                            UISelectionFeedbackGenerator().selectionChanged()
                                            icon = symbol
                                        } label: {
                                            Image(systemName:symbol)
                                                .font(.system(size:16,weight:active ? .bold : .medium))
                                                .frame(maxWidth:.infinity)
                                                .frame(height:40)
                                                .foregroundStyle(active ? Color.acPink : Color.ink.opacity(0.76))
                                                .background(active ? Color.ink : Color.canvas)
                                                .overlay(Rectangle().strokeBorder(active ? Color.ink : Color.ink.opacity(0.28),lineWidth:1.2))
                                                .background {
                                                    if active {
                                                        Rectangle()
                                                            .fill(Color.acPink)
                                                            .offset(x:2,y:2)
                                                    }
                                                }
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:nil))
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
                                    .font(ACFont.tech(12,weight:.bold))
                                    .tracking(1.2)
                                    .foregroundStyle(ACPalette.pureCarbon)
                                    .frame(maxWidth:.infinity)
                                    .padding(.vertical,13)
                                    .background {
                                        ZStack {
                                            ACChamferedShape(chamfer:8).fill(Color.acPink)
                                            ACWornInkOverlay(seed:0x7B21A4C5,opacity:0.12)
                                                .clipShape(ACChamferedShape(chamfer:8))
                                        }
                                    }
                                    .overlay(ACChamferedShape(chamfer:8).stroke(Color.ink,lineWidth:1.2))
                                    .background {
                                        ACChamferedShape(chamfer:8)
                                            .fill(Color.ink)
                                            .offset(x:2.5,y:2.5)
                                    }
                            }
                            .buttonStyle(ACStampPressStyle(depth:2,haptic:.medium))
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
    @State private var cards: [Card] = []
    @State private var byKey: [String:Card] = [:]
    @State private var cardGroups: [String] = [Self.all, Self.starred]
    @State private var notes: [String:String] = [:]
    @State private var foldedNotes: [String:String] = [:]
    nonisolated private static let all = "\u{2217}all", starred = "\u{2217}saved"
    private struct Card: Identifiable { let page: VaultEntry; let name: String; let foldedName: String; let key: String; let group: String; var id: String { page.relativePath } }
    var body: some View {
        ZStack {
            PaperSurface()
            if let instance {
                let prefix = instance.source + "/"
                let current = group.flatMap { cardGroups.contains($0) ? $0 : nil } ?? Self.starred
                let needle = debouncedNeedle
                let shown: [Card] = !needle.isEmpty ? cards.filter { $0.foldedName.contains(needle) || (foldedNotes[$0.id] ?? "").contains(needle) }
                    : current == Self.all ? cards : current == Self.starred ? instance.saved.compactMap { byKey[$0] } : cards.filter { $0.group == current }
                let perRow = min(max(instance.columns,2),6)
                VStack(spacing:12) {
                    HStack(spacing:10) {
                        Picker("",selection:Binding(get:{ current },set:{ group = $0 })) {
                            ForEach(cardGroups,id:\.self) { Text($0 == Self.all ? model.localized("全部") : $0 == Self.starred ? "★" : $0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .padding(.horizontal,8)
                        .frame(height:36)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.36),lineWidth:1.2))
                        .accessibilityIdentifier("cardGroup")

                        HStack(spacing:6) {
                            ACCropMark(size:7,opacity:0.48)
                            TextField(model.localized("搜索"),text:$query)
                                .font(.editorial(14))
                                .foregroundStyle(Color.ink)
                                .textFieldStyle(.plain)
                        }
                        .padding(.horizontal,10)
                        .frame(maxWidth:260)
                        .frame(height:36)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.36),lineWidth:1.2))

                        Spacer(minLength:4)

                        Stepper(model.language.number(perRow),value:Binding(get:{ perRow },set:{ change { $0.columns = $1 }(min(max($0,2),6)) }),in:2...6)
                            .font(ACFont.tech(11,weight:.bold))
                            .fixedSize()
                            .accessibilityIdentifier("cardColumns")
                    }
                    .padding(.horizontal,16)
                    .padding(.top,12)

                    ACDoubleRule()
                        .padding(.horizontal,16)

                    ScrollView {
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12,alignment:.top),count:perRow),spacing:12) {
                            ForEach(shown) { card in
                                let saved = instance.saved.contains(card.key)
                                ZStack(alignment:.topTrailing) {
                                    Button { model.open(card.page) } label: {
                                        VStack(alignment:.leading,spacing:6) {
                                            Text(card.name)
                                                .font(.editorial(17.5,weight:.bold))
                                                .foregroundStyle(saved ? Color.acPink : Color.ink)
                                                .lineLimit(2)
                                                .minimumScaleFactor(0.72)
                                                .padding(.trailing,24)
                                            Text(notes[card.id] ?? "")
                                                .font(.editorial(12))
                                                .foregroundStyle(Color.ink.opacity(0.62))
                                                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                                        }
                                        .padding(12)
                                        .padding(.top,saved ? 2 : 0)
                                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                                        .aspectRatio(1,contentMode:.fit)
                                        .background(Color.canvas)
                                        .overlay(Rectangle().strokeBorder(saved ? Color.ink : Color.ink.opacity(0.32),lineWidth:saved ? 1.4 : 1.1))
                                        .overlay(alignment:.top) {
                                            if saved {
                                                Rectangle()
                                                    .fill(Color.acPink)
                                                    .frame(height:3)
                                            }
                                        }
                                        .overlay(alignment:.bottomTrailing) {
                                            ACDogEarCorner(size:11,curled:saved,accentFlip:true)
                                        }
                                        .background {
                                            Rectangle()
                                                .fill(Color.ink.opacity(saved ? 0.85 : 0.18))
                                                .offset(x:2.5,y:2.5)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))

                                    Button {
                                        change { instance,_ in instance.saved = ComponentInstance.toggled(card.key,in:instance.saved) }(0)
                                    } label: {
                                        Image(systemName:saved ? "star.fill" : "star")
                                            .font(.system(size:13,weight:.bold))
                                            .foregroundStyle(saved ? Color.acPink : Color.ink.opacity(0.45))
                                            .frame(width:34,height:34)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                    .accessibilityIdentifier("star-" + card.name)
                                }
                            }
                        }
                        .padding(.horizontal,16)
                        .padding(.vertical,4)
                        .padding(.bottom,24)

                        if shown.isEmpty {
                            VStack(spacing:12) {
                                ACSpotIllustration(kind:.emptyPage,height:96)
                                HStack(spacing:6) {
                                    ACCropMark(size:8,opacity:0.48)
                                    Text(current == Self.starred && needle.isEmpty ? "NO STARRED CARDS" : "NO MATCHING CARDS")
                                        .font(ACFont.tech(10,weight:.bold))
                                        .tracking(1.1)
                                        .foregroundStyle(Color.ink.opacity(0.52))
                                }
                            }
                            .frame(maxWidth:.infinity)
                            .padding(.top,48)
                        }
                    }
                }
                .navigationTitle((file.name as NSString).deletingPathExtension)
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
                ACPressSpinner(label:"LOADING // INDEX",size:16)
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
    @State private var filter: Filter = .all
    @State private var confirmingClean = false
    @State private var renamingEntry: VaultEntry?
    nonisolated private static func addedDate(of url: URL, modified: Date?) -> Date {
        let vals = try? url.resourceValues(forKeys:[.addedToDirectoryDateKey,.creationDateKey,.contentModificationDateKey])
        return vals?.addedToDirectoryDate ?? vals?.creationDate ?? vals?.contentModificationDate ?? modified ?? .distantPast
    }
    private static func isProtectedSubfolder(_ relativePath: String) -> Bool {
        relativePath.hasPrefix(StickerStore.folderPath + "/") || relativePath.hasPrefix(BookStore.folderPath + "/")
    }
    var body: some View {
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
        let activeFilter: Filter = (filter == .unused && unusedFiles.isEmpty) ? .all : filter
        let shown: [VaultEntry] = {
            switch activeFilter {
            case .all: return media
            case .images: return media.filter { MediaKinds.images.contains($0.ext) }
            case .videos: return media.filter { MediaKinds.videos.contains($0.ext) }
            case .unused: return unusedFiles
            }
        }()
        let filterOptions: [(Filter, String)] = [
            (.all, model.localized("全部")),
            (.images, model.localized("图片")),
            (.videos, model.localized("视频"))
        ] + (unusedFiles.isEmpty ? [] : [(.unused, model.localized("未被引用"))])
        return ZStack {
            PaperSurface()
            VStack(alignment:.leading,spacing:14) {
                VStack(alignment:.leading,spacing:10) {
                    HStack(spacing:8) {
                        ACCropMark(size:8,opacity:0.55)
                        Text("ARCHIVE // ATTACHMENTS")
                            .font(ACFont.tech(10,weight:.bold))
                            .tracking(1.3)
                            .foregroundStyle(Color.ink.opacity(0.56))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        ACKnockoutStamp(text:sizeText,accent:false,size:9.5)
                            .fixedSize()
                        Spacer(minLength:4)
                        if sizeClass != .compact, !unusedFiles.isEmpty {
                            cleanUnusedButton(count:unusedFiles.count)
                        }
                    }
                    if sizeClass == .compact, !unusedFiles.isEmpty {
                        HStack {
                            Spacer(minLength:0)
                            cleanUnusedButton(count:unusedFiles.count)
                        }
                    }
                    if sizeClass != .compact {
                        Text(module.name)
                            .font(.editorial(32,weight:.bold))
                            .tracking(-0.8)
                            .foregroundStyle(Color.ink)
                    }
                    ACDoubleRule()
                }
                .padding(.horizontal,20)
                .padding(.top,sizeClass == .compact ? 12 : 18)

                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:10) {
                        ForEach(filterOptions,id:\.0) { item in
                            let selected = activeFilter == item.0
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                withAnimation(.easeInOut(duration:0.15)) { filter = item.0 }
                            } label: {
                                HStack(spacing:5) {
                                    if selected {
                                        Text("■")
                                            .font(ACFont.tech(7))
                                            .foregroundStyle(ACPalette.pureCarbon)
                                    }
                                    Text(item.1)
                                        .font(.editorial(12.5,weight:selected ? .bold : .medium))
                                }
                                .foregroundStyle(selected ? ACPalette.pureCarbon : Color.ink.opacity(0.76))
                                .padding(.horizontal,selected ? 12 : 10)
                                .padding(.vertical,6.5)
                                .background {
                                    if selected {
                                        ACTornPaperBackground(fill:Color.acPink,stripStyle:.pink,seed:extrasStableSeed(item.1),animatedTear:true)
                                            .rotationEffect(.degrees(-0.7))
                                    } else {
                                        Color.canvas
                                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.1))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.5,haptic:nil))
                        }
                    }
                    .padding(.horizontal,20)
                    .padding(.vertical,10)
                }
                .scrollClipDisabled()

                if shown.isEmpty {
                    VStack(spacing:12) {
                        Spacer()
                        ACCollageCutout(kind:.filmstrip,height:96,animateEntry:true)
                        HStack(spacing:6) {
                            ACCropMark(size:8,opacity:0.48)
                            Text("NO ATTACHMENTS")
                                .font(ACFont.tech(10,weight:.bold))
                                .tracking(1.2)
                                .foregroundStyle(Color.ink.opacity(0.52))
                        }
                        Spacer()
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:145,maximum:200),spacing:14)],spacing:16) {
                            ForEach(shown) { file in
                                Button { model.open(file) } label: {
                                    VStack(alignment:.leading,spacing:6) {
                                        Thumbnail(file:file)
                                            .frame(height:118)
                                            .frame(maxWidth:.infinity)
                                            .clipped()
                                            .background(Color.canvas)
                                            .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.2))
                                            .background {
                                                Rectangle()
                                                    .fill(Color.ink.opacity(0.24))
                                                    .offset(x:2.5,y:2.5)
                                            }
                                        Text(file.name)
                                            .font(ACFont.tech(10))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                            .foregroundStyle(Color.ink.opacity(0.84))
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
                }
            }
        }
        .sheet(item:$renamingEntry) { entry in RenameSheet(model:model,entry:entry) }
        .confirmationDialog(model.localized("清除未使用"),isPresented:$confirmingClean,titleVisibility:.visible) {
            Button(role:.destructive) {
                model.deleteBatch(unusedFiles)
            } label: {
                let bytes = Int64(unusedFiles.reduce(0) { $0 + $1.size })
                let sizeStr = ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
                Text("\(model.localized("移到垃圾桶")) (\(unusedFiles.count) · \(sizeStr))")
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

    private func cleanUnusedButton(count: Int) -> some View {
        Button { confirmingClean = true } label: {
            HStack(spacing:5) {
                Image(systemName:"trash").font(.system(size:10,weight:.bold))
                Text("\(model.localized("清除未使用")) (\(count))")
                    .font(ACFont.tech(10,weight:.bold))
                    .lineLimit(1)
            }
            .foregroundStyle(ACPalette.pureCarbon)
            .padding(.horizontal,10)
            .padding(.vertical,6)
            .background {
                ZStack {
                    ACChamferedShape(chamfer:7).fill(Color.acPink)
                    ACWornInkOverlay(seed:0x62E3A19F,opacity:0.12)
                        .clipShape(ACChamferedShape(chamfer:7))
                }
            }
            .overlay(ACChamferedShape(chamfer:7).stroke(Color.ink,lineWidth:1.1))
            .background {
                ACChamferedShape(chamfer:7)
                    .fill(Color.ink)
                    .offset(x:2.5,y:2.5)
            }
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.medium))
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
            else { Image(systemName:MediaKinds.videos.contains(file.ext) ? "film" : "photo").font(.title).foregroundStyle(Color.ink.opacity(0.45)) }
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
    @ObservedObject var model: AppModel
    @ObservedObject var chrome: EditorChromeState
    let done: () -> Void
    init(model: AppModel, done: @escaping () -> Void) { self.model = model; self.chrome = model.chrome; self.done = done }
    var body: some View {
        ZStack {
            PaperSurface()
            VStack(spacing:0) {
                ACPrintSheetHeader(code:"CONTENTS",title:model.localized("文章目录"),collage:.tape,onClose:done)

                if model.headings.isEmpty {
                    VStack(spacing:12) {
                        Spacer()
                        ACCollageCutout(kind:.key,height:84,animateEntry:true)
                        HStack(spacing:6) {
                            ACCropMark(size:8,opacity:0.48)
                            Text("NO HEADINGS")
                                .font(ACFont.tech(10,weight:.bold))
                                .tracking(1.2)
                                .foregroundStyle(Color.ink.opacity(0.52))
                        }
                        Spacer()
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        VStack(alignment:.leading,spacing:5) {
                            ForEach(Array(model.headings.enumerated()),id:\.offset) { index, heading in
                                let active = index == chrome.activeHeading
                                Button {
                                    model.anchor = "#heading-index:\(index)"
                                    model.activeHeading = index
                                    done()
                                } label: {
                                    HStack(spacing:8) {
                                        if active {
                                            Text("■")
                                                .font(ACFont.tech(7.5))
                                                .foregroundStyle(ACPalette.pureCarbon)
                                        } else {
                                            Rectangle()
                                                .fill(Color.ink.opacity(0.32))
                                                .frame(width:heading.level <= 2 ? 8 : 5,height:1.2)
                                        }
                                        Text(heading.title)
                                            .font(.editorial(14,weight:active ? .bold : .regular))
                                            .foregroundStyle(active ? ACPalette.pureCarbon : Color.ink.opacity(0.86))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength:4)
                                    }
                                    .padding(.leading,CGFloat(max(0,heading.level - 1)) * 14 + (active ? 10 : 6))
                                    .padding(.trailing,10)
                                    .padding(.vertical,active ? 8.5 : 7.5)
                                    .background {
                                        if active {
                                            ACTornPaperBackground(fill:Color.acPink,stripStyle:.pink,seed:extrasStableSeed(heading.title),animatedTear:true)
                                                .rotationEffect(.degrees(-0.5))
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                            }
                        }
                        .padding(.horizontal,14)
                        .padding(.vertical,12)
                    }
                }
            }
        }
        .frame(minWidth:296,minHeight:360)
    }
}

struct SettingsSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var icon = UIApplication.shared.alternateIconName == nil ? AppIconStyle.pink : .black
    @State private var apiKey = ""
    @State private var geminiKey = ""

    var body: some View {
        let isCloud = (model.index?.root.path ?? "").contains("/Mobile Documents/")
        NavigationStack {
            ZStack {
                PaperSurface()
                VStack(spacing:0) {
                    ACPrintSheetHeader(code:"SETTINGS // COLOPHON",title:model.localized("设置"),collage:.pressGears) {
                        dismiss()
                    }

                    ScrollView {
                        VStack(alignment:.leading,spacing:20) {
                            settingsSection(code:"DISPLAY // EDITION") {
                                VStack(spacing:0) {
                                    HStack {
                                        settingsLabel(model.localized("外观"),systemImage:"circle.lefthalf.filled")
                                        Spacer()
                                        HStack(spacing:4) {
                                            ForEach(AppAppearance.allCases) { option in
                                                let selected = model.appearance == option
                                                Button {
                                                    withAnimation(.easeInOut(duration:0.18)) { model.appearance = option }
                                                } label: {
                                                    Image(systemName:option.icon)
                                                        .font(.system(size:13,weight:selected ? .bold : .medium))
                                                        .foregroundStyle(selected ? Color.acPink : Color.ink.opacity(0.68))
                                                        .frame(width:34,height:30)
                                                        .background(selected ? Color.ink : Color.canvas)
                                                        .overlay(Rectangle().strokeBorder(selected ? Color.ink : Color.ink.opacity(0.28),lineWidth:1.1))
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                                .accessibilityLabel(model.localized(option.title))
                                            }
                                        }
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,11)

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)

                                    HStack {
                                        settingsLabel(model.localized("语言"),systemImage:"globe")
                                        Spacer()
                                        Picker("",selection:$model.language) {
                                            ForEach(AppLanguage.allCases) { Text($0.name).tag($0) }
                                        }
                                        .pickerStyle(.menu)
                                        .tint(Color.acPink)
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,8)

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)

                                    HStack {
                                        settingsLabel(model.localized("图标"),systemImage:"app.badge")
                                        Spacer()
                                        HStack(spacing:10) {
                                            ForEach(AppIconStyle.allCases) { style in
                                                let selected = icon == style
                                                Button {
                                                    icon = style
                                                    UIApplication.shared.setAlternateIconName(style == .black ? "AppIconBlack" : nil)
                                                } label: {
                                                    ZStack {
                                                        Rectangle()
                                                            .fill(style == .black ? ACPalette.pureCarbon : Color.acPink)
                                                            .frame(width:24,height:24)
                                                        Text("A")
                                                            .font(.editorial(13,weight:.bold))
                                                            .foregroundStyle(style == .black ? Color.acPink : ACPalette.pureCarbon)
                                                    }
                                                    .padding(2.5)
                                                    .background(Color.canvas)
                                                    .overlay(Rectangle().strokeBorder(selected ? Color.acPink : Color.ink.opacity(0.32),lineWidth:selected ? 1.6 : 1))
                                                    .background {
                                                        if selected {
                                                            Rectangle()
                                                                .fill(Color.ink)
                                                                .offset(x:2,y:2)
                                                        }
                                                    }
                                                }
                                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                                .accessibilityLabel(model.localized(style.title))
                                            }
                                        }
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,11)
                                }
                            }

                            settingsSection(code:"AI // ENGINES") {
                                VStack(spacing:0) {
                                    providerLink(.deepseek,key:$apiKey)
                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)
                                    providerLink(.gemini,key:$geminiKey)
                                }
                            }

                            settingsSection(code:"PROMPTS // \(model.localized("提示词").uppercased())") {
                                VStack(spacing:0) {
                                    ForEach(Array(AIScenario.allCases.enumerated()),id:\.element.id) { idx, scenario in
                                        if idx > 0 {
                                            Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)
                                        }
                                        NavigationLink {
                                            IOSScenarioPromptEditorView(model:model,scenario:scenario)
                                        } label: {
                                            HStack(spacing:10) {
                                                Rectangle()
                                                    .fill(model.isCustomPrompt(for:scenario) ? Color.acPink : Color.ink.opacity(0.32))
                                                    .frame(width:5,height:5)
                                                Text(model.localized(scenario.title))
                                                    .font(.editorial(14.5,weight:.medium))
                                                    .foregroundStyle(Color.ink)
                                                Spacer()
                                                Image(systemName:"chevron.right")
                                                    .font(.system(size:11,weight:.bold))
                                                    .foregroundStyle(Color.acPink)
                                            }
                                            .padding(.horizontal,14)
                                            .padding(.vertical,12)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            settingsSection(code:"STORAGE // VAULT") {
                                HStack(spacing:10) {
                                    settingsLabel("iCloud",systemImage:isCloud ? "icloud" : "icloud.slash")
                                    Spacer()
                                    ACKnockoutStamp(
                                        text:isCloud ? model.localized("iCloud 云盘").uppercased() : model.localized("本机").uppercased(),
                                        accent:isCloud,
                                        size:9.5
                                    )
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
            }
        }
    }

    private func settingsSection<Content: View>(code: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                ACCropMark(size:7,opacity:0.52)
                Text(code)
                    .font(ACFont.tech(9.5,weight:.bold))
                    .tracking(1.2)
                    .foregroundStyle(Color.ink.opacity(0.56))
            }
            content()
                .background(Color.canvas)
                .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
        }
    }

    private func settingsLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing:10) {
            Image(systemName:systemImage)
                .font(.system(size:14,weight:.semibold))
                .foregroundStyle(Color.acPink)
                .frame(width:20,alignment:.center)
            Text(title)
                .font(.editorial(14.5,weight:.semibold))
                .foregroundStyle(Color.ink)
        }
    }

    @ViewBuilder private func providerLink(_ provider: AIProviderKind, key: Binding<String>) -> some View {
        NavigationLink {
            IOSAIProviderDetailView(model:model,provider:provider,apiKey:key)
        } label: {
            HStack(spacing:10) {
                AIProviderLogo(provider:provider,size:20)
                Text(provider.name)
                    .font(.editorial(14.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                Spacer()
                if !key.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    ACKnockoutStamp(text:"KEY SET",accent:false,size:8.5)
                }
                Image(systemName:"chevron.right")
                    .font(.system(size:11,weight:.bold))
                    .foregroundStyle(Color.acPink)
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
        let options = provider.presets.contains(current) || current.isEmpty ? provider.presets : [current] + provider.presets
        let activeModel = current.isEmpty ? (provider.presets.first ?? "") : current

        ZStack {
            PaperSurface()
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    HStack(spacing:12) {
                        AIProviderLogo(provider:provider,size:28)
                        VStack(alignment:.leading,spacing:2) {
                            Text("AI // ENGINE")
                                .font(ACFont.tech(9.5,weight:.bold))
                                .tracking(1.3)
                                .foregroundStyle(Color.ink.opacity(0.54))
                            Text(provider.name)
                                .font(.editorial(24,weight:.bold))
                                .foregroundStyle(Color.ink)
                        }
                        Spacer()
                        ACCollageCutout(kind:.bustAI,height:54,shadow:false)
                    }
                    ACDoubleRule()

                    VStack(alignment:.leading,spacing:8) {
                        HStack(spacing:6) {
                            ACCropMark(size:7,opacity:0.52)
                            Text("API KEY // CREDENTIALS")
                                .font(ACFont.tech(9.5,weight:.bold))
                                .tracking(1.2)
                                .foregroundStyle(Color.ink.opacity(0.56))
                            Spacer()
                            if testResult != nil && testOK {
                                HStack(spacing:5) {
                                    ACKnockoutStamp(text:"OK // READY",accent:true,size:9)
                                    ACBrushCheckView(size:16)
                                }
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
                                            Text("PING")
                                                .font(ACFont.tech(10,weight:.bold))
                                                .tracking(0.8)
                                                .foregroundStyle(ACPalette.pureCarbon)
                                                .padding(.horizontal,9)
                                                .padding(.vertical,5)
                                                .background(Color.acPink)
                                                .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1))
                                        }
                                    }
                                    .frame(minWidth:44,minHeight:28)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                                .disabled(testing)
                            }
                        }
                        .padding(.horizontal,12)
                        .padding(.vertical,11)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.36),lineWidth:1.2))

                        if let result = testResult, !testOK {
                            HStack(spacing:8) {
                                Rectangle().fill(Color.acPink).frame(width:3)
                                Text(result)
                                    .font(ACFont.tech(10.5))
                                    .foregroundStyle(Color.acPink)
                            }
                            .padding(8)
                            .background(Color.canvas)
                            .overlay(Rectangle().strokeBorder(Color.acPink.opacity(0.55),lineWidth:1))
                        }
                    }

                    VStack(alignment:.leading,spacing:8) {
                        HStack(spacing:6) {
                            ACCropMark(size:7,opacity:0.52)
                            Text("MODEL // \(model.localized("模型").uppercased())")
                                .font(ACFont.tech(9.5,weight:.bold))
                                .tracking(1.2)
                                .foregroundStyle(Color.ink.opacity(0.56))
                        }
                        VStack(spacing:0) {
                            ForEach(Array(options.enumerated()),id:\.element) { idx, item in
                                let on = activeModel == item
                                if idx > 0 {
                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,12)
                                }
                                Button {
                                    modelBinding.wrappedValue = item
                                } label: {
                                    HStack {
                                        Text(item)
                                            .font(ACFont.tech(12.5,weight:on ? .bold : .regular))
                                            .foregroundStyle(on ? Color.acPink : Color.ink)
                                        Spacer()
                                        if on {
                                            ACBrushCheckView(size:16)
                                        }
                                    }
                                    .padding(.horizontal,12)
                                    .padding(.vertical,11)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                            }
                        }
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
                    }

                    VStack(alignment:.leading,spacing:10) {
                        HStack(spacing:6) {
                            ACCropMark(size:7,opacity:0.52)
                            Text("ADVANCED // \(model.localized("高级").uppercased())")
                                .font(ACFont.tech(9.5,weight:.bold))
                                .tracking(1.2)
                                .foregroundStyle(Color.ink.opacity(0.56))
                        }
                        VStack(alignment:.leading,spacing:12) {
                            VStack(alignment:.leading,spacing:5) {
                                Text(model.localized("接口地址"))
                                    .font(ACFont.tech(10,weight:.bold))
                                    .foregroundStyle(Color.ink.opacity(0.62))
                                TextField(defaultBaseURL,text:baseURLBinding)
                                    .font(ACFont.tech(12.5))
                                    .foregroundStyle(Color.ink)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .padding(.horizontal,10)
                                    .padding(.vertical,9)
                                    .background(Color.canvas)
                                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.30),lineWidth:1.1))
                            }
                            VStack(alignment:.leading,spacing:5) {
                                Text("Model ID")
                                    .font(ACFont.tech(10,weight:.bold))
                                    .foregroundStyle(Color.ink.opacity(0.62))
                                TextField(defaultModel,text:modelBinding)
                                    .font(ACFont.tech(12.5))
                                    .foregroundStyle(Color.ink)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .padding(.horizontal,10)
                                    .padding(.vertical,9)
                                    .background(Color.canvas)
                                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.30),lineWidth:1.1))
                            }
                        }
                        .padding(12)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
                    }
                }
                .padding(16)
                .padding(.bottom,24)
            }
        }
        .navigationTitle(provider.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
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

    var body: some View {
        ZStack {
            PaperSurface()
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:6) {
                    ACCropMark(size:7,opacity:0.52)
                    Text("PROMPT // \(scenario.rawValue.uppercased())")
                        .font(ACFont.tech(9.5,weight:.bold))
                        .tracking(1.2)
                        .foregroundStyle(Color.ink.opacity(0.56))
                    Spacer()
                }
                .padding(.horizontal,16)
                .padding(.top,12)

                TextEditor(text:model.promptBinding(for:scenario))
                    .font(ACFont.tech(13))
                    .foregroundStyle(Color.ink)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.36),lineWidth:1.2))
                    .padding(.horizontal,16)
                    .padding(.bottom,16)
            }
        }
        .navigationTitle(model.localized(scenario.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .toolbar {
            if model.isCustomPrompt(for:scenario) {
                ToolbarItem(placement:.topBarTrailing) {
                    Button(model.localized("恢复默认")) {
                        model.resetPrompt(for:scenario)
                    }
                    .font(ACFont.tech(11,weight:.bold))
                    .foregroundStyle(Color.acPink)
                }
            }
        }
    }
}
