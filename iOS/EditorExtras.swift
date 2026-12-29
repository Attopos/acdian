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
                                ModuleTileIcon(icon:icon,color:color,size:64,active:true)
                                Spacer()
                            }
                            .padding(.top,8)

                            TextField(model.localized("模块名称"),text:$name)
                                .font(.editorial(16,weight:.semibold))
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal,12)
                                .padding(.vertical,11)
                                .background(Color.canvas)
                                .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.3))
                                .accessibilityIdentifier("moduleName")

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
                                    .foregroundStyle(ACPalette.onAccent)
                                    .frame(maxWidth:.infinity)
                                    .padding(.vertical,13)
                                    .background {
                                        ZStack {
                                            ACChamferedShape(chamfer:8).fill(ACPalette.accentFill)
                                            ACWornInkOverlay(seed:0x7B21A4C5,opacity:0.10)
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
                let headerTitle = model.activeModule?.name ?? (file.name as NSString).deletingPathExtension
                VStack(spacing:12) {
                    VStack(alignment:.leading,spacing:10) {
                        HStack(alignment:.center,spacing:10) {
                            ACPosterTitle(text:headerTitle,size:30)
                                .lineLimit(1)
                            Spacer(minLength:8)
                            HStack(spacing:0) {
                                Button {
                                    change { $0.columns = $1 }(max(2,perRow - 1))
                                } label: {
                                    Image(systemName:"minus")
                                        .font(.system(size:12,weight:.bold))
                                        .frame(width:44,height:44)
                                        .contentShape(Rectangle())
                                }
                                .disabled(perRow <= 2)
                                .opacity(perRow <= 2 ? 0.35 : 1)
                                Rectangle().fill(Color.ink.opacity(0.28)).frame(width:1,height:24)
                                HStack(spacing:4) {
                                    Image(systemName:"square.grid.3x3")
                                        .font(.system(size:11,weight:.semibold))
                                    Text(model.language.number(perRow))
                                        .font(ACFont.tech(11.5,weight:.bold))
                                        .monospacedDigit()
                                }
                                .frame(minWidth:46,minHeight:44)
                                Rectangle().fill(Color.ink.opacity(0.28)).frame(width:1,height:24)
                                Button {
                                    change { $0.columns = $1 }(min(6,perRow + 1))
                                } label: {
                                    Image(systemName:"plus")
                                        .font(.system(size:12,weight:.bold))
                                        .frame(width:44,height:44)
                                        .contentShape(Rectangle())
                                }
                                .disabled(perRow >= 6)
                                .opacity(perRow >= 6 ? 0.35 : 1)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.ink)
                            .background(Color.canvas)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.85),lineWidth:1.2))
                            .accessibilityIdentifier("cardColumns")
                        }
                        ACDoubleRule()
                    }
                    .padding(.horizontal,16)
                    .padding(.top,12)

                    HStack(spacing:10) {
                        Picker("",selection:Binding(get:{ current },set:{ group = $0 })) {
                            ForEach(cardGroups,id:\.self) { Text($0 == Self.all ? model.localized("全部") : $0 == Self.starred ? "★" : $0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .padding(.horizontal,10)
                        .frame(minHeight:44)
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
                        .frame(maxWidth:.infinity)
                        .frame(height:44)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.36),lineWidth:1.2))
                    }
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
                                                .padding(.trailing,28)
                                            Text(notes[card.id] ?? "")
                                                .font(.editorial(12))
                                                .foregroundStyle(Color.ink.opacity(0.62))
                                                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                                        }
                                        .padding(12)
                                        .padding(.top,2)
                                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                                        .aspectRatio(1,contentMode:.fit)
                                        .background(Color.canvas)
                                        .overlay(Rectangle().strokeBorder(saved ? Color.ink : Color.ink.opacity(0.32),lineWidth:saved ? 1.4 : 1.1))
                                        .overlay(alignment:.top) {
                                            Rectangle()
                                                .fill(saved ? Color.acPink : Color.ink)
                                                .frame(height:2)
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
                    if sizeClass != .compact {
                        HStack(alignment:.firstTextBaseline,spacing:10) {
                            ACPosterTitle(text:module.name,size:30)
                            ACKnockoutStamp(text:sizeText,accent:false,size:9.5)
                                .fixedSize()
                            Spacer(minLength:4)
                            if !unusedFiles.isEmpty {
                                cleanUnusedButton(count:unusedFiles.count)
                            }
                        }
                    } else {
                        HStack(alignment:.center,spacing:8) {
                            ACKnockoutStamp(text:sizeText,accent:false,size:9.5)
                                .fixedSize()
                            Spacer(minLength:4)
                            if !unusedFiles.isEmpty {
                                cleanUnusedButton(count:unusedFiles.count)
                            }
                        }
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
                                Text(item.1)
                                    .font(.editorial(12.5,weight:.semibold))
                                    .foregroundStyle(selected ? ACPalette.onAccent : Color.ink.opacity(0.76))
                                    .padding(.horizontal,12)
                                    .padding(.vertical,6.5)
                                    .background {
                                        if selected {
                                            ACTornPaperBackground(fill:ACPalette.accentFill,stripStyle:.pink,seed:extrasStableSeed(item.1),animatedTear:false)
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
                                                    Image(systemName:"play.fill")
                                                        .font(.system(size:12,weight:.bold))
                                                        .foregroundStyle(Color.canvas)
                                                        .frame(width:28,height:28)
                                                        .background(Color.ink)
                                                        .overlay(Rectangle().strokeBorder(Color.acPink,lineWidth:1.5))
                                                }
                                            }
                                            .overlay(alignment:.topTrailing) {
                                                if unused {
                                                    Circle()
                                                        .fill(Color.acPink)
                                                        .frame(width:6,height:6)
                                                        .overlay(Circle().strokeBorder(Color.canvas,lineWidth:1))
                                                        .padding(7)
                                                }
                                            }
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
                Image(systemName:"trash").font(.system(size:11.5,weight:.bold))
                Text("\(count)")
                    .font(ACFont.tech(11.5,weight:.bold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .foregroundStyle(ACPalette.onAccent)
            .padding(.horizontal,13)
            .frame(minHeight:44)
            .background {
                ZStack {
                    ACChamferedShape(chamfer:7).fill(ACPalette.accentFill)
                    ACWornInkOverlay(seed:0x62E3A19F,opacity:0.10)
                        .clipShape(ACChamferedShape(chamfer:7))
                }
            }
            .overlay(ACChamferedShape(chamfer:7).stroke(Color.ink,lineWidth:1.1))
            .background {
                ACChamferedShape(chamfer:7)
                    .fill(Color.ink)
                    .offset(x:2.5,y:2.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.medium))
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
                + model.headings.enumerated().map { Row(index:$0.offset,title:$0.element.title,level:$0.element.level + 1) }
        }
        return model.headings.enumerated().map { Row(index:$0.offset,title:$0.element.title,level:$0.element.level) }
    }
    var body: some View {
        ZStack {
            if embedPaper { PaperSurface() }
            VStack(spacing:0) {
                ACPrintSheetHeader(code:"",title:model.localized("文章目录"),collage:.tape,onClose:done)

                if rows.isEmpty {
                    VStack(spacing:12) {
                        Spacer()
                        ACSignalArtwork(kind:.portal,height:84)
                        Spacer()
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        VStack(alignment:.leading,spacing:5) {
                            ForEach(rows) { row in
                                let active = row.index == chrome.activeHeading
                                Button {
                                    model.anchor = row.index < 0 ? "#" : "#heading-index:\(row.index)"
                                    model.activeHeading = row.index
                                    done()
                                } label: {
                                    HStack(spacing:8) {
                                        Rectangle()
                                            .fill(active ? ACPalette.onAccent : Color.ink.opacity(0.32))
                                            .frame(width:row.level <= 2 ? 8 : 5,height:active ? 2 : 1.2)
                                        Text(row.title)
                                            .font(.editorial(14,weight:active ? .bold : .regular))
                                            .foregroundStyle(active ? ACPalette.onAccent : Color.ink.opacity(0.86))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength:4)
                                    }
                                    .padding(.leading,CGFloat(max(0,row.level - 1)) * 12 + 10)
                                    .padding(.trailing,10)
                                    .frame(minHeight:44)
                                    .background {
                                        if active {
                                            ACTornPaperBackground(fill:ACPalette.accentFill,stripStyle:.pink,seed:extrasStableSeed(row.title),animatedTear:false)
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
        VStack(spacing:10) {
            HStack(alignment:.center,spacing:10) {
                Button(action:onBack) {
                    Image(systemName:"chevron.left")
                        .font(.system(size:12,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width:28,height:28)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1))
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .padding(-8)
                .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
                .accessibilityLabel(backLabel)

                if let providerLogo {
                    AIProviderLogo(provider:providerLogo,size:22)
                }

                ACPosterTitle(text:title,size:22,animateOverprint:false)
                    .lineLimit(1)

                Spacer(minLength:8)

                trailing()
            }
            ACDoubleRule()
        }
        .padding(.horizontal,18)
        .padding(.top,14)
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
                                            .font(.editorial(14.5,weight:.semibold))
                                            .foregroundStyle(Color.ink)
                                        Spacer()
                                        HStack(spacing:0) {
                                            ForEach(Array(AppAppearance.allCases.enumerated()),id:\.element.id) { idx, option in
                                                let selected = model.appearance == option
                                                if idx > 0 {
                                                    Rectangle().fill(Color.ink.opacity(0.28)).frame(width:1,height:22)
                                                }
                                                Button {
                                                    withAnimation(.easeInOut(duration:0.18)) { model.appearance = option }
                                                } label: {
                                                    Image(systemName:option.icon)
                                                        .font(.system(size:13,weight:selected ? .bold : .medium))
                                                        .foregroundStyle(selected ? Color.canvas : Color.ink.opacity(0.68))
                                                        .frame(minWidth:44,minHeight:44)
                                                        .background {
                                                            if selected {
                                                                ZStack {
                                                                    Color.ink
                                                                    ACWornInkOverlay(seed:0x41B2991D,opacity:0.12)
                                                                }
                                                            }
                                                        }
                                                        .overlay(alignment:.bottom) {
                                                            if selected { Rectangle().fill(Color.acPink).frame(height:2) }
                                                        }
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                                .accessibilityLabel(model.localized(option.title))
                                                .accessibilityAddTraits(selected ? .isSelected : [])
                                            }
                                        }
                                        .background(Color.canvas)
                                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1.2))
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,10)

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)

                                    HStack {
                                        Text(model.localized("语言"))
                                            .font(.editorial(14.5,weight:.semibold))
                                            .foregroundStyle(Color.ink)
                                        Spacer()
                                        HStack(spacing:0) {
                                            ForEach(Array(Self.languageButtons.enumerated()),id:\.element.0.id) { idx, item in
                                                let selected = model.language == item.0
                                                if idx > 0 {
                                                    Rectangle().fill(Color.ink.opacity(0.28)).frame(width:1,height:22)
                                                }
                                                Button {
                                                    withAnimation(.easeInOut(duration:0.18)) { model.language = item.0 }
                                                } label: {
                                                    Text(item.1)
                                                        .font(ACFont.tech(11.5,weight:selected ? .bold : .medium))
                                                        .foregroundStyle(selected ? Color.canvas : Color.ink.opacity(0.68))
                                                        .frame(minWidth:44,minHeight:44)
                                                        .padding(.horizontal,6)
                                                        .background {
                                                            if selected {
                                                                ZStack {
                                                                    Color.ink
                                                                    ACWornInkOverlay(seed:0x41B2991D,opacity:0.12)
                                                                }
                                                            }
                                                        }
                                                        .overlay(alignment:.bottom) {
                                                            if selected { Rectangle().fill(Color.acPink).frame(height:2) }
                                                        }
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                                .accessibilityLabel(item.0.name)
                                                .accessibilityAddTraits(selected ? .isSelected : [])
                                            }
                                        }
                                        .background(Color.canvas)
                                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1.2))
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,10)

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)

                                    HStack {
                                        Text(model.localized("图标"))
                                            .font(.editorial(14.5,weight:.semibold))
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
                                                        .padding(3)
                                                        .background(Color.canvas)
                                                        .overlay(Rectangle().strokeBorder(selected ? Color.acPink : Color.ink.opacity(0.32),lineWidth:selected ? 1.6 : 1))
                                                        .background {
                                                            if selected {
                                                                Rectangle()
                                                                    .fill(Color.ink)
                                                                    .offset(x:2,y:2)
                                                            }
                                                        }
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

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)

                                    HStack {
                                        Text(model.localized("日历"))
                                            .font(.editorial(14.5,weight:.semibold))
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
                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)
                                    providerLink(.gemini,key:$geminiKey)
                                }
                            }

                            settingsSection(title:model.localized("提示词")) {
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

                            settingsSection(title:model.localized("数据位置")) {
                                HStack(spacing:10) {
                                    settingsLabel(isCloud ? "iCloud" : model.localized("本机"),systemImage:isCloud ? "icloud" : "icloud.slash")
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
            HStack(spacing:8) {
                Text(title)
                    .font(.poster(14,weight:.heavy))
                    .tracking(-0.3)
                    .foregroundStyle(Color.ink)
                Rectangle()
                    .fill(Color.ink.opacity(0.18))
                    .frame(height:1)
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
        let rawModel = provider == .deepseek ? model.aiModel : model.geminiModel
        let trimmedModel = rawModel.trimmingCharacters(in:.whitespacesAndNewlines)
        let activeModel = trimmedModel.isEmpty ? (provider == .deepseek ? AIConfig.defaultModel : AIService.defaultGeminiModel) : trimmedModel
        NavigationLink {
            IOSAIProviderDetailView(model:model,provider:provider,apiKey:key)
        } label: {
            HStack(spacing:10) {
                AIProviderLogo(provider:provider,size:20)
                Text(provider.name)
                    .font(.editorial(14.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                Spacer(minLength:8)
                Text(activeModel)
                    .font(ACFont.tech(11,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.58))
                    .lineLimit(1)
                if !key.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    ACBrushCheckView(size:15,animated:false)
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
                                    .font(.poster(14,weight:.heavy))
                                    .tracking(-0.3)
                                    .foregroundStyle(Color.ink)
                                Rectangle()
                                    .fill(Color.ink.opacity(0.18))
                                    .frame(height:1)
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
                                                Image(systemName:"bolt.horizontal.fill")
                                                    .font(.system(size:12,weight:.bold))
                                                    .foregroundStyle(ACPalette.onAccent)
                                                    .frame(width:34,height:28)
                                                    .background(ACPalette.accentFill)
                                                    .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1))
                                            }
                                        }
                                        .frame(minWidth:34,minHeight:28)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                                    .disabled(testing)
                                    .accessibilityLabel(model.localized("测试"))
                                }
                            }
                            .padding(.horizontal,12)
                            .padding(.vertical,11)
                            .background(Color.canvas)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.36),lineWidth:1.2))

                            if let result = testResult, !testOK {
                                HStack(alignment:.top,spacing:8) {
                                    Rectangle().fill(Color.acPink).frame(width:2.5)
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
                            HStack(spacing:8) {
                                Text(model.localized("模型"))
                                    .font(.poster(14,weight:.heavy))
                                    .tracking(-0.3)
                                    .foregroundStyle(Color.ink)
                                Rectangle()
                                    .fill(Color.ink.opacity(0.18))
                                    .frame(height:1)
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
                            HStack(spacing:8) {
                                Text(model.localized("高级"))
                                    .font(.poster(14,weight:.heavy))
                                    .tracking(-0.3)
                                    .foregroundStyle(Color.ink)
                                Rectangle()
                                    .fill(Color.ink.opacity(0.18))
                                    .frame(height:1)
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
                                TextField("\(model.localized("自定义…")) (\(defaultModel))",text:modelBinding)
                                    .font(ACFont.tech(12.5))
                                    .foregroundStyle(Color.ink)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .padding(.horizontal,10)
                                    .padding(.vertical,9)
                                    .background(Color.canvas)
                                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.30),lineWidth:1.1))
                            }
                            .padding(12)
                            .background(Color.canvas)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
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
                    .padding(10)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.36),lineWidth:1.2))
                    .padding(16)
            }
        }
        .toolbar(.hidden,for:.navigationBar)
    }
}
