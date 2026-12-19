import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import QuickLook

struct EditorRoot: View {
    @StateObject private var holder = ModelHolder()
    init() {
        DocumentKernel.registerPlatformDefaults()
    }
    var body: some View {
        Group {
            if let model = holder.model { EditorWorkspace(model:model,services:model.services as! IOSPlatformServices) }
            else { ZStack { PaperSurface(); BookOpeningShimmer() } }
        }.tint(.acPink).task { holder.start() }
    }
}

@MainActor final class ModelHolder: ObservableObject {
    @Published var model: AppModel?
    static func refreshWhenLoaded(_ model: AppModel) {
        guard !model.loading, model.index != nil else {
            DispatchQueue.main.asyncAfter(deadline:.now() + 1) { refreshWhenLoaded(model) }
            return
        }
        model.refresh()
        DispatchQueue.main.asyncAfter(deadline:.now() + 20) { PerfLog.mark("iPad shows \(model.index?.files.count ?? 0) files, page open: \(model.selected?.relativePath ?? "none")") }
    }
    func start() {
        DocumentKernel.registerPlatformDefaults()
        guard model == nil else { return }
        if UserDefaults.standard.string(forKey:"appLanguage") == nil { UserDefaults.standard.set(AppLanguage.forDevice.rawValue,forKey:"appLanguage") }
        DispatchQueue.global(qos:.userInitiated).async {
            let found = ReaderFiles.pagesRoot()
            DispatchQueue.main.async {
                DocumentKernel.registerPlatformDefaults()
                PagesStorage.adopt(found.root)
                let model = AppModel()
                model.services.applyAppearance(model.appearance)
                self.model = model
                PerfLog.mark("iPad pages root \(found.root.path) (iCloud \(found.iCloud))")
                if PerfLog.enabled { DispatchQueue.main.asyncAfter(deadline:.now() + 30) { PerfLog.mark("after launch: \(model.index?.files.count ?? 0) files, page open: \(model.selected?.relativePath ?? "none"), tabs: \(model.tabs.count)")
                    let list = (model.index?.files ?? []).map(\.relativePath).sorted().joined(separator:"\n")
                    try? list.write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("perf-files.txt").deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tmp/perf-files.txt"),atomically:true,encoding:.utf8)
                } }
                if found.iCloud { ICloudDownloader.start(root:found.root) { Self.refreshWhenLoaded(model) } }
            }
        }
    }
}

enum EditorSheet: Identifiable {
    case rename(VaultEntry), move(VaultEntry), module(PageModule?), settings, blindBox
    var id: String {
        switch self {
        case .rename(let entry): return "rename:" + entry.id
        case .move(let entry): return "move:" + entry.id
        case .module(let module): return "module:" + (module?.id ?? "+")
        case .settings: return "settings"
        case .blindBox: return "blindBox"
        }
    }
}

struct EditorWorkspace: View {
    @ObservedObject var model: AppModel
    @ObservedObject var services: IOSPlatformServices
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var photos: [PhotosPickerItem] = []
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var sheet: EditorSheet?
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var compactColumn: NavigationSplitViewColumn
    @State private var searching = false
    @State private var showingOutline = false

    init(model: AppModel, services: IOSPlatformServices) {
        self.model = model
        self.services = services
        let openDetail = model.showingTrash || model.selected != nil || model.activeModule != nil
        _compactColumn = State(initialValue:openDetail ? .detail : .sidebar)
    }
    var body: some View {
        Group {
            if sizeClass == .compact {
                IOSCompactWorkspace(
                    model:model,
                    services:services,
                    sheet:$sheet,
                    searching:$searching,
                    showingPhotos:$showingPhotos,
                    showingFiles:$showingFiles,
                    showingOutline:$showingOutline
                )
            } else {
                NavigationSplitView(columnVisibility:$columns,preferredCompactColumn:$compactColumn) {
                    SidebarList(model:model,sheet:$sheet,searching:$searching,compactColumn:$compactColumn)
                        .navigationSplitViewColumnWidth(min:210,ideal:236,max:268)
                } detail: { DetailPane(model:model,sheet:$sheet,showingPhotos:$showingPhotos,showingFiles:$showingFiles,showingOutline:$showingOutline) }
                .onChange(of:model.selected?.id) { _,id in
                    if id != nil { compactColumn = .detail }
                }
                .onChange(of:model.showingTrash) { _,showing in
                    if showing { compactColumn = .detail }
                }
                .onAppear {
                    if model.showingTrash || model.selected != nil || model.activeModule != nil {
                        compactColumn = .detail
                    }
                }
                .onChange(of:model.activeModuleID) { _,id in
                    if id != nil { compactColumn = .detail }
                }
            }
        }
        .onChange(of:model.selected?.id) { _,_ in
            if !DocumentKernel.shared.capabilities(for: model.selected).contains(.hidesTabStrip) { services.readerStatusBarHidden = false }
        }
        .statusBarHidden(services.readerStatusBarHidden)
        .persistentSystemOverlays(services.readerStatusBarHidden ? .hidden : .automatic)
        .background { shortcuts }
        .sheet(item:$sheet) { item in
            switch item {
            case .rename(let entry): RenameSheet(model:model,entry:entry)
            case .move(let entry): MoveSheet(model:model,entry:entry)
            case .module(let module): ModuleSheet(model:model,module:module)
            case .settings: SettingsSheet(model:model)
            case .blindBox:
                BlindBoxCardView(model:model,onOpen:{ entry in model.open(entry); compactColumn = .detail },onClose:{ sheet = nil })
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
        }
        .photosPicker(isPresented:$showingPhotos,selection:$photos,matching:.images)
        .onChange(of:photos) { _,items in Task { await importPhotos(items) } }
        .fileImporter(isPresented:$showingFiles,allowedContentTypes:[.item],allowsMultipleSelection:true) { result in
            if case .success(let urls) = result { importFiles(urls) }
        }
        .onChange(of:services.pickRequest != nil) { _,asked in
            guard asked, let request = services.pickRequest else { return }
            services.pickRequest = nil
            if request.imagesOnly { showingPhotos = true } else { showingFiles = true }
        }
        .alert(services.confirmation?.title ?? "",isPresented:Binding(get:{ services.confirmation != nil },set:{ if !$0 { services.confirmation = nil } })) {
            if let ask = services.confirmation {
                Button(ask.action) { ask.answer(true); services.confirmation = nil }
                Button(ask.cancel,role:.cancel) { ask.answer(false); services.confirmation = nil }
            }
        } message: { Text(services.confirmation?.detail ?? "") }
        .alert(model.localized("好"),isPresented:Binding(get:{ model.error != nil },set:{ if !$0 { model.error = nil } })) { Button(model.localized("好"),role:.cancel) {} } message: { Text(model.error ?? "") }
        .onChange(of:scenePhase) { _,phase in
            if phase == .inactive {
                DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model.index?.root)
            }
            if phase == .background {
                DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model.index?.root)
                saveInBackground()
            }
            if phase == .active { ModelHolder.refreshWhenLoaded(model) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
            DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model.index?.root)
        }
        .overlay {
            VoiceCaptureOverlay(model:model,services:services,compactColumn:$compactColumn)
                .ignoresSafeArea(.keyboard,edges:.bottom)
        }
    }
    private var shortcuts: some View {
        Group {
            Button(model.localized("新建页面")) { model.newPageFromEditor() }.keyboardShortcut("n")
            Button(model.localized("保存页面")) { model.save() }.keyboardShortcut("s")
            Button(model.localized("关闭标签页")) { model.closeCurrentTab() }.keyboardShortcut("w")
            Button(model.localized("在页面中查找")) {
                if activeWorkspaceFile != nil { model.findInPage(replace:false) }
                else { columns = .all; searching = true }
            }.keyboardShortcut("f")
            Button(model.localized("搜索全部页面")) { columns = .all; searching = true }.keyboardShortcut("f",modifiers:[.command,.shift])
            Button(model.localized("插入附件…")) { model.importAttachment() }.keyboardShortcut("i",modifiers:[.command,.shift])
            Button(model.localized("显示或隐藏目录")) { showingOutline.toggle() }.keyboardShortcut("l",modifiers:[.command,.shift])
            Button(model.localized("刷新页面")) { model.refresh() }.keyboardShortcut("r")
            Button(model.localized("所有页面")) { model.goHome() }.keyboardShortcut("a",modifiers:[.command,.shift])
            Button(model.localized("显示或隐藏侧栏")) { withAnimation { columns = columns == .detailOnly ? .all : .detailOnly } }.keyboardShortcut("s",modifiers:[.control,.command])
            Button(model.localized("评论")) { EditorHost.shared.format("comment") }.keyboardShortcut("m",modifiers:[.command,.shift])
            Button(model.localized("显示或隐藏评论")) { EditorHost.shared.toggleComments() }.keyboardShortcut("c",modifiers:[.command,.option])
        }.opacity(0).frame(width:0,height:0).accessibilityHidden(true)
    }
    private var activeWorkspaceFile: VaultEntry? {
        if let file = model.selected, file.ext == ComponentStore.fileExtension, ComponentStore.read(file.url)?.component == .workspace { return file }
        if model.selected == nil, let module = model.activeModule, let home = module.home, let file = model.index?.files.first(where: { $0.relativePath == home }), ComponentStore.read(file.url)?.component == .workspace { return file }
        return nil
    }
    private func saveInBackground() {
        var task = UIBackgroundTaskIdentifier.invalid
        func finish() { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
        task = UIApplication.shared.beginBackgroundTask(withName:"Save page") { finish() }
        model.withEditorSnapshot({ model.save(); model.saveSplit(); finish() },onFailure:{ model.save(); finish() })
    }
    private func importFiles(_ urls: [URL]) {
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        model.insertAttachments(urls)
        scoped.forEach { $0.stopAccessingSecurityScopedResource() }
    }
    private func importPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        for item in items {
            guard let data = try? await item.loadTransferable(type:Data.self) else { continue }
            model.insertImage(data,ext:item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg")
        }
        photos = []
    }
}

