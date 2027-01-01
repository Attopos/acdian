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
        ZStack {
            if let model = holder.model {
                EditorWorkspace(model:model,services:model.services as! IOSPlatformServices)
                    .environmentObject(model)
                    .transition(.opacity.combined(with:.scale(scale:0.985)))
            } else {
                ACdianLaunchMark()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration:0.26),value:holder.model != nil)
        .tint(.acPink)
        .task { holder.start() }
        .onOpenURL { url in holder.openIncomingURL(url) }
    }
}

private struct ACdianLogoStrokeShape: Shape {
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
        return strokes.applying(mark).applying(fit)
    }
}

private struct ACdianLaunchMark: View {
    var size: CGFloat = 76
    @State private var startDate = Date()

    private func ease(_ t: Double) -> CGFloat {
        let clamped = min(max(t,0),1)
        return CGFloat(clamped < 0.5 ? 2 * clamped * clamped : 1 - pow(-2 * clamped + 2,2) / 2)
    }

    var body: some View {
        let lineWidth = size * (112.0 / 914.0) * 0.88
        let style = StrokeStyle(lineWidth:lineWidth,lineCap:.round,lineJoin:.round)
        ZStack {
            PaperSurface()
            VStack(spacing:16) {
                TimelineView(.animation) { context in
                    let cycle = 1.9
                    let phase = context.date.timeIntervalSince(startDate).truncatingRemainder(dividingBy:cycle) / cycle
                    let drawEnd: CGFloat = phase < 0.56 ? ease(phase / 0.56) : 1
                    let drawStart: CGFloat = phase > 0.72 ? ease((phase - 0.72) / 0.28) : 0
                    let echoShift = CGFloat(sin(phase * .pi * 2)) * 2.4
                    ZStack {
                        ACdianLogoStrokeShape()
                            .stroke(Color.ink.opacity(0.11),style:style)
                        ACdianLogoStrokeShape()
                            .trim(from:drawStart,to:drawEnd)
                            .stroke(Color.acPink.opacity(0.32),style:style)
                            .offset(x:-2.2 + echoShift * 0.4,y:1.0)
                        ACdianLogoStrokeShape()
                            .trim(from:drawStart,to:drawEnd)
                            .stroke(Color.ink,style:style)
                    }
                    .frame(width:size,height:size)
                }
                .padding(20)

                ACBrushUnderlineView(height:7,animatedDraw:true,seed:0xAC1D2026)
                    .frame(width:116)

                ACSpriteLoopView(kind:.leap,height:54,fps:6.0)
                    .padding(.top,4)
            }
        }
    }
}

@MainActor final class ModelHolder: ObservableObject {
    @Published var model: AppModel?
    private var pendingURLs: [URL] = []
    private var drainTask: Task<Void, Never>?
    private static var refreshTask: Task<Void, Never>?

    deinit {
        drainTask?.cancel()
    }

    func openIncomingURL(_ url: URL) {
        if let model, model.index != nil {
            model.handleIncomingAppURL(url)
        } else {
            pendingURLs.append(url)
            if let model {
                drainPendingURLsWhenLoaded(model)
            }
        }
    }
    private func drainPendingURLsWhenLoaded(_ model: AppModel, maxAttempts: Int = 20) {
        guard !pendingURLs.isEmpty else {
            drainTask?.cancel()
            drainTask = nil
            return
        }
        if model.index != nil {
            drainTask?.cancel()
            drainTask = nil
            let urls = pendingURLs
            pendingURLs.removeAll()
            for url in urls {
                model.handleIncomingAppURL(url)
            }
            return
        }
        drainTask?.cancel()
        drainTask = Task { @MainActor [weak self, weak model] in
            for _ in 0..<maxAttempts {
                try? await Task.sleep(for:.milliseconds(300))
                guard !Task.isCancelled, let self, let model else { return }
                if model.index != nil {
                    let urls = self.pendingURLs
                    self.pendingURLs.removeAll()
                    self.drainTask = nil
                    for url in urls {
                        model.handleIncomingAppURL(url)
                    }
                    return
                }
            }
            self?.drainTask = nil
        }
    }
    static func refreshWhenLoaded(_ model: AppModel, maxAttempts: Int = 20) {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak model] in
            for _ in 0..<maxAttempts {
                guard !Task.isCancelled, let model else { return }
                if !model.loading && model.index != nil {
                    model.refresh()
                    refreshTask = nil
                    try? await Task.sleep(for:.seconds(20))
                    guard !Task.isCancelled else { return }
                    PerfLog.mark("iPad shows \(model.index?.files.count ?? 0) files, page open: \(model.selected?.relativePath ?? "none")")
                    return
                }
                try? await Task.sleep(for:.seconds(1))
            }
            refreshTask = nil
        }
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
                self.drainPendingURLsWhenLoaded(model)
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

@MainActor private func cachedComponentKind(for file: VaultEntry, model: AppModel) -> ComponentKind? {
    let stamp = "\(file.size):\(file.modified?.timeIntervalSince1970 ?? 0)"
    return model.memo("comp:\(file.relativePath):\(stamp)") {
        ComponentStore.read(file.url)?.component
    }
}

enum EditorSheet: Identifiable {
    case rename(VaultEntry), move(VaultEntry), module(PageModule?), settings, blindBox, templates, quickClip
    var id: String {
        switch self {
        case .rename(let entry): return "rename:" + entry.id
        case .move(let entry): return "move:" + entry.id
        case .module(let module): return "module:" + (module?.id ?? "+")
        case .settings: return "settings"
        case .blindBox: return "blindBox"
        case .templates: return "templates"
        case .quickClip: return "quickClip"
        }
    }
}

private enum WorkspaceAlert: Identifiable {
    case confirmation(IOSPlatformServices.Confirmation)
    case error(String)
    var id: String {
        switch self {
        case .confirmation(let ask): return "confirm:" + ask.id.uuidString
        case .error(let msg): return "error:" + msg
        }
    }
    var title: String {
        switch self {
        case .confirmation(let ask): return ask.title
        case .error: return "ACdian"
        }
    }
}

struct EditorWorkspace: View {
    @ObservedObject var model: AppModel
    @ObservedObject var services: IOSPlatformServices
    @State private var sniffedIOSClipboard = false
    @State private var lastIOSPasteChangeCount = -1
    @State private var iosSniffTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var photos: [PhotosPickerItem] = []
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var pendingPickCallback: (([URL]) -> Void)?
    @State private var sheet: EditorSheet?
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var compactColumn: NavigationSplitViewColumn
    @State private var searching = false
    @State private var showingOutline = false
    @State private var pdfFindSignal = 0

    init(model: AppModel, services: IOSPlatformServices) {
        self.model = model
        self.services = services
        let openDetail = model.showingTrash || model.selected != nil || model.activeModule != nil
        _compactColumn = State(initialValue:openDetail ? .detail : .sidebar)
    }

