import SwiftUI
import QuickLookThumbnailing

struct ModuleSheet: View {
    @ObservedObject var model: AppModel
    let module: PageModule?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "sparkles"
    @State private var color = "pink"
    private static let validIcons: [String] = ModuleStore.icons.filter { UIImage(systemName:$0) != nil }
    var body: some View {
        NavigationStack {
            Form {
                Section { HStack { Spacer(); ModuleTileIcon(icon:icon,color:color,size:56); Spacer() } }.listRowBackground(Color.clear)
                Section { TextField(model.localized("模块名称"),text:$name).accessibilityIdentifier("moduleName") }
                Section(model.localized("图标")) {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:6),spacing:10) {
                        ForEach(Self.validIcons,id:\.self) { symbol in
                            Image(systemName:symbol).font(.title3).frame(width:40,height:36)
                                .background(icon == symbol ? Color.acPink.opacity(0.18) : Color.wash,in:RoundedRectangle(cornerRadius:8))
                                .onTapGesture { icon = symbol }
                        }
                    }
                }
                Section(model.localized("颜色")) {
                    HStack { ForEach(ModuleStore.colors,id:\.self) { option in
                        Circle().fill(ModuleStyle.tile(option)).frame(width:26,height:26).padding(3)
                            .overlay(Circle().strokeBorder(color == option ? Color.acPink : .clear,lineWidth:2)).onTapGesture { color = option }
                    } }
                }
            }
            .navigationTitle(module == nil ? model.localized("新建模块") : model.localized("编辑模块")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button(model.localized("取消")) { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button(module == nil ? model.localized("创建") : model.localized("保存")) {
                        if let module { model.updateModule(module.id,name:name,icon:icon,color:color); dismiss() }
                        else if model.createModule(name:name,icon:icon,color:color) { dismiss() }
                    }.disabled(name.trimmingCharacters(in:.whitespaces).isEmpty).accessibilityIdentifier("moduleDone")
                }
            }
        }.onAppear { if let module { name = module.name; icon = module.icon; color = module.color } }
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
        if let instance {
            let prefix = instance.source + "/"
            let current = group.flatMap { cardGroups.contains($0) ? $0 : nil } ?? Self.starred
            let needle = debouncedNeedle
            let shown: [Card] = !needle.isEmpty ? cards.filter { $0.foldedName.contains(needle) || (foldedNotes[$0.id] ?? "").contains(needle) }
                : current == Self.all ? cards : current == Self.starred ? instance.saved.compactMap { byKey[$0] } : cards.filter { $0.group == current }
            let perRow = min(max(instance.columns,2),6)
            VStack(spacing:10) {
                HStack {
                    Picker("",selection:Binding(get:{ current },set:{ group = $0 })) {
                        ForEach(cardGroups,id:\.self) { Text($0 == Self.all ? model.localized("全部") : $0 == Self.starred ? "★" : $0).tag($0) }
                    }.pickerStyle(.menu).accessibilityIdentifier("cardGroup")
                    TextField(model.localized("搜索"),text:$query).textFieldStyle(.roundedBorder).frame(maxWidth:260)
                    Spacer()
                    Stepper(model.language.number(perRow),value:Binding(get:{ perRow },set:{ change { $0.columns = $1 }(min(max($0,2),6)) }),in:2...6).fixedSize().accessibilityIdentifier("cardColumns")
                }.padding(.horizontal,16).padding(.top,10)
                ScrollView {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10,alignment:.top),count:perRow),spacing:10) {
                        ForEach(shown) { card in
                            let saved = instance.saved.contains(card.key)
                            ZStack(alignment:.topTrailing) {
                                Button { model.open(card.page) } label: {
                                    VStack(alignment:.leading,spacing:6) {
                                        Text(card.name).font(.system(size:19,weight:.bold)).foregroundStyle(Color.acPink).lineLimit(2).minimumScaleFactor(0.7).padding(.trailing,22)
                                        Text(notes[card.id] ?? "").font(.footnote).foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                                    }.padding(12).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).aspectRatio(1,contentMode:.fit)
                                    .background(Color.wash,in:RoundedRectangle(cornerRadius:12,style:.continuous)).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Button { change { instance,_ in instance.saved = ComponentInstance.toggled(card.key,in:instance.saved) }(0) } label: {
                                    Image(systemName:saved ? "star.fill" : "star").foregroundStyle(saved ? Color.acPink : Color.secondary).frame(width:34,height:34)
                                }.buttonStyle(.plain).accessibilityIdentifier("star-" + card.name)
                            }
                        }
                    }.padding(.horizontal,16).padding(.bottom,24)
                    if shown.isEmpty {
                        Image(systemName:current == Self.starred && needle.isEmpty ? "star" : "magnifyingglass")
                            .font(.system(size:28,weight:.ultraLight))
                            .foregroundStyle(Color.acPink.opacity(0.55))
                            .padding(.top,56)
                    }
                }
            }
            .background(Color.canvas)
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
            ProgressView().task(id:file.id) { instance = try? JSONDecoder().decode(ComponentInstance.self,from:await ReaderFiles.data(file.url)) }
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
                HStack(alignment:.firstTextBaseline,spacing:10) {
                    if sizeClass != .compact {
                        Text(module.name)
                            .font(.editorial(28,weight:.bold))
                            .foregroundStyle(Color.ink)
                    }
                    Text(sizeText)
                        .font(.editorial(13))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !unusedFiles.isEmpty {
                        Button { confirmingClean = true } label: {
                            HStack(spacing:4) {
                                Image(systemName:"trash").font(.caption)
                                Text("\(model.localized("清除未使用")) (\(unusedFiles.count))").font(.caption.weight(.medium))
                            }
                            .foregroundStyle(Color.acPink)
                            .padding(.horizontal,10).padding(.vertical,5)
                            .background(Color.acPink.opacity(0.12),in:Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal,20)
                .padding(.top,sizeClass == .compact ? 12 : 16)

                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:8) {
                        ForEach(filterOptions,id:\.0) { item in
                            let selected = activeFilter == item.0
                            Button {
                                withAnimation(.easeInOut(duration:0.15)) { filter = item.0 }
                            } label: {
                                Text(item.1)
                                    .font(.system(size:13,weight:selected ? .medium : .regular))
                                    .foregroundStyle(selected ? Color.acPink : Color.secondary)
                                    .padding(.horizontal,12)
                                    .padding(.vertical,6)
                                    .background(selected ? Color.acPink.opacity(0.14) : Color.wash,in:Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal,20)
                }

                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:145,maximum:200),spacing:14)],spacing:14) {
                        ForEach(shown) { file in
                            Button { model.open(file) } label: {
                                VStack(alignment:.leading,spacing:6) {
                                    Thumbnail(file:file)
                                        .frame(height:118)
                                        .frame(maxWidth:.infinity)
                                        .clipped()
                                        .background(Color.wash)
                                        .clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
                                    Text(file.name)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .foregroundStyle(Color.ink.opacity(0.86))
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button { renamingEntry = file } label: { Label(model.localized("重命名"),systemImage:"pencil") }
                                Button(role:.destructive) { model.delete(file) } label: { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
                            }
                        }
                    }
                    .padding(.horizontal,20)
                    .padding(.bottom,28)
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
            else { Image(systemName:MediaKinds.videos.contains(file.ext) ? "film" : "photo").font(.title).foregroundStyle(.secondary) }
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
        List {
            ForEach(Array(model.headings.enumerated()),id:\.offset) { index,heading in
                Button { model.anchor = "#heading-index:\(index)"; model.activeHeading = index; done() } label: {
                    Text(heading.title).padding(.leading,CGFloat(max(0,heading.level - 1)) * 14).foregroundStyle(index == chrome.activeHeading ? Color.acPink : Color.ink)
                }
            }
        }.frame(minWidth:280,minHeight:320).overlay {
            if model.headings.isEmpty {
                Image(systemName:"list.bullet.indent")
                    .font(.system(size:30,weight:.ultraLight))
                    .foregroundStyle(.secondary.opacity(0.6))
            }
        }
    }
}

