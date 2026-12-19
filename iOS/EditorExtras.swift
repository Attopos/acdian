import SwiftUI
import QuickLookThumbnailing

struct ModuleSheet: View {
    @ObservedObject var model: AppModel
    let module: PageModule?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "sparkles"
    @State private var color = "pink"
    var body: some View {
        NavigationStack {
            Form {
                Section { HStack { Spacer(); ModuleTileIcon(icon:icon,color:color,size:56); Spacer() } }.listRowBackground(Color.clear)
                Section { TextField(model.localized("模块名称"),text:$name).accessibilityIdentifier("moduleName") }
                Section(model.localized("图标")) {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:6),spacing:10) {
                        ForEach(ModuleStore.icons.filter { UIImage(systemName:$0) != nil },id:\.self) { symbol in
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
    @State private var notes: [String:String] = [:]
    private static let all = "\u{2217}all", starred = "\u{2217}saved"
    private struct Card: Identifiable { let page: VaultEntry; let name: String; let key: String; let group: String; var id: String { page.relativePath } }
    var body: some View {
        if let instance {
            let prefix = instance.source + "/"
            let cards = (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" }.map { page in
                let name = String(page.name.dropLast(3)), first = name.prefix(1).uppercased()
                return Card(page:page,name:name,key:String(page.relativePath.dropFirst(prefix.count).dropLast(3)),group:first.range(of:"^[A-Z]$",options:.regularExpression) != nil ? first : "#")
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            let groups = [Self.all,Self.starred] + Array(Set(cards.map(\.group))).sorted()
            let current = group.flatMap { groups.contains($0) ? $0 : nil } ?? Self.starred
            let byKey = Dictionary(cards.map { ($0.key,$0) },uniquingKeysWith: { first,_ in first })
            let needle = AppModel.searchFold(query.trimmingCharacters(in:.whitespaces))
            let shown: [Card] = !needle.isEmpty ? cards.filter { AppModel.searchFold($0.name).contains(needle) || AppModel.searchFold(notes[$0.id] ?? "").contains(needle) }
                : current == Self.all ? cards : current == Self.starred ? instance.saved.compactMap { byKey[$0] } : cards.filter { $0.group == current }
            let perRow = min(max(instance.columns,2),6)
            VStack(spacing:10) {
                HStack {
                    Picker("",selection:Binding(get:{ current },set:{ group = $0 })) {
                        ForEach(groups,id:\.self) { Text($0 == Self.all ? model.localized("全部") : $0 == Self.starred ? "★" : $0).tag($0) }
                    }.pickerStyle(.menu).accessibilityIdentifier("cardGroup")
                    TextField(model.localized("搜索"),text:$query).textFieldStyle(.roundedBorder).frame(maxWidth:260)
                    Spacer()
                    Stepper(model.localized("每行卡片数") + " " + model.language.number(perRow),value:Binding(get:{ perRow },set:{ change { $0.columns = $1 }(min(max($0,2),6)) }),in:2...6).fixedSize().accessibilityIdentifier("cardColumns")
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
            .task(id:"\(instance.source)-\(model.searchedPageCount)") {
                let pages = model.searchedPages.filter { $0.path.hasPrefix(prefix) }
                notes = await Task.detached { Dictionary(pages.map { ($0.path,ComponentStore.cardNote($0.text)) },uniquingKeysWith: { first,_ in first }) }.value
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
    @State private var usage: [String:[String]] = [:]
    @State private var counted = false
    @State private var filter: Filter = .all
    @State private var confirmingClean = false
    @State private var renamingEntry: VaultEntry?
    private static func addedDate(of file: VaultEntry) -> Date {
        let vals = try? file.url.resourceValues(forKeys:[.addedToDirectoryDateKey,.creationDateKey,.contentModificationDateKey])
        return vals?.addedToDirectoryDate ?? vals?.creationDate ?? vals?.contentModificationDate ?? file.modified ?? .distantPast
    }
    private static func isProtectedSubfolder(_ relativePath: String) -> Bool {
        relativePath.hasPrefix(StickerStore.folderPath + "/") || relativePath.hasPrefix(BookStore.folderPath + "/")
    }
    var body: some View {
        let media: [VaultEntry] = model.memo("ios.media:" + module.folder) {
            let items = (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(module.folder + "/") && MediaKinds.isMedia($0.ext) }
            let dated = items.map { ($0, Self.addedDate(of:$0)) }
            return dated.sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                return a.0.name.localizedStandardCompare(b.0.name) == .orderedAscending
            }.map(\.0)
        }
        let totalBytes = media.reduce(0) { $0 + $1.size }
        let sizeText = ByteCountFormatter.string(fromByteCount:Int64(totalBytes),countStyle:.file)
        let unusedFiles: [VaultEntry] = (counted && model.allPagesSearched)
            ? media.filter { usage[$0.relativePath] == nil && !Self.isProtectedSubfolder($0.relativePath) }
            : []
        let shown: [VaultEntry] = {
            switch filter {
            case .all: return media
            case .images: return media.filter { MediaKinds.images.contains($0.ext) }
            case .videos: return media.filter { MediaKinds.videos.contains($0.ext) }
            case .unused: return unusedFiles
            }
        }()
        return ZStack {
            PaperSurface()
            VStack(alignment:.leading,spacing:14) {
                HStack(alignment:.firstTextBaseline,spacing:10) {
                    Text(module.name)
                        .font(.editorial(28,weight:.bold))
                        .foregroundStyle(Color.ink)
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
                .padding(.top,16)

                Picker("",selection:$filter) {
                    Text(model.localized("全部")).tag(Filter.all)
                    Text(model.localized("图片")).tag(Filter.images)
                    Text(model.localized("视频")).tag(Filter.videos)
                    Text(model.localized("未被引用")).tag(Filter.unused)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth:360)
                .padding(.horizontal,20)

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
                for file in unusedFiles { model.delete(file) }
            } label: {
                let bytes = Int64(unusedFiles.reduce(0) { $0 + $1.size })
                let sizeStr = ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
                Text("\(model.localized("移到垃圾桶")) (\(unusedFiles.count) · \(sizeStr))")
            }
            Button(model.localized("取消"),role:.cancel) {}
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
    let file: VaultEntry
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage:image).resizable().scaledToFill() }
            else { Image(systemName:MediaKinds.videos.contains(file.ext) ? "film" : "photo").font(.title).foregroundStyle(.secondary) }
        }.task(id:file.id) {
            try? await ReaderFiles.materialize(file.url)
            let req = QLThumbnailGenerator.Request(fileAt:file.url,size:CGSize(width:320,height:320),scale:UIScreen.main.scale,representationTypes:.thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:req) {
                if !Task.isCancelled { image = rep.uiImage }
                return
            }
            guard MediaKinds.images.contains(file.ext), let data = try? await ReaderFiles.data(file.url) else { return }
            let fallback = await Task.detached { UIImage(data:data)?.preparingThumbnail(of:CGSize(width:320,height:320)) }.value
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
                Button { model.anchor = heading.title; model.activeHeading = index; done() } label: {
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
    @State private var apiKey = AIKeychain.load()
    @State private var geminiKey = AIKeychain.load(named:"gemini-key")
    @State private var expandedProvider: AIProviderKind? = nil
    @State private var expandedPrompts: AIProviderKind? = nil
    @State private var expandedAdvanced: AIProviderKind? = nil
    @State private var selectedScenario: AIScenario = .comment
    @State private var aiTesting = false
    @State private var aiTestOK = false
    @State private var aiTestResult: String?
    @State private var geminiTesting = false
    @State private var geminiTestOK = false
    @State private var geminiTestResult: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(model.localized("语言")) {
                    Picker(model.localized("语言"),selection:$model.language) { ForEach(AppLanguage.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
                }
                Section(model.localized("外观")) {
                    Picker(model.localized("外观"),selection:$model.appearance) { ForEach(AppAppearance.allCases) { Text(model.localized($0.title)).tag($0) } }.pickerStyle(.segmented)
                }
                Section(model.localized("图标")) {
                    Picker(model.localized("图标"),selection:$icon) { ForEach(AppIconStyle.allCases) { Text(model.localized($0.title)).tag($0) } }.pickerStyle(.segmented)
                        .onChange(of:icon) { _,style in UIApplication.shared.setAlternateIconName(style == .black ? "AppIconBlack" : nil) }
                }
                Section("AI") {
                    providerRow(
                        .deepseek,
                        activeModel:model.aiModel.isEmpty ? AIConfig.defaultModel : model.aiModel,
                        configured:!apiKey.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
                    ) {
                        iosKeyRow(
                            placeholder:"API Key (sk-...)",
                            key:$apiKey,
                            testing:aiTesting,
                            testOK:aiTestOK,
                            result:aiTestResult,
                            onChange:{ value in aiTestResult = nil; aiTestOK = false; model.saveAIKey(value) },
                            onTest:{
                                aiTesting = true; aiTestResult = nil; aiTestOK = false
                                let config = model.aiConfig
                                Task {
                                    do {
                                        _ = try await AIService.complete(config:config,system:"Reply with OK.",user:"Ping")
                                        aiTestOK = true; aiTestResult = "OK"
                                    } catch { aiTestOK = false; aiTestResult = error.localizedDescription }
                                    aiTesting = false
                                }
                            }
                        )
                        iosModelRow(provider:.deepseek,selection:$model.aiModel)
                        iosPromptsRow(provider:.deepseek)
                        iosAdvancedRow(
                            provider:.deepseek,
                            modelID:$model.aiModel,
                            modelPlaceholder:AIConfig.defaultModel,
                            baseURL:$model.aiBaseURL,
                            urlPlaceholder:AIConfig.defaultBaseURL
                        )
                    }

                    providerRow(
                        .gemini,
                        activeModel:model.geminiModel.isEmpty ? AIService.defaultGeminiModel : model.geminiModel,
                        configured:!geminiKey.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
                    ) {
                        iosKeyRow(
                            placeholder:"API Key (AIza...)",
                            key:$geminiKey,
                            testing:geminiTesting,
                            testOK:geminiTestOK,
                            result:geminiTestResult,
                            onChange:{ value in geminiTestResult = nil; geminiTestOK = false; model.saveGeminiKey(value) },
                            onTest:{
                                geminiTesting = true; geminiTestResult = nil; geminiTestOK = false
                                let key = model.geminiAPIKey, gm = model.geminiModel, base = model.geminiBaseURL
                                Task {
                                    do {
                                        _ = try await AIService.pingGemini(apiKey:key,model:gm,baseURL:base)
                                        geminiTestOK = true; geminiTestResult = "OK"
                                    } catch { geminiTestOK = false; geminiTestResult = error.localizedDescription }
                                    geminiTesting = false
                                }
                            }
                        )
                        iosModelRow(provider:.gemini,selection:$model.geminiModel)
                        iosPromptsRow(provider:.gemini)
                        iosAdvancedRow(
                            provider:.gemini,
                            modelID:$model.geminiModel,
                            modelPlaceholder:AIService.defaultGeminiModel,
                            baseURL:$model.geminiBaseURL,
                            urlPlaceholder:AIService.defaultGeminiBaseURL
                        )
                    }
                }
                Section("iCloud") {
                    let path = model.index?.root.path ?? ""
                    Label(path.contains("/Mobile Documents/") ? "iCloud Drive › ACdian" : model.localized("iCloud 不可用，正在显示本机文件夹。"),systemImage:path.contains("/Mobile Documents/") ? "icloud" : "icloud.slash")
                }
            }
            .navigationTitle(model.localized("设置")).navigationBarTitleDisplayMode(.inline)
            .onAppear {
                apiKey = AIKeychain.load(vaultRoot:model.index?.root)
                geminiKey = AIKeychain.load(named:"gemini-key",vaultRoot:model.index?.root)
            }
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button(model.localized("好")) { dismiss() } } }
        }
    }

    @ViewBuilder private func providerRow<Content: View>(
        _ provider: AIProviderKind,
        activeModel: String,
        configured: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isExpanded = expandedProvider == provider
        VStack(alignment:.leading,spacing:10) {
            Button {
                withAnimation(.spring(response:0.24,dampingFraction:0.86)) {
                    expandedProvider = isExpanded ? nil : provider
                }
            } label: {
                HStack(spacing:10) {
                    AIProviderLogo(provider:provider,size:20)
                    Text(provider.name)
                        .font(.system(size:15,weight:.medium))
                        .foregroundStyle(Color.ink)
                    Spacer(minLength:8)
                    Text(activeModel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Circle()
                        .fill(configured ? Color.green : Color.secondary.opacity(0.28))
                        .frame(width:6.5,height:6.5)
                    Image(systemName:"chevron.right")
                        .font(.system(size:11,weight:.semibold))
                        .foregroundStyle(.secondary.opacity(0.8))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                content()
            }
        }
        .padding(.vertical,3)
    }

    @ViewBuilder private func iosKeyRow(
        placeholder: String,
        key: Binding<String>,
        testing: Bool,
        testOK: Bool,
        result: String?,
        onChange: @escaping (String) -> Void,
        onTest: @escaping () -> Void
    ) -> some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:8) {
                SecureField(placeholder,text:key)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of:key.wrappedValue) { _, value in onChange(value) }
                if !key.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    Button(action:onTest) {
                        Group {
                            if testing {
                                ProgressView().controlSize(.small)
                            } else if result != nil {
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
            if let result, !testOK {
                Text(result)
                    .font(.caption2)
                    .foregroundStyle(Color.acPink)
                    .lineLimit(2)
            }
        }
    }

    @ViewBuilder private func iosModelRow(provider: AIProviderKind, selection: Binding<String>) -> some View {
        let current = selection.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let options = provider.presets.contains(current) || current.isEmpty ? provider.presets : [current] + provider.presets
        Picker(model.localized("模型"),selection:Binding(
            get:{ current.isEmpty ? (provider.presets.first ?? "") : current },
            set:{ selection.wrappedValue = $0 }
        )) {
            ForEach(options,id:\.self) { item in
                Text(item).tag(item)
            }
        }
        .font(.subheadline)
    }

    @ViewBuilder private func iosPromptsRow(provider: AIProviderKind) -> some View {
        let open = expandedPrompts == provider
        let customized = provider.scenarios.contains { model.isCustomPrompt(for:$0) }
        let activeScenario: AIScenario = provider.scenarios.count == 1 ? provider.scenarios[0] : (provider.scenarios.contains(selectedScenario) ? selectedScenario : provider.scenarios[0])
        VStack(alignment:.leading,spacing:8) {
            Button {
                withAnimation(.easeInOut(duration:0.18)) {
                    expandedPrompts = open ? nil : provider
                }
            } label: {
                HStack(spacing:6) {
                    Text("Prompts")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if customized {
                        Circle().fill(Color.acPink).frame(width:5,height:5)
                    }
                    Spacer()
                    Image(systemName:"chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary.opacity(0.65))
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                if provider.scenarios.count > 1 {
                    Picker("",selection:$selectedScenario) {
                        ForEach(provider.scenarios) { item in
                            Text(model.localized(item.title)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                TextField("Prompt",text:model.promptBinding(for:activeScenario),axis:.vertical)
                    .font(.footnote)
                    .lineLimit(3...8)
                if model.isCustomPrompt(for:activeScenario) {
                    Button(model.localized("恢复默认")) { model.resetPrompt(for:activeScenario) }
                        .font(.caption)
                        .foregroundStyle(Color.acPink)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private func iosAdvancedRow(
        provider: AIProviderKind,
        modelID: Binding<String>,
        modelPlaceholder: String,
        baseURL: Binding<String>,
        urlPlaceholder: String
    ) -> some View {
        let open = expandedAdvanced == provider
        VStack(alignment:.leading,spacing:8) {
            Button {
                withAnimation(.easeInOut(duration:0.18)) {
                    expandedAdvanced = open ? nil : provider
                }
            } label: {
                HStack {
                    Text(model.localized("高级"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName:"chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary.opacity(0.65))
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                TextField(urlPlaceholder,text:baseURL)
                    .font(.footnote)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                TextField(modelPlaceholder,text:modelID)
                    .font(.footnote)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
        }
    }
}