    private var activeAlert: WorkspaceAlert? {
        if let ask = services.confirmation { return .confirmation(ask) }
        if let err = model.error { return .error(err) }
        return nil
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
                    showingOutline:$showingOutline,
                    pdfFindSignal:$pdfFindSignal
                )
            } else {
                NavigationSplitView(columnVisibility:$columns,preferredCompactColumn:$compactColumn) {
                    SidebarList(model:model,sheet:$sheet,searching:$searching,compactColumn:$compactColumn)
                        .navigationSplitViewColumnWidth(min:210,ideal:236,max:268)
                } detail: { DetailPane(model:model,sheet:$sheet,searching:$searching,showingPhotos:$showingPhotos,showingFiles:$showingFiles,showingOutline:$showingOutline,pdfFindSignal:$pdfFindSignal) }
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
        .environment(\.locale,model.language.locale)
        .onChange(of:model.selected?.id) { _,_ in
            if !DocumentKernel.shared.capabilities(for: model.selected).contains(.hidesTabStrip) { services.readerStatusBarHidden = false }
        }
        .statusBarHidden(services.readerStatusBarHidden)
        .persistentSystemOverlays(services.readerStatusBarHidden ? .hidden : .automatic)
        .background { shortcuts }
        .overlay { CalendarCaptureSheetHost() }
        .onReceive(CalendarCaptureCoordinator.shared.$pendingSession) { pending in
            if pending != nil && sheet != nil {
                sheet = nil
            }
        }
        .sheet(item:$sheet) { item in
            switch item {
            case .rename(let entry): RenameSheet(model:model,entry:entry)
            case .move(let entry): MoveSheet(model:model,entry:entry)
            case .module(let module): ModuleSheet(model:model,module:module)
            case .settings: SettingsSheet(model:model)
            case .blindBox:
                BlindBoxCardView(model:model,onOpen:{ entry in model.open(entry); compactColumn = .detail },onClose:{ sheet = nil })
                    .presentationDetents([.fraction(0.75),.large])
                    .presentationDragIndicator(.visible)
            case .templates:
                TemplatePickerSheet(model:model) { sheet = nil }
                    .presentationDetents([.medium,.large])
            case .quickClip:
                IOSQuickClipSheet(model:model) { sheet = nil }
                    .presentationDetents([.medium,.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .photosPicker(isPresented:$showingPhotos,selection:$photos,matching:.images)
        .onChange(of:photos) { _,items in Task { await importPhotos(items) } }
        .onChange(of:showingPhotos) { _,presented in
            if !presented {
                Task { @MainActor in
                    try? await Task.sleep(for:.milliseconds(300))
                    if !showingPhotos && !showingFiles && photos.isEmpty { pendingPickCallback = nil }
                }
            }
        }
        .fileImporter(isPresented:$showingFiles,allowedContentTypes:[.item],allowsMultipleSelection:true) { result in
            let callback = pendingPickCallback
            pendingPickCallback = nil
            if case .success(let urls) = result { importFiles(urls,callback:callback) }
        }
        .onChange(of:services.pickRequest != nil) { _,asked in
            guard asked, let request = services.pickRequest else { return }
            services.pickRequest = nil
            pendingPickCallback = request.picked
            if request.imagesOnly { showingPhotos = true } else { showingFiles = true }
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianOpenCommands"))) { note in
            let q = note.userInfo?["query"] as? String ?? ""
            if q.hasPrefix("template:") {
                sheet = .templates
            } else {
                columns = .all
                searching = true
                if !q.isEmpty { model.query = q }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:ShareClipConstants.vaultUpdatedNotification)) { note in
            let oldPath = note.userInfo?["oldPath"] as? String ?? ""
            let newPath = note.userInfo?["newPath"] as? String ?? oldPath
            model.handleShareClipUpdated(oldPath:oldPath,newPath:newPath)
        }
        .alert(
            activeAlert?.title ?? "",
            isPresented:Binding(get:{ activeAlert != nil },set:{ if !$0 { dismissActiveAlert() } }),
            presenting:activeAlert
        ) { current in
            switch current {
            case .confirmation(let ask):
                Button(ask.action) { services.confirmation = nil; ask.answer(true) }
                Button(ask.cancel,role:.cancel) { services.confirmation = nil; ask.answer(false) }
            case .error:
                Button(model.localized("好"),role:.cancel) { model.error = nil }
            }
        } message: { current in
            switch current {
            case .confirmation(let ask): Text(ask.detail)
            case .error(let msg): Text(msg)
            }
        }
        .onChange(of:scenePhase) { _,phase in
            if phase == .active {
                checkIOSClipboardForURL()
            }
            if phase == .inactive {
                DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model.index?.root)
                saveInBackground()
            }
            if phase == .background {
                DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model.index?.root)
                saveInBackground()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
            DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model.index?.root)
        }
        .overlay(alignment:.bottomLeading) {
            iosClipboardBanner
        }
        .animation(ACPaperMotion.stampPress,value:sniffedIOSClipboard)
        .overlay {
            VoiceCaptureOverlay(model:model,services:services,compactColumn:$compactColumn)
                .ignoresSafeArea(.keyboard,edges:.bottom)
        }
        .overlay {
            if model.activeOverlay == .ai {
                AISummaryOverlay()
                    .environmentObject(model)
                    .transition(.opacity)
                    .zIndex(90)
            }
        }
        .animation(.easeOut(duration:0.22),value:model.activeOverlay == .ai)
    }
    @ViewBuilder
    private var iosClipboardBanner: some View {
        if sniffedIOSClipboard, model.activeOverlay == nil, sheet == nil {
            HStack(spacing:6) {
                PasteButton(payloadType:URL.self) { urls in
                    iosSniffTask?.cancel()
                    sniffedIOSClipboard = false
                    if let first = urls.first {
                        model.clipInput(first.absoluteString,folder:model.defaultClipTargetFolder)
                    }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.roundedRectangle(radius:9))
                .tint(ACPalette.accentFill)
                Button {
                    iosSniffTask?.cancel()
                    sniffedIOSClipboard = false
                } label: {
                    ACCharcoalIcon(glyph:.close,size:12,tint:.muted)
                        .frame(width:36,height:36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.localized("取消"))
            }
            .padding(.leading,10)
            .padding(.trailing,4)
            .padding(.vertical,5)
            .background(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .fill(ACPalette.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
            )
            .shadow(color:.black.opacity(0.06),radius:14,y:4)
            .padding(.leading,16)
            .padding(.bottom,22)
            .transition(.opacity.combined(with:.move(edge:.bottom)))
        }
    }

    private func checkIOSClipboardForURL() {
        let pb = UIPasteboard.general
        let count = pb.changeCount
        guard count != lastIOSPasteChangeCount else { return }
        lastIOSPasteChangeCount = count
        guard model.activeOverlay == nil, sheet == nil, pb.hasURLs else { return }
        iosSniffTask?.cancel()
        sniffedIOSClipboard = true
        iosSniffTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds:6_500_000_000)
            guard !Task.isCancelled else { return }
            sniffedIOSClipboard = false
        }
    }

    private func dismissActiveAlert() {
        if let ask = services.confirmation {
            services.confirmation = nil
            ask.answer(false)
        } else if model.error != nil {
            model.error = nil
        }
    }
    private var shortcuts: some View {
        Group {
            Button(model.localized("新建页面")) { model.newPageFromEditor() }.keyboardShortcut("n")
            Button(model.localized("保存页面")) { model.saveFromEditor() }.keyboardShortcut("s")
            Button(model.localized("关闭标签页")) { model.closeCurrentTab() }.keyboardShortcut("w")
            Button(model.localized("跳转到页面…")) { columns = .all; searching = true }.keyboardShortcut("o")
            Button(model.localized("在页面中查找")) {
                if !model.showingTrash, model.selected?.ext == "md" {
                    EditorHost.shared.presentFind(replace:false)
                } else if !model.showingTrash, model.selected?.ext == "pdf" {
                    pdfFindSignal += 1
                } else {
                    model.findInPage(replace:false)
                }
            }.keyboardShortcut("f")
            Button(model.localized("搜索全部页面")) { columns = .all; searching = true }.keyboardShortcut("f",modifiers:[.command,.shift])
            Button(model.localized("插入附件…")) { model.importAttachment() }.keyboardShortcut("i",modifiers:[.command,.shift])
            Button(model.localized("显示或隐藏目录")) {
                if !model.showingTrash, model.selected?.ext == "md" {
                    withAnimation(ACPaperMotion.sheetPull) { showingOutline.toggle() }
                }
            }.keyboardShortcut("l",modifiers:[.command,.shift])
            Button(model.localized("刷新页面")) { model.refresh() }.keyboardShortcut("r")
            Button(model.localized("所有页面")) { model.goHome() }.keyboardShortcut("a",modifiers:[.command,.shift])
            Button(model.localized("显示或隐藏侧栏")) { withAnimation { columns = columns == .detailOnly ? .all : .detailOnly } }.keyboardShortcut("s",modifiers:[.control,.command])
            Button(model.localized("评论")) { EditorHost.shared.format("comment") }.keyboardShortcut("m",modifiers:[.command,.shift])
            Button(model.localized("显示或隐藏评论")) { EditorHost.shared.toggleComments() }.keyboardShortcut("c",modifiers:[.command,.option])
        }.opacity(0).frame(width:0,height:0).accessibilityHidden(true)
    }
    private func saveInBackground() {
        var task = UIBackgroundTaskIdentifier.invalid
        func finish() { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
        task = UIApplication.shared.beginBackgroundTask(withName:"Save page") { finish() }
        model.withEditorSnapshot({
            _ = model.save()
            _ = model.saveSplit()
            finish()
        },onFailure:{
            _ = model.save()
            if EditorHost.isSplitInitialized && model.splitEntry?.ext == "md" {
                EditorHost.split.snapshotSplit { _ in
                    _ = model.saveSplit()
                    finish()
                }
            } else {
                _ = model.saveSplit()
                finish()
            }
        })
    }
    private func importFiles(_ urls: [URL], callback: (([URL]) -> Void)?) {
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
        if let callback {
            callback(urls)
        } else {
            model.insertAttachments(urls)
        }
    }
    private func importPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        let callback = pendingPickCallback
        pendingPickCallback = nil
        if let callback {
            var tempURLs: [URL] = []
            for item in items {
                guard let data = try? await item.loadTransferable(type:Data.self) else { continue }
                let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                let temp = FileManager.default.temporaryDirectory.appendingPathComponent("acdian-photo-\(UUID().uuidString).\(ext)")
                if (try? data.write(to:temp)) != nil { tempURLs.append(temp) }
            }
            if !tempURLs.isEmpty { callback(tempURLs) }
            for url in tempURLs { try? FileManager.default.removeItem(at:url) }
        } else {
            for item in items {
                guard let data = try? await item.loadTransferable(type:Data.self) else { continue }
                model.insertImage(data,ext:item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg")
            }
        }
        photos = []
    }
}

private struct TemplatePickerSheet: View {
    @ObservedObject var model: AppModel
    let close: () -> Void
    var body: some View {
        NavigationStack {
            let templates = model.templateFiles
            ZStack {
                PaperSurface()
                VStack(spacing:0) {
                    ACPrintSheetHeader(code:"",title:model.localized("套用模板"),collage:.paperclip,onClose:close)
                    if templates.isEmpty {
                        VStack(spacing:12) {
                            Spacer()
                            ACCutoutArtView(motif:.quoteFolio,polarity:.whiteOnRose,cornerRadius:16)
                                .frame(width:92,height:92)
                            Spacer()
                        }
                    } else {
                        ScrollView {
                            VStack(spacing:8) {
                                ForEach(templates) { tpl in
                                    Button {
                                        model.applyTemplate(tpl)
                                        close()
                                    } label: {
                                        HStack(spacing:10) {
                                            Text(AppModel.editableName(tpl))
                                                .font(.editorial(15,weight:.medium))
                                                .foregroundStyle(Color.ink)
                                            Spacer()
                                            ACCharcoalIcon(glyph:.arrowUpRight,size:14,tint:.rose)
                                        }
                                        .padding(.horizontal,14)
                                        .padding(.vertical,13)
                                        .background(
                                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                                .fill(ACPalette.surfaceCard)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                                .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
            .toolbar(.hidden,for:.navigationBar)
        }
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
    @State private var searchNames: [VaultEntry] = []
    @State private var searchHits: [AppModel.SearchHit] = []
    @State private var expandedModuleIDs: Set<String> = []
    @FocusState private var sidebarSearchFocused: Bool

    private var canCreatePage: Bool {
        if model.showingTrash { return false }
        if let module = model.activeModule {
            return module.kind == .pages && !module.readOnly
        }
        return true
    }

    private var isSearchBarVisible: Bool {
        searching || !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }

    private func closeSidebarSearch() {
        sidebarSearchFocused = false
        model.query = ""
        searching = false
    }

    private func scopeTitle(_ scope: SearchScope) -> String {
        switch scope {
        case .all: return model.localized("全部")
        case .title: return model.localized("文件名")
        case .body: return model.localized("正文提到")
        }
    }

    private func syncExpandedForActiveModule() {
        guard let id = model.activeModuleID,
              let module = model.modules.first(where: { $0.id == id }) else {
            expandedModuleIDs = []
            return
        }
        let count = model.moduleFirstLevelSections(for:module).count
        if model.activeSectionPath != nil && count > 0 {
            expandedModuleIDs = [id]
        } else if count >= 1 && count <= 6 {
            expandedModuleIDs = [id]
        } else {
            expandedModuleIDs = []
        }
    }

    var body: some View {
        List {
            if !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                let hasNames = searchScope != .body && !searchNames.isEmpty
                let hasBody = searchScope != .title && !searchHits.isEmpty
                if hasNames {
                    Section(model.localized("文件名")) {
                        ForEach(searchNames) { item in searchTitleRow(item) }
                    }
                }
                if hasBody {
                    Section(model.localized("正文提到")) {
                        ForEach(searchHits) { hit in searchBodyRow(hit) }
                    }
                }
                if !hasNames && !hasBody {
                    ACSpotIllustration(kind:.archiveCrane,height:92)
                        .frame(maxWidth:.infinity)
                        .padding(.vertical,32)
                        .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    Button {
                        model.newPageFromEditor()
                        compactColumn = .detail
                    } label: {
                        HStack(spacing:10) {
                            ZStack {
                                Circle()
                                    .fill(ACPalette.accentFill)
                                    .frame(width:20,height:20)
                                ACCharcoalIcon(glyph:.plus,size:11.5,lineWidth:1.9,tint:.onAccent)
                            }
                            Text(model.localized("新建页面"))
                                .font(.system(size:14.5,weight:.medium))
                                .foregroundStyle(Color.ink)
                                .lineLimit(1)
                            Spacer(minLength:0)
                        }
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sidebarNewPage")

                    Button {
                        sheet = .quickClip
                    } label: {
                        HStack(spacing:10) {
                            ACCharcoalIcon(glyph:.inboxTray,size:15.5)
                                .frame(width:20,alignment:.center)
                            Text(model.localized("快捷剪藏"))
                                .font(.system(size:14.5,weight:.regular))
                                .foregroundStyle(Color.ink)
                                .lineLimit(1)
                            Spacer(minLength:0)
                        }
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sidebarQuickClip")
                }

                Section(model.localized("空间")) {
                    let shown = model.presentModules.filter { !$0.hidden || showHidden }
                    ForEach(shown) { module in
                        let isModuleActive = !model.showingTrash && model.activeModuleID == module.id
                        let isModuleHome = isModuleActive && model.selected == nil
                        let sections = model.moduleFirstLevelSections(for:module)
                        let isExpanded = expandedModuleIDs.contains(module.id)
                        let kindStr = module.kind == .books ? "books" : (module.kind == .attachments ? "attachments" : "pages")

                        HStack(spacing:4) {
                            Button {
                                model.showModuleHome(module.id,section:nil)
                                compactColumn = .detail
                                withAnimation(.easeInOut(duration:0.16)) {
                                    expandedModuleIDs = (sections.count >= 1 && sections.count <= 6) ? [module.id] : []
                                }
                            } label: {
                                HStack(spacing:10) {
                                    ACCharcoalIcon(
                                        glyph:ACCharcoalGlyph.forModule(folder:module.folder,icon:module.icon,kindString:kindStr),
                                        size:16,
                                        active:isModuleActive
                                    )
                                    .frame(width:20,alignment:.center)
                                    Text(module.name)
                                        .font(.system(size:14.5,weight:isModuleActive ? .semibold : .regular))
                                        .foregroundStyle(isModuleActive ? Color.acPink : Color.ink)
                                        .lineLimit(1)
                                    Spacer(minLength:0)
                                }
                                .frame(maxWidth:.infinity,alignment:.leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("module-" + module.folder)

                            if !sections.isEmpty {
                                Button {
                                    withAnimation(.easeInOut(duration:0.16)) {
                                        if isExpanded {
                                            expandedModuleIDs.remove(module.id)
                                        } else {
                                            expandedModuleIDs.insert(module.id)
                                        }
                                    }
                                } label: {
                                    ACCharcoalIcon(glyph:isExpanded ? .chevronDown : .chevronRight,size:11.5,tint:.muted)
                                        .frame(width:30,height:30)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .opacity(module.hidden ? 0.45 : 1)
                        .contextMenu {
                            Button { sheet = .module(module) } label: { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
                            Button { model.setModuleHidden(module.id,!module.hidden) } label: {
                                Label(module.hidden ? model.localized("取消隐藏") : model.localized("隐藏"),systemImage:module.hidden ? "eye" : "eye.slash")
                            }
                            Button(role:.destructive) { model.removeModule(module.id) } label: {
                                Label(model.localized("从模块中移除（保留文件夹）"),systemImage:"minus.circle")
                            }
                            if module.kind == .pages && !module.readOnly {
                                Button(role:.destructive) { model.confirmDeleteModule(module.id) } label: {
                                    Label(model.localized("删除模块…"),systemImage:"trash")
                                }
                            }
                        }

                        if isExpanded && !sections.isEmpty {
                            ForEach(sections) { sec in
                                let isSecActive = isModuleHome && model.activeSectionPath == sec.key
                                Button {
                                    model.showModuleHome(module.id,section:sec.key)
                                    compactColumn = .detail
                                } label: {
                                    HStack(spacing:8) {
                                        Capsule(style:.continuous)
                                            .fill(isSecActive ? Color.acPink : Color.ink.opacity(0.14))
                                            .frame(width:2,height:13)
                                        Text(sec.title)
                                            .font(.system(size:13.5,weight:isSecActive ? .semibold : .regular))
                                            .foregroundStyle(isSecActive ? Color.acPink : Color.ink.opacity(0.68))
                                            .lineLimit(1)
                                        Spacer(minLength:0)
                                    }
                                    .padding(.leading,30)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id("\(module.id)::\(sec.key)")
                            }
                        }
                    }

                    if model.presentModules.contains(where:\.hidden) {
                        let hiddenLabel = showHidden
                            ? model.localized("收起已隐藏的模块")
                            : model.localized("显示已隐藏的模块 (%@)","").replacingOccurrences(of:" ()",with:"")
                        Button {
                            withAnimation(.easeInOut(duration:0.16)) { showHidden.toggle() }
                        } label: {
                            HStack(spacing:10) {
                                ACCharcoalIcon(glyph:showHidden ? .eyeOff : .eye,size:14,tint:.muted)
                                    .frame(width:20,alignment:.center)
                                Text(hiddenLabel)
                                    .font(.system(size:13,weight:.regular))
                                    .foregroundStyle(Color.ink.opacity(0.50))
                                    .lineLimit(1)
                                Spacer(minLength:0)
                            }
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if sizeClass == .compact {
                    Section {
                        Button { sheet = .blindBox } label: {
                            HStack(spacing:10) {
                                ACCharcoalIcon(glyph:.dice,size:15.5)
                                    .frame(width:20,alignment:.center)
                                Text(model.localized("盲盒漫游"))
                                    .foregroundStyle(Color.ink)
                            }
                        }
                        .accessibilityIdentifier("blindBox")

                        Button { model.showTrash(); compactColumn = .detail } label: {
                            HStack(spacing:10) {
                                ACCharcoalIcon(glyph:.trash,size:15.5,active:model.showingTrash,tint:model.showingTrash ? .rose : .ink)
                                    .frame(width:20,alignment:.center)
                                Text(model.localized("垃圾桶"))
                                    .foregroundStyle(model.showingTrash ? Color.acPink : Color.ink)
                            }
                        }
                        .accessibilityIdentifier("Trash")

                        Button { sheet = .settings } label: {
                            HStack(spacing:10) {
                                ACCharcoalIcon(glyph:.sliders,size:15.5)
                                    .frame(width:20,alignment:.center)
                                Text(model.localized("设置"))
                                    .foregroundStyle(Color.ink)
                            }
                        }
                        .accessibilityIdentifier("Settings")
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(PaperSurface())
        .safeAreaInset(edge:.top,spacing:0) {
            if sizeClass != .compact || isSearchBarVisible {
                VStack(alignment:.leading,spacing:10) {
                    if sizeClass != .compact {
                        Button {
                            model.goHome()
                            compactColumn = .detail
                        } label: {
                            Text("ACdian")
                                .font(.editorial(21,weight:.semibold))
                                .tracking(-0.5)
                                .foregroundStyle(Color.ink)
                                .lineLimit(1)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if isSearchBarVisible {
                        VStack(alignment:.leading,spacing:8) {
                            HStack(spacing:7) {
                                ACCharcoalIcon(glyph:.search,size:14,active:sidebarSearchFocused,tint:sidebarSearchFocused ? .rose : .muted)
                                TextField(model.localized("搜索"),text:$model.query)
                                    .textFieldStyle(.plain)
                                    .font(.system(size:13.5,weight:.regular))
                                    .foregroundStyle(Color.ink)
                                    .focused($sidebarSearchFocused)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .submitLabel(.search)
                                if !model.query.isEmpty {
                                    Button { model.query = "" } label: {
                                        ACCharcoalIcon(glyph:.close,size:11,tint:.muted)
                                            .frame(width:22,height:22)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                Button {
                                    withAnimation(ACMotion.silk) { closeSidebarSearch() }
                                } label: {
                                    ACCharcoalIcon(glyph:.close,size:11.5)
                                        .frame(width:24,height:24)
                                        .background(Circle().fill(Color.ink.opacity(0.06)))
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(model.localized("取消"))
                                .keyboardShortcut(.escape,modifiers:[])
                            }
                            .padding(.leading,11)
                            .padding(.trailing,7)
                            .frame(height:38)
                            .background(
                                RoundedRectangle(cornerRadius:10,style:.continuous)
                                    .fill(ACPalette.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius:10,style:.continuous)
                                    .strokeBorder(sidebarSearchFocused ? Color.acPink.opacity(0.42) : Color.ink.opacity(0.09),lineWidth:0.85)
                            )

                            if !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                                HStack(spacing:6) {
                                    ForEach(SearchScope.allCases) { scope in
                                        let active = searchScope == scope
                                        Button {
                                            searchScope = scope
                                        } label: {
                                            Text(scopeTitle(scope))
                                                .font(.system(size:11.5,weight:active ? .semibold : .medium))
                                                .foregroundStyle(active ? Color.canvas : Color.ink.opacity(0.70))
                                                .padding(.horizontal,10)
                                                .padding(.vertical,4.5)
                                                .background(
                                                    Capsule(style:.continuous)
                                                        .fill(active ? Color.ink : ACPalette.surfaceCard)
                                                )
                                                .contentShape(Capsule(style:.continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Spacer(minLength:0)
                                }
                            }
                        }
                        .transition(.move(edge:.top).combined(with:.opacity))
                    }

                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height:0.8)
                }
                .padding(.horizontal,16)
                .padding(.top,8)
                .padding(.bottom,6)
                .background(PaperSurface())
            }
        }
        .refreshable { model.refresh() }
        .modifier(SidebarFooterModifier(enabled:sizeClass != .compact,model:model,sheet:$sheet,compactColumn:$compactColumn))
        .navigationTitle(sizeClass == .compact ? model.localized("空间") : "ACdian")
        .onAppear {
            syncExpandedForActiveModule()
        }
        .onChange(of:model.indexGeneration) { oldGen, _ in
            if oldGen == 0 && expandedModuleIDs.isEmpty {
                syncExpandedForActiveModule()
            }
        }
        .onChange(of:model.activeModuleID) { _, _ in
            withAnimation(.easeInOut(duration:0.16)) {
                syncExpandedForActiveModule()
            }
        }
        .onChange(of:model.activeSectionPath) { _, nextSection in
            if nextSection != nil, let id = model.activeModuleID {
                withAnimation(.easeInOut(duration:0.16)) {
                    expandedModuleIDs.insert(id)
                }
            }
        }
        .onChange(of:searching,initial:true) { _, active in
            if active {
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.06) {
                    sidebarSearchFocused = true
                }
            } else {
                sidebarSearchFocused = false
            }
        }
        .task(id:"\(model.query)|\(model.indexGeneration)|\(model.searchedPageCount)|\(model.activeModuleID ?? "")") {
            let trimmed = model.query.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                searchNames = []
                searchHits = []
                return
            }
            try? await Task.sleep(for:.milliseconds(80))
            guard !Task.isCancelled else { return }
            let grouped = model.sidebarSearchResults()
            searchNames = grouped.names
            searchHits = grouped.content
        }
        .toolbar {
            ToolbarItem(placement:.topBarLeading) {
                Button { sheet = .module(nil) } label: { ACCharcoalIcon(glyph:.plus,size:16.5) }
                    .accessibilityLabel(model.localized("新建模块"))
                    .accessibilityIdentifier("newModule")
            }
            ToolbarItemGroup(placement:.topBarTrailing) {
                Button {
                    withAnimation(ACMotion.silk) {
                        if isSearchBarVisible {
                            closeSidebarSearch()
                        } else {
                            searching = true
                        }
                    }
                } label: {
                    ACCharcoalIcon(glyph:.search,size:16.5,active:isSearchBarVisible,tint:isSearchBarVisible ? .rose : .ink)
                }
                .accessibilityLabel(model.localized("搜索"))
                .accessibilityIdentifier("sidebarSearch")

                if canCreatePage {
                    Button {
                        model.newPageFromEditor()
                        compactColumn = .detail
                    } label: {
                        ACCharcoalIcon(glyph:.pencil,size:16.5)
                    }
                    .accessibilityIdentifier("newPage")
                }
            }
        }
    }

    private func searchTitleRow(_ entry: VaultEntry) -> some View {
        let name = AppModel.editableName(entry)
        let parent = (entry.relativePath as NSString).deletingLastPathComponent
        let author: String? = entry.ext == "md" ? model.author(for:entry.relativePath) : nil
        return Button {
            model.open(entry)
            compactColumn = .detail
        } label: {
            VStack(alignment:.leading,spacing:2) {
                HStack(spacing:6) {
                    ACCharcoalIcon(glyph:.pageDoc,size:13.5,active:true,tint:.rose)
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
        .accessibilityIdentifier("row-" + entry.relativePath)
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
        .accessibilityIdentifier("row-" + hit.entry.relativePath)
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
                VStack(spacing:0) {
                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height:0.8)
                        .padding(.horizontal,14)

                    VStack(spacing:2) {
                        Button { sheet = .blindBox } label: {
                            HStack(spacing:8) {
                                ACCharcoalIcon(glyph:.dice,size:15.5)
                                    .frame(width:18,alignment:.center)
                                Text(model.localized("盲盒漫游"))
                                    .font(.system(size:13,weight:.regular))
                                    .foregroundStyle(Color.ink.opacity(0.78))
                                    .lineLimit(1)
                                Spacer(minLength:0)
                            }
                            .padding(.horizontal,8)
                            .frame(maxWidth:.infinity,minHeight:32,maxHeight:32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
                        .accessibilityLabel(model.localized("盲盒漫游"))
                        .accessibilityIdentifier("blindBox")

                        HStack(spacing:4) {
                            Button {
                                model.showTrash()
                                compactColumn = .detail
                            } label: {
                                HStack(spacing:7) {
                                    ACCharcoalIcon(glyph:.trash,size:15.5,active:model.showingTrash,tint:model.showingTrash ? .rose : .ink)
                                        .frame(width:18,alignment:.center)
                                    Text(model.localized("垃圾桶"))
                                        .font(.system(size:13,weight:model.showingTrash ? .semibold : .regular))
                                        .foregroundStyle(model.showingTrash ? Color.acPink : Color.ink.opacity(0.78))
                                        .lineLimit(1)
                                    Spacer(minLength:0)
                                }
                                .padding(.horizontal,8)
                                .frame(maxWidth:.infinity,minHeight:32,maxHeight:32)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
                            .accessibilityLabel(model.localized("垃圾桶"))
                            .accessibilityIdentifier("Trash")

                            Button { sheet = .settings } label: {
                                HStack(spacing:7) {
                                    ACCharcoalIcon(glyph:.sliders,size:15.5)
                                        .frame(width:18,alignment:.center)
                                    Text(model.localized("设置"))
                                        .font(.system(size:13,weight:.regular))
                                        .foregroundStyle(Color.ink.opacity(0.78))
                                        .lineLimit(1)
                                    Spacer(minLength:0)
                                }
                                .padding(.horizontal,8)
                                .frame(maxWidth:.infinity,minHeight:32,maxHeight:32)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
                            .accessibilityLabel(model.localized("设置"))
                            .accessibilityIdentifier("Settings")
                        }
                    }
                    .padding(.horizontal,10)
                    .padding(.vertical,6)
                }
                .background(PaperSurface())
            }
        } else {
            content
        }
    }
}

private func epubHexColor(_ hex: String) -> Color {
    var s = hex.trimmingCharacters(in:.whitespacesAndNewlines)
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let val = UInt32(s,radix:16) else {
        return Color(red:0.953,green:0.937,blue:0.910)
    }
    return Color(
        red:Double((val >> 16) & 0xFF) / 255.0,
        green:Double((val >> 8) & 0xFF) / 255.0,
        blue:Double(val & 0xFF) / 255.0
    )
}

private func epubDestinationBackground(scheme: ColorScheme) -> Color {
    epubHexColor(EPUBPreferences.load().theme.palette(systemDark:scheme == .dark).bg)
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
    @Binding var pdfFindSignal: Int
    @State private var path: [CompactRoute]
    @State private var syncToken = 0
    @State private var handledSyncToken = 0
    @State private var searchScope: SearchScope = .all
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    init(
        model: AppModel,
        services: IOSPlatformServices,
        sheet: Binding<EditorSheet?>,
        searching: Binding<Bool>,
        showingPhotos: Binding<Bool>,
        showingFiles: Binding<Bool>,
        showingOutline: Binding<Bool>,
        pdfFindSignal: Binding<Int>
    ) {
        self.model = model
        self.services = services
        self._sheet = sheet
        self._searching = searching
        self._showingPhotos = showingPhotos
        self._showingFiles = showingFiles
        self._showingOutline = showingOutline
        self._pdfFindSignal = pdfFindSignal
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
        NavigationStack(path:$path) {
            IOSLauncherView(model:model,sheet:$sheet,searching:$searching)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement:.topBarLeading) {
                        if model.booksModule != nil {
                            Button { model.openBookLibrary() } label: {
                                ACCharcoalIcon(glyph:.openBook,size:18)
                                    .frame(width:44,height:44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                            .accessibilityLabel(model.localized("书库"))
                            .accessibilityIdentifier("bookLibrary")
                        }
                        Button { sheet = .blindBox } label: {
                            ACCharcoalIcon(glyph:.dice,size:18)
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                        .accessibilityLabel(model.localized("旧笔记盲盒"))
                        .accessibilityIdentifier("blindBox")
                    }
                    ToolbarItemGroup(placement:.topBarTrailing) {
                        Button { sheet = .quickClip } label: {
                            ACCharcoalIcon(glyph:.inboxTray,size:17.5)
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                        .accessibilityLabel(model.localized("快捷剪藏"))
                        .accessibilityIdentifier("quickClip")
                        Button { model.showTrash() } label: {
                            ACCharcoalIcon(glyph:.trash,size:17.5)
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                        .accessibilityLabel(model.localized("垃圾桶"))
                        .accessibilityIdentifier("Trash")
                        Button { sheet = .settings } label: {
                            ACCharcoalIcon(glyph:.sliders,size:18)
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                        .accessibilityLabel(model.localized("设置"))
                        .accessibilityIdentifier("Settings")
                    }
                }
                .navigationDestination(for:CompactRoute.self) { route in
                    switch route {
                    case .module(let moduleID):
                        compactModuleDestination(moduleID)
                    case .page(let pageID):
                        let isEPUB = pageID.lowercased().hasSuffix(".epub") || (!model.showingTrash && model.selected?.ext == "epub")
                        DetailBody(
                            model:model,
                            sheet:$sheet,
                            searching:$searching,
                            showingPhotos:$showingPhotos,
                            showingFiles:$showingFiles,
                            showingOutline:$showingOutline,
                            pdfFindSignal:$pdfFindSignal
                        )
                        .toolbar(isEPUB ? .hidden : .automatic,for:.navigationBar)
                        .background(isEPUB ? epubDestinationBackground(scheme:colorScheme) : Color.canvas)
                    case .trash:
                        TrashList(model:model)
                            .navigationTitle("")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }
        }
        .onAppear { syncPathFromModel() }
        .onChange(of:model.activeModuleID) { _,_ in syncPathFromModel() }
        .onChange(of:model.selected?.id) { _,_ in syncPathFromModel() }
        .onChange(of:model.showingTrash) { _,_ in syncPathFromModel() }
        .onChange(of:path) { _,next in
            if handledSyncToken != syncToken {
                handledSyncToken = syncToken
                if next == Self.routePath(for:model) { return }
            }
            if next.isEmpty {
                if model.selected != nil || model.showingTrash || model.activeModuleID != nil {
                    let expectedSelectedID = model.selected?.id
                    model.withEditorSnapshot({
                        guard model.leavePage(), model.closeSplit() else {
                            if model.selected?.id == expectedSelectedID { syncPathFromModel(force:true) }
                            return
                        }
                        model.goHome()
                    },onFailure:{
                        if model.selected?.id == expectedSelectedID { syncPathFromModel(force:true) }
                    })
                }
            } else if case .module(let modID) = next.last {
                if model.selected != nil || model.showingTrash {
                    let expectedSelectedID = model.selected?.id
                    model.withEditorSnapshot({
                        guard model.leavePage(), model.closeSplit() else {
                            if model.selected?.id == expectedSelectedID { syncPathFromModel(force:true) }
                            return
                        }
                        model.showModuleHome(modID,section:model.activeModuleID == modID ? model.activeSectionPath : nil)
                    },onFailure:{
                        if model.selected?.id == expectedSelectedID { syncPathFromModel(force:true) }
                    })
                } else if model.activeModuleID != modID {
                    model.enterModule(modID)
                }
            }
        }
    }

    private func syncPathFromModel(force: Bool = false) {
        let desired = Self.routePath(for:model)
        if !force,
           case .page(let currentID) = path.last,
           case .page(let desiredID) = desired.last,
           currentID == desiredID,
           path.count == 1,
           desired.count == 2 {
            return
        }
        guard force || path != desired else { return }
        syncToken &+= 1
        path = desired
    }

    @ViewBuilder private func compactModuleDestination(_ moduleID: String) -> some View {
        if let module = model.modules.first(where: { $0.id == moduleID }) ?? model.activeModule {
            Group {
                if module.kind == .attachments {
                    AttachmentsGrid(model:model,module:module)
                        .navigationTitle("")
                        .navigationBarTitleDisplayMode(.inline)
                } else if module.kind == .books {
                    IOSBookLibraryScreen(model:model)
                } else if let home = module.home,
                          let file = model.index?.files.first(where: { $0.relativePath == home }),
                          let kind = cachedComponentKind(for:file,model:model) {
                    switch kind {
                    case .roadmap: EditableRoadmap(model:model,file:file).id(file.id)
                    case .workspace: EditableWorkspace(model:model,file:file).id(file.id)
                    case .cardIndex: EditableCardIndex(model:model,file:file).id(file.id)
                    }
                } else {
                    IOSModuleHomeView(model:model,module:module,sheet:$sheet).id(module.id)
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement:.topBarTrailing) {
                    if model.aiKeyConfigured, module.kind == .pages {
                        Button { model.summarizeActiveModule() } label: {
                            ACCharcoalIcon(glyph:.sparkStar,size:16.5,active:model.activeOverlay == .ai,tint:model.activeOverlay == .ai ? .rose : .ink)
                        }
                        .accessibilityLabel(model.localized("AI 总结当前模块"))
                        .accessibilityIdentifier("aiSummarizeModule")
                    }
                    if module.kind == .pages && !module.readOnly {
                        Button { model.newPageFromEditor() } label: { ACCharcoalIcon(glyph:.pencil,size:16.5) }
                            .accessibilityIdentifier("newPage")
                    }
                }
            }
        } else {
            PaperSurface()
        }
    }
}

struct DetailPane: View {
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    @Binding var searching: Bool
    @Binding var showingPhotos: Bool
    @Binding var showingFiles: Bool
    @Binding var showingOutline: Bool
    @Binding var pdfFindSignal: Int
    var body: some View {
        NavigationStack {
            DetailBody(
                model:model,
                sheet:$sheet,
                searching:$searching,
                showingPhotos:$showingPhotos,
                showingFiles:$showingFiles,
                showingOutline:$showingOutline,
                pdfFindSignal:$pdfFindSignal
            )
        }
    }
}

private enum DetailSheet: Identifiable {
    case refDrawer
    case backlinks(String)
    case share(URL)
    var id: String {
        switch self {
        case .refDrawer: return "refDrawer"
        case .backlinks(let path): return "backlinks:" + path
        case .share(let url): return "share:" + url.path
        }
    }
}

private struct TeachingPencilScrollBridge: View {
    @ObservedObject var metrics: EditorScrollMetrics
    let pagePath: String
    let vaultRoot: URL?
    let active: Bool
    let clearSignal: Int
    let onCanvasScroll: (CGFloat) -> Void
    var body: some View {
        TeachingPencilOverlayView(
            pagePath:pagePath,
            vaultRoot:vaultRoot,
            active:active,
            clearSignal:clearSignal,
            scrollTop:metrics.scrollTop,
            scrollHeight:metrics.scrollHeight,
            onCanvasScroll:onCanvasScroll
        )
        .onAppear { EditorHost.shared.trackScrollMetrics = true }
        .onDisappear { EditorHost.shared.trackScrollMetrics = false }
    }
}

private struct ImageMenuOverlay: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var host = EditorHost.shared
    let onShare: (URL) -> Void
    @State private var copiedImage = false
    @State private var copyCheckID = UUID()
    @State private var copyCheckTask: DispatchWorkItem?
    var body: some View {
        ZStack {
            if let menu = host.imageMenu, let url = model.index?.resolve(menu.target,from:menu.page) {
                ZStack(alignment:.bottom) {
                    Color.black.opacity(0.22)
                        .ignoresSafeArea()
                        .onTapGesture { host.imageMenu = nil }
                    HStack(spacing:0) {
                        Button {
                            model.copyImage(menu.target,from:menu.page)
                            host.imageMenu = nil
                            copyCheckTask?.cancel()
                            copyCheckID = UUID()
                            copiedImage = true
                            let task = DispatchWorkItem { copiedImage = false }
                            copyCheckTask = task
                            DispatchQueue.main.asyncAfter(deadline:.now() + 0.5,execute:task)
                        } label: {
                            ACCharcoalIcon(glyph:.clipboard,size:16.5)
                                .frame(width:52,height:46)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))

                        Rectangle()
                            .fill(Color.ink.opacity(0.09))
                            .frame(width:0.8,height:22)

                        Button {
                            host.imageMenu = nil
                            onShare(url)
                        } label: {
                            ACCharcoalIcon(glyph:.share,size:16.5)
                                .frame(width:52,height:46)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))

                        Rectangle()
                            .fill(Color.ink.opacity(0.09))
                            .frame(width:0.8,height:22)

                        Button {
                            host.imageMenu = nil
                            if let encoded = url.path.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed),
                               let files = URL(string:"shareddocuments://" + encoded) {
                                UIApplication.shared.open(files)
                            }
                        } label: {
                            ACCharcoalIcon(glyph:.folder,size:16.5)
                                .frame(width:52,height:46)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                    }
                    .background(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .fill(ACPalette.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:12,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                    )
                    .shadow(color:.black.opacity(0.08),radius:14,y:4)
                    .padding(.bottom,44)
                }
                .transition(.opacity.combined(with:.scale(scale:0.94)))
            }

            if copiedImage {
                ACBrushCheckView(size:36,animated:true)
                    .id(copyCheckID)
                    .padding(10)
                    .background { ACSoftPaperMist(spread:16,centerOpacity:0.72) }
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.spring(response:0.24,dampingFraction:0.82),value:host.imageMenu != nil)
        .animation(.easeOut(duration:0.16),value:copiedImage)
        .onDisappear {
            copyCheckTask?.cancel()
            copyCheckTask = nil
        }
    }
}

struct DetailBody: View {
    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    @Binding var searching: Bool
    @Binding var showingPhotos: Bool
    @Binding var showingFiles: Bool
    @Binding var showingOutline: Bool
    @Binding var pdfFindSignal: Int
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var colorScheme
    @State private var shareURL: URL?
    @State private var showRefDrawer = false
    @State private var refDrawerKey = "JD"
    @State private var pencilActive = false
    @State private var pencilClearSignal = 0
    @GestureState private var outlineDragOffset: CGFloat = 0
    private var isEPUBSelected: Bool {
        !model.showingTrash && model.selected?.ext == "epub"
    }
    private var isTeachingPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
            && model.selected?.ext == "md"
            && !model.showingTrash
            && (model.selected?.relativePath.hasPrefix("Teaching/") == true)
    }
    private var refs: [RefDocItem] {
        guard let page = model.selected, page.ext == "md", !model.showingTrash else { return [] }
        return model.memo("refs:\(page.relativePath):\(model.indexGeneration)") {
            RefDocItem.discover(for:page,in:model.index?.files ?? [])
        }
    }
    private func hasRoadmapPlace(for selected: VaultEntry) -> Bool {
        guard let index = model.index else { return false }
        return model.memo("roadmapPlace:\(selected.relativePath):\(model.indexGeneration)") {
            RoadmapPayload.place(of:selected,index:index) != nil
        }
    }
    private func toggleRefDrawer(for selected: VaultEntry) {
        if refs.isEmpty, let root = model.index?.root {
            if RefDocItem.createJD(for:selected,root:root) {
                model.refresh()
                refDrawerKey = "JD"
                if sizeClass == .compact { model.showBacklinks = false }
                withAnimation(ACPaperMotion.sheetPull) { showRefDrawer = true }
            }
        } else {
            if !refs.contains(where: { $0.key == refDrawerKey }), let first = refs.first { refDrawerKey = first.key }
            if sizeClass == .compact && !showRefDrawer { model.showBacklinks = false }
            withAnimation(ACPaperMotion.sheetPull) { showRefDrawer.toggle() }
        }
    }
    private var activeDetailSheet: Binding<DetailSheet?> {
        Binding(
            get:{
                if let shareURL { return .share(shareURL) }
                if sizeClass == .compact {
                    if showRefDrawer && !refs.isEmpty { return .refDrawer }
                    if model.showBacklinks, let path = model.selected?.relativePath, model.selected?.ext == "md" { return .backlinks(path) }
                }
                return nil
            },
            set:{ next in
                guard next == nil else { return }
                if shareURL != nil {
                    shareURL = nil
                } else if sizeClass == .compact {
                    if showRefDrawer { showRefDrawer = false }
                    else if model.showBacklinks { model.showBacklinks = false }
                }
            }
        )
    }
    var body: some View {
        VStack(spacing:0) {
            if sizeClass != .compact, model.tabs.count > 1, !model.showingTrash, !DocumentKernel.shared.capabilities(for: model.selected).contains(.hidesTabStrip) {
                TabStrip(model:model)
            }
            content.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .background(isEPUBSelected ? epubDestinationBackground(scheme:colorScheme) : Color.canvas)
        .toolbar(isEPUBSelected ? .hidden : .automatic,for:.navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let selected = model.selected, !model.showingTrash {
                let caps = DocumentKernel.shared.capabilities(for: selected)
                if caps.contains(.editableText) {
                    ToolbarItemGroup(placement:.topBarTrailing) {
                        let canAddJD = !model.selectedIsReadOnly && RefDocItem.canCreateJD(for:selected,existing:refs)
                        if sizeClass == .compact {
                            Button {
                                EditorHost.shared.presentFind(replace:false)
                            } label: {
                                ACCharcoalIcon(glyph:.search,size:16.5)
                                    .frame(width:34,height:34)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(model.localized("在页面中查找"))
                            .accessibilityIdentifier("findInPage")

                            if !model.headings.isEmpty {
                                Button {
                                    EditorHost.shared.dismissKeyboard()
                                    withAnimation(ACPaperMotion.sheetPull) { showingOutline.toggle() }
                                } label: {
                                    ACCharcoalIcon(glyph:.outline,size:16.5,active:showingOutline,tint:showingOutline ? .rose : .ink)
                                        .frame(width:34,height:34)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel(model.localized("目录"))
                                .accessibilityIdentifier("outline")
                            }

                            Menu {
                                if !model.selectedIsReadOnly {
                                    Button { showingPhotos = true } label: {
                                        Label(model.localized("图片"),systemImage:"photo")
                                    }
                                    Button { showingFiles = true } label: {
                                        Label(model.localized("文件"),systemImage:"folder")
                                    }
                                    Divider()
                                }
                                if !refs.isEmpty || canAddJD {
                                    Button {
                                        toggleRefDrawer(for:selected)
                                    } label: {
                                        Label(model.localized("对照岗位 JD"),systemImage:"doc.text.magnifyingglass")
                                    }
                                }
                                Button {
                                    if !model.showBacklinks { showRefDrawer = false }
                                    withAnimation(ACPaperMotion.sheetPull) { model.showBacklinks.toggle() }
                                } label: {
                                    Label(model.localized("反向链接"),systemImage:"link")
                                }
                                if hasRoadmapPlace(for:selected) {
                                    Button {
                                        model.showInRoadmap(selected)
                                    } label: {
                                        Label(model.localized("在路线图中的位置"),systemImage:"point.3.connected.trianglepath.dotted")
                                    }
                                }
                                if model.aiKeyConfigured {
                                    Button {
                                        EditorHost.shared.dismissKeyboard()
                                        model.summarizeCurrentPage()
                                    } label: {
                                        Label(model.localized("AI 总结当前页"),systemImage:"sparkles")
                                    }
                                }
                                if !model.selectedIsReadOnly {
                                    Divider()
                                    Button { sheet = .rename(selected) } label: {
                                        Label(model.localized("重命名"),systemImage:"pencil")
                                    }
                                    Button { sheet = .move(selected) } label: {
                                        Label(model.localized("移动到"),systemImage:"folder")
                                    }
                                    Button(role:.destructive) {
                                        model.delete(selected)
                                    } label: {
                                        Label(model.localized("移到垃圾桶"),systemImage:"trash")
                                    }
                                }
                            } label: {
                                Image(systemName:"ellipsis")
                                    .font(.system(size:15.5,weight:.semibold))
                                    .foregroundStyle(showRefDrawer || model.showBacklinks || model.activeOverlay == .ai ? Color.acPink : Color.ink.opacity(0.78))
                                    .frame(width:36,height:36)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("pageMoreMenu")
                        } else {
                            if isTeachingPad {
                                if pencilActive {
                                    Button { pencilClearSignal += 1 } label: {
                                        ACCharcoalIcon(glyph:.trash,size:16,tint:.muted)
                                    }
                                    .accessibilityLabel(model.localized("清空"))
                                }
                                Button {
                                    if !pencilActive { EditorHost.shared.dismissKeyboard() }
                                    pencilActive.toggle()
                                } label: {
                                    ACCharcoalIcon(glyph:.pencil,size:16.5,active:pencilActive,tint:pencilActive ? .rose : .ink)
                                }
                                .accessibilityIdentifier("teachingPencil")
                            }
                            if !refs.isEmpty || canAddJD {
                                Button {
                                    toggleRefDrawer(for:selected)
                                } label: {
                                    ACCharcoalIcon(glyph:.loupe,size:16.5,active:showRefDrawer,tint:showRefDrawer ? .rose : (refs.isEmpty ? .muted : .ink))
                                }
                                .accessibilityIdentifier("refDrawer")
                            }
                            Button {
                                withAnimation(ACPaperMotion.sheetPull) { model.showBacklinks.toggle() }
                            } label: {
                                ACCharcoalIcon(glyph:.link,size:16.5,active:model.showBacklinks,tint:model.showBacklinks ? .rose : .ink)
                            }
                            .accessibilityIdentifier("backlinks")
                            if model.aiKeyConfigured {
                                Button {
                                    EditorHost.shared.dismissKeyboard()
                                    model.summarizeCurrentPage()
                                } label: {
                                    ACCharcoalIcon(glyph:.sparkStar,size:16.5,active:model.activeOverlay == .ai,tint:model.activeOverlay == .ai ? .rose : .ink)
                                }
                                .accessibilityLabel(model.localized("AI 总结当前页"))
                                .accessibilityIdentifier("aiSummarizePage")
                            }
                            Button { EditorHost.shared.presentFind(replace:false) } label: { ACCharcoalIcon(glyph:.search,size:16.5) }
                                .accessibilityIdentifier("findInPage")
                            Button {
                                withAnimation(ACPaperMotion.sheetPull) { showingOutline.toggle() }
                            } label: {
                                ACCharcoalIcon(glyph:.outline,size:16.5,active:showingOutline,tint:showingOutline ? .rose : .ink)
                            }
                            .accessibilityIdentifier("outline")
                            if hasRoadmapPlace(for:selected) {
                                Button { model.showInRoadmap(selected) } label: { ACCharcoalIcon(glyph:.constellation,size:16.5) }.accessibilityLabel(model.localized("在路线图中的位置"))
                            }
                            if !model.selectedIsReadOnly {
                                Menu {
                                    Button { showingPhotos = true } label: { Label(model.localized("图片"),systemImage:"photo") }
                                    Button { showingFiles = true } label: { Label(model.localized("文件"),systemImage:"folder") }
                                } label: { ACCharcoalIcon(glyph:.photo,size:16.5) }
                                .accessibilityIdentifier("attach")
                            }
                        }
                    }
                    if !model.selectedIsReadOnly {
                        ToolbarItemGroup(placement:.keyboard) {
                            FormatBar()
                        }
                    }
                } else if DocumentKernel.shared.plugin(for: selected)?.role == .media, caps.contains(.findInPage) {
                    ToolbarItem(placement:.topBarTrailing) {
                        Button { pdfFindSignal += 1 } label: { ACCharcoalIcon(glyph:.search,size:16.5) }
                    }
                }
            } else if !model.showingTrash, let module = model.activeModule, module.kind == .pages, model.aiKeyConfigured {
                ToolbarItem(placement:.topBarTrailing) {
                    Button { model.summarizeActiveModule() } label: {
                        ACCharcoalIcon(glyph:.sparkStar,size:16.5,active:model.activeOverlay == .ai,tint:model.activeOverlay == .ai ? .rose : .ink)
                    }
                    .accessibilityLabel(model.localized("AI 总结当前模块"))
                    .accessibilityIdentifier("aiSummarizeModule")
                }
            }
        }
        .sheet(item:activeDetailSheet) { active in
            switch active {
            case .refDrawer:
                JDReferenceDrawer(items:refs,selectedKey:$refDrawerKey,close:{ showRefDrawer = false }) { target in
                    showRefDrawer = false
                    model.open(target)
                }
                .environmentObject(model)
                .presentationDetents([.medium,.large])
            case .backlinks(let pagePath):
                IOSBacklinksDrawer(model:model,path:pagePath,close:{ model.showBacklinks = false })
                    .presentationDetents([.medium,.large])
            case .share(let url):
                ShareSheet(url:url)
            }
        }
        .onChange(of:model.selected?.id) { _,_ in
            if !isTeachingPad { pencilActive = false }
            if showingOutline { showingOutline = false }
            let currentRefs = refs
            if currentRefs.isEmpty { showRefDrawer = false }
            else if !currentRefs.contains(where: { $0.key == refDrawerKey }), let first = currentRefs.first { refDrawerKey = first.key }
        }
        .overlay {
            ImageMenuOverlay(model:model) { url in shareURL = url }
        }
    }
    @ViewBuilder private var content: some View {
        if model.showingTrash { TrashList(model:model) }
        else if let file = model.selected {
            let caps = DocumentKernel.shared.capabilities(for: file)
            if caps.contains(.editableText) {
                HStack(spacing:0) {
                    ZStack {
                        PaperSurface()
                        if let split = model.splitEntry, sizeClass != .compact {
                            SplitPanes(model:model,split:split).ignoresSafeArea(edges:.bottom)
                        } else {
                            VStack(spacing:0) {
                                if model.isDraft { DraftTitleField(model:model) }
                                ZStack {
                                    DocumentKernel.shared.primaryView(for: file, model: model, pdfFindSignal: pdfFindSignal)
                                    if isTeachingPad {
                                        TeachingPencilScrollBridge(
                                            metrics:EditorHost.shared.scrollMetrics,
                                            pagePath:file.relativePath,
                                            vaultRoot:model.index?.root,
                                            active:pencilActive,
                                            clearSignal:pencilClearSignal,
                                            onCanvasScroll:{ y in EditorHost.shared.setScrollTop(y) }
                                        )
                                    }
                                }
                            }.ignoresSafeArea(edges:.bottom)
                        }
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    if sizeClass != .compact, caps.contains(.referenceDrawer), showRefDrawer, !refs.isEmpty {
                        JDReferenceDrawer(items:refs,selectedKey:$refDrawerKey,close:{ withAnimation(ACPaperMotion.sheetPull) { showRefDrawer = false } }) { target in
                            model.open(target)
                        }
                        .environmentObject(model)
                        .frame(width:340)
                        .overlay(alignment:.leading) {
                            Rectangle().fill(Color.ink.opacity(0.09)).frame(width:0.8)
                        }
                        .transition(.asymmetric(
                            insertion:.modifier(
                                active:ACPaperGatefoldModifier(progress:0,edge:.trailing,slideWidth:340),
                                identity:ACPaperGatefoldModifier(progress:1,edge:.trailing,slideWidth:340)
                            ),
                            removal:.modifier(
                                active:ACPaperGatefoldModifier(progress:0,edge:.trailing,slideWidth:340),
                                identity:ACPaperGatefoldModifier(progress:1,edge:.trailing,slideWidth:340)
                            )
                        ))
                    }
                    if sizeClass != .compact, caps.contains(.backlinks), model.showBacklinks {
                        IOSBacklinksDrawer(model:model,path:file.relativePath,close:{
                            withAnimation(ACPaperMotion.sheetPull) { model.showBacklinks = false }
                        })
                        .frame(width:340)
                        .overlay(alignment:.leading) {
                            Rectangle().fill(Color.ink.opacity(0.09)).frame(width:0.8)
                        }
                        .transition(.asymmetric(
                            insertion:.modifier(
                                active:ACPaperGatefoldModifier(progress:0,edge:.trailing,slideWidth:340),
                                identity:ACPaperGatefoldModifier(progress:1,edge:.trailing,slideWidth:340)
                            ),
                            removal:.modifier(
                                active:ACPaperGatefoldModifier(progress:0,edge:.trailing,slideWidth:340),
                                identity:ACPaperGatefoldModifier(progress:1,edge:.trailing,slideWidth:340)
                            )
                        ))
                    }
                }
                .animation(ACPaperMotion.sheetPull,value:showRefDrawer)
                .animation(ACPaperMotion.sheetPull,value:model.showBacklinks)
                .overlay {
                    GeometryReader { geo in
                        let drawerW: CGFloat = sizeClass == .compact ? min(264,round(geo.size.width * 0.76)) : 268
                        ZStack(alignment:.trailing) {
                            if showingOutline {
                                Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08)
                                    .ignoresSafeArea()
                                    .onTapGesture {
                                        withAnimation(ACPaperMotion.sheetPull) { showingOutline = false }
                                    }
                                    .transition(.opacity)

                                OutlineList(model:model,embedPaper:true) {
                                    withAnimation(ACPaperMotion.sheetPull) { showingOutline = false }
                                }
                                .frame(width:drawerW)
                                .frame(maxHeight:.infinity)
                                .overlay(alignment:.leading) {
                                    Rectangle().fill(Color.ink.opacity(0.09)).frame(width:0.8)
                                }
                                .shadow(color:.black.opacity(colorScheme == .dark ? 0.32 : 0.08),radius:16,x:-4,y:0)
                                .offset(x:max(0,outlineDragOffset))
                                .animation(.interactiveSpring(response:0.24,dampingFraction:0.86),value:outlineDragOffset)
                                .gesture(
                                    DragGesture(minimumDistance:8)
                                        .updating($outlineDragOffset) { value, state, _ in
                                            if value.translation.width > 0 {
                                                state = value.translation.width
                                            }
                                        }
                                        .onEnded { value in
                                            if value.translation.width > 56 || value.predictedEndTranslation.width > 110 {
                                                withAnimation(ACPaperMotion.sheetPull) { showingOutline = false }
                                            }
                                        }
                                )
                                .ignoresSafeArea(edges:.bottom)
                                .transition(.asymmetric(
                                    insertion:.modifier(
                                        active:ACPaperGatefoldModifier(progress:0,edge:.trailing,slideWidth:drawerW),
                                        identity:ACPaperGatefoldModifier(progress:1,edge:.trailing,slideWidth:drawerW)
                                    ),
                                    removal:.modifier(
                                        active:ACPaperGatefoldModifier(progress:0,edge:.trailing,slideWidth:drawerW),
                                        identity:ACPaperGatefoldModifier(progress:1,edge:.trailing,slideWidth:drawerW)
                                    )
                                ))
                            }
                        }
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.trailing)
                    }
                    .allowsHitTesting(showingOutline)
                }
                .animation(ACPaperMotion.sheetPull,value:showingOutline)
            } else {
                DocumentKernel.shared.primaryView(for: file, model: model, pdfFindSignal: pdfFindSignal)
            }
        }
        else if let module = model.activeModule, module.kind == .attachments { AttachmentsGrid(model:model,module:module) }
        else if let module = model.activeModule, module.kind == .books { IOSBookLibraryScreen(model:model) }
        else if let module = model.activeModule,
                let home = module.home,
                let file = model.index?.files.first(where: { $0.relativePath == home }),
                let kind = cachedComponentKind(for:file,model:model) {
            switch kind {
            case .roadmap: EditableRoadmap(model:model,file:file).id(file.id)
            case .workspace: EditableWorkspace(model:model,file:file).id(file.id)
            case .cardIndex: EditableCardIndex(model:model,file:file).id(file.id)
            }
        }
        else if let module = model.activeModule { IOSModuleHomeView(model:model,module:module,sheet:$sheet).id(module.id) }
        else { IOSLauncherView(model:model,sheet:$sheet,searching:sizeClass == .compact ? $searching : nil) }
    }
}

struct TabStrip: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:6) {
                ForEach(model.tabs) { tab in
                    let active = tab.id == model.activeTabID
                    let title = model.tabTitle(tab)
                    HStack(spacing:6) {
                        if active {
                            Circle()
                                .fill(Color.acPink)
                                .frame(width:5,height:5)
                        }
                        Text(title)
                            .font(.editorial(13,weight:active ? .semibold : .regular))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Button { model.closeTab(tab.id) } label: {
                            ACCharcoalIcon(glyph:.close,size:10.5,tint:active ? .ink : .muted)
                                .frame(width:30,height:34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                        .accessibilityLabel(model.localized("关闭标签页"))
                    }
                    .foregroundStyle(active ? Color.ink : Color.ink.opacity(0.55))
                    .padding(.leading,12)
                    .padding(.trailing,2)
                    .frame(height:34)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius:9,style:.continuous)
                                .fill(ACPalette.surfaceCard)
                                .overlay(
                                    RoundedRectangle(cornerRadius:9,style:.continuous)
                                        .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.75)
                                )
                                .shadow(color:.black.opacity(0.03),radius:5,y:1)
                        }
                    }
                    .frame(height:42)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        UISelectionFeedbackGenerator().selectionChanged()
                        model.selectTab(tab.id)
                    }
                    .accessibilityIdentifier("tab-" + title)
                }
            }
            .padding(.horizontal,10)
            .padding(.vertical,2)
        }
        .background(Color.rail.opacity(0.75))
        .overlay(alignment:.bottom) {
            Rectangle().fill(Color.ink.opacity(0.08)).frame(height:0.75)
        }
    }
}

struct FormatBar: View {
    private let actions: [String] = ["bold","italic","strike","code","h1","bullet","todo","quote","undo","redo"]

    @ViewBuilder
    private func actionLabel(_ action: String) -> some View {
        switch action {
        case "bold":
            Text("B").font(.editorial(16,weight:.bold))
        case "italic":
            Text("I").font(.editorial(16,weight:.medium)).italic()
        case "strike":
            Text("S").font(.editorial(15.5,weight:.medium)).strikethrough(true,color:Color.ink.opacity(0.85))
        case "code":
            Text("<>").font(ACFont.mono(13.5,weight:.semibold))
        case "h1":
            Text("H1").font(.editorial(14.5,weight:.semibold))
        case "bullet":
            ACCharcoalIcon(glyph:.outline,size:15.5)
        case "todo":
            ACBrushCheckView(size:15,animated:false)
        case "quote":
            Text("\u{201C}").font(.editorial(21,weight:.bold)).offset(y:3)
        case "undo":
            ACCharcoalIcon(glyph:.restore,size:15)
        case "redo":
            ACCharcoalIcon(glyph:.restore,size:15).scaleEffect(x:-1,y:1)
        default:
            EmptyView()
        }
    }

    var body: some View {
        HStack(spacing:4) {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:2) {
                    ForEach(actions,id:\.self) { action in
                        Button { EditorHost.shared.format(action) } label: {
                            actionLabel(action)
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                        .foregroundStyle(Color.ink.opacity(0.88))
                        .accessibilityIdentifier("format-\(action)")
                    }
                }
            }
            ACPerforation(axis:.vertical,color:Color.ink,opacity:0.32)
                .frame(height:22)
            Button { EditorHost.shared.dismissKeyboard() } label: {
                ACCharcoalIcon(glyph:.chevronDown,size:15,tint:.muted)
                    .frame(width:44,height:44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
            .accessibilityIdentifier("hideKeyboard")
        }
    }
}

struct AttachmentPreview: View {
    let file: VaultEntry
    @ObservedObject var model: AppModel
    var pdfFindSignal = 0
    var isSplit = false
    @State private var data: Data?
    @State private var materialized = false
    @State private var loadFailed = false
    @State private var retryToken = 0
    @State private var quickLookURL: URL?
    var body: some View {
        Group {
            if materialized, file.ext == "pdf" { PDFScreen(url:file.url,fragment:isSplit ? "" : model.anchor,findSignal:pdfFindSignal,relativePath:file.relativePath,vaultRoot:model.vaultRoot).ignoresSafeArea(edges:.bottom) }
            else if let data, file.ext == "svg" { SVGScreen(data:data) }
            else if let data, MediaKinds.images.contains(file.ext) {
                ImageScreen(data:data)
                    .toolbar {
                        ToolbarItem(placement:.topBarTrailing) {
                            Button { quickLookURL = file.url } label: { ACCharcoalIcon(glyph:.share,size:16.5) }
                        }
                    }
            } else if materialized {
                QuickLookFileView(url:file.url).ignoresSafeArea(edges:.bottom)
            } else if loadFailed {
                ZStack {
                    PaperSurface()
                    VStack(spacing:16) {
                        ACCutoutArtView(motif:.horizonOrbit,polarity:.whiteOnRose,cornerRadius:16)
                            .frame(width:88,height:88)
                        Button {
                            retryToken += 1
                        } label: {
                            ACCharcoalIcon(glyph:.refresh,size:16.5,tint:.onAccent)
                                .frame(width:46,height:42)
                                .background(
                                    RoundedRectangle(cornerRadius:12,style:.continuous)
                                        .fill(ACPalette.accentFill)
                                )
                                .shadow(color:.black.opacity(0.08),radius:12,y:4)
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.medium))
                        .accessibilityLabel(model.localized("重试"))
                    }
                }
            } else {
                ZStack {
                    PaperSurface()
                    ACSpriteLoopView(kind:.pages,height:84,fps:5.5)
                }
            }
        }
        .quickLookPreview($quickLookURL)
        .task(id:"\(file.id)|\(retryToken)") {
            data = nil
            materialized = false
            loadFailed = false
            if file.ext == "svg" || MediaKinds.images.contains(file.ext) {
                do {
                    data = try await ReaderFiles.data(file.url)
                } catch {
                    if !Task.isCancelled { loadFailed = true }
                }
            } else {
                do {
                    try await ReaderFiles.materialize(file.url)
                    materialized = true
                } catch {
                    if !Task.isCancelled { loadFailed = true }
                }
            }
        }
    }
}

struct TrashList: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ZStack {
            PaperSurface()
            VStack(spacing:0) {
                ACPrintSheetHeader(code:"",title:model.localized("垃圾桶"),collage:.crumpled)

                if !model.trashEntries.isEmpty {
                    HStack {
                        Spacer()
                        Button { model.confirmEmptyTrash() } label: {
                            ACCharcoalIcon(glyph:.trashSlash,size:15.5,tint:.onAccent)
                                .frame(width:42,height:40)
                                .background(
                                    RoundedRectangle(cornerRadius:11,style:.continuous)
                                        .fill(ACPalette.accentFill)
                                )
                                .shadow(color:.black.opacity(0.08),radius:12,y:4)
                                .contentShape(RoundedRectangle(cornerRadius:11,style:.continuous))
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.medium))
                        .accessibilityLabel(model.localized("清空垃圾桶"))
                        .accessibilityIdentifier("emptyTrash")
                    }
                    .padding(.horizontal,16)
                    .padding(.top,10)
                    .padding(.bottom,6)
                }

                if model.trashEntries.isEmpty {
                    VStack(spacing:14) {
                        Spacer()
                        ACSpriteLoopView(kind:.birds,height:112,fps:5.0)
                        Spacer()
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    List(model.trashEntries) { entry in
                        let days = max(1,Int(ceil(entry.expiresAt.timeIntervalSinceNow / 86400)))
                        HStack(spacing:10) {
                            VStack(alignment:.leading,spacing:3) {
                                Text(entry.name)
                                    .font(.editorial(15,weight:.semibold))
                                    .foregroundStyle(Color.ink)
                                    .lineLimit(1)
                                Text(entry.originalRelativePath)
                                    .font(ACFont.tech(10))
                                    .foregroundStyle(Color.ink.opacity(0.50))
                                    .lineLimit(1)
                            }
                            Spacer(minLength:6)
                            ACDateStamp(text:"\(days)d",accent:false,compact:true)
                            Button { model.restoreFromTrash(entry) } label: {
                                ACCharcoalIcon(glyph:.restore,size:14.5)
                                    .frame(width:36,height:36)
                                    .background(
                                        RoundedRectangle(cornerRadius:9,style:.continuous)
                                            .fill(Color.ink.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius:9,style:.continuous)
                                            .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                                    )
                                    .frame(width:44,height:44)
                                    .contentShape(Rectangle())
                            }
                            .padding(-4)
                            .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                            .accessibilityLabel(model.localized("恢复"))
                            .accessibilityIdentifier("restore-" + entry.name)
                        }
                        .padding(13)
                        .background(
                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                .fill(ACPalette.surfaceCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius:12,style:.continuous)
                                .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top:5,leading:16,bottom:5,trailing:16))
                        .swipeActions(edge:.leading,allowsFullSwipe:true) {
                            Button { model.restoreFromTrash(entry) } label: {
                                Label(model.localized("恢复"),systemImage:"arrow.uturn.backward")
                            }
                            .tint(Color.acPink)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
        }
    }
}

struct IOSQuickClipSheet: View {
    @ObservedObject var model: AppModel
    let close: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var inputText = ""
    @State private var targetFolder = ShareClipConstants.inboxFolder
    @State private var clipboardHasURL = false
    @State private var clipboardHasContent = false
    @FocusState private var inputFocused: Bool

    private var moduleChoices: [(folder: String, title: String)] {
        let writable = model.presentModules.filter { $0.kind == .pages && !$0.readOnly && !$0.hidden }
        var result: [(folder: String, title: String)] = []
        if let inbox = writable.first(where: { $0.folder == ShareClipConstants.inboxFolder }) {
            result.append((inbox.folder, inbox.name))
        } else {
            result.append((ShareClipConstants.inboxFolder, ShareClipConstants.inboxFolder))
        }
        for module in writable where module.folder != ShareClipConstants.inboxFolder {
            result.append((module.folder, module.name))
        }
        return result
    }

    private var trimmedInput: String {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PaperSurface()
                VStack(spacing: 0) {
                    ACPrintSheetHeader(code: "", title: model.localized("快捷剪藏"), onClose: close)

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(moduleChoices, id: \.folder) { item in
                                        let selected = targetFolder == item.folder
                                        Button {
                                            targetFolder = item.folder
                                        } label: {
                                            Text(item.title)
                                                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                                                .foregroundStyle(selected ? ACPalette.rawCotton : Color.ink.opacity(0.74))
                                                .lineLimit(1)
                                                .padding(.horizontal, 14)
                                                .frame(height: 34)
                                                .background(
                                                    Capsule(style: .continuous)
                                                        .fill(selected ? ACPalette.mineralIndigoField : Color.ink.opacity(0.05))
                                                )
                                                .frame(minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(ACStampPressStyle(depth: 1.2, haptic: .light))
                                    }
                                }
                                .padding(.horizontal, 18)
                            }

                            TextField(
                                "",
                                text: $inputText,
                                prompt: Text(model.localized("粘贴链接或笔记…")).foregroundColor(Color.ink.opacity(0.32)),
                                axis: .vertical
                            )
                            .lineLimit(4...8)
                            .font(.editorial(15.5, weight: .regular))
                            .foregroundStyle(Color.ink)
                            .focused($inputFocused)
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(ACPalette.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.ink.opacity(0.09), lineWidth: 0.85)
                            )
                            .padding(.horizontal, 18)
                            .accessibilityIdentifier("quickClipField")

                            HStack(spacing: 12) {
                                Button {
                                    pasteFromClipboard()
                                } label: {
                                    ACCharcoalIcon(
                                        glyph: clipboardHasURL ? .link : .clipboard,
                                        size: 16.5,
                                        active: clipboardHasURL,
                                        tint: clipboardHasURL ? .rose : .ink
                                    )
                                    .frame(width: 44, height: 44)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(ACPalette.surfaceCard)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(clipboardHasURL ? Color.acPink.opacity(0.38) : Color.ink.opacity(0.09), lineWidth: 0.85)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(ACStampPressStyle(depth: 1.5, haptic: .light))
                                .disabled(!clipboardHasContent)
                                .opacity(clipboardHasContent ? 1 : 0.4)
                                .accessibilityLabel(model.localized("粘贴"))
                                .accessibilityIdentifier("quickClipPaste")

                                Button {
                                    submit()
                                } label: {
                                    HStack(spacing: 8) {
                                        ACCharcoalIcon(glyph: .inboxTray, size: 15, tint: .onAccent)
                                        Text(model.localized("剪藏"))
                                            .font(ACFont.tech(12.5, weight: .semibold))
                                            .tracking(0.6)
                                    }
                                    .foregroundStyle(ACPalette.onAccent)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(ACPalette.accentFill)
                                    )
                                    .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(ACStampPressStyle(depth: 1.5, haptic: .medium))
                                .disabled(trimmedInput.isEmpty)
                                .opacity(trimmedInput.isEmpty ? 0.45 : 1)
                                .accessibilityIdentifier("quickClipSubmit")
                            }
                            .padding(.horizontal, 18)
                        }
                        .padding(.top, 14)
                        .padding(.bottom, 18)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(model.localized("完成")) {
                        inputFocused = false
                    }
                    .font(ACFont.tech(12, weight: .bold))
                    .foregroundStyle(Color.acPink)
                }
            }
        }
        .onAppear {
            refreshClipboardState()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshClipboardState()
            }
        }
    }

    private func refreshClipboardState() {
        clipboardHasURL = UIPasteboard.general.hasURLs
        clipboardHasContent = UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings
    }

    private func pasteFromClipboard() {
        if let url = UIPasteboard.general.url?.absoluteString, !url.isEmpty {
            inputText = url
        } else if let str = UIPasteboard.general.string, !str.isEmpty {
            inputText = str
        }
    }

    private func submit() {
        guard !trimmedInput.isEmpty else { return }
        model.clipInput(trimmedInput, folder: targetFolder)
        close()
    }
}

struct RenameSheet: View {
    @ObservedObject var model: AppModel
    let entry: VaultEntry
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        NavigationStack {
            ZStack {
                PaperSurface()
                VStack(alignment:.leading,spacing:18) {
                    ACPrintSheetHeader(code:"",title:model.localized("重命名"),collage:.nibPen) {
                        dismiss()
                    }
                    VStack(alignment:.leading,spacing:12) {
                        TextField(model.localized("名称"),text:$name)
                            .font(.editorial(16,weight:.regular))
                            .foregroundStyle(Color.ink)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .padding(.horizontal,14)
                            .padding(.vertical,12)
                            .background(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .fill(ACPalette.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius:12,style:.continuous)
                                    .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.85)
                            )
                            .accessibilityIdentifier("renameField")

                        Button {
                            model.finishRenaming(entry.relativePath,to:name)
                            dismiss()
                        } label: {
                            Text(model.localized("好"))
                                .font(ACFont.tech(12.5,weight:.semibold))
                                .tracking(0.6)
                                .foregroundStyle(ACPalette.onAccent)
                                .frame(maxWidth:.infinity)
                                .padding(.vertical,13)
                                .background(
                                    RoundedRectangle(cornerRadius:12,style:.continuous)
                                        .fill(ACPalette.accentFill)
                                )
                                .shadow(color:.black.opacity(0.08),radius:12,y:4)
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.medium))
                        .disabled(name.isEmpty)
                        .opacity(name.isEmpty ? 0.45 : 1)
                        .padding(.top,4)
                        .accessibilityIdentifier("renameDone")
                    }
                    .padding(.horizontal,16)
                    Spacer()
                }
            }
            .toolbar(.hidden,for:.navigationBar)
        }
        .onAppear { name = entry.ext == "md" ? String(entry.name.dropLast(3)) : entry.name; model.renamingPath = entry.relativePath }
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
            ZStack {
                PaperSurface()
                VStack(spacing:0) {
                    ACPrintSheetHeader(code:"",title:model.localized("移动到"),collage:.arrowScrap) {
                        dismiss()
                    }
                    ScrollView {
                        VStack(spacing:8) {
                            ForEach(folders,id:\.self) { folder in
                                Button {
                                    model.movePage(entry.relativePath,to:PageDropTarget(folder:folder))
                                    dismiss()
                                } label: {
                                    HStack(spacing:10) {
                                        ACCharcoalIcon(glyph:.folder,size:15.5,active:folder.isEmpty,tint:.rose)
                                        Text(folder.isEmpty ? model.localized("顶层") : folder)
                                            .font(.editorial(14.5,weight:.medium))
                                            .foregroundStyle(Color.ink)
                                            .lineLimit(1)
                                        Spacer()
                                        ACCharcoalIcon(glyph:.chevronRight,size:11.5,tint:.muted)
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,12)
                                    .background(
                                        RoundedRectangle(cornerRadius:12,style:.continuous)
                                            .fill(ACPalette.surfaceCard)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius:12,style:.continuous)
                                            .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.85)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                                }
                                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                                .accessibilityIdentifier("moveTo-" + folder)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .toolbar(.hidden,for:.navigationBar)
        }
    }
}

struct DraftTitleField: View {
    @ObservedObject var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @FocusState private var focused: Bool
    var body: some View {
        TextField("",text:$model.draftTitle,prompt:Text(model.localized("新建页面")).foregroundColor(Color.primary.opacity(0.25)))
            .font(.editorial(sizeClass == .compact ? 26 : 34,weight:.medium))
            .tracking(-0.4)
            .foregroundStyle(Color.ink)
            .focused($focused).submitLabel(.next)
            .accessibilityIdentifier("draftTitle")
            .onSubmit { focused = false; model.editorFocus?() }
            .onChange(of:focused) { _,isFocused in if !isFocused { model.draftTitleEnded() } }
            .padding(.horizontal,sizeClass == .compact ? 22 : 36)
            .padding(.top,sizeClass == .compact ? 16 : 24)
            .padding(.bottom,4)
            .frame(maxWidth:840,alignment:.leading).frame(maxWidth:.infinity)
            .onAppear { focused = true }
    }
}

struct SplitPanes: View {
    @ObservedObject var model: AppModel
    let split: VaultEntry
    @State private var dragStart: CGFloat?
    @State private var dragFraction: CGFloat?
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            if width <= 14 {
                VStack(spacing:0) {
                    if model.isDraft { DraftTitleField(model:model) }
                    EditorWebView(model:model)
                }
            } else {
                let usable = width - 14
                let minPane = min(200,usable * 0.4)
                let fraction = dragFraction ?? model.splitFraction
                let divider = max(minPane,min(usable - minPane,usable * fraction))
                let primaryWidth = max(0,model.splitOnLeft ? usable - divider : divider)
                let handleCenterX = divider + 7
                ZStack(alignment:.leading) {
                    HStack(spacing:0) {
                        VStack(spacing:0) {
                            if model.isDraft { DraftTitleField(model:model) }
                            EditorWebView(model:model)
                        }
                        .environment(\.layoutDirection,.leftToRight)
                        .frame(width:primaryWidth)
                        handleVisual
                        splitPane.environment(\.layoutDirection,.leftToRight)
                    }
                    .environment(\.layoutDirection,model.splitOnLeft ? .rightToLeft : .leftToRight)

                    Color.clear
                        .frame(width:44)
                        .frame(maxHeight:.infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global).onChanged { drag in
                            guard usable > 0 else { return }
                            let origin = dragStart ?? divider; dragStart = origin
                            dragFraction = min(max((origin + drag.translation.width) / usable,0.2),0.8)
                        }.onEnded { _ in
                            if let final = dragFraction { model.splitFraction = final }
                            dragStart = nil
                            dragFraction = nil
                        })
                        .onTapGesture(count:2) {
                            dragFraction = nil
                            model.splitFraction = 0.5
                        }
                        .offset(x:handleCenterX - 22)
                        .accessibilityIdentifier("splitDivider")
                }
            }
        }
    }
    private var handleVisual: some View {
        ZStack {
            Rectangle()
                .fill(Color.ink.opacity(0.08))
                .frame(width:0.8)
            Capsule(style:.continuous)
                .fill(Color.ink.opacity(0.18))
                .frame(width:3,height:28)
        }
        .frame(width:14).frame(maxHeight:.infinity)
        .allowsHitTesting(false)
    }
    private var splitPane: some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                Text((split.name as NSString).deletingPathExtension)
                    .font(.editorial(13.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Spacer()
                Button { model.swapSplitSides() } label: {
                    ACCharcoalIcon(glyph:.swap,size:15)
                        .frame(width:40,height:40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("左右互换"))
                .accessibilityIdentifier("swapSplit")
                Button { model.closeSplit() } label: {
                    ACCharcoalIcon(glyph:.close,size:11.5)
                        .frame(width:26,height:26)
                        .background(Circle().fill(Color.ink.opacity(0.06)))
                        .frame(width:40,height:40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("关闭分屏"))
                .accessibilityIdentifier("closeSplit")
            }
            .padding(.leading,14)
            .padding(.trailing,4)
            .frame(height:42)
            .background(Color.rail.opacity(0.75))
            .overlay(alignment:.bottom) {
                Rectangle().fill(Color.ink.opacity(0.08)).frame(height:0.75)
            }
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
    @MainActor private static var activeTask: Task<Void, Never>?

    @MainActor static func start(root: URL, refresh: @escaping @MainActor () -> Void) {
        activeTask?.cancel()
        activeTask = Task.detached(priority:.utility) {
            var last = -1, quiet = 0
            while quiet < 60, !Task.isCancelled {
                let waiting = requestMissing(root:root)
                PerfLog.mark("iCloud pages still downloading: \(waiting)")
                if waiting != last {
                    if last >= 0 { await MainActor.run { refresh() } }
                    last = waiting
                    quiet = 0
                } else {
                    quiet += 1
                }
                if waiting == 0 { return }
                do {
                    try await Task.sleep(for:.seconds(5))
                } catch {
                    return
                }
            }
        }
    }

    @MainActor static func stop() {
        activeTask?.cancel()
        activeTask = nil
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