struct SidebarList: View {
    private enum SearchScope: String, CaseIterable, Identifiable {
        case all, title, body
        var id: String { rawValue }
    }
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    @Binding var searching: Bool
    @Binding var compactColumn: NavigationSplitViewColumn
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showHidden = false
    @State private var searchScope: SearchScope = .all

    private var canCreatePage: Bool {
        if model.showingTrash { return false }
        if let module = model.activeModule {
            return module.kind == .pages && !module.readOnly
        }
        return true
    }

    var body: some View {
        List {
            if !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                let grouped = model.sidebarSearchResults()
                let hasNames = searchScope != .body && !grouped.names.isEmpty
                let hasBody = searchScope != .title && !grouped.content.isEmpty
                if hasNames {
                    Section(model.localized("文件名")) {
                        ForEach(grouped.names) { item in searchTitleRow(item) }
                    }
                }
                if hasBody {
                    Section(model.localized("正文提到")) {
                        ForEach(grouped.content) { hit in searchBodyRow(hit) }
                    }
                }
                if !hasNames && !hasBody {
                    ContentUnavailableView.search(text:model.query)
                        .listRowBackground(Color.clear)
                }
            } else {
                if model.activeModule == nil {
                    Section(model.localized("模块")) {
                        let shown = model.presentModules.filter { !$0.hidden || showHidden }
                        ForEach(shown) { module in
                            Button { model.enterModule(module.id) } label: {
                                Label {
                                    Text(module.name).foregroundStyle(Color.ink)
                                } icon: {
                                    Image(systemName:ModuleStyle.symbol(module.icon))
                                        .foregroundStyle(ModuleStyle.glyph(module.color))
                                }
                            }
                            .opacity(module.hidden ? 0.45 : 1)
                            .contextMenu {
                                Button { sheet = .module(module) } label: { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
                                Button { model.setModuleHidden(module.id,!module.hidden) } label: { Label(module.hidden ? model.localized("取消隐藏") : model.localized("隐藏"),systemImage:module.hidden ? "eye" : "eye.slash") }
                                Button(role:.destructive) { model.removeModule(module.id) } label: { Label(model.localized("从模块中移除（保留文件夹）"),systemImage:"minus.circle") }
                                if module.kind == .pages && !module.readOnly {
                                    Button(role:.destructive) { model.confirmDeleteModule(module.id) } label: { Label(model.localized("删除模块…"),systemImage:"trash") }
                                }
                            }
                            .accessibilityIdentifier("module-" + module.folder)
                        }
                        .onMove { from,to in
                            guard let index = from.first else { return }
                            model.moveModule(shown[index].id,before:to < shown.count ? shown[to].id : "")
                        }
                        if model.presentModules.contains(where:\.hidden) {
                            Button { showHidden.toggle() } label: {
                                Label(showHidden ? model.localized("收起已隐藏的模块") : model.localized("显示已隐藏的模块 (%@)",model.language.number(model.presentModules.filter(\.hidden).count)),systemImage:showHidden ? "eye.slash" : "eye")
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                } else if let module = model.activeModule,
                          (module.kind == .pages || (module.home != nil && model.index?.files.contains(where: { $0.relativePath == module.home }) == true)) {
                    Section {
                        Button {
                            model.showModuleHome(module.id)
                            compactColumn = .detail
                        } label: {
                            Label {
                                Text(model.localized("主页")).foregroundStyle(Color.ink)
                            } icon: {
                                Image(systemName:"house").foregroundStyle(ModuleStyle.accentColor(module.color))
                            }
                        }
                    }
                }
                Section { OutlineGroup(rows,children:\.children) { entry in row(entry) } }
                if sizeClass == .compact {
                    Section {
                        Button { model.showTrash(); compactColumn = .detail } label: { Label(model.localized("垃圾桶"),systemImage:"trash").foregroundStyle(Color.ink) }
                            .accessibilityIdentifier("Trash")
                        Button { sheet = .settings } label: { Label(model.localized("设置"),systemImage:"gearshape").foregroundStyle(Color.ink) }
                            .accessibilityIdentifier("Settings")
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Color.rail)
        .refreshable { model.refresh() }
        .modifier(SidebarFooterModifier(enabled:sizeClass != .compact,model:model,sheet:$sheet,compactColumn:$compactColumn))
        .searchable(text:$model.query,isPresented:$searching,prompt:model.localized("搜索"))
        .searchScopes($searchScope) {
            Text(model.localized("全部")).tag(SearchScope.all)
            Text(model.localized("文件名")).tag(SearchScope.title)
            Text(model.localized("正文提到")).tag(SearchScope.body)
        }
        .navigationTitle(model.activeModule?.name ?? model.localized("模块"))
        .toolbar {
            ToolbarItem(placement:.topBarLeading) {
                if model.activeModule != nil {
                    Button { model.enterModule(nil) } label: { Image(systemName:"square.grid.2x2") }.accessibilityIdentifier("modules")
                } else {
                    Button { sheet = .module(nil) } label: { Image(systemName:"plus") }.accessibilityIdentifier("newModule")
                }
            }
            if canCreatePage {
                ToolbarItem(placement:.topBarTrailing) {
                    Button { model.newPageFromEditor() } label: { Image(systemName:"square.and.pencil") }.accessibilityIdentifier("newPage")
                }
            }
        }
    }

    private var rows: [VaultEntry] {
        let hidden = model.componentHiddenFolders.union(model.moduleHomes)
        func visible(_ list: [VaultEntry]) -> [VaultEntry] { list.filter { !hidden.contains($0.relativePath) } }
        return visible(model.activeModule == nil ? model.sidebarEntries.filter { !$0.isDirectory } : model.sidebarEntries)
    }

    private func searchTitleRow(_ entry: VaultEntry) -> some View {
        let name = AppModel.editableName(entry)
        let parent = (entry.relativePath as NSString).deletingLastPathComponent
        let author: String? = model.memo("author:" + entry.relativePath) {
            entry.ext == "md" ? MarkdownKnowledge.frontmatterAuthor(at:entry.url) : nil
        }
        return Button {
            model.open(entry)
            compactColumn = .detail
        } label: {
            VStack(alignment:.leading,spacing:2) {
                HStack(spacing:6) {
                    Image(systemName:"doc.text")
                        .font(.system(size:11.5))
                        .foregroundStyle(Color.acPink)
                    Text(name)
                        .font(.system(size:14,weight:.medium))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                    if let author, !author.isEmpty {
                        Text("· \(author)")
                            .font(.editorial(11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength:0)
                }
                if !parent.isEmpty {
                    Text(parent)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.leading,18)
                }
            }
            .padding(.vertical,2)
        }
        .buttonStyle(.plain)
    }

    private func searchBodyRow(_ hit: AppModel.SearchHit) -> some View {
        let name = AppModel.editableName(hit.entry)
        let topModule = hit.entry.relativePath.split(separator:"/").first.map(String.init) ?? ""
        let cleanSnippet = hit.snippet
            .replacingOccurrences(of:"`",with:"")
            .replacingOccurrences(of:"**",with:"")
            .replacingOccurrences(of:"|",with:" ")
            .replacingOccurrences(of:"\n",with:" ")
        return Button {
            model.openHit(hit.entry,text:model.query)
            compactColumn = .detail
        } label: {
            VStack(alignment:.leading,spacing:3) {
                HStack(spacing:6) {
                    Text(name)
                        .font(.system(size:13.5,weight:.medium))
                        .foregroundStyle(Color.ink.opacity(0.9))
                        .lineLimit(1)
                    Spacer(minLength:4)
                    if !topModule.isEmpty {
                        Text(topModule)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                if !cleanSnippet.isEmpty {
                    Text(cleanSnippet)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical,2)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func row(_ entry: VaultEntry) -> some View {
        let name = entry.ext == "md" || entry.ext == ComponentStore.fileExtension ? (entry.name as NSString).deletingPathExtension : entry.name
        let isSelected = model.selected?.id == entry.id && !model.showingTrash
        let accent = model.accentColor
        let readOnly = model.isReadOnly(entry.relativePath)
        let author: String? = (!entry.isDirectory && entry.ext == "md") ? model.memo("author:" + entry.relativePath) {
            MarkdownKnowledge.frontmatterAuthor(at:entry.url)
        } : nil

        Button {
            if !entry.isDirectory {
                model.open(entry)
                compactColumn = .detail
            }
        } label: {
            HStack(spacing:8) {
                Image(systemName:entry.isDirectory ? "folder" : entry.ext == "md" ? "doc.text" : entry.ext == ComponentStore.fileExtension ? "rectangle.grid.2x2" : "paperclip")
                    .font(.system(size:entry.isDirectory ? 13 : 12,weight:entry.isDirectory ? .medium : .regular))
                    .foregroundStyle(entry.isDirectory ? Color.secondary.opacity(0.68) : (isSelected ? accent : Color.secondary.opacity(0.46)))
                    .frame(width:16,alignment:.center)
                Text(name)
                    .font(.system(size:14,weight:isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? accent : Color.ink)
                    .lineLimit(1)
                if let author, !author.isEmpty {
                    Text("· \(author)")
                        .font(.editorial(11.5))
                        .foregroundStyle(Color.secondary.opacity(0.62))
                        .lineLimit(1)
                        .fixedSize()
                }
                Spacer(minLength:0)
            }
        }
        .accessibilityIdentifier("row-" + entry.relativePath)
        .swipeActions(edge:.trailing,allowsFullSwipe:false) {
            if !readOnly {
                Button(role:.destructive) { model.delete(entry) } label: {
                    Label(model.localized("移到垃圾桶"),systemImage:"trash")
                }
            }
        }
        .contextMenu {
            if sizeClass != .compact, !entry.isDirectory, entry.ext == "md" {
                Button { model.openInSplit(entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
            }
            if !readOnly {
                Button { sheet = .rename(entry) } label: { Label(model.localized("重命名"),systemImage:"pencil") }
                Button { sheet = .move(entry) } label: { Label(model.localized("移动到"),systemImage:"folder") }
                Divider()
                Button(role:.destructive) { model.delete(entry) } label: { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
            }
        }
    }
}

private struct SidebarFooterModifier: ViewModifier {
    let enabled: Bool
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    @Binding var compactColumn: NavigationSplitViewColumn
    func body(content: Content) -> some View {
        if enabled {
            content.safeAreaInset(edge:.bottom,spacing:0) {
                VStack(alignment:.leading,spacing:0) {
                    Divider()
                    Button { model.showTrash(); compactColumn = .detail } label: { Label(model.localized("垃圾桶"),systemImage:"trash").frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,11).contentShape(Rectangle()) }
                        .accessibilityIdentifier("Trash")
                    Button { sheet = .settings } label: { Label(model.localized("设置"),systemImage:"gearshape").frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,11).contentShape(Rectangle()) }
                        .accessibilityIdentifier("Settings")
                }
                .buttonStyle(.plain).foregroundStyle(Color.ink).padding(.horizontal,20).padding(.bottom,8).background(Color.rail)
            }
        } else {
            content
        }
    }
}

private enum CompactRoute: Hashable {
    case module(String)
    case page(String)
    case trash
}

private struct IOSCompactWorkspace: View {
    private enum SearchScope: String, CaseIterable, Identifiable {
        case all, title, body
        var id: String { rawValue }
    }
    @ObservedObject var model: AppModel
    @ObservedObject var services: IOSPlatformServices
    @Binding var sheet: EditorSheet?
    @Binding var searching: Bool
    @Binding var showingPhotos: Bool
    @Binding var showingFiles: Bool
    @Binding var showingOutline: Bool
    @State private var path: [CompactRoute]
    @State private var syncingFromModel = false
    @State private var searchScope: SearchScope = .all
    @FocusState private var searchFocused: Bool

    init(
        model: AppModel,
        services: IOSPlatformServices,
        sheet: Binding<EditorSheet?>,
        searching: Binding<Bool>,
        showingPhotos: Binding<Bool>,
        showingFiles: Binding<Bool>,
        showingOutline: Binding<Bool>
    ) {
        self.model = model
        self.services = services
        self._sheet = sheet
        self._searching = searching
        self._showingPhotos = showingPhotos
        self._showingFiles = showingFiles
        self._showingOutline = showingOutline
        self._path = State(initialValue:Self.routePath(for:model))
    }

    private static func routePath(for model: AppModel) -> [CompactRoute] {
        if model.showingTrash { return [.trash] }
        if let sel = model.selected {
            if let modID = model.activeModuleID { return [.module(modID),.page(sel.id)] }
            return [.page(sel.id)]
        }
        if let modID = model.activeModuleID { return [.module(modID)] }
        return []
    }

    var body: some View {
        ZStack(alignment:.top) {
            NavigationStack(path:$path) {
                IOSLauncherView(model:model,sheet:$sheet,onPullSearch:{ openGlobalSearch() })
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement:.topBarLeading) {
                            Button { sheet = .blindBox } label: { Image(systemName:"shippingbox") }
                                .accessibilityIdentifier("blindBox")
                        }
                        ToolbarItem(placement:.topBarTrailing) {
                            Menu {
                                Button { openGlobalSearch() } label: { Label(model.localized("搜索"),systemImage:"magnifyingglass") }
                                Button { model.newPageFromEditor() } label: { Label(model.localized("新建页面"),systemImage:"square.and.pencil") }
                                Divider()
                                Button { sheet = .settings } label: { Label(model.localized("设置"),systemImage:"gearshape") }
                                Button { model.showTrash() } label: { Label(model.localized("垃圾桶"),systemImage:"trash") }
                            } label: {
                                Image(systemName:"ellipsis.circle")
                            }
                            .accessibilityIdentifier("homeMenu")
                        }
                    }
                    .navigationDestination(for:CompactRoute.self) { route in
                        switch route {
                        case .module(let moduleID):
                            compactModuleDestination(moduleID)
                        case .page(_):
                            DetailBody(
                                model:model,
                                sheet:$sheet,
                                showingPhotos:$showingPhotos,
                                showingFiles:$showingFiles,
                                showingOutline:$showingOutline
                            )
                        case .trash:
                            TrashList(model:model)
                                .navigationTitle(model.localized("垃圾桶"))
                                .navigationBarTitleDisplayMode(.inline)
                        }
                    }
            }
            .overlay(alignment:.top) {
                if !searching && !services.readerStatusBarHidden {
                    Color.clear
                        .frame(height:44)
                        .contentShape(Rectangle())
                        .simultaneousGesture(
                            DragGesture(minimumDistance:20)
                                .onEnded { value in
                                    if value.translation.height > 44 && abs(value.translation.height) > abs(value.translation.width) * 1.4 {
                                        UIImpactFeedbackGenerator(style:.light).impactOccurred()
                                        openGlobalSearch()
                                    }
                                }
                        )
                }
            }

            if searching {
                globalSearchDropdown
                    .transition(.move(edge:.top).combined(with:.opacity))
                    .zIndex(50)
            }
        }
        .animation(.spring(response:0.28,dampingFraction:0.86),value:searching)
        .onAppear { syncPathFromModel() }
        .onChange(of:model.activeModuleID) { _,_ in syncPathFromModel() }
        .onChange(of:model.selected?.id) { _,_ in syncPathFromModel() }
        .onChange(of:model.showingTrash) { _,_ in syncPathFromModel() }
        .onChange(of:path) { _,next in
            guard !syncingFromModel else { return }
            if next.isEmpty {
                if model.selected != nil || model.showingTrash || model.activeModuleID != nil {
                    model.goHome()
                }
            } else if case .module(let modID) = next.last {
                if model.selected != nil || model.showingTrash {
                    model.showModuleHome(modID)
                } else if model.activeModuleID != modID {
                    model.enterModule(modID)
                }
            }
        }
    }

    private func openGlobalSearch() {
        searching = true
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.06) { searchFocused = true }
    }

    private func closeGlobalSearch() {
        searchFocused = false
        searching = false
        model.query = ""
    }

    private var globalSearchDropdown: some View {
        ZStack(alignment:.top) {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { closeGlobalSearch() }

            VStack(spacing:0) {
                HStack(spacing:10) {
                    HStack(spacing:8) {
                        Image(systemName:"magnifyingglass")
                            .font(.system(size:14,weight:.medium))
                            .foregroundStyle(.secondary)
                        TextField(model.localized("搜索"),text:$model.query)
                            .font(.system(size:15))
                            .foregroundStyle(Color.ink)
                            .focused($searchFocused)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        if !model.query.isEmpty {
                            Button { model.query = "" } label: {
                                Image(systemName:"xmark.circle.fill")
                                    .font(.system(size:14))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal,12)
                    .padding(.vertical,9)
                    .background(Color.wash,in:Capsule())
                    .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))

                    Button(model.localized("取消")) { closeGlobalSearch() }
                        .font(.system(size:15,weight:.medium))
                        .foregroundStyle(Color.acPink)
                }
                .padding(.horizontal,16)
                .padding(.top,12)
                .padding(.bottom,10)

                if !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    Picker("",selection:$searchScope) {
                        Text(model.localized("全部")).tag(SearchScope.all)
                        Text(model.localized("文件名")).tag(SearchScope.title)
                        Text(model.localized("正文提到")).tag(SearchScope.body)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal,16)
                    .padding(.bottom,8)

                    compactSearchResults
                        .frame(maxHeight:420)
                }
            }
            .background(Color.canvas,in:UnevenRoundedRectangle(bottomLeadingRadius:22,bottomTrailingRadius:22,style:.continuous))
            .overlay(
                UnevenRoundedRectangle(bottomLeadingRadius:22,bottomTrailingRadius:22,style:.continuous)
                    .strokeBorder(Color.faint,lineWidth:1)
            )
            .shadow(color:.black.opacity(0.22),radius:22,y:10)
        }
    }

    private func syncPathFromModel() {
        let desired = Self.routePath(for:model)
        guard path != desired else { return }
        syncingFromModel = true
        path = desired
        DispatchQueue.main.async { syncingFromModel = false }
    }

    @ViewBuilder private func compactModuleDestination(_ moduleID: String) -> some View {
        if let module = model.modules.first(where: { $0.id == moduleID }) ?? model.activeModule {
            Group {
                if module.kind == .attachments {
                    AttachmentsGrid(model:model,module:module)
                        .navigationTitle(module.name)
                        .navigationBarTitleDisplayMode(.inline)
                } else if module.kind == .books {
                    IOSBookLibraryScreen(model:model)
                } else if let home = module.home,
                          let file = model.index?.files.first(where: { $0.relativePath == home }),
                          ComponentStore.read(file.url)?.component == .roadmap {
                    EditableRoadmap(model:model,file:file).id(file.id)
                        .navigationBarTitleDisplayMode(.inline)
                } else if let home = module.home,
                          let file = model.index?.files.first(where: { $0.relativePath == home }),
                          ComponentStore.read(file.url)?.component == .workspace {
                    EditableWorkspace(model:model,file:file).id(file.id)
                        .navigationBarTitleDisplayMode(.inline)
                } else {
                    IOSModuleHomeView(model:model,module:module,sheet:$sheet).id(module.id)
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
            .toolbar {
                if module.kind == .pages && !module.readOnly {
                    ToolbarItem(placement:.topBarTrailing) {
                        Button { model.newPageFromEditor() } label: { Image(systemName:"square.and.pencil") }
                            .accessibilityIdentifier("newPage")
                    }
                }
            }
        } else {
            PaperSurface()
        }
    }

    private var compactSearchResults: some View {
        let grouped = model.sidebarSearchResults()
        let hasNames = searchScope != .body && !grouped.names.isEmpty
        let hasBody = searchScope != .title && !grouped.content.isEmpty
        return List {
            if hasNames {
                Section(model.localized("文件名")) {
                    ForEach(grouped.names) { item in
                        let name = AppModel.editableName(item)
                        let parent = (item.relativePath as NSString).deletingLastPathComponent
                        Button {
                            searching = false
                            model.open(item)
                        } label: {
                            VStack(alignment:.leading,spacing:2) {
                                HStack(spacing:6) {
                                    Image(systemName:"doc.text")
                                        .font(.system(size:11.5))
                                        .foregroundStyle(Color.acPink)
                                    Text(name)
                                        .font(.editorial(14.5,weight:.medium))
                                        .foregroundStyle(Color.ink)
                                        .lineLimit(1)
                                    Spacer(minLength:0)
                                }
                                if !parent.isEmpty {
                                    Text(parent)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .padding(.leading,18)
                                }
                            }
                            .padding(.vertical,2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if hasBody {
                Section(model.localized("正文提到")) {
                    ForEach(grouped.content) { hit in
                        let name = AppModel.editableName(hit.entry)
                        let topModule = hit.entry.relativePath.split(separator:"/").first.map(String.init) ?? ""
                        let cleanSnippet = hit.snippet
                            .replacingOccurrences(of:"`",with:"")
                            .replacingOccurrences(of:"**",with:"")
                            .replacingOccurrences(of:"|",with:" ")
                            .replacingOccurrences(of:"\n",with:" ")
                        Button {
                            searching = false
                            model.openHit(hit.entry,text:model.query)
                        } label: {
                            VStack(alignment:.leading,spacing:3) {
                                HStack(spacing:6) {
                                    Text(name)
                                        .font(.editorial(14,weight:.medium))
                                        .foregroundStyle(Color.ink.opacity(0.9))
                                        .lineLimit(1)
                                    Spacer(minLength:4)
                                    if !topModule.isEmpty {
                                        Text(topModule)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                                if !cleanSnippet.isEmpty {
                                    Text(cleanSnippet)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .padding(.vertical,2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !hasNames && !hasBody {
                ContentUnavailableView.search(text:model.query)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.canvas)
    }
}

struct DetailPane: View {
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    @Binding var showingPhotos: Bool
    @Binding var showingFiles: Bool
    @Binding var showingOutline: Bool
    var body: some View {
        NavigationStack {
            DetailBody(
                model:model,
                sheet:$sheet,
                showingPhotos:$showingPhotos,
                showingFiles:$showingFiles,
                showingOutline:$showingOutline
            )
        }
    }
}

struct DetailBody: View {
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    @Binding var showingPhotos: Bool
    @Binding var showingFiles: Bool
    @Binding var showingOutline: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var shareURL: URL?
    @State private var copiedImage = false
    @State private var showRefDrawer = false
    @State private var refDrawerKey = "JD"
    @State private var pencilActive = false
    @State private var pencilClearSignal = 0
    @State private var pdfFindSignal = 0
    @ObservedObject private var host = EditorHost.shared
    private var isTeachingPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
            && model.selected?.ext == "md"
            && !model.showingTrash
            && (model.selected?.relativePath.hasPrefix("Teaching/") == true)
    }
    private var refs: [RefDocItem] {
        guard let page = model.selected, page.ext == "md", !model.showingTrash else { return [] }
        return RefDocItem.discover(for:page,in:model.index?.files ?? [])
    }
    var body: some View {
        VStack(spacing:0) {
            if sizeClass != .compact, model.tabs.count > 1, !model.showingTrash, !DocumentKernel.shared.capabilities(for: model.selected).contains(.hidesTabStrip) {
                TabStrip(model:model)
            }
            content.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .background(Color.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let selected = model.selected, !model.showingTrash {
                let caps = DocumentKernel.shared.capabilities(for: selected)
                if caps.contains(.editableText) {
                    ToolbarItemGroup(placement:.topBarTrailing) {
                        if isTeachingPad {
                            if pencilActive {
                                Button { pencilClearSignal += 1 } label: {
                                    Image(systemName:"trash")
                                        .foregroundStyle(Color.secondary)
                                }
                                .accessibilityLabel(model.localized("清空"))
                            }
                            Button {
                                if !pencilActive { EditorHost.shared.dismissKeyboard() }
                                pencilActive.toggle()
                            } label: {
                                Image(systemName:pencilActive ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                                    .foregroundStyle(pencilActive ? Color.acPink : Color.primary)
                            }
                            .accessibilityIdentifier("teachingPencil")
                        }
                        if !refs.isEmpty {
                            Button {
                                if !refs.contains(where: { $0.key == refDrawerKey }), let first = refs.first { refDrawerKey = first.key }
                                withAnimation(.easeOut(duration:0.18)) { showRefDrawer.toggle() }
                            } label: {
                                Image(systemName:"doc.text.magnifyingglass")
                                    .foregroundStyle(showRefDrawer ? Color.acPink : Color.primary)
                            }
                            .accessibilityIdentifier("refDrawer")
                        }
                        let blCount = model.linkedBacklinkCount(for:selected.relativePath)
                        Button {
                            withAnimation(.easeOut(duration:0.18)) { model.showBacklinks.toggle() }
                        } label: {
                            HStack(spacing:3) {
                                Image(systemName:"arrow.turn.up.left")
                                if blCount > 0 {
                                    Text("\(blCount)").font(.caption2.monospacedDigit())
                                }
                            }
                            .foregroundStyle(model.showBacklinks ? Color.acPink : Color.primary)
                        }
                        .accessibilityIdentifier("backlinks")
                        Button { host.presentFind(replace:false) } label: { Image(systemName:"magnifyingglass") }
                            .accessibilityIdentifier("findInPage")
                        Button { showingOutline.toggle() } label: { Image(systemName:"list.bullet.indent") }.accessibilityIdentifier("outline")
                            .popover(isPresented:$showingOutline) { OutlineList(model:model) { showingOutline = false } }
                        if let index = model.index, RoadmapPayload.place(of:selected,index:index) != nil {
                            Button { model.showInRoadmap(selected) } label: { Image(systemName:"point.3.connected.trianglepath.dotted") }.accessibilityLabel(model.localized("在路线图中的位置"))
                        }
                        if !model.selectedIsReadOnly {
                            Menu {
                                Button { showingPhotos = true } label: { Label(model.localized("图片"),systemImage:"photo") }
                                Button { showingFiles = true } label: { Label(model.localized("文件"),systemImage:"folder") }
                            } label: { Image(systemName:"paperclip") }
                            .accessibilityIdentifier("attach")
                        }
                    }
                    if !model.selectedIsReadOnly {
                        ToolbarItemGroup(placement:.keyboard) {
                            FormatBar()
                        }
                    }
                } else if DocumentKernel.shared.plugin(for: selected)?.role == .media, caps.contains(.findInPage) {
                    ToolbarItem(placement:.topBarTrailing) {
                        Button { pdfFindSignal += 1 } label: { Image(systemName:"magnifyingglass") }
                    }
                }
            }
        }
        .sheet(isPresented:Binding(get:{ sizeClass == .compact && showRefDrawer && !refs.isEmpty },set:{ showRefDrawer = $0 })) {
            JDReferenceDrawer(items:refs,selectedKey:$refDrawerKey,close:{ showRefDrawer = false }) { target in
                showRefDrawer = false
                model.open(target)
            }
            .presentationDetents([.medium,.large])
        }
        .sheet(isPresented:Binding(get:{ sizeClass == .compact && model.showBacklinks && model.selected?.ext == "md" },set:{ model.showBacklinks = $0 })) {
            if let pagePath = model.selected?.relativePath {
                IOSBacklinksDrawer(model:model,path:pagePath,close:{ model.showBacklinks = false })
                    .presentationDetents([.medium,.large])
            }
        }
        .onChange(of:model.selected?.id) { _,_ in
            if !isTeachingPad { pencilActive = false }
            let currentRefs = refs
            if currentRefs.isEmpty { showRefDrawer = false }
            else if !currentRefs.contains(where: { $0.key == refDrawerKey }), let first = currentRefs.first { refDrawerKey = first.key }
        }
        .overlay {
            if let menu = host.imageMenu, let url = model.index?.resolve(menu.target,from:menu.page) {
                ZStack(alignment:.bottom) {
                    Color.black.opacity(0.18)
                        .ignoresSafeArea()
                        .onTapGesture { host.imageMenu = nil; copiedImage = false }
                    HStack(spacing:16) {
                        Button {
                            model.copyImage(menu.target,from:menu.page)
                            UIImpactFeedbackGenerator(style:.light).impactOccurred()
                            copiedImage = true
                            DispatchQueue.main.asyncAfter(deadline:.now() + 0.55) {
                                copiedImage = false
                                host.imageMenu = nil
                            }
                        } label: {
                            Image(systemName:copiedImage ? "checkmark" : "doc.on.doc")
                                .font(.system(size:19,weight:.semibold))
                                .foregroundStyle(copiedImage ? Color.acPink : Color.ink)
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width:46,height:46)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Rectangle().fill(Color.faint).frame(width:1,height:22)

                        Button {
                            host.imageMenu = nil
                            shareURL = url
                        } label: {
                            Image(systemName:"square.and.arrow.up")
                                .font(.system(size:19,weight:.semibold))
                                .foregroundStyle(Color.ink)
                                .frame(width:46,height:46)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Rectangle().fill(Color.faint).frame(width:1,height:22)

                        Button {
                            host.imageMenu = nil
                            if let files = URL(string:"shareddocuments://" + url.path.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed)!) {
                                UIApplication.shared.open(files)
                            }
                        } label: {
                            Image(systemName:"folder")
                                .font(.system(size:19,weight:.semibold))
                                .foregroundStyle(Color.ink)
                                .frame(width:46,height:46)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal,14)
                    .padding(.vertical,6)
                    .background(.ultraThinMaterial,in:Capsule())
                    .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))
                    .shadow(color:.black.opacity(0.2),radius:16,y:6)
                    .padding(.bottom,44)
                }
                .transition(.opacity.combined(with:.scale(scale:0.92)))
            }
        }
        .animation(.spring(response:0.24,dampingFraction:0.82),value:host.imageMenu != nil)
        .sheet(item:Binding(get:{ shareURL.map(SharedFile.init) },set:{ shareURL = $0?.url })) { ShareSheet(url:$0.url) }
    }
    @ViewBuilder private var content: some View {
        if model.showingTrash { TrashList(model:model) }
        else if let file = model.selected {
            let caps = DocumentKernel.shared.capabilities(for: file)
            if caps.contains(.editableText) {
                HStack(spacing:0) {
                    ZStack {
                        PaperSurface()
                        if let split = model.splitEntry {
                            SplitPanes(model:model,split:split).ignoresSafeArea(edges:.bottom)
                        } else {
                            VStack(spacing:0) {
                                if model.isDraft { DraftTitleField(model:model) }
                                ZStack {
                                    DocumentKernel.shared.primaryView(for: file, model: model, pdfFindSignal: pdfFindSignal)
                                    if isTeachingPad {
                                        TeachingPencilOverlayView(
                                            pagePath:file.relativePath,
                                            vaultRoot:model.index?.root,
                                            active:pencilActive,
                                            clearSignal:pencilClearSignal,
                                            scrollTop:host.scrollTop,
                                            scrollHeight:host.scrollHeight,
                                            onCanvasScroll:{ y in host.setScrollTop(y) }
                                        )
                                    }
                                }
                            }.ignoresSafeArea(edges:.bottom)
                        }
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    if sizeClass != .compact, caps.contains(.referenceDrawer), showRefDrawer, !refs.isEmpty {
                        Rectangle().fill(Color.faint).frame(width:1)
                        JDReferenceDrawer(items:refs,selectedKey:$refDrawerKey,close:{ withAnimation(.easeOut(duration:0.18)) { showRefDrawer = false } }) { target in
                            model.open(target)
                        }
                        .frame(width:340)
                    }
                    if sizeClass != .compact, caps.contains(.backlinks), model.showBacklinks {
                        Rectangle().fill(Color.faint).frame(width:1)
                        IOSBacklinksDrawer(model:model,path:file.relativePath,close:{
                            withAnimation(.easeOut(duration:0.18)) { model.showBacklinks = false }
                        })
                        .frame(width:310)
                    }
                }
            } else {
                DocumentKernel.shared.primaryView(for: file, model: model, pdfFindSignal: pdfFindSignal)
            }
        }
        else if let module = model.activeModule, module.kind == .attachments { AttachmentsGrid(model:model,module:module) }
        else if let module = model.activeModule, module.kind == .books { IOSBookLibraryScreen(model:model) }
        else if let module = model.activeModule, let home = module.home, let file = model.index?.files.first(where: { $0.relativePath == home }), ComponentStore.read(file.url)?.component == .roadmap { EditableRoadmap(model:model,file:file).id(file.id) }
        else if let module = model.activeModule, let home = module.home, let file = model.index?.files.first(where: { $0.relativePath == home }), ComponentStore.read(file.url)?.component == .workspace { EditableWorkspace(model:model,file:file).id(file.id) }
        else if let module = model.activeModule { IOSModuleHomeView(model:model,module:module,sheet:$sheet).id(module.id) }
        else { IOSLauncherView(model:model,sheet:$sheet) }
    }
}

struct TabStrip: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:4) {
                ForEach(model.tabs) { tab in
                    let active = tab.id == model.activeTabID
                    HStack(spacing:6) {
                        Text(model.tabTitle(tab)).font(.footnote.weight(active ? .semibold : .regular)).lineLimit(1)
                        Button { model.closeTab(tab.id) } label: { Image(systemName:"xmark").font(.caption2.weight(.semibold)) }.buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal,12).padding(.vertical,7)
                    .background(active ? Color.wash : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                    .foregroundStyle(active ? Color.ink : .secondary)
                    .contentShape(Rectangle()).onTapGesture { model.selectTab(tab.id) }
                    .accessibilityIdentifier("tab-" + model.tabTitle(tab))
                }
            }.padding(.horizontal,10).padding(.vertical,6)
        }.background(Color.canvas)
    }
}

struct FormatBar: View {
    private let actions: [(String,String)] = [("bold","bold"),("italic","italic"),("strike","strikethrough"),("code","chevron.left.forwardslash.chevron.right"),("h1","textformat.size"),("bullet","list.bullet"),("todo","checklist"),("quote","text.quote"),("undo","arrow.uturn.backward"),("redo","arrow.uturn.forward")]
    var body: some View {
        HStack(spacing:4) {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:2) {
                    ForEach(actions,id:\.0) { action,symbol in
                        Button { EditorHost.shared.format(action) } label: {
                            Image(systemName:symbol).font(.system(size:14.5,weight:.medium)).frame(width:36,height:32)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.ink.opacity(0.88))
                        .accessibilityIdentifier("format-\(action)")
                    }
                }
            }
            Button { EditorHost.shared.dismissKeyboard() } label: {
                Image(systemName:"keyboard.chevron.compact.down").font(.system(size:15)).frame(width:34,height:32)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("hideKeyboard")
        }
    }
}

struct AttachmentPreview: View {
    let file: VaultEntry
    @ObservedObject var model: AppModel
    var pdfFindSignal = 0
    @State private var data: Data?
    @State private var materialized = false
    @State private var quickLookURL: URL?
    var body: some View {
        Group {
            if let data, file.ext == "pdf" { PDFScreen(data:data,findSignal:pdfFindSignal).ignoresSafeArea(edges:.bottom) }
            else if let data, file.ext == "svg" { SVGScreen(data:data) }
            else if let data, MediaKinds.images.contains(file.ext) {
                ImageScreen(data:data)
                    .toolbar {
                        ToolbarItem(placement:.topBarTrailing) {
                            Button { quickLookURL = file.url } label: { Image(systemName:"square.and.arrow.up") }
                        }
                    }
            } else if materialized {
                QuickLookFileView(url:file.url).ignoresSafeArea(edges:.bottom)
            } else {
                ProgressView()
            }
        }
        .quickLookPreview($quickLookURL)
        .task(id:file.id) {
            if file.ext == "pdf" || file.ext == "svg" || MediaKinds.images.contains(file.ext) {
                data = try? await ReaderFiles.data(file.url)
            } else {
                try? await ReaderFiles.materialize(file.url)
                materialized = true
            }
        }
    }
}

struct TrashList: View {
    @ObservedObject var model: AppModel
    var body: some View {
        List(model.trashEntries) { entry in
            HStack {
                VStack(alignment:.leading) { Text(entry.name).foregroundStyle(Color.ink); Text(entry.originalRelativePath).font(.caption2).foregroundStyle(.tertiary) }
                Spacer()
                Text(model.language.remainingTrashDays(max(1,Int(ceil(entry.expiresAt.timeIntervalSinceNow / 86400))))).font(.caption).foregroundStyle(.secondary)
                Button(model.localized("恢复")) { model.restoreFromTrash(entry) }.buttonStyle(.bordered).accessibilityIdentifier("restore-" + entry.name)
            }
            .swipeActions(edge:.leading,allowsFullSwipe:true) {
                Button { model.restoreFromTrash(entry) } label: {
                    Label(model.localized("恢复"),systemImage:"arrow.uturn.backward")
                }
                .tint(Color.acPink)
            }
        }.overlay {
            if model.trashEntries.isEmpty {
                ContentUnavailableView(
                    model.localized("垃圾桶是空的"),
                    systemImage:"trash",
                    description:Text(model.localized("删除的文件会保留 15 天，之后自动彻底删除。"))
                )
            }
        }
        .toolbar {
            if !model.trashEntries.isEmpty {
                ToolbarItem(placement:.primaryAction) {
                    Button(role:.destructive) { model.confirmEmptyTrash() } label: { Text(model.localized("清空垃圾桶")) }.accessibilityIdentifier("emptyTrash")
                }
            }
        }
    }
}

struct RenameSheet: View {
    @ObservedObject var model: AppModel
    let entry: VaultEntry
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        NavigationStack {
            Form { TextField(model.localized("名称"),text:$name).autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier("renameField") }
                .navigationTitle(model.localized("重命名")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button(model.localized("取消")) { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) { Button(model.localized("好")) { model.finishRenaming(entry.relativePath,to:name); dismiss() }.disabled(name.isEmpty).accessibilityIdentifier("renameDone") }
                }
        }.onAppear { name = entry.ext == "md" ? String(entry.name.dropLast(3)) : entry.name; model.renamingPath = entry.relativePath }
    }
}

struct MoveSheet: View {
    @ObservedObject var model: AppModel
    let entry: VaultEntry
    @Environment(\.dismiss) private var dismiss
    private var folders: [String] {
        var list = [""]
        func walk(_ entries: [VaultEntry]) { for item in entries where item.isDirectory && item.relativePath != entry.relativePath { list.append(item.relativePath); walk(item.children ?? []) } }
        walk(model.index?.entries ?? [])
        return list
    }
    var body: some View {
        NavigationStack {
            List(folders,id:\.self) { folder in
                Button { model.movePage(entry.relativePath,to:PageDropTarget(folder:folder)); dismiss() } label: { Label(folder.isEmpty ? model.localized("顶层") : folder,systemImage:"folder").foregroundStyle(Color.ink) }
                    .accessibilityIdentifier("moveTo-" + folder)
            }
            .navigationTitle(model.localized("移动到")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(model.localized("取消")) { dismiss() } } }
        }
    }
}

struct DraftTitleField: View {
    @ObservedObject var model: AppModel
    @FocusState private var focused: Bool
    var body: some View {
        TextField("",text:$model.draftTitle,prompt:Text("New Page").foregroundColor(Color.primary.opacity(0.25)))
            .font(.system(size:model.fontSize * 2,weight:.bold)).foregroundStyle(Color.ink)
            .focused($focused).submitLabel(.next)
            .accessibilityIdentifier("draftTitle")
            .onSubmit { focused = false; model.editorFocus?() }
            .onChange(of:focused) { _,isFocused in if !isFocused { model.draftTitleEnded() } }
            .padding(.horizontal,36).padding(.top,24).padding(.bottom,4)
            .frame(maxWidth:840,alignment:.leading).frame(maxWidth:.infinity)
            .onAppear { focused = true }
    }
}

struct SplitPanes: View {
    @ObservedObject var model: AppModel
    let split: VaultEntry
    @State private var dragStart: CGFloat?
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, divider = max(200,min(width - 200,width * model.splitFraction))
            HStack(spacing:0) {
                EditorWebView(model:model).environment(\.layoutDirection,.leftToRight)
                    .frame(width:model.splitOnLeft ? width - divider - 14 : divider)
                handle(width:width,divider:divider)
                splitPane.environment(\.layoutDirection,.leftToRight)
            }
            .environment(\.layoutDirection,model.splitOnLeft ? .rightToLeft : .leftToRight)
        }
    }
    private func handle(width: CGFloat, divider: CGFloat) -> some View {
        ZStack { Rectangle().fill(Color.faint).frame(width:1); Capsule().fill(Color.secondary.opacity(0.5)).frame(width:4,height:40) }
            .frame(width:14).frame(maxHeight:.infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global).onChanged { drag in
                let origin = dragStart ?? divider; dragStart = origin
                model.splitFraction = min(max((origin + drag.translation.width) / width,0.2),0.8)
            }.onEnded { _ in dragStart = nil })
            .onTapGesture(count:2) { model.splitFraction = 0.5 }
            .accessibilityIdentifier("splitDivider")
    }
    private var splitPane: some View {
        VStack(spacing:0) {
            HStack(spacing:14) {
                Text((split.name as NSString).deletingPathExtension).font(.footnote.weight(.medium)).lineLimit(1)
                Spacer()
                Button { model.swapSplitSides() } label: { Image(systemName:"arrow.left.arrow.right") }.accessibilityIdentifier("swapSplit")
                Button { model.closeSplit() } label: { Image(systemName:"xmark") }.accessibilityIdentifier("closeSplit")
            }.padding(.horizontal,12).padding(.vertical,6).background(Color.wash)
            DocumentKernel.shared.splitView(for: split, model: model)
        }
    }
}

struct SharedFile: Identifiable { let url: URL; var id: String { url.path } }
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems:[url],applicationActivities:nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

enum ICloudDownloader {
    static func start(root: URL, refresh: @escaping @MainActor () -> Void) {
        DispatchQueue.global(qos:.utility).async {
            var last = -1, quiet = 0
            while quiet < 60 {
                let waiting = requestMissing(root:root)
                PerfLog.mark("iCloud pages still downloading: \(waiting)")
                if waiting != last { if last >= 0 { DispatchQueue.main.async { refresh() } }; last = waiting; quiet = 0 } else { quiet += 1 }
                if waiting == 0 { return }
                Thread.sleep(forTimeInterval:5)
            }
        }
    }
    private static func requestMissing(root: URL) -> Int {
        let manager = FileManager.default
        guard let walk = manager.enumerator(at:root,includingPropertiesForKeys:[.ubiquitousItemDownloadingStatusKey],options:[],errorHandler:{ _,_ in true }) else { return 0 }
        var waiting = 0, seen = 0
        PerfLog.mark("iCloud scan start")
        for case let url as URL in walk {
            seen += 1; if seen % 1000 == 0 { PerfLog.mark("iCloud scan \(seen) items, \(waiting) waiting") }
            let name = url.lastPathComponent
            if let logical = ReaderFiles.logicalName(ofPlaceholder:name) {
                waiting += 1
                try? manager.startDownloadingUbiquitousItem(at:url.deletingLastPathComponent().appendingPathComponent(logical))
            } else if let status = try? url.resourceValues(forKeys:[.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus, status == .notDownloaded {
                waiting += 1
                try? manager.startDownloadingUbiquitousItem(at:url)
            }
        }
        return waiting
    }
}