struct SettingsSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var icon = UIApplication.shared.alternateIconName == nil ? AppIconStyle.pink : .black
    @State private var apiKey = ""
    @State private var geminiKey = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        settingsLabel(model.localized("外观"),systemImage:"circle.lefthalf.filled")
                        Spacer()
                        HStack(spacing:2) {
                            ForEach(AppAppearance.allCases) { option in
                                let selected = model.appearance == option
                                Button {
                                    withAnimation(.easeInOut(duration:0.18)) { model.appearance = option }
                                } label: {
                                    Image(systemName:option.icon)
                                        .font(.system(size:13,weight:selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? Color.acPink : .secondary)
                                        .frame(width:34,height:28)
                                        .background(selected ? Color.acPink.opacity(0.14) : .clear,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(model.localized(option.title))
                            }
                        }
                        .padding(2)
                        .background(Color.wash,in:RoundedRectangle(cornerRadius:9,style:.continuous))
                    }

                    Picker(selection:$model.language) {
                        ForEach(AppLanguage.allCases) { Text($0.name).tag($0) }
                    } label: {
                        settingsLabel(model.localized("语言"),systemImage:"globe")
                    }
                    .pickerStyle(.menu)

                    HStack {
                        settingsLabel(model.localized("图标"),systemImage:"app.badge")
                        Spacer()
                        HStack(spacing:8) {
                            ForEach(AppIconStyle.allCases) { style in
                                let selected = icon == style
                                Button {
                                    icon = style
                                    UIApplication.shared.setAlternateIconName(style == .black ? "AppIconBlack" : nil)
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius:5.5,style:.continuous)
                                            .fill(style == .black ? Color(red:0.10,green:0.10,blue:0.12) : Color.acPink)
                                            .frame(width:22,height:22)
                                        Text("A")
                                            .font(.system(size:12,weight:.semibold,design:.serif))
                                            .foregroundStyle(style == .black ? Color.acPink : Color.white)
                                    }
                                    .padding(2)
                                    .overlay(RoundedRectangle(cornerRadius:7,style:.continuous).strokeBorder(selected ? Color.acPink : .clear,lineWidth:1.5))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(model.localized(style.title))
                            }
                        }
                    }
                }

                Section("AI") {
                    providerLink(.deepseek,key:$apiKey)
                    providerLink(.gemini,key:$geminiKey)
                }

                Section(model.localized("提示词")) {
                    ForEach(AIScenario.allCases) { scenario in
                        NavigationLink(model.localized(scenario.title)) {
                            IOSScenarioPromptEditorView(model:model,scenario:scenario)
                        }
                    }
                }

                Section {
                    let isCloud = (model.index?.root.path ?? "").contains("/Mobile Documents/")
                    LabeledContent {
                        Text(isCloud ? model.localized("iCloud 云盘") : model.localized("本机"))
                    } label: {
                        settingsLabel("iCloud",systemImage:isCloud ? "icloud" : "icloud.slash")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(model.localized("设置"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                apiKey = AIKeychain.load(vaultRoot:model.index?.root)
                geminiKey = AIKeychain.load(named:"gemini-key",vaultRoot:model.index?.root)
            }
            .toolbar {
                ToolbarItem(placement:.confirmationAction) {
                    Button(model.localized("好")) { dismiss() }
                }
            }
        }
    }

    private func settingsLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing:10) {
            Image(systemName:systemImage)
                .font(.system(size:15,weight:.medium))
                .foregroundStyle(Color.acPink)
                .frame(width:22,alignment:.center)
            Text(title)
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
                    .foregroundStyle(Color.ink)
            }
        }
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

        Form {
            Section {
                HStack(spacing:8) {
                    SecureField(keyPlaceholder,text:$apiKey)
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
                                    ProgressView().controlSize(.small)
                                } else if testResult != nil {
                                    Image(systemName:testOK ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                        .foregroundStyle(testOK ? Color.green : Color.acPink)
                                } else {
                                    Image(systemName:"bolt.fill")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width:28,height:28)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(testing)
                    }
                }
            } header: {
                Text("API Key")
            } footer: {
                if let result = testResult, !testOK {
                    Text(result)
                        .foregroundStyle(Color.acPink)
                }
            }

            Section {
                Picker(model.localized("模型"),selection:Binding(
                    get:{ current.isEmpty ? (provider.presets.first ?? "") : current },
                    set:{ modelBinding.wrappedValue = $0 }
                )) {
                    ForEach(options,id:\.self) { item in
                        Text(item).tag(item)
                    }
                }
                .pickerStyle(.menu)
            }

            Section {
                NavigationLink(model.localized("高级")) {
                    Form {
                        Section(model.localized("接口地址")) {
                            TextField(defaultBaseURL,text:baseURLBinding)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                        Section("Model ID") {
                            TextField(defaultModel,text:modelBinding)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .navigationTitle(model.localized("高级"))
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(provider.name)
        .navigationBarTitleDisplayMode(.inline)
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
        TextEditor(text:model.promptBinding(for:scenario))
            .font(.system(.body,design:.monospaced))
            .padding(.horizontal,12)
            .padding(.vertical,8)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(Color.canvas)
            .navigationTitle(model.localized(scenario.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.isCustomPrompt(for:scenario) {
                    ToolbarItem(placement:.topBarTrailing) {
                        Button(model.localized("恢复默认")) {
                            model.resetPrompt(for:scenario)
                        }
                        .foregroundStyle(Color.acPink)
                    }
                }
            }
    }
}
