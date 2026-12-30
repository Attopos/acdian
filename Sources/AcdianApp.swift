import SwiftUI
import AppKit

@main struct AcdianApp: App {
    @StateObject private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    init() {
        if CommandLine.arguments.contains("--smoke-test") {
            _ = AppLanguage.english.localized("好")
            _ = AppLanguage.spanish.localized("目录")
            ACFontRegistration.registerBundledFontsIfNeeded()
            _ = Font.editorial(16, weight: .regular)
            _ = Font.editorial(34, weight: .semibold)
            for glyph in ACCharcoalGlyph.allCases {
                _ = ACCharcoalPenRenderer.image(glyph: glyph, pointSize: 16, lineWidth: 1.65, dark: false, active: false, hovered: false, tint: .ink)
                _ = ACCharcoalPenRenderer.image(glyph: glyph, pointSize: 16, lineWidth: 1.65, dark: true, active: true, hovered: true, tint: .rose)
            }
            for motif in ACCutoutMotif.allCases {
                _ = ACCutoutRenderer.image(motif: motif, polarity: .roseOnWhite, pointSize: CGSize(width: 48, height: 48), dark: false)
                _ = ACCutoutRenderer.image(motif: motif, polarity: .whiteOnRose, pointSize: CGSize(width: 48, height: 48), dark: true)
            }
            exit(0)
        }
        DocumentKernel.registerPlatformDefaults()
    }
    var body: some Scene {
        WindowGroup("ACdian") {
            ContentView()
                .environmentObject(model)
                .onAppear { delegate.model = model; DispatchQueue.main.async { delegate.configureWindow() } }
                .onOpenURL { url in model.handleIncomingAppURL(url) }
        }.defaultSize(width:1260,height:840).windowStyle(.hiddenTitleBar).commands {
            CommandGroup(replacing:.newItem) {
                Button(model.localized("新建页面")) { model.newPageFromEditor() }.keyboardShortcut("n")
                Button(model.localized("跳转到页面…")) { model.showingSearch = false; model.showingJump = true }.keyboardShortcut("o")
                Button(model.localized("快捷剪藏")) { model.showingClip.toggle() }.keyboardShortcut("v",modifiers:[.command,.shift])
            }
            let inSplit = model.splitFocused && model.splitEntry != nil && model.selected != nil
            let focusedEntry = inSplit ? model.splitEntry : model.selected
            let focusedReadOnly = inSplit ? model.isReadOnly(model.splitEntry?.relativePath ?? "") : model.selectedIsReadOnly
            let hasAnyMarkdown = model.selected?.ext == "md" || model.splitEntry?.ext == "md"
            let canFindInFocusedEntry = DocumentKernel.shared.capabilities(for: focusedEntry).contains(.findInPage)
                || (focusedEntry.map { AppModel.textExtensions.contains($0.ext) } ?? false)
            let canFindInPage = model.showingTrash
                || (model.selected == nil && !model.showingMarket)
                || canFindInFocusedEntry
            CommandGroup(replacing:.saveItem) {
                Button(model.localized("关闭标签页")) {
                    if model.selected == nil && !model.tabs.isEmpty {
                        let target = model.activeTabID.flatMap { id in model.tabs.contains(where: { $0.id == id }) ? id : nil } ?? model.tabs.last?.id
                        if let target { model.closeTab(target) }
                    } else {
                        model.closeCurrentTab()
                    }
                }.keyboardShortcut("w")
                Button(model.localized("保存页面")) { model.saveFromEditor() }.keyboardShortcut("s").disabled(!hasAnyMarkdown)
                Button(model.localized("重新载入文件")) { model.reload() }.disabled(model.persistedPage == nil)
            }
            CommandGroup(after:.textEditing) {
                Button(model.localized("在页面中查找")) { model.findInPage(replace:false) }.keyboardShortcut("f").disabled(!canFindInPage)
                Button(model.localized("查找并替换")) { model.findInPage(replace:true) }.keyboardShortcut("f",modifiers:[.command,.option]).disabled(focusedEntry?.ext != "md")
                Button(model.localized("搜索全部页面")) { model.showingJump = false; model.showingSearch = true }.keyboardShortcut("f",modifiers:[.command,.shift])
                Button(model.localized("添加批注")) { NotificationCenter.default.post(name:Notification.Name("acdianStartComment"),object:nil) }.keyboardShortcut("l").disabled(focusedEntry?.ext != "md")
                Button(model.localized("问 DeepSeek")) { NotificationCenter.default.post(name:Notification.Name("acdianAskAI"),object:nil) }.keyboardShortcut("e").disabled(focusedEntry?.ext != "md")
                Button(model.localized("插入附件…")) {
                    if inSplit { SplitEditorHost.shared.importAttachment() } else { model.importAttachment() }
                }.keyboardShortcut("i",modifiers:[.command,.shift]).disabled(focusedEntry?.ext != "md" || focusedReadOnly)
            }
            CommandMenu(model.localized("视图")) {
                Button(model.localized("显示或隐藏侧边栏")) { model.toggleSidebarPinned() }.keyboardShortcut("\\",modifiers:[.command])
                Button(model.localized(model.focusMode ? "退出沉浸模式" : "沉浸阅读模式")) { model.toggleFocusMode() }.keyboardShortcut("\\",modifiers:[.command,.shift])
                Picker(model.localized("外观"),selection:$model.appearance) { ForEach(AppAppearance.allCases) { Text(model.localized($0.title)).tag($0) } }
                Divider()
                Button(model.localized("显示或隐藏目录")) { model.showOutline.toggle() }.keyboardShortcut("l",modifiers:[.command,.shift])
                Button(model.localized("显示或隐藏反向链接")) { withAnimation(ACPaperMotion.sheetPull) { model.showBacklinks.toggle() } }.keyboardShortcut("b",modifiers:[.command,.shift]).disabled(model.selected?.ext != "md")
                Button(model.localized(model.widePage ? "标准页宽" : "宽版页面")) { model.toggleWidePage() }.keyboardShortcut("w",modifiers:[.command,.option])
                Divider()
                Button(model.localized("增大字号")) { model.zoomIn() }.keyboardShortcut("=",modifiers:[.command])
                Button(model.localized("减小字号")) { model.zoomOut() }.keyboardShortcut("-",modifiers:[.command])
                Button(model.localized("实际大小")) { model.resetZoom() }.keyboardShortcut("0",modifiers:[.command])
                Divider()
                Button(model.localized("恢复本页之前的评论")) { model.restoreEarlierComments() }.disabled(model.selected?.ext != "md" || model.isDraft)
                Button(model.localized("刷新页面")) { model.refresh() }.keyboardShortcut("r")
                Button(model.localized("所有页面")) { model.goHome() }.keyboardShortcut("a",modifiers:[.command,.shift])
                Divider()
                Button(model.localized("后退")) { model.goBack() }.keyboardShortcut("[").disabled(model.backHistory.isEmpty)
                Button(model.localized("前进")) { model.goForward() }.keyboardShortcut("]").disabled(model.forwardHistory.isEmpty)
            }
            CommandGroup(replacing:.appInfo) { Button(model.localized("关于 ACdian")) { NSApp.orderFrontStandardAboutPanel(options:[.applicationName:"ACdian",.applicationVersion:(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.10.1"),.credits:NSAttributedString(string:model.localized("本地 Markdown 阅读器"))]) } }
        }
        Settings {
            SettingsPanel(onClose:{ NSApp.keyWindow?.close() },showCloseButton:false)
                .environmentObject(model)
                .frame(width:640,height:480)
                .background(PaperSurface())
        }
    }
}
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    weak var model: AppModel? {
        didSet { flushPendingOpenURLs() }
    }
    private var pendingOpenURLs: [URL] = []
    private var closePending = false
    private var closeApproved = false
    private var terminationPending = false
    private var lastWindowCloseApproved = false
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard model != nil else {
            pendingOpenURLs.append(contentsOf: urls)
            return
        }
        routeIncomingURLs(urls)
    }
    private func flushPendingOpenURLs() {
        guard model != nil, !pendingOpenURLs.isEmpty else { return }
        let queued = pendingOpenURLs
        pendingOpenURLs.removeAll()
        routeIncomingURLs(queued)
    }
    private func routeIncomingURLs(_ urls: [URL]) {
        guard let model else { return }
        for url in urls {
            model.handleIncomingAppURL(url)
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.4) { [weak self] in
            let host = LiveEditorHost.shared
            if host.model == nil { host.model = self?.model }
        }
        NSEvent.addLocalMonitorForEvents(matching:[.leftMouseUp,.leftMouseDown,.keyDown]) { [weak self] event in
            if let model = self?.model, model.sidebarDrop != nil || model.draggingPath != nil { DispatchQueue.main.async { model.setSidebarDrop(nil); model.draggingPath = nil } }
            if event.type == .keyDown,
               let model = self?.model,
               event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               event.charactersIgnoringModifiers?.lowercased() == "v",
               Self.shouldInterceptHomePaste(model: model) {
                if Self.performHomePasteClip(model: model) {
                    return nil
                }
            }
            return event
        }
        NSApp.appearance = model?.appearance.nsAppearance ?? AppAppearance(rawValue:UserDefaults.standard.string(forKey:"appAppearance") ?? "")?.nsAppearance; AppIconStyle.stored().apply(); AppDelegate.syncSystemLanguage(AppLanguage.stored()); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps:true) }
    private static func shouldInterceptHomePaste(model: AppModel) -> Bool {
        guard model.selected == nil,
              model.activeOverlay == nil,
              !BlindBoxOverlayState.shared.isOpen,
              !model.showingTrash,
              !model.showingMarket,
              !model.editingStickers else {
            return false
        }
        guard let window = NSApp.keyWindow, window.sheets.isEmpty else { return false }
        if let responder = window.firstResponder {
            if responder is NSText || responder is NSTextView { return false }
            let typeName = String(describing: type(of: responder))
            if typeName.contains("WKWebView") || typeName.contains("WKContentView") || typeName.contains("TextField") {
                return false
            }
        }
        return true
    }

    private static func performHomePasteClip(model: AppModel) -> Bool {
        let pb = NSPasteboard.general
        let folder = model.defaultClipTargetFolder
        if let fileURLs = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !fileURLs.isEmpty {
            model.clipDroppedURLs(fileURLs, folder: folder)
            return true
        }
        if let text = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            model.clipInput(text, folder: folder)
            return true
        }
        return false
    }

    private static func snapshotAll(_ model: AppModel, done: @escaping () -> Void, onFailure: (() -> Void)? = nil) {
        model.withEditorSnapshot(done,onFailure:onFailure)
    }
    static func syncSystemLanguage(_ language: AppLanguage) { UserDefaults.standard.set([language.rawValue],forKey:"AppleLanguages") }
    static func switchLanguage(to language: AppLanguage, model: AppModel) {
        guard language != model.language else { return }
        snapshotAll(model,done:{
            guard model.leavePage(), model.saveSplit(), model.splitTitleEditEnded() else { return }
            model.language = language
            syncSystemLanguage(language)
            UserDefaults.standard.synchronize()
            let script = "for i in $(seq 1 150); do kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null || { /usr/bin/open \"$0\"; exit 0; }; sleep 0.2; done"
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath:"/bin/sh")
            helper.arguments = ["-c",script,Bundle.main.bundlePath]
            guard (try? helper.run()) != nil else { return }
            NSApp.terminate(nil)
        })
    }
    func applicationDidBecomeActive(_ notification: Notification) { model?.refreshTrash() }
    func applicationWillResignActive(_ notification: Notification) {
        DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model?.index?.root)
    }
    func applicationWillTerminate(_ notification: Notification) {
        DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model?.index?.root)
    }
    func configureWindow() {
        for window in NSApp.windows where window.canBecomeMain && window.identifier?.rawValue.localizedCaseInsensitiveContains("settings") != true {
            window.delegate = self; window.title = "ACdian"; window.titleVisibility = .hidden
            window.backgroundColor = NSColor(name:nil) {
                $0.bestMatch(from:[.darkAqua,.aqua]) == .aqua
                    ? NSColor(red:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2,alpha:1)
                    : NSColor(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2,alpha:1)
            }
            window.isMovableByWindowBackground = true; window.tabbingMode = .disallowed
            window.setFrameAutosaveName("ACdianMainWindow")
            window.toolbar = nil
            positionTrafficLights(in:window)
        }
    }
    private func positionTrafficLights(in window: NSWindow) {
        let buttons: [NSWindow.ButtonType] = [.closeButton,.miniaturizeButton,.zoomButton]
        guard let close = window.standardWindowButton(.closeButton), let titlebar = close.superview else { return }
        let y = max(0,titlebar.bounds.height - TabStrip.height / 2 - close.frame.height / 2)
        for (index, kind) in buttons.enumerated() {
            guard let button = window.standardWindowButton(kind) else { continue }
            button.setFrameOrigin(NSPoint(x:14 + CGFloat(index) * 20,y:y))
        }
    }
    func windowDidResize(_ notification: Notification) {
        if let window = notification.object as? NSWindow { positionTrafficLights(in:window) }
    }
    func windowDidBecomeKey(_ notification: Notification) {
        if let window = notification.object as? NSWindow { positionTrafficLights(in:window) }
    }
    func windowDidEnterFullScreen(_ notification: Notification) { model?.fullScreen = true }
    func windowDidExitFullScreen(_ notification: Notification) {
        model?.fullScreen = false
        if model?.focusMode == true { model?.setFocusMode(false,toggleWindow:false) }
        if let window = notification.object as? NSWindow { DispatchQueue.main.async { self.positionTrafficLights(in:window) } }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if closeApproved { return true }
        guard sender.attachedSheet == nil else { return false }
        guard let model else { return true }
        guard !closePending, !terminationPending else { return false }
        closePending = true
        DispatchQueue.main.async { [weak self, weak sender] in
            guard let self else { return }
            Self.snapshotAll(model,done:{
                self.closePending = false
                guard let sender, sender.attachedSheet == nil, model.leavePage(), model.saveSplit(), model.splitTitleEditEnded() else { return }
                let isLastMain = NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }.count <= 1
                self.lastWindowCloseApproved = isLastMain
                self.closeApproved = true; sender.close(); self.closeApproved = false
                if isLastMain {
                    DispatchQueue.main.async { self.lastWindowCloseApproved = false }
                }
            },onFailure:{ self.closePending = false })
        }
        return false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if lastWindowCloseApproved {
            lastWindowCloseApproved = false
            DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model?.index?.root)
            return .terminateNow
        }
        guard let model else {
            DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: nil)
            return .terminateNow
        }
        guard !terminationPending, !closePending else { return .terminateCancel }
        terminationPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { NSApp.reply(toApplicationShouldTerminate:false); return }
            Self.snapshotAll(model,done:{
                self.terminationPending = false
                let saved = model.leavePage() && model.saveSplit() && model.splitTitleEditEnded()
                if saved {
                    DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: model.index?.root)
                }
                NSApp.reply(toApplicationShouldTerminate:saved)
            },onFailure:{
                self.terminationPending = false
                NSApp.reply(toApplicationShouldTerminate:false)
            })
        }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
