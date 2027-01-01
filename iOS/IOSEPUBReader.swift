import SwiftUI
import UIKit
import WebKit
import Metal

private func readerRGBComponents(hex: String) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
    var s = hex.trimmingCharacters(in:.whitespacesAndNewlines)
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let val = UInt32(s,radix:16) else { return (1, 1, 1) }
    return (
        CGFloat((val >> 16) & 0xFF) / 255.0,
        CGFloat((val >> 8) & 0xFF) / 255.0,
        CGFloat(val & 0xFF) / 255.0
    )
}

private func readerUIColor(hex: String) -> UIColor {
    let c = readerRGBComponents(hex:hex)
    return UIColor(red:c.r,green:c.g,blue:c.b,alpha:1)
}

private func readerColor(hex: String) -> Color {
    let c = readerRGBComponents(hex:hex)
    return Color(red:Double(c.r),green:Double(c.g),blue:Double(c.b))
}

private func readerPaperRGB(hex: String) -> SIMD3<Float> {
    let c = readerRGBComponents(hex:hex)
    return SIMD3<Float>(Float(c.r),Float(c.g),Float(c.b))
}

final class IOSEPUBNativeWebView: WKWebView, UIEditMenuInteractionDelegate {
    var highlightActionTitle = "Highlight"
    var copyActionTitle = "Copy"
    var deleteHighlightActionTitle = "Delete"
    var onHighlightAction: (() -> Void)?
    var onDeleteHighlightAction: ((String) -> Void)?
    private var highlightEditMenu: UIEditMenuInteraction?
    private var activeHighlightMenu: (id: String, text: String)?
    private var highlightMenuDismissedAt: CFTimeInterval = 0

    var isHighlightMenuActiveOrRecent: Bool {
        activeHighlightMenu != nil || (CACurrentMediaTime() - highlightMenuDismissedAt) < 0.28
    }

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame:frame,configuration:configuration)
        let interaction = UIEditMenuInteraction(delegate:self)
        addInteraction(interaction)
        self.highlightEditMenu = interaction
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    func presentHighlightMenu(id: String, text: String, at point: CGPoint) {
        activeHighlightMenu = (id, text)
        let clampedX = min(max(24,point.x),max(24,bounds.width - 24))
        let clampedY = min(max(44,point.y),max(44,bounds.height - 44))
        let config = UIEditMenuConfiguration(identifier:id as NSString,sourcePoint:CGPoint(x:clampedX,y:clampedY))
        highlightEditMenu?.presentEditMenu(with:config)
    }

    func dismissHighlightMenu() {
        if activeHighlightMenu != nil {
            highlightMenuDismissedAt = CACurrentMediaTime()
        }
        activeHighlightMenu = nil
        highlightEditMenu?.dismissMenu()
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let hl = activeHighlightMenu else { return nil }
        let copyAction = UIAction(title:copyActionTitle,image:UIImage(systemName:"doc.on.doc")) { [weak self] _ in
            if !hl.text.isEmpty { UIPasteboard.general.string = hl.text }
            UIImpactFeedbackGenerator(style:.light).impactOccurred()
            self?.activeHighlightMenu = nil
        }
        let deleteAction = UIAction(title:deleteHighlightActionTitle,image:UIImage(systemName:"trash"),attributes:.destructive) { [weak self] _ in
            UIImpactFeedbackGenerator(style:.medium).impactOccurred()
            self?.onDeleteHighlightAction?(hl.id)
            self?.activeHighlightMenu = nil
        }
        return UIMenu(children:[copyAction,deleteAction])
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration, animator: any UIEditMenuInteractionAnimating) {
        activeHighlightMenu = nil
        highlightMenuDismissedAt = CACurrentMediaTime()
    }

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with:builder)
        guard builder.system == .context else { return }
        let cmd = UICommand(
            title:highlightActionTitle,
            image:UIImage(systemName:"highlighter"),
            action:#selector(acdianTriggerHighlight)
        )
        let menu = UIMenu(title:"",options:.displayInline,children:[cmd])
        builder.insertChild(menu,atStartOfMenu:.standardEdit)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(acdianTriggerHighlight) { return true }
        return super.canPerformAction(action,withSender:sender)
    }

    @objc private func acdianTriggerHighlight() {
        onHighlightAction?()
    }
}

final class IOSEPUBShortTapGestureRecognizer: UITapGestureRecognizer {
    private var touchBeganTime: CFTimeInterval = 0
    private var touchBeganPoint: CGPoint = .zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if touches.count == 1, let t = touches.first {
            touchBeganTime = CACurrentMediaTime()
            touchBeganPoint = t.location(in:view)
        }
        super.touchesBegan(touches,with:event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first {
            let p = t.location(in:view)
            let dx = p.x - touchBeganPoint.x
            let dy = p.y - touchBeganPoint.y
            if dx * dx + dy * dy > 100 {
                state = .failed
                return
            }
        }
        super.touchesMoved(touches,with:event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if CACurrentMediaTime() - touchBeganTime > 0.28 {
            state = .failed
            return
        }
        super.touchesEnded(touches,with:event)
    }

    override func reset() {
        touchBeganTime = 0
        touchBeganPoint = .zero
        super.reset()
    }
}

final class IOSEPUBPagePanGestureRecognizer: UIPanGestureRecognizer {
    private(set) var touchBeganTime: CFTimeInterval = 0

    var holdDuration: CFTimeInterval {
        touchBeganTime > 0 ? (CACurrentMediaTime() - touchBeganTime) : 0
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if touches.count == 1 {
            touchBeganTime = CACurrentMediaTime()
        }
        super.touchesBegan(touches,with:event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible && holdDuration >= 0.22 {
            state = .failed
            return
        }
        super.touchesMoved(touches,with:event)
    }

    override func reset() {
        touchBeganTime = 0
        super.reset()
    }
}

final class IOSEPUBHostView: UIView {
    let webView: IOSEPUBNativeWebView
    let curlView: EPUBPageCurlView
    var onSafeAreaChanged: ((CGFloat, CGFloat, CGFloat, CGFloat) -> Void)?
    var onBoundsChange: (() -> Void)?
    private var lastSafeTop: CGFloat = -1
    private var lastSafeBot: CGFloat = -1
    private var lastSafeLeft: CGFloat = -1
    private var lastSafeRight: CGFloat = -1
    private var lastBoundsSize: CGSize = .zero

    init(configuration: WKWebViewConfiguration) {
        self.webView = IOSEPUBNativeWebView(frame:.zero,configuration:configuration)
        self.curlView = EPUBPageCurlView(frame:.zero)
        super.init(frame:.zero)
        webView.isOpaque = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        webView.isFindInteractionEnabled = true
        webView.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        curlView.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        addSubview(webView)
        addSubview(curlView)
    }

    func applyBackgroundColor(_ color: UIColor) {
        backgroundColor = color
        webView.isOpaque = true
        webView.backgroundColor = color
        webView.scrollView.backgroundColor = color
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let changed = abs(bounds.width - lastBoundsSize.width) > 1 || abs(bounds.height - lastBoundsSize.height) > 1
        if changed && lastBoundsSize != .zero {
            onBoundsChange?()
        }
        lastBoundsSize = bounds.size
        webView.frame = bounds
        curlView.frame = bounds
        notifySafeAreaIfNeeded()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        notifySafeAreaIfNeeded()
    }

    private func notifySafeAreaIfNeeded() {
        let top = safeAreaInsets.top
        let bot = safeAreaInsets.bottom
        let left = safeAreaInsets.left
        let right = safeAreaInsets.right
        if abs(top - lastSafeTop) > 0.5
            || abs(bot - lastSafeBot) > 0.5
            || abs(left - lastSafeLeft) > 0.5
            || abs(right - lastSafeRight) > 0.5 {
            lastSafeTop = top
            lastSafeBot = bot
            lastSafeLeft = left
            lastSafeRight = right
            onSafeAreaChanged?(top,bot,left,right)
        }
    }
}

struct IOSEPUBWebView: UIViewRepresentable {
    let book: EPUBBook
    let initialAnchor: SemanticAnchor?
    let initialFraction: Double
    let initialHighlights: [EPUBHighlight]
    let initialHighlightID: String?
    let jumpSignal: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)
    let remoteAnchorJumpSignal: (id: Int, anchor: SemanticAnchor?, fraction: Double?)
    let searchJumpSignal: (id: Int, chapterIndex: Int, matchQuote: String, matchPrefix: String, textOffset: Int)
    let highlightsJSON: String
    let uiLabels: [String:String]
    let prefs: EPUBPreferences
    let systemDark: Bool
    let accentHex: String
    let showChrome: Bool
    let fontRevision: Int
    let findSignal: Int
    let onReady: () -> Void
    let onMetrics: (Int, Int, Int, Double, SemanticAnchor?, Bool) -> Void
    let onToggleChrome: () -> Void
    let onInternalJump: (Int, Double) -> Void
    let onHighlightTap: (String, String) -> Void
    let onHighlightAdd: (String?, String, String, Int, Int, Int, String, Int, String, EPUBHighlightColor, String) -> Void
    let onHighlightDelete: (String) -> Void

    static func resolvedInitialSafeArea() -> (top: Int, bottom: Int, left: Int, right: Int) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let win = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first else {
            return (0, 0, 0, 0)
        }
        let insets = win.safeAreaInsets
        return (
            Int(insets.top.rounded()),
            Int(insets.bottom.rounded()),
            Int(insets.left.rounded()),
            Int(insets.right.rounded())
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent:self) }

    func makeUIView(context: Context) -> IOSEPUBHostView {
        let config = WKWebViewConfiguration()
        let handler = EPUBSchemeHandler()
        let initSafe = Self.resolvedInitialSafeArea()
        let bgHex = prefs.theme.palette(systemDark:systemDark).bg
        let bgColor = readerUIColor(hex:bgHex)
        handler.book = book
        handler.bookRoot = book.sourceURL
        handler.prefs = prefs
        handler.systemDark = systemDark
        handler.accentHex = accentHex
        handler.bookTitle = book.title
        handler.uiLabels = uiLabels
        handler.initialAnchor = initialAnchor
        handler.initialFraction = initialFraction
        handler.initialHighlights = initialHighlights
        handler.initialHighlightID = initialHighlightID
        handler.initialChromeVisible = showChrome
        handler.initialSafeTop = initSafe.top
        handler.initialSafeBot = initSafe.bottom
        handler.initialSafeLeft = initSafe.left
        handler.initialSafeRight = initSafe.right
        context.coordinator.schemeHandler = handler
        context.coordinator.lastPushedSafeArea = initSafe
        context.coordinator.lastThemeBgHex = bgHex
        config.setURLSchemeHandler(handler,forURLScheme:"acdian-epub")
        config.userContentController.add(WeakScriptMessageHandler(context.coordinator),name:"acdianEpub")

        let host = IOSEPUBHostView(configuration:config)
        host.applyBackgroundColor(bgColor)
        host.webView.highlightActionTitle = uiLabels["highlight"] ?? "Highlight"
        host.webView.copyActionTitle = uiLabels["copy"] ?? "Copy"
        host.webView.deleteHighlightActionTitle = uiLabels["delete"] ?? "Delete"
        host.webView.onHighlightAction = { [weak wv = host.webView] in
            wv?.evaluateJavaScript("window.acdianEpubHighlightSelection && window.acdianEpubHighlightSelection()")
        }
        host.webView.onDeleteHighlightAction = { [weak coord = context.coordinator] id in
            coord?.parent.onHighlightDelete(id)
        }
        host.webView.navigationDelegate = context.coordinator
        host.webView.scrollView.isScrollEnabled = prefs.layout == .scroll
        host.webView.scrollView.bounces = prefs.layout == .scroll
        host.onSafeAreaChanged = { [weak coord = context.coordinator] top, bot, left, right in
            coord?.pushSafeArea(top:top,bottom:bot,left:left,right:right)
        }
        host.onBoundsChange = { [weak coord = context.coordinator] in
            coord?.invalidatePrecache()
            coord?.cancelActiveCurl()
        }

        let pan = IOSEPUBPagePanGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        host.addGestureRecognizer(pan)

        let tap = IOSEPUBShortTapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
        tap.cancelsTouchesInView = false
        tap.require(toFail:pan)
        host.addGestureRecognizer(tap)

        context.coordinator.hostView = host
        context.coordinator.webView = host.webView
        context.coordinator.curlView = host.curlView
        context.coordinator.loadBookIfNeeded(book:book,initialJump:jumpSignal)
        return host
    }

    func updateUIView(_ host: IOSEPUBHostView, context: Context) {
        let c = context.coordinator
        c.parent = self
        c.schemeHandler?.book = book
        c.schemeHandler?.bookRoot = book.sourceURL
        c.schemeHandler?.prefs = prefs
        c.schemeHandler?.systemDark = systemDark
        c.schemeHandler?.accentHex = accentHex
        c.schemeHandler?.bookTitle = book.title
        c.schemeHandler?.uiLabels = uiLabels
        let bgHex = prefs.theme.palette(systemDark:systemDark).bg
        if c.lastThemeBgHex != bgHex {
            c.lastThemeBgHex = bgHex
            host.applyBackgroundColor(readerUIColor(hex:bgHex))
            c.invalidatePaperTexture()
        }
        host.webView.highlightActionTitle = uiLabels["highlight"] ?? "Highlight"
        host.webView.copyActionTitle = uiLabels["copy"] ?? "Copy"
        host.webView.deleteHighlightActionTitle = uiLabels["delete"] ?? "Delete"
        host.webView.scrollView.isScrollEnabled = prefs.layout == .scroll
        host.webView.scrollView.bounces = prefs.layout == .scroll

        let loaded = c.loadBookIfNeeded(book:book,initialJump:jumpSignal)
        if !loaded {
            let fontChanged = c.lastPrefs.font != prefs.font
            var refreshedFontsInPrefs = false
            if c.lastPrefs != prefs || c.lastSystemDark != systemDark || c.lastAccent != accentHex || c.lastUILabels != uiLabels {
                c.lastPrefs = prefs
                c.lastSystemDark = systemDark
                c.lastAccent = accentHex
                c.lastUILabels = uiLabels
                c.invalidatePrecache()
                if let rawJSON = c.schemeHandler?.prefsJSON(),
                   let rawData = rawJSON.data(using:.utf8),
                   var dict = (try? JSONSerialization.jsonObject(with:rawData)) as? [String:Any] {
                    dict["latinFont"] = prefs.font.latinCssStack
                    dict["fontKey"] = prefs.font.rawValue
                    if fontChanged {
                        dict["fontCSS"] = EPUBFontLoader.shared.fontFaceCSS(for:prefs.font)
                        refreshedFontsInPrefs = true
                    }
                    if let mergedData = try? JSONSerialization.data(withJSONObject:dict),
                       let mergedJSON = String(data:mergedData,encoding:.utf8) {
                        host.webView.evaluateJavaScript("window.acdianEpubApplyPrefs && window.acdianEpubApplyPrefs(\(mergedJSON))")
                    }
                } else if let json = c.schemeHandler?.prefsJSON() {
                    host.webView.evaluateJavaScript("window.acdianEpubApplyPrefs && window.acdianEpubApplyPrefs(\(json))")
                }
            }
            if c.lastShowChrome != showChrome {
                c.lastShowChrome = showChrome
                c.invalidatePrecache()
                host.webView.evaluateJavaScript("window.acdianEpubSetChromeVisible && window.acdianEpubSetChromeVisible(\(showChrome ? "true" : "false"))")
                if !showChrome { c.schedulePrecache() }
            }
            if c.lastFontRevision != fontRevision {
                c.lastFontRevision = fontRevision
                if !refreshedFontsInPrefs {
                    if c.isReady {
                        c.pushRefreshedFonts()
                    } else {
                        c.fontRefreshPendingBeforeReady = true
                    }
                }
            }
            if c.lastFindSignal != findSignal {
                c.lastFindSignal = findSignal
                host.webView.findInteraction?.presentFindNavigator(showingReplace:false)
            }
            if c.lastHighlightsJSON != highlightsJSON {
                c.lastHighlightsJSON = highlightsJSON
                if c.isReady {
                    c.invalidatePrecache()
                    c.pushHighlights(highlightsJSON)
                } else {
                    c.highlightsDirtyBeforeReady = true
                }
            }
            if c.lastJumpID != jumpSignal.id {
                c.lastJumpID = jumpSignal.id
                c.invalidatePrecache()
                if c.isReady {
                    c.applyJump(jumpSignal)
                } else {
                    c.pendingJumpAfterReady = jumpSignal
                }
            }
            if c.lastRemoteAnchorJumpID != remoteAnchorJumpSignal.id {
                c.lastRemoteAnchorJumpID = remoteAnchorJumpSignal.id
                c.invalidatePrecache()
                if c.isReady {
                    c.applyRemoteAnchorJump(remoteAnchorJumpSignal)
                } else {
                    c.pendingRemoteAnchorJumpAfterReady = remoteAnchorJumpSignal
                }
            }
            if c.lastSearchJumpID != searchJumpSignal.id {
                c.lastSearchJumpID = searchJumpSignal.id
                c.invalidatePrecache()
                if c.isReady {
                    c.applySearchJump(searchJumpSignal)
                } else {
                    c.pendingSearchJumpAfterReady = searchJumpSignal
                }
            }
        }
    }

    static func dismantleUIView(_ host: IOSEPUBHostView, coordinator: Coordinator) {
        BookStore.flushPendingProgress(for:coordinator.parent.book.bookID,sync:false)
        coordinator.cancelActiveCurl()
        coordinator.removeObservers()
        host.curlView.hideAndRelease()
        host.webView.configuration.userContentController.removeScriptMessageHandler(forName:"acdianEpub")
        host.webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, UIGestureRecognizerDelegate {
        private struct ActivePanState {
            let sid: Int
            let forward: Bool
            var jsSessionId: Int?
            var origin: Int
            var target: Int
            var ready: Bool
            var instantOnly: Bool
            var isSpread: Bool
            var isDark: Bool
            var progress: Float
            var angle: Float
            var pendingEnd: Bool
            var pendingCommit: Bool
            var pendingVelocity: CGFloat
            var animatingCommit: Bool?
            var destFallbackWork: DispatchWorkItem?
        }

        var parent: IOSEPUBWebView
        weak var hostView: IOSEPUBHostView?
        weak var webView: WKWebView?
        weak var curlView: EPUBPageCurlView?
        var schemeHandler: EPUBSchemeHandler?
        var loadedBookKey: String?
        var pendingJumpAfterReady: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)?
        var pendingRemoteAnchorJumpAfterReady: (id: Int, anchor: SemanticAnchor?, fraction: Double?)?
        var pendingSearchJumpAfterReady: (id: Int, chapterIndex: Int, matchQuote: String, matchPrefix: String, textOffset: Int)?
        var lastPrefs: EPUBPreferences
        var lastSystemDark: Bool
        var lastAccent: String
        var lastUILabels: [String:String]
        var lastHighlightsJSON: String
        var lastJumpID: Int
        var lastRemoteAnchorJumpID: Int
        var lastSearchJumpID: Int
        var lastShowChrome: Bool
        var lastFontRevision: Int
        var lastFindSignal: Int
        var lastThemeBgHex: String
        var lastPushedSafeArea: (top: Int, bottom: Int, left: Int, right: Int)?
        var isReady = false
        var highlightsDirtyBeforeReady = false
        var fontRefreshPendingBeforeReady = false
        private let pageHaptic = UIImpactFeedbackGenerator(style:.light)

        private var hasActiveSelection = false
        private var pendingSafeArea: (CGFloat, CGFloat, CGFloat, CGFloat)?
        private var curlSessionID = 0
        private var lastReportedPage = 0
        private var latestAnchor: SemanticAnchor?
        private var latestFraction: Double?
        private var lastHotCenter = -1
        private var cachedCurTex: (page: Int, size: CGSize, tex: MTLTexture)?
        private var cachedPaperTex: (hex: String, tex: MTLTexture)?
        private var precacheWork: DispatchWorkItem?
        private let precacheQueue = DispatchQueue(label:"acdian.epub.precache",qos:.utility)
        private let hotTierQueue = DispatchQueue(label:"acdian.epub.hottier",qos:.utility)
        private var snapshotWatchdog: DispatchWorkItem?
        private var pendingPanSettleSID: Int?
        private var panSettleFallbackWork: DispatchWorkItem?
        private var activePan: ActivePanState?
        private var activeJSSessionId: Int?
        private var slidePanActive = false
        private var lifecycleObservers: [NSObjectProtocol] = []

        private var currentPaperRGB: SIMD3<Float> {
            readerPaperRGB(hex:parent.prefs.theme.palette(systemDark:parent.systemDark).bg)
        }

        func invalidatePaperTexture() {
            cachedPaperTex = nil
        }

        private func paperTexture(for curlView: EPUBPageCurlView) -> MTLTexture? {
            let hex = parent.prefs.theme.palette(systemDark:parent.systemDark).bg
            if let hit = cachedPaperTex, hit.hex == hex {
                return hit.tex
            }
            guard let tex = curlView.makePaperTexture(color:readerPaperRGB(hex:hex)) else { return nil }
            cachedPaperTex = (hex, tex)
            return tex
        }

        private func clearPanSettle() {
            panSettleFallbackWork?.cancel()
            panSettleFallbackWork = nil
            pendingPanSettleSID = nil
        }

        private func completePanSettle(expectedSID: Int? = nil) {
            guard let pendingSID = pendingPanSettleSID else { return }
            if let expectedSID, expectedSID != pendingSID { return }
            clearPanSettle()
            guard curlSessionID == pendingSID else { return }
            curlView?.hideAndRelease()
            schedulePrecache()
        }

        func invalidatePrecache() {
            precacheWork?.cancel()
            precacheWork = nil
            cachedCurTex = nil
        }

        func schedulePrecache(forPage page: Int? = nil) {
            precacheWork?.cancel()
            guard isReady, parent.prefs.animation == .curl, parent.prefs.layout != .scroll,
                  !parent.showChrome, activePan == nil, activeJSSessionId == nil, pendingPanSettleSID == nil else { return }
            let targetPage = page ?? lastReportedPage
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isReady, self.parent.prefs.animation == .curl, self.parent.prefs.layout != .scroll,
                      !self.parent.showChrome, self.activePan == nil, self.activeJSSessionId == nil, self.pendingPanSettleSID == nil,
                      let webView = self.webView, let curlView = self.curlView,
                      curlView.isReady, curlView.isHidden else { return }
                let snapSize = webView.bounds.size
                guard snapSize.width > 10, snapSize.height > 10 else { return }
                let cfg = WKSnapshotConfiguration()
                cfg.afterScreenUpdates = false
                webView.takeSnapshot(with:cfg) { [weak self, weak curlView] img, _ in
                    guard let self, let curlView, self.isReady, !self.parent.showChrome,
                          self.activePan == nil, self.activeJSSessionId == nil, self.pendingPanSettleSID == nil,
                          curlView.isHidden, self.lastReportedPage == targetPage, let img else { return }
                    self.precacheQueue.async { [weak self, weak curlView] in
                        guard let curlView, let tex = curlView.makeTexture(from:img) else { return }
                        DispatchQueue.main.async { [weak self] in
                            guard let self, self.isReady, !self.parent.showChrome,
                                  self.activePan == nil, self.activeJSSessionId == nil, self.pendingPanSettleSID == nil,
                                  self.curlView?.isHidden == true, self.lastReportedPage == targetPage else { return }
                            self.cachedCurTex = (targetPage, snapSize, tex)
                        }
                    }
                }
            }
            precacheWork = work
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.03,execute:work)
        }

        init(parent: IOSEPUBWebView) {
            self.parent = parent
            self.lastPrefs = parent.prefs
            self.lastSystemDark = parent.systemDark
            self.lastAccent = parent.accentHex
            self.lastUILabels = parent.uiLabels
            self.lastHighlightsJSON = parent.highlightsJSON
            self.lastJumpID = parent.jumpSignal.id
            self.lastRemoteAnchorJumpID = parent.remoteAnchorJumpSignal.id
            self.lastSearchJumpID = parent.searchJumpSignal.id
            self.lastShowChrome = parent.showChrome
            self.lastFontRevision = parent.fontRevision
            self.lastFindSignal = parent.findSignal
            self.lastThemeBgHex = parent.prefs.theme.palette(systemDark:parent.systemDark).bg
            super.init()
            let nc = NotificationCenter.default
            lifecycleObservers.append(
                nc.addObserver(forName:UIApplication.willResignActiveNotification,object:nil,queue:.main) { [weak self] _ in
                    guard let self else { return }
                    self.webView?.evaluateJavaScript("window.acdianEpubFlushMetrics && window.acdianEpubFlushMetrics()")
                    BookStore.flushPendingProgress(for:self.parent.book.bookID,sync:false)
                    self.cancelActiveCurl()
                }
            )
            lifecycleObservers.append(
                nc.addObserver(forName:UIApplication.didEnterBackgroundNotification,object:nil,queue:.main) { [weak self] _ in
                    guard let self else { return }
                    self.webView?.evaluateJavaScript("window.acdianEpubFlushMetrics && window.acdianEpubFlushMetrics()")
                    BookStore.flushPendingProgress(for:self.parent.book.bookID,sync:false)
                    self.cancelActiveCurl()
                    self.invalidatePrecache()
                    self.invalidatePaperTexture()
                }
            )
            lifecycleObservers.append(
                nc.addObserver(forName:UIApplication.didReceiveMemoryWarningNotification,object:nil,queue:.main) { [weak self] _ in
                    self?.invalidatePrecache()
                    self?.invalidatePaperTexture()
                }
            )
        }

        deinit {
            removeObservers()
        }

        func removeObservers() {
            let nc = NotificationCenter.default
            for obs in lifecycleObservers {
                nc.removeObserver(obs)
            }
            lifecycleObservers.removeAll()
        }

        private func clearSnapshotWatchdog() {
            snapshotWatchdog?.cancel()
            snapshotWatchdog = nil
        }

        private func armSnapshotWatchdog(sid: Int, finishTarget: Int, jsSessionId: Int?) {
            snapshotWatchdog?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.curlSessionID == sid else { return }
                self.snapshotWatchdog = nil
                self.clearPanSettle()
                self.curlSessionID += 1
                self.activePan?.destFallbackWork?.cancel()
                self.activePan = nil
                self.activeJSSessionId = nil
                self.curlView?.hideAndRelease()
                self.finishJS(target:finishTarget,report:true,jsSessionId:jsSessionId)
            }
            snapshotWatchdog = item
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.50,execute:item)
        }

        func cancelActiveCurl() {
            clearSnapshotWatchdog()
            clearPanSettle()
            slidePanActive = false
            activePan?.destFallbackWork?.cancel()
            activePan = nil
            activeJSSessionId = nil
            curlSessionID += 1
            curlView?.hideAndRelease()
            webView?.evaluateJavaScript("window.acdianEpubCancelFlip && window.acdianEpubCancelFlip()")
        }

        private func finishJS(target: Int, report: Bool, jsSessionId: Int?, completion: (() -> Void)? = nil) {
            let script: String
            if let jsSessionId {
                script = "window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), \(report ? "true" : "false"), \(jsSessionId))"
            } else {
                script = "window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), \(report ? "true" : "false"))"
            }
            if let completion {
                webView?.evaluateJavaScript(script) { _, _ in completion() }
            } else {
                webView?.evaluateJavaScript(script)
            }
        }

        @discardableResult
        func loadBookIfNeeded(book: EPUBBook, initialJump: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)) -> Bool {
            let key = "\(book.bookID)|\(book.sourceURL.path)"
            if loadedBookKey == key { return false }
            loadedBookKey = key
            pendingJumpAfterReady = (initialJump.elementID != nil || initialJump.highlightID != nil) ? initialJump : nil
            pendingSearchJumpAfterReady = nil
            isReady = false
            highlightsDirtyBeforeReady = false
            fontRefreshPendingBeforeReady = false
            pendingRemoteAnchorJumpAfterReady = nil
            hasActiveSelection = false
            slidePanActive = false
            (webView as? IOSEPUBNativeWebView)?.dismissHighlightMenu()
            latestAnchor = nil
            latestFraction = nil
            lastHotCenter = -1
            invalidatePrecache()
            clearPanSettle()
            activePan?.destFallbackWork?.cancel()
            activePan = nil
            activeJSSessionId = nil
            clearSnapshotWatchdog()
            let initSafe = IOSEPUBWebView.resolvedInitialSafeArea()
            lastPushedSafeArea = initSafe
            pendingSafeArea = nil
            schemeHandler?.book = book
            schemeHandler?.bookRoot = book.sourceURL
            schemeHandler?.initialAnchor = parent.initialAnchor
            schemeHandler?.initialFraction = parent.initialFraction
            schemeHandler?.initialHighlights = parent.initialHighlights
            schemeHandler?.initialHighlightID = parent.initialHighlightID
            schemeHandler?.initialChromeVisible = parent.showChrome
            schemeHandler?.initialSafeTop = initSafe.top
            schemeHandler?.initialSafeBot = initSafe.bottom
            schemeHandler?.initialSafeLeft = initSafe.left
            schemeHandler?.initialSafeRight = initSafe.right
            lastPrefs = parent.prefs
            lastSystemDark = parent.systemDark
            lastAccent = parent.accentHex
            lastUILabels = parent.uiLabels
            lastHighlightsJSON = parent.highlightsJSON
            lastJumpID = initialJump.id
            lastRemoteAnchorJumpID = parent.remoteAnchorJumpSignal.id
            lastSearchJumpID = parent.searchJumpSignal.id
            curlView?.hideAndRelease()
            if let url = URL(string:"acdian-epub://book/\(EPUBBook.readerEntryPath)") {
                webView?.load(URLRequest(url:url))
            }
            return true
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            cancelActiveCurl()
            invalidatePrecache()
            isReady = false
            highlightsDirtyBeforeReady = false
            fontRefreshPendingBeforeReady = false
            lastHotCenter = -1
            let saved = BookStore.progress(for:parent.book.bookID)
            let initSafe = IOSEPUBWebView.resolvedInitialSafeArea()
            lastPushedSafeArea = initSafe
            pendingSafeArea = nil
            schemeHandler?.initialAnchor = saved?.semanticAnchor ?? latestAnchor ?? parent.initialAnchor
            schemeHandler?.initialFraction = saved?.overallFraction ?? latestFraction ?? parent.initialFraction
            schemeHandler?.initialHighlights = parent.initialHighlights
            schemeHandler?.initialHighlightID = nil
            schemeHandler?.initialChromeVisible = parent.showChrome
            schemeHandler?.initialSafeTop = initSafe.top
            schemeHandler?.initialSafeBot = initSafe.bottom
            schemeHandler?.initialSafeLeft = initSafe.left
            schemeHandler?.initialSafeRight = initSafe.right
            if let url = URL(string:"acdian-epub://book/\(EPUBBook.readerEntryPath)") {
                webView.load(URLRequest(url:url))
            }
        }

        func pushSafeArea(top: CGFloat, bottom: CGFloat, left: CGFloat, right: CGFloat) {
            let t = Int(top.rounded())
            let b = Int(bottom.rounded())
            let l = Int(left.rounded())
            let r = Int(right.rounded())
            if let last = lastPushedSafeArea,
               abs(last.top - t) <= 1,
               abs(last.bottom - b) <= 1,
               abs(last.left - l) <= 1,
               abs(last.right - r) <= 1 {
                pendingSafeArea = nil
                return
            }
            pendingSafeArea = (top,bottom,left,right)
            guard isReady else { return }
            lastPushedSafeArea = (t,b,l,r)
            pendingSafeArea = nil
            webView?.evaluateJavaScript("window.acdianEpubSetSafeArea && window.acdianEpubSetSafeArea(\(t),\(b),\(l),\(r))")
        }

        func pushHighlights(_ json: String) {
            webView?.evaluateJavaScript("window.acdianEpubSetHighlights && window.acdianEpubSetHighlights(\(json))")
        }

        func pushRefreshedFonts() {
            invalidatePrecache()
            let css = EPUBFontLoader.shared.fontFaceCSS(for:parent.prefs.font)
            if let data = try? JSONSerialization.data(withJSONObject:[css]),
               let arr = String(data:data,encoding:.utf8) {
                webView?.evaluateJavaScript("window.acdianEpubRefreshFonts && window.acdianEpubRefreshFonts((\(arr))[0])")
            } else {
                webView?.evaluateJavaScript("window.acdianEpubRefreshFonts && window.acdianEpubRefreshFonts()")
            }
        }

        func applyRemoteAnchorJump(_ sig: (id: Int, anchor: SemanticAnchor?, fraction: Double?)) {
            if let anchor = sig.anchor {
                let dict: [String:Any] = [
                    "chapterHref": anchor.chapterHref,
                    "chapterIndex": anchor.chapterIndex,
                    "cfi": anchor.cfi,
                    "textOffset": anchor.textOffset,
                    "quotePrefix": anchor.quotePrefix,
                    "quoteExact": anchor.quoteExact,
                    "chapterFraction": anchor.chapterFraction
                ]
                if let data = try? JSONSerialization.data(withJSONObject:dict),
                   let json = String(data:data,encoding:.utf8) {
                    webView?.evaluateJavaScript("window.acdianEpubJumpSemanticAnchor && window.acdianEpubJumpSemanticAnchor(\(json))")
                    return
                }
            }
            if let frac = sig.fraction {
                webView?.evaluateJavaScript("window.acdianEpubJumpFraction && window.acdianEpubJumpFraction(\(frac))")
            }
        }

        private static func jsEscape(_ raw: String) -> String {
            raw.replacingOccurrences(of:"\\",with:"\\\\")
                .replacingOccurrences(of:"'",with:"\\'")
                .replacingOccurrences(of:"\n",with:"\\n")
                .replacingOccurrences(of:"\r",with:"\\r")
        }

        func applyJump(_ jump: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)) {
            if let hlID = jump.highlightID, !hlID.isEmpty {
                let escaped = Self.jsEscape(hlID)
                webView?.evaluateJavaScript("window.acdianEpubJumpHighlight && window.acdianEpubJumpHighlight('\(escaped)')")
            } else if let elID = jump.elementID, !elID.isEmpty {
                let escaped = Self.jsEscape(elID)
                webView?.evaluateJavaScript("window.acdianEpubJumpElement && window.acdianEpubJumpElement('\(escaped)')")
            } else if let frac = jump.fraction {
                webView?.evaluateJavaScript("window.acdianEpubJumpFraction && window.acdianEpubJumpFraction(\(frac))")
            }
        }

        func applySearchJump(_ signal: (id: Int, chapterIndex: Int, matchQuote: String, matchPrefix: String, textOffset: Int)) {
            let quote = Self.jsEscape(signal.matchQuote)
            let prefix = Self.jsEscape(signal.matchPrefix)
            webView?.evaluateJavaScript("window.acdianEpubJumpSearchHit && window.acdianEpubJumpSearchHit(\(signal.chapterIndex), '\(quote)', '\(prefix)', \(signal.textOffset))")
        }

        private func updateHotChaptersAround(_ centerIndex: Int) {
            guard centerIndex != lastHotCenter else { return }
            lastHotCenter = centerIndex
            let book = parent.book
            guard !book.chapters.isEmpty else { return }
            let start = max(0, centerIndex - 1)
            let end = min(book.chapters.count - 1, centerIndex + 1)
            let keepIndices = Set(start...end)
            hotTierQueue.async {
                guard let archive = try? EPUBArchiveIndex.cached(for:book.sourceURL) else { return }
                for idx in start...end {
                    let ch = book.chapters[idx]
                    if let data = archive.data(for:ch.relativePath) {
                        let plain = HTMLTextExtractor.plainText(from:data)
                        TieredSearchEngine.shared.updateHotChapter(
                            bookID:book.bookID,
                            chapterIndex:idx,
                            chapterHref:ch.relativePath,
                            chapterTitle:ch.title,
                            plainText:plain
                        )
                    }
                }
                TieredSearchEngine.shared.evictHotChapters(bookID:book.bookID,keeping:keepIndices)
            }
        }

        private func hasActiveWebKitInteraction() -> Bool {
            if hasActiveSelection { return true }
            if (webView as? IOSEPUBNativeWebView)?.isHighlightMenuActiveOrRecent == true { return true }
            guard let webView else { return false }
            var stack: [UIView] = [webView]
            while let v = stack.popLast() {
                if let grs = v.gestureRecognizers {
                    for gr in grs where gr is UILongPressGestureRecognizer {
                        if gr.state == .began || gr.state == .changed {
                            return true
                        }
                    }
                }
                stack.append(contentsOf:v.subviews)
            }
            return false
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if hasActiveWebKitInteraction() { return false }
            if let pan = gestureRecognizer as? IOSEPUBPagePanGestureRecognizer {
                guard parent.prefs.layout != .scroll else { return false }
                if pan.holdDuration >= 0.22 { return false }
                let tr = pan.translation(in:hostView)
                let vel = pan.velocity(in:hostView)
                let horizontalIntent = abs(vel.x) > abs(vel.y) * 1.4 && (abs(tr.x) >= 8 || abs(vel.x) >= 140)
                let horizontalDelta = abs(tr.x) >= abs(tr.y) * 1.2 || abs(tr.y) < 6
                return horizontalIntent && horizontalDelta
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer is UITapGestureRecognizer {
                if otherGestureRecognizer is UILongPressGestureRecognizer { return false }
                return true
            }
            return false
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, let hostView, let webView, activePan == nil, !slidePanActive else { return }
            if hasActiveWebKitInteraction() { return }
            let loc = gr.location(in:hostView)
            let w = max(1,hostView.bounds.width)
            let h = max(1,hostView.bounds.height)
            let xRatio = Double(loc.x / w)
            let yRatio = Double(loc.y / h)
            webView.evaluateJavaScript("window.acdianEpubHandleTap && window.acdianEpubHandleTap(\(xRatio), \(yRatio))")
        }

        private func takeCachedTextureIfValid(for webView: WKWebView) -> MTLTexture? {
            guard let cached = cachedCurTex,
                  cached.page == lastReportedPage,
                  abs(cached.size.width - webView.bounds.size.width) < 1,
                  abs(cached.size.height - webView.bounds.size.height) < 1 else {
                return nil
            }
            cachedCurTex = nil
            return cached.tex
        }

        @objc func handlePan(_ gr: UIPanGestureRecognizer) {
            guard let hostView, let webView, let curlView else { return }
            guard parent.prefs.layout != .scroll else { return }
            let w = max(240,hostView.bounds.width)
            let h = max(240,hostView.bounds.height)
            let tx = gr.translation(in:hostView).x
            let vx = gr.velocity(in:hostView).x
            let locY = gr.location(in:hostView).y
            let yNorm = Float((locY / h) - 0.5)
            let angle = max(-0.24,min(0.24,-yNorm * 0.42))

            switch gr.state {
            case .began:
                (webView as? IOSEPUBNativeWebView)?.dismissHighlightMenu()
                let forward = vx <= 0
                let wasActive = (activePan != nil) || !curlView.isHidden || pendingPanSettleSID != nil
                if wasActive {
                    let prev = activePan
                    prev?.destFallbackWork?.cancel()
                    activePan = nil
                    clearSnapshotWatchdog()
                    clearPanSettle()
                    curlSessionID += 1
                    curlView.hideAndRelease()
                    precacheWork?.cancel()
                    precacheWork = nil
                    if let prev, prev.animatingCommit == false {
                        finishJS(target:prev.origin,report:false,jsSessionId:prev.jsSessionId)
                    } else if let prev, prev.animatingCommit == true {
                        finishJS(target:prev.target,report:true,jsSessionId:prev.jsSessionId)
                    }
                }
                if parent.prefs.animation == .slide {
                    slidePanActive = true
                    webView.evaluateJavaScript("window.acdianEpubSlideDrag && window.acdianEpubSlideDrag(\(tx))")
                    return
                }
                if parent.prefs.animation != .curl {
                    return
                }
                let cachedHit = (!wasActive && curlView.isReady) ? takeCachedTextureIfValid(for:webView) : nil
                let isInstant = wasActive || !curlView.isReady || cachedHit == nil
                activeJSSessionId = nil
                curlSessionID += 1
                let sid = curlSessionID
                let initP: Float = forward ? 0.0 : 1.0
                let approxSpread = parent.prefs.layout == .spread && hostView.bounds.width >= 980
                let approxDark = parent.prefs.theme.palette(systemDark:parent.systemDark).dark
                if let curTex = cachedHit, !isInstant {
                    let paperRGB = currentPaperRGB
                    let paperTex = paperTexture(for:curlView) ?? curTex
                    let initFront = forward ? curTex : paperTex
                    let initBack = forward ? paperTex : curTex
                    curlView.prepare(front:initFront,back:initBack,initialProgress:initP,angle:angle,isSpread:approxSpread,isDark:approxDark,paperColor:paperRGB)
                }
                activePan = ActivePanState(
                    sid:sid,
                    forward:forward,
                    jsSessionId:nil,
                    origin:0,
                    target:0,
                    ready:false,
                    instantOnly:isInstant,
                    isSpread:approxSpread,
                    isDark:approxDark,
                    progress:initP,
                    angle:angle,
                    pendingEnd:false,
                    pendingCommit:false,
                    pendingVelocity:0,
                    animatingCommit:nil,
                    destFallbackWork:nil
                )
                webView.evaluateJavaScript("window.acdianEpubBeginPan && window.acdianEpubBeginPan(\(forward ? "true" : "false"))") { [weak self] result, _ in
                    guard let self, var pan = self.activePan, pan.sid == sid else { return }
                    guard let dict = result as? [String:Any],
                          let origin = dict["originSpread"] as? Int,
                          let target = dict["targetSpread"] as? Int else {
                        pan.destFallbackWork?.cancel()
                        self.activePan = nil
                        self.activeJSSessionId = nil
                        curlView.hideAndRelease()
                        self.schedulePrecache()
                        return
                    }
                    let isSpread = dict["isSpread"] as? Bool ?? pan.isSpread
                    let isDark = dict["isDark"] as? Bool ?? pan.isDark
                    let jsSid = dict["sessionId"] as? Int
                    let jsInstant = dict["instantOnly"] as? Bool ?? false
                    pan.origin = origin
                    pan.target = target
                    pan.isSpread = isSpread
                    pan.isDark = isDark
                    pan.jsSessionId = jsSid
                    self.activeJSSessionId = jsSid
                    if jsInstant || pan.instantOnly || cachedHit == nil {
                        pan.instantOnly = true
                        pan.destFallbackWork?.cancel()
                        pan.destFallbackWork = nil
                        curlView.hideAndRelease()
                        self.activePan = pan
                        if pan.pendingEnd {
                            self.completeInstantPan(pan:pan,commit:pan.pendingCommit)
                        }
                        return
                    }
                    self.activePan = pan
                    if pan.pendingEnd && !pan.pendingCommit {
                        pan.destFallbackWork?.cancel()
                        self.activePan = nil
                        self.activeJSSessionId = nil
                        curlView.hideAndRelease()
                        self.finishJS(target:origin,report:false,jsSessionId:jsSid)
                        self.schedulePrecache()
                        return
                    }
                    if let curTex = cachedHit {
                        self.captureDestinationForPan(sid:sid,curTex:curTex,forward:forward,origin:origin,target:target,isSpread:isSpread,isDark:isDark,jsSessionId:jsSid)
                    }
                }

            case .changed:
                if parent.prefs.animation == .slide {
                    guard slidePanActive else { return }
                    webView.evaluateJavaScript("window.acdianEpubSlideDrag && window.acdianEpubSlideDrag(\(tx))")
                    return
                }
                guard var pan = activePan else { return }
                let span = max(180,w * 0.72)
                let moved = pan.forward ? Float(min(1,max(0,-tx / span))) : Float(min(1,max(0,tx / span)))
                pan.progress = pan.forward ? moved : (1.0 - moved)
                pan.angle = angle
                activePan = pan
                if !pan.instantOnly && (pan.ready || !curlView.isHidden) {
                    curlView.updateInteractive(progress:pan.progress,angle:pan.angle)
                }

            case .ended, .cancelled, .failed:
                if parent.prefs.animation == .slide {
                    guard slidePanActive else { return }
                    slidePanActive = false
                    let commit = (gr.state == .ended) && (abs(tx) > w * 0.16 || abs(vx) > 280)
                    let forward = abs(tx) > 10 ? (tx < 0) : (vx < 0)
                    let delta = forward ? 1 : -1
                    if commit {
                        pageHaptic.impactOccurred(intensity:0.45)
                    }
                    webView.evaluateJavaScript("window.acdianEpubSlideEnd && window.acdianEpubSlideEnd(\(commit ? "true" : "false"), \(delta))")
                    return
                }
                if parent.prefs.animation != .curl {
                    guard gr.state == .ended else { return }
                    guard abs(tx) > 40 || abs(vx) > 300 else { return }
                    let forward = abs(tx) > 10 ? (tx < 0) : (vx < 0)
                    let instant = parent.prefs.animation == .none ? "true" : "false"
                    webView.evaluateJavaScript("window.acdianEpubTurn && window.acdianEpubTurn(\(forward ? 1 : -1), \(instant))")
                    return
                }
                guard var pan = activePan else { return }
                let moved = pan.forward ? pan.progress : (1.0 - pan.progress)
                let flicked = (pan.forward && vx < -340) || (!pan.forward && vx > 340)
                let commit = (gr.state == .ended) && (moved >= 0.22 || flicked)
                if pan.instantOnly {
                    if pan.jsSessionId != nil {
                        completeInstantPan(pan:pan,commit:commit)
                    } else if !commit {
                        pan.destFallbackWork?.cancel()
                        activePan = nil
                        activeJSSessionId = nil
                        curlSessionID += 1
                        curlView.hideAndRelease()
                        webView.evaluateJavaScript("window.acdianEpubCancelFlip && window.acdianEpubCancelFlip()")
                        schedulePrecache()
                    } else {
                        pan.pendingEnd = true
                        pan.pendingCommit = true
                        pan.pendingVelocity = vx
                        activePan = pan
                    }
                    return
                }
                if pan.ready {
                    pan.destFallbackWork?.cancel()
                    pan.destFallbackWork = nil
                    finishPan(pan:pan,commit:commit,velocityX:vx)
                } else if !commit {
                    pan.destFallbackWork?.cancel()
                    activePan = nil
                    activeJSSessionId = nil
                    if let jsSid = pan.jsSessionId, !curlView.isHidden {
                        pendingPanSettleSID = pan.sid
                        panSettleFallbackWork?.cancel()
                        let sid = pan.sid
                        let fallback = DispatchWorkItem { [weak self] in
                            self?.completePanSettle(expectedSID:sid)
                        }
                        panSettleFallbackWork = fallback
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.09,execute:fallback)
                        finishJS(target:pan.origin,report:false,jsSessionId:jsSid)
                    } else {
                        curlSessionID += 1
                        curlView.hideAndRelease()
                        if let jsSid = pan.jsSessionId {
                            finishJS(target:pan.origin,report:false,jsSessionId:jsSid)
                        } else {
                            webView.evaluateJavaScript("window.acdianEpubCancelFlip && window.acdianEpubCancelFlip()")
                        }
                        schedulePrecache()
                    }
                } else {
                    pan.pendingEnd = true
                    pan.pendingCommit = true
                    pan.pendingVelocity = vx
                    pan.destFallbackWork?.cancel()
                    let sid = pan.sid
                    let fallback = DispatchWorkItem { [weak self] in
                        guard let self, var p = self.activePan, p.sid == sid, p.pendingEnd, !p.ready else { return }
                        p.destFallbackWork = nil
                        self.activePan = nil
                        self.activeJSSessionId = nil
                        self.curlSessionID += 1
                        self.curlView?.hideAndRelease()
                        self.pageHaptic.impactOccurred(intensity:0.55)
                        if let jsSid = p.jsSessionId {
                            let delta = p.forward ? 1 : -1
                            self.webView?.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(p.origin), false, \(jsSid)); window.acdianEpubTurn && window.acdianEpubTurn(\(delta), true)")
                        } else {
                            let delta = p.forward ? 1 : -1
                            self.webView?.evaluateJavaScript("window.acdianEpubCancelFlip && window.acdianEpubCancelFlip(); window.acdianEpubTurn && window.acdianEpubTurn(\(delta), true)")
                        }
                    }
                    pan.destFallbackWork = fallback
                    activePan = pan
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.18,execute:fallback)
                }

            default:
                break
            }
        }

        private func completeInstantPan(pan: ActivePanState, commit: Bool) {
            pan.destFallbackWork?.cancel()
            activePan = nil
            activeJSSessionId = nil
            curlView?.hideAndRelease()
            guard let jsSid = pan.jsSessionId else {
                schedulePrecache()
                return
            }
            if commit {
                pageHaptic.impactOccurred(intensity:0.55)
                let delta = pan.forward ? 1 : -1
                webView?.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(pan.origin), false, \(jsSid)); window.acdianEpubTurn && window.acdianEpubTurn(\(delta), true)")
            } else {
                finishJS(target:pan.origin,report:false,jsSessionId:jsSid)
                schedulePrecache()
            }
        }

        private func captureDestinationForPan(sid: Int, curTex: MTLTexture, forward: Bool, origin: Int, target: Int, isSpread: Bool, isDark: Bool, jsSessionId: Int?) {
            guard let webView, let curlView else { return }
            precacheWork?.cancel()
            webView.evaluateJavaScript("window.acdianEpubPreviewSpread && window.acdianEpubPreviewSpread(\(target))") { [weak self] _, _ in
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.004) { [weak self] in
                    guard let self, self.curlSessionID == sid else { return }
                    let destCfg = WKSnapshotConfiguration()
                    destCfg.afterScreenUpdates = true
                    webView.takeSnapshot(with:destCfg) { [weak self, weak curlView] destImg, _ in
                        guard let self, let curlView, self.curlSessionID == sid else { return }
                        guard let destImg else {
                            if var pan = self.activePan, pan.sid == sid {
                                pan.destFallbackWork?.cancel()
                                pan.destFallbackWork = nil
                                curlView.hideAndRelease()
                                self.activePan = nil
                                self.activeJSSessionId = nil
                                let shouldCommit = pan.pendingEnd && pan.pendingCommit
                                self.finishJS(target:shouldCommit ? target : origin,report:shouldCommit,jsSessionId:jsSessionId)
                                if !shouldCommit { self.schedulePrecache() }
                            }
                            return
                        }
                        self.precacheQueue.async { [weak self, weak curlView] in
                            guard let curlView else { return }
                            let destTex = curlView.makeTexture(from:destImg)
                            DispatchQueue.main.async { [weak self, weak curlView] in
                                guard let self, let curlView, self.curlSessionID == sid, var pan = self.activePan, pan.sid == sid else { return }
                                pan.destFallbackWork?.cancel()
                                pan.destFallbackWork = nil
                                guard let destTex else {
                                    curlView.hideAndRelease()
                                    self.activePan = nil
                                    self.activeJSSessionId = nil
                                    let shouldCommit = pan.pendingEnd && pan.pendingCommit
                                    self.finishJS(target:shouldCommit ? target : origin,report:shouldCommit,jsSessionId:jsSessionId)
                                    if !shouldCommit { self.schedulePrecache() }
                                    return
                                }
                                if forward {
                                    curlView.setBackTexture(destTex)
                                } else {
                                    curlView.prepare(front:destTex,back:curTex,initialProgress:pan.progress,angle:pan.angle,isSpread:isSpread,isDark:isDark,paperColor:self.currentPaperRGB)
                                }
                                pan.ready = true
                                self.activePan = pan
                                if pan.pendingEnd {
                                    self.finishPan(pan:pan,commit:pan.pendingCommit,velocityX:pan.pendingVelocity)
                                }
                            }
                        }
                    }
                }
            }
        }

        private func finishPan(pan: ActivePanState, commit: Bool, velocityX: CGFloat) {
            guard webView != nil, let curlView else { activePan = nil; return }
            pan.destFallbackWork?.cancel()
            var updated = pan
            updated.animatingCommit = commit
            updated.destFallbackWork = nil
            activePan = updated
            let endP: Float = commit ? (pan.forward ? 1.0 : 0.0) : (pan.forward ? 0.0 : 1.0)
            let rem = Double(abs(endP - pan.progress))
            let span = Double(max(180, (hostView?.bounds.width ?? 390) * 0.72))
            let baseDur = max(0.12, min(0.28, rem * 0.26))
            let vel = Double(abs(velocityX))
            let dur = (commit && vel > 260) ? max(0.11, min(baseDur, (rem * span) / (vel * 1.25))) : baseDur
            curlView.animate(to:endP,duration:dur) { [weak self] in
                guard let self, self.curlSessionID == pan.sid else { return }
                self.activePan = nil
                self.activeJSSessionId = nil
                if commit {
                    self.pageHaptic.impactOccurred(intensity:0.55)
                    curlView.hideAndRelease()
                    self.finishJS(target:pan.target,report:true,jsSessionId:pan.jsSessionId)
                } else {
                    self.pendingPanSettleSID = pan.sid
                    self.panSettleFallbackWork?.cancel()
                    let fallback = DispatchWorkItem { [weak self] in
                        self?.completePanSettle(expectedSID:pan.sid)
                    }
                    self.panSettleFallbackWork = fallback
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.09,execute:fallback)
                    self.finishJS(target:pan.origin,report:false,jsSessionId:pan.jsSessionId)
                }
            }
        }

        private func handleCurlTurn(forward: Bool, origin: Int, target: Int, isSpread: Bool, isDark: Bool, jsSessionId: Int?) {
            if activePan != nil {
                finishJS(target:origin,report:false,jsSessionId:jsSessionId)
                return
            }
            guard let webView, let curlView, curlView.isReady, curlView.isHidden else {
                clearSnapshotWatchdog()
                clearPanSettle()
                activeJSSessionId = nil
                curlSessionID += 1
                curlView?.hideAndRelease()
                finishJS(target:target,report:true,jsSessionId:jsSessionId)
                return
            }
            curlSessionID += 1
            let sid = curlSessionID
            activeJSSessionId = jsSessionId
            precacheWork?.cancel()
            armSnapshotWatchdog(sid:sid,finishTarget:target,jsSessionId:jsSessionId)

            let startTurnWithFront: (MTLTexture) -> Void = { [weak self] curTex in
                guard let self, self.curlSessionID == sid else { return }
                let paperRGB = self.currentPaperRGB
                let paperTex = self.paperTexture(for:curlView) ?? curTex
                curlView.prepare(front:curTex,back:paperTex,initialProgress:0,angle:0,isSpread:isSpread,isDark:isDark,paperColor:paperRGB)
                webView.evaluateJavaScript("window.acdianEpubPreviewSpread && window.acdianEpubPreviewSpread(\(target))") { [weak self] _, _ in
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.004) { [weak self] in
                        guard let self, self.curlSessionID == sid else { return }
                        let destCfg = WKSnapshotConfiguration()
                        destCfg.afterScreenUpdates = true
                        webView.takeSnapshot(with:destCfg) { [weak self, weak curlView] destImg, _ in
                            guard let self, let curlView, self.curlSessionID == sid else { return }
                            guard let destImg else {
                                self.clearSnapshotWatchdog()
                                curlView.hideAndRelease()
                                self.activeJSSessionId = nil
                                self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                                return
                            }
                            self.precacheQueue.async { [weak self, weak curlView] in
                                guard let curlView else { return }
                                let destTex = curlView.makeTexture(from:destImg)
                                DispatchQueue.main.async { [weak self, weak curlView] in
                                    guard let self, let curlView, self.curlSessionID == sid else { return }
                                    self.clearSnapshotWatchdog()
                                    guard let destTex else {
                                        curlView.hideAndRelease()
                                        self.activeJSSessionId = nil
                                        self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                                        return
                                    }
                                    let front = forward ? curTex : destTex
                                    let back = forward ? destTex : curTex
                                    let startP: Float = forward ? 0.0 : 1.0
                                    let endP: Float = forward ? 1.0 : 0.0
                                    let angle: Float = forward ? -0.09 : 0.07
                                    curlView.prepare(front:front,back:back,initialProgress:startP,angle:angle,isSpread:isSpread,isDark:isDark,paperColor:self.currentPaperRGB)
                                    curlView.animate(to:endP,duration:0.26) { [weak self] in
                                        guard let self, self.curlSessionID == sid else { return }
                                        self.activeJSSessionId = nil
                                        self.pageHaptic.impactOccurred(intensity:0.5)
                                        curlView.hideAndRelease()
                                        self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if let curTex = takeCachedTextureIfValid(for:webView) {
                startTurnWithFront(curTex)
                return
            }

            let curCfg = WKSnapshotConfiguration()
            curCfg.afterScreenUpdates = false
            webView.takeSnapshot(with:curCfg) { [weak self, weak curlView] img, _ in
                guard let self, let curlView, self.curlSessionID == sid else { return }
                guard let img else {
                    self.clearSnapshotWatchdog()
                    self.activeJSSessionId = nil
                    curlView.hideAndRelease()
                    self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                    return
                }
                self.precacheQueue.async { [weak self, weak curlView] in
                    guard let curlView else { return }
                    let curTex = curlView.makeTexture(from:img)
                    DispatchQueue.main.async { [weak self, weak curlView] in
                        guard let self, let curlView, self.curlSessionID == sid else { return }
                        guard let curTex else {
                            self.clearSnapshotWatchdog()
                            self.activeJSSessionId = nil
                            curlView.hideAndRelease()
                            self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                            return
                        }
                        startTurnWithFront(curTex)
                    }
                }
            }
        }

        private static func parseSemanticAnchor(from dict: [String:Any]?) -> SemanticAnchor? {
            guard let dict else { return nil }
            let href = dict["chapterHref"] as? String ?? ""
            let chIdx = dict["chapterIndex"] as? Int ?? 0
            let cfi = dict["cfi"] as? String ?? ""
            let off = dict["textOffset"] as? Int ?? 0
            let qPre = dict["quotePrefix"] as? String ?? ""
            let qExact = dict["quoteExact"] as? String ?? ""
            let chFrac = dict["chapterFraction"] as? Double ?? 0
            return SemanticAnchor(
                chapterHref:href,
                chapterIndex:chIdx,
                cfi:cfi,
                textOffset:off,
                quotePrefix:String(qPre.prefix(24)),
                quoteExact:String(qExact.prefix(32)),
                chapterFraction:chFrac
            )
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String:Any], let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                isReady = true
                if let sa = pendingSafeArea { pushSafeArea(top:sa.0,bottom:sa.1,left:sa.2,right:sa.3) }
                if fontRefreshPendingBeforeReady {
                    fontRefreshPendingBeforeReady = false
                    pushRefreshedFonts()
                }
                if highlightsDirtyBeforeReady {
                    highlightsDirtyBeforeReady = false
                    pushHighlights(lastHighlightsJSON)
                }
                if let jump = pendingJumpAfterReady {
                    pendingJumpAfterReady = nil
                    applyJump(jump)
                }
                if let remoteJump = pendingRemoteAnchorJumpAfterReady {
                    pendingRemoteAnchorJumpAfterReady = nil
                    applyRemoteAnchorJump(remoteJump)
                }
                if let searchJump = pendingSearchJumpAfterReady {
                    pendingSearchJumpAfterReady = nil
                    applySearchJump(searchJump)
                }
                schedulePrecache()
                parent.onReady()
            case "panSettled":
                completePanSettle()
            case "metrics":
                let pIdx = body["pageIndex"] as? Int ?? 0
                let pCnt = max(1,body["pageCount"] as? Int ?? 1)
                let chIdx = body["chapterIndex"] as? Int ?? 0
                let frac = body["fraction"] as? Double ?? 0
                let isInitial = body["isInitial"] as? Bool ?? false
                let anchor = Self.parseSemanticAnchor(from:body["semanticAnchor"] as? [String:Any])
                if let anchor { latestAnchor = anchor }
                latestFraction = frac
                if lastReportedPage != pIdx {
                    lastReportedPage = pIdx
                    cachedCurTex = nil
                }
                updateHotChaptersAround(chIdx)
                schedulePrecache(forPage:pIdx)
                parent.onMetrics(pIdx,pCnt,chIdx,frac,anchor,isInitial)
            case "toggleChrome":
                parent.onToggleChrome()
            case "internalJump":
                let fromPage = body["fromPage"] as? Int ?? 1
                let fromFrac = body["fromFraction"] as? Double ?? 0
                parent.onInternalJump(fromPage,fromFrac)
            case "curlCancel":
                if let pan = activePan, pan.jsSessionId == nil {
                    return
                }
                if let msgSid = body["sessionId"] as? Int,
                   let activeJS = activePan?.jsSessionId ?? activeJSSessionId,
                   msgSid < activeJS {
                    return
                }
                clearSnapshotWatchdog()
                clearPanSettle()
                activePan?.destFallbackWork?.cancel()
                activePan = nil
                activeJSSessionId = nil
                curlSessionID += 1
                curlView?.hideAndRelease()
            case "curlTurn":
                let forward = body["forward"] as? Bool ?? true
                let origin = body["originSpread"] as? Int ?? 0
                let target = body["targetSpread"] as? Int ?? 0
                let isSpread = body["isSpread"] as? Bool ?? false
                let isDark = body["isDark"] as? Bool ?? false
                let jsSid = body["sessionId"] as? Int
                handleCurlTurn(forward:forward,origin:origin,target:target,isSpread:isSpread,isDark:isDark,jsSessionId:jsSid)
            case "highlightAdd":
                let customID = body["id"] as? String
                let chIdx = body["chapterIndex"] as? Int ?? 0
                let chHref = body["chapterHref"] as? String ?? ""
                let txtAnchor = body["textAnchor"] as? String ?? ""
                let startOff = body["startOffset"] as? Int ?? 0
                let endOff = body["endOffset"] as? Int ?? 0
                let ctxPrefix = body["contextPrefix"] as? String ?? ""
                let pageNum = body["pageNumber"] as? Int ?? 1
                let text = body["text"] as? String ?? ""
                let color = EPUBHighlightColor(rawValue:body["color"] as? String ?? "pink") ?? .pink
                let note = body["note"] as? String ?? ""
                parent.onHighlightAdd(customID,chHref,txtAnchor,chIdx,startOff,endOff,ctxPrefix,pageNum,text,color,note)
            case "selectionState":
                hasActiveSelection = body["active"] as? Bool ?? false
                if hasActiveSelection {
                    (webView as? IOSEPUBNativeWebView)?.dismissHighlightMenu()
                }
            case "highlightTap":
                if let id = body["id"] as? String {
                    let text = body["text"] as? String ?? ""
                    if let nativeWebView = webView as? IOSEPUBNativeWebView {
                        let x = body["x"] as? Double ?? Double(nativeWebView.bounds.midX)
                        let y = body["y"] as? Double ?? Double(nativeWebView.bounds.midY)
                        nativeWebView.presentHighlightMenu(id:id,text:text,at:CGPoint(x:x,y:y))
                    } else {
                        parent.onHighlightTap(id,text)
                    }
                }
            case "highlightDelete":
                if let id = body["id"] as? String {
                    parent.onHighlightDelete(id)
                }
            case "copyText":
                if let text = body["text"] as? String {
                    UIPasteboard.general.string = text
                }
            case "lookupText":
                if let text = body["text"] as? String {
                    let trimmed = text.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !trimmed.isEmpty { presentDictionary(term:trimmed) }
                }
            case "shareText":
                if let text = body["text"] as? String {
                    let trimmed = text.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !trimmed.isEmpty { presentShare(text:trimmed) }
                }
            case "external":
                if let href = body["href"] as? String,
                   let url = URL(string:href),
                   let scheme = url.scheme?.lowercased(),
                   ["http", "https", "mailto"].contains(scheme) {
                    UIApplication.shared.open(url)
                }
            default:
                break
            }
        }

        private func topViewController() -> UIViewController? {
            guard let scene = hostView?.window?.windowScene ?? UIApplication.shared.connectedScenes.first as? UIWindowScene,
                  var vc = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return nil }
            while let presented = vc.presentedViewController { vc = presented }
            return vc
        }

        private func presentDictionary(term: String) {
            guard let vc = topViewController() else { return }
            let dict = UIReferenceLibraryViewController(term:term)
            dict.modalPresentationStyle = .pageSheet
            vc.present(dict,animated:true)
        }

        private func presentShare(text: String) {
            guard let vc = topViewController() else { return }
            let activity = UIActivityViewController(activityItems:[text],applicationActivities:nil)
            if let pop = activity.popoverPresentationController, let hostView {
                pop.sourceView = hostView
                pop.sourceRect = CGRect(x:hostView.bounds.midX,y:hostView.bounds.midY,width:1,height:1)
            }
            vc.present(activity,animated:true)
        }
    }
}

struct IOSEPUBReaderScreen: View {
    let url: URL
    let relativePath: String
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var book: EPUBBook?
    @State private var webReady = false
    @State private var loadError: String?
    @State private var chapterIndex = 0
    @State private var pageIndex = 0
    @State private var pageCount = 1
    @State private var overallFraction: Double = 0
    @State private var initialAnchor: SemanticAnchor?
    @State private var initialHighlightID: String?
    @State private var jumpSignal: (id: Int, elementID: String?, fraction: Double?, highlightID: String?) = (0, nil, nil, nil)
    @State private var remoteAnchorJumpSignal: (id: Int, anchor: SemanticAnchor?, fraction: Double?) = (0, nil, nil)
    @State private var lastPersistedAt: Date = .distantPast
    @State private var searchJumpSignal: (id: Int, chapterIndex: Int, matchQuote: String, matchPrefix: String, textOffset: Int) = (0, 0, "", "", 0)
    @State private var highlights: [EPUBHighlight] = []
    @State private var highlightsJSON = "[]"
    @State private var showChrome = false
    @State private var showTOC = false
    @State private var showHighlights = false
    @State private var showSearch = false
    @State private var showAppearance = false
    @State private var tappedHighlight: (id: String, text: String)?
    @State private var copiedHighlight = false
    @State private var copyCheckID = UUID()
    @State private var copyCheckTask: DispatchWorkItem?
    @State private var searchQuery = ""
    @State private var searchHits: [EPUBSearchHit] = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var bookSearchFocused: Bool
    private enum IPadDrawerPanel: Equatable {
        case toc
        case highlights
    }

    @State private var prefs = EPUBPreferences.load()
    @State private var lastLightTheme: EPUBThemeMode = .auto
    @State private var findSignal = 0
    @State private var returnBookmark: (page: Int, fraction: Double)?
    @State private var scrubOrigin: (page: Int, fraction: Double)?
    @ObservedObject private var fontLoader = EPUBFontLoader.shared

    private var activeIPadDrawer: IPadDrawerPanel? {
        guard sizeClass == .regular else { return nil }
        if showTOC { return .toc }
        if showHighlights { return .highlights }
        return nil
    }

    private func openTOC() {
        if sizeClass == .regular {
            withAnimation(ACPaperMotion.sheetPull) {
                showHighlights = false
                showTOC.toggle()
            }
        } else {
            showHighlights = false
            showTOC = true
        }
    }

    private func openHighlights() {
        if sizeClass == .regular {
            withAnimation(ACPaperMotion.sheetPull) {
                showTOC = false
                showHighlights.toggle()
            }
        } else {
            showTOC = false
            showHighlights = true
        }
    }

    private func closeDrawers() {
        if sizeClass == .regular {
            withAnimation(ACPaperMotion.sheetPull) {
                showTOC = false
                showHighlights = false
            }
        } else {
            showTOC = false
            showHighlights = false
        }
    }

    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }

    private var effectivePrefs: EPUBPreferences {
        var p = prefs
        if isPhone {
            p.layout = .single
        }
        return p
    }

    private var currentPalette: EPUBThemePalette {
        prefs.theme.palette(systemDark:scheme == .dark)
    }

    private var openingBookTitle: String {
        if let title = book?.title, !title.isEmpty { return title }
        return BookStore.cleanFilenameTitle(url.deletingPathExtension().lastPathComponent)
    }

    private func closeReader() {
        (model.services as? IOSPlatformServices)?.readerStatusBarHidden = false
        if model.activeModuleID == nil {
            model.goHome()
        } else {
            model.openBookLibrary()
        }
    }

    private var readerBackground: Color {
        readerColor(hex:currentPalette.bg)
    }

    private var accentHex: String {
        currentPalette.dark ? ACPalette.magentaHexDark : ACPalette.magentaHexLight
    }

    private var localeID: String { model.language.rawValue }

    private var resolvedVaultRoot: URL? {
        if let root = model.index?.root { return root }
        if let path = UserDefaults.standard.string(forKey:"pagesPath"), !path.isEmpty {
            return URL(fileURLWithPath:path,isDirectory:true)
        }
        return try? PagesStorage.resolve().root
    }

    var body: some View {
        ZStack {
            readerBackground.ignoresSafeArea()
            if let book {
                IOSEPUBWebView(
                    book:book,
                    initialAnchor:initialAnchor,
                    initialFraction:overallFraction,
                    initialHighlights:highlights,
                    initialHighlightID:initialHighlightID,
                    jumpSignal:jumpSignal,
                    remoteAnchorJumpSignal:remoteAnchorJumpSignal,
                    searchJumpSignal:searchJumpSignal,
                    highlightsJSON:highlightsJSON,
                    uiLabels:[
                        "highlight": model.localized("高亮"),
                        "copy": model.localized("复制"),
                        "lookup": model.localized("查询"),
                        "share": model.localized("分享"),
                        "delete": model.localized("删除")
                    ],
                    prefs:effectivePrefs,
                    systemDark:scheme == .dark,
                    accentHex:accentHex,
                    showChrome:showChrome,
                    fontRevision:fontLoader.revision,
                    findSignal:findSignal,
                    onReady:{
                        withAnimation(.easeOut(duration:0.24)) { webReady = true }
                    },
                    onMetrics:{ pIdx, pCnt, chIdx, frac, anchor, isInitial in
                        pageIndex = pIdx
                        pageCount = pCnt
                        chapterIndex = chIdx
                        overallFraction = frac
                        if !isInitial {
                            persistProgress(book:book,chapterIndex:chIdx,fraction:frac,anchor:anchor)
                        }
                    },
                    onToggleChrome:{
                        withAnimation(.easeInOut(duration:0.2)) { showChrome.toggle() }
                    },
                    onInternalJump:{ fromPage, fromFrac in
                        withAnimation(.easeOut(duration:0.2)) {
                            returnBookmark = (fromPage, fromFrac)
                        }
                    },
                    onHighlightTap:{ id, text in
                        tappedHighlight = (id, text)
                    },
                    onHighlightAdd:{ customID, chHref, txtAnchor, chIdx, startOff, endOff, ctxPrefix, pageNum, text, color, note in
                        guard let root = resolvedVaultRoot else { return }
                        let chTitle = (chIdx >= 0 && chIdx < book.chapters.count) ? book.chapters[chIdx].title : ""
                        let resolvedHref = chHref.isEmpty && chIdx >= 0 && chIdx < book.chapters.count ? book.chapters[chIdx].relativePath : chHref
                        let hlID = customID ?? ("hl_" + String(UUID().uuidString.prefix(8)).lowercased())
                        let item = EPUBHighlight(
                            id:hlID,
                            bookID:book.bookID,
                            bookRelativePath:relativePath,
                            chapterIndex:chIdx,
                            chapterTitle:chTitle,
                            chapterHref:resolvedHref.isEmpty ? nil : resolvedHref,
                            textAnchor:txtAnchor.isEmpty ? nil : txtAnchor,
                            pageNumber:pageNum,
                            startOffset:startOff,
                            endOffset:endOff,
                            contextPrefix:ctxPrefix,
                            text:text,
                            note:note,
                            color:color,
                            createdAt:Date()
                        )
                        if let res = EPUBHighlightStore.upsert(item,bookID:book.bookID,bookTitle:book.title,author:book.author,root:root) {
                            highlights = res.highlights
                            model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                        }
                    },
                    onHighlightDelete:{ id in
                        guard let root = resolvedVaultRoot else { return }
                        if let res = EPUBHighlightStore.delete(id:id,bookID:book.bookID,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root) {
                            highlights = res.highlights
                            model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                        }
                    }
                )
                .ignoresSafeArea()
                .opacity(webReady ? 1 : 0)
                .scaleEffect(webReady ? 1.0 : 0.992)

                if showChrome {
                    VStack(spacing:0) {
                        topOverlay(book:book)
                        Spacer()
                        bottomOverlay(book:book)
                    }
                    .transition(.opacity)
                }

                if let rb = returnBookmark {
                    VStack {
                        Spacer()
                        HStack {
                            returnBookmarkPill(page:rb.page,fraction:rb.fraction)
                            Spacer()
                        }
                        .padding(.leading,18)
                        .padding(.bottom,showChrome ? 78 : 14)
                    }
                    .transition(.move(edge:.bottom).combined(with:.opacity))
                }
                if let panel = activeIPadDrawer {
                    Color.black.opacity(0.28)
                        .ignoresSafeArea()
                        .onTapGesture {
                            closeDrawers()
                        }
                        .transition(.opacity)
                        .zIndex(28)

                    HStack(spacing:0) {
                        ipadPullOutDrawer(panel:panel,book:book)
                        Spacer(minLength:0)
                    }
                    .transition(.asymmetric(
                        insertion:.modifier(
                            active:ACPaperGatefoldModifier(progress:0,edge:.leading,tornMargin:30,slideWidth:320),
                            identity:ACPaperGatefoldModifier(progress:1,edge:.leading,tornMargin:30,slideWidth:320)
                        ),
                        removal:.modifier(
                            active:ACPaperGatefoldModifier(progress:0,edge:.leading,tornMargin:30,slideWidth:320),
                            identity:ACPaperGatefoldModifier(progress:1,edge:.leading,tornMargin:30,slideWidth:320)
                        )
                    ))
                    .zIndex(30)
                }

                if let hl = tappedHighlight {
                    ZStack(alignment:.bottom) {
                        Color.black.opacity(0.22)
                            .ignoresSafeArea()
                            .onTapGesture { tappedHighlight = nil }
                        HStack(spacing:0) {
                            Button {
                                if !hl.text.isEmpty { UIPasteboard.general.string = hl.text }
                                tappedHighlight = nil
                                copyCheckTask?.cancel()
                                copyCheckID = UUID()
                                copiedHighlight = true
                                let work = DispatchWorkItem {
                                    copiedHighlight = false
                                }
                                copyCheckTask = work
                                DispatchQueue.main.asyncAfter(deadline:.now() + 0.5,execute:work)
                            } label: {
                                ACCharcoalIcon(glyph:.clipboard,size:16)
                                    .frame(width:52,height:48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                            .accessibilityLabel(model.localized("复制"))

                            ACPerforation(axis:.vertical,color:Color.ink,opacity:0.35)
                                .frame(height:24)

                            Button {
                                if let root = resolvedVaultRoot {
                                    if let res = EPUBHighlightStore.delete(id:hl.id,bookID:book.bookID,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root) {
                                        highlights = res.highlights
                                        model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                                    }
                                }
                                tappedHighlight = nil
                            } label: {
                                ACCharcoalIcon(glyph:.trash,size:16,tint:.rose)
                                    .frame(width:52,height:48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.medium))
                            .accessibilityLabel(model.localized("删除"))
                        }
                        .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                        .shadow(color:.black.opacity(0.12),radius:16,x:0,y:6)
                        .padding(.bottom,44)
                        .environment(\.colorScheme,currentPalette.dark ? .dark : .light)
                    }
                    .transition(.opacity.combined(with:.scale(scale:0.94)))
                    .zIndex(40)
                }

                if copiedHighlight {
                    ACBrushCheckView(size:36,animated:true)
                        .id(copyCheckID)
                        .padding(10)
                        .background { ACSoftPaperMist(spread:16,centerOpacity:0.72) }
                        .environment(\.colorScheme,currentPalette.dark ? .dark : .light)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        .zIndex(45)
                        .onDisappear {
                            copyCheckTask?.cancel()
                            copyCheckTask = nil
                        }
                }
            } else if let loadError {
                ZStack {
                    PaperSurface()
                    VStack(spacing:14) {
                        ACSignalArtwork(kind:.stack,height:96)
                        Text(loadError)
                            .font(.editorial(13.5))
                            .foregroundStyle(Color.ink.opacity(0.68))
                            .multilineTextAlignment(.center)
                    }
                    .padding(28)
                }
                fallbackCloseOverlay
                    .transition(.opacity)
            }

            if loadError == nil && !webReady {
                BookOpeningShimmer(palette:currentPalette,bookTitle:openingBookTitle)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .zIndex(20)
                if !showChrome {
                    fallbackCloseOverlay
                        .transition(.opacity)
                        .zIndex(21)
                }
            }
        }
        .animation(ACPaperMotion.sheetPull,value:activeIPadDrawer)
        .animation(.spring(response:0.24,dampingFraction:0.82),value:tappedHighlight?.id)
        .animation(.easeOut(duration:0.16),value:copiedHighlight)
        .toolbar(.hidden,for:.navigationBar)
        .statusBarHidden(!showChrome)
        .persistentSystemOverlays(!showChrome ? .hidden : .automatic)
        .onChange(of:showChrome) { _, visible in
            (model.services as? IOSPlatformServices)?.readerStatusBarHidden = !visible
        }
        .onChange(of:prefs) { _, updated in
            updated.save()
            fontLoader.ensureFont(updated.font)
            if !updated.theme.palette(systemDark:scheme == .dark).dark {
                lastLightTheme = updated.theme
            }
        }
        .onAppear {
            (model.services as? IOSPlatformServices)?.readerStatusBarHidden = !showChrome
            fontLoader.ensureFont(prefs.font)
            if !prefs.theme.palette(systemDark:scheme == .dark).dark {
                lastLightTheme = prefs.theme
            } else if prefs.theme != .night {
                lastLightTheme = prefs.theme
            }
        }
        .onDisappear {
            searchTask?.cancel()
            if let book {
                BookStore.flushPendingProgress(for:book.bookID,sync:false)
            }
            if !DocumentKernel.shared.capabilities(for:model.selected).contains(.hidesTabStrip) {
                (model.services as? IOSPlatformServices)?.readerStatusBarHidden = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:.acdianBookProgressDidChange)) { _ in
            guard let book else { return }
            if let latest = BookStore.progress(for:book.bookID,legacyRelativePath:relativePath,root:resolvedVaultRoot),
               latest.lastReadAt > lastPersistedAt.addingTimeInterval(1.0) {
                lastPersistedAt = latest.lastReadAt
                overallFraction = latest.overallFraction
                chapterIndex = latest.chapterIndex
                if latest.semanticAnchor != nil || latest.overallFraction > 0.0001 {
                    remoteAnchorJumpSignal = (remoteAnchorJumpSignal.id + 1, latest.semanticAnchor, latest.overallFraction)
                }
            }
        }
        .onChange(of:model.index?.root) { _, root in
            guard let root, let book, highlights.isEmpty else { return }
            let relPath = relativePath
            let bid = book.bookID
            Task.detached(priority:.utility) {
                BookStore.syncProgressFromVault(root:root)
                if let hls = EPUBHighlightStore.loadIfAvailable(bookID:bid,bookRelativePath:relPath,root:root), !hls.isEmpty {
                    await MainActor.run { highlights = hls }
                }
            }
        }
        .onChange(of:model.anchor) { _, next in
            if next.hasPrefix("hl=") {
                let hlID = String(next.dropFirst(3))
                jumpSignal = (jumpSignal.id + 1, nil, nil, hlID)
                model.anchor = ""
            } else if next.hasPrefix("#hl=") {
                let hlID = String(next.dropFirst(4))
                jumpSignal = (jumpSignal.id + 1, nil, nil, hlID)
                model.anchor = ""
            }
        }
        .onChange(of:searchQuery) { _, next in
            if let book {
                scheduleBookSearch(book:book,query:next)
            }
        }
        .sheet(isPresented:Binding(get:{ sizeClass != .regular && showTOC },set:{ if !$0 { showTOC = false } })) {
            if let book {
                tocSheet(book:book)
                    .presentationDetents([.medium,.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented:Binding(get:{ sizeClass != .regular && showHighlights },set:{ if !$0 { showHighlights = false } })) {
            if let book {
                highlightsSheet(book:book)
                    .presentationDetents([.medium,.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented:$showSearch) {
            if let book {
                searchSheet(book:book)
                    .presentationDetents([.medium,.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented:$showAppearance) {
            iosReadingSettingsSheet
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { note in
            let isSplitFind = (note.userInfo?["split"] as? Bool) == true
            let thisIsSplit = model.splitEntry?.relativePath == relativePath && model.selected != nil
            guard isSplitFind == thisIsSplit else { return }
            guard book != nil else { return }
            closeDrawers()
            showAppearance = false
            showSearch = true
        }
        .sensoryFeedback(.selection,trigger:prefs)
        .onChange(of:highlights) { _, updated in
            highlightsJSON = EPUBHighlightStore.jsonString(for:updated)
        }
        .task(id:url) {
            loadError = nil
            highlights = []
            highlightsJSON = "[]"
            webReady = false
            initialHighlightID = nil
            fontLoader.ensureFont(prefs.font)
            do {
                try await ReaderFiles.materialize(url)
                let root = resolvedVaultRoot
                let relPath = relativePath
                let (loaded, loadedHighlights, saved) = try await Task.detached(priority:.userInitiated) {
                    let parsed = try EPUBParser.openBook(at:url)
                    var hl: [EPUBHighlight]? = nil
                    if let root {
                        BookStore.syncProgressFromVault(root:root)
                        hl = EPUBHighlightStore.loadIfAvailable(bookID:parsed.bookID,bookRelativePath:relPath,root:root)
                    }
                    let prog = BookStore.progress(for:parsed.bookID,legacyRelativePath:relPath,root:root)
                    return (parsed, hl, prog)
                }.value
                if let loadedHighlights {
                    highlights = loadedHighlights
                    highlightsJSON = EPUBHighlightStore.jsonString(for:loadedHighlights)
                }
                let rawAnchor = model.anchor
                let anchorHL: String?
                if rawAnchor.hasPrefix("hl=") {
                    anchorHL = String(rawAnchor.dropFirst(3))
                } else if rawAnchor.hasPrefix("#hl=") {
                    anchorHL = String(rawAnchor.dropFirst(4))
                } else {
                    anchorHL = nil
                }
                if anchorHL != nil { model.anchor = "" }
                initialHighlightID = anchorHL
                lastPersistedAt = saved?.lastReadAt ?? .distantPast
                overallFraction = saved?.overallFraction ?? 0
                initialAnchor = saved?.semanticAnchor
                book = loaded
                let searchInput = loaded.tieredSearchInput()
                DispatchQueue.global(qos:.utility).async {
                    TieredSearchEngine.shared.indexBookIfNeeded(searchInput)
                }
            } catch {
                loadError = error.localizedDescription
                showChrome = true
                (model.services as? IOSPlatformServices)?.readerStatusBarHidden = false
            }
        }
    }

    private func epubStableSeed(_ text: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for byte in text.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    private var fallbackCloseOverlay: some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        return VStack {
            HStack {
                Button {
                    closeReader()
                } label: {
                    ACCharcoalIcon(glyph:.close,size:13.5)
                        .frame(width:44,height:44)
                        .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                        .shadow(color:.black.opacity(0.12),radius:16,x:0,y:6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("返回"))
                Spacer()
            }
            .padding(.horizontal,16)
            .padding(.top,6)
            Spacer()
        }
        .environment(\.colorScheme,isDarkTheme ? .dark : .light)
    }

    private func topOverlay(book: EPUBBook) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        return HStack(spacing:0) {
            Button {
                closeReader()
            } label: {
                ACCharcoalIcon(glyph:.close,size:13.5)
                    .frame(width:44,height:44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
            .accessibilityLabel(model.localized("返回"))

            Rectangle().fill(Color.ink.opacity(0.24)).frame(width:1,height:24)

            HStack(spacing:6) {
                Text(book.title)
                    .font(.editorial(13.5,weight:.bold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal,10)
            .frame(maxWidth:.infinity,alignment:.leading)

            Rectangle().fill(Color.ink.opacity(0.24)).frame(width:1,height:24)

            HStack(spacing:0) {
                Button {
                    if isDarkTheme {
                        prefs.theme = lastLightTheme.palette(systemDark:scheme == .dark).dark ? .paper : lastLightTheme
                    } else {
                        lastLightTheme = prefs.theme
                        prefs.theme = .night
                    }
                } label: {
                    Image(systemName:isDarkTheme ? "sun.max" : "moon")
                        .font(.system(size:14,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized(isDarkTheme ? "浅色" : "深色"))

                Rectangle().fill(Color.ink.opacity(0.18)).frame(width:1,height:20)

                Button {
                    showSearch = true
                } label: {
                    ACCharcoalIcon(glyph:.search,size:15)
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("查找"))

                Rectangle().fill(Color.ink.opacity(0.18)).frame(width:1,height:20)

                Button {
                    openHighlights()
                } label: {
                    ACCharcoalIcon(glyph:.highlighter,size:15.5,active:!highlights.isEmpty,tint:highlights.isEmpty ? .ink : .rose)
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("高亮与笔记"))
            }
        }
        .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
        .shadow(color:.black.opacity(0.12),radius:16,x:0,y:6)
        .padding(.horizontal,16)
        .padding(.top,6)
        .environment(\.colorScheme,isDarkTheme ? .dark : .light)
    }

    private func bottomOverlay(book: EPUBBook) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        let scrubberBinding = Binding<Double>(
            get:{ overallFraction },
            set:{ next in
                if scrubOrigin == nil {
                    scrubOrigin = (pageIndex + 1, overallFraction)
                }
                overallFraction = next
                jumpSignal = (jumpSignal.id + 1, nil, next, nil)
            }
        )
        return HStack(spacing:0) {
            VStack(alignment:.leading,spacing:2) {
                if pageCount > 1 {
                    EPUBBookmarkRibbonScrubber(
                        value:scrubberBinding,
                        pageNumber:pageIndex + 1,
                        pageCount:pageCount,
                        accent:Color.acPink,
                        inkColor:Color.ink,
                        isDark:isDarkTheme,
                        trackWidth:isPhone ? 148 : 220,
                        showPercentage:true,
                        tooltipAbove:true
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance:0).onEnded { _ in
                            if let origin = scrubOrigin, abs(origin.fraction - overallFraction) > 0.015 {
                                withAnimation(.easeOut(duration:0.2)) {
                                    returnBookmark = origin
                                }
                            }
                            scrubOrigin = nil
                        }
                    )
                }
                HStack(spacing:6) {
                    Text("\(pageIndex + 1) / \(pageCount)")
                        .font(ACFont.tech(10,weight:.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.ink.opacity(0.68))
                }
            }
            .padding(.horizontal,14)
            .padding(.vertical,8)

            Spacer(minLength:4)

            Rectangle().fill(Color.ink.opacity(0.24)).frame(width:1,height:32)

            Menu {
                Button {
                    openTOC()
                } label: {
                    Label(model.localized("目录"),systemImage:"list.bullet.rectangle")
                }

                Divider()

                Button {
                    showAppearance = true
                } label: {
                    Label(model.localized("主题与设置"),systemImage:"textformat.size")
                }
            } label: {
                Text("Aa")
                    .font(.editorial(14,weight:.bold))
                    .foregroundStyle(Color.ink)
                    .frame(minWidth:48,minHeight:44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
            .accessibilityLabel(model.localized("主题与设置"))
        }
        .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
        .shadow(color:.black.opacity(0.12),radius:16,x:0,y:6)
        .padding(.horizontal,16)
        .padding(.bottom,8)
        .environment(\.colorScheme,isDarkTheme ? .dark : .light)
    }

    private func returnBookmarkPill(page: Int, fraction: Double) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        return VStack(spacing:3) {
            HStack(spacing:6) {
                Button {
                    jumpSignal = (jumpSignal.id + 1, nil, fraction, nil)
                    withAnimation(.easeOut(duration:0.18)) { returnBookmark = nil }
                } label: {
                    HStack(spacing:5) {
                        ACCharcoalIcon(glyph:.restore,size:13.5,tint:.rose)
                        Text("\(page)")
                            .font(ACFont.tech(12,weight:.bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.ink)
                    }
                    .padding(.horizontal,4)
                    .frame(minWidth:44,minHeight:44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.language.localized("返回第 %@ 页",arguments:[model.language.number(page)]))

                Button {
                    withAnimation(.easeOut(duration:0.18)) { returnBookmark = nil }
                } label: {
                    ACCharcoalIcon(glyph:.close,size:11.5,tint:.muted)
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("取消"))
            }
        }
        .padding(.horizontal,6)
        .background {
            ACSoftPaperMist(tint:readerColor(hex:currentPalette.bg),spread:18,centerOpacity:0.86)
        }
        .overlay(alignment:.bottom) {
            ACBrushUnderlineView(height:4,animatedDraw:false,seed:0x6A41E92D)
                .padding(.horizontal,6)
                .offset(y:-8)
        }
        .environment(\.colorScheme,isDarkTheme ? .dark : .light)
    }

    private func readerPanelHeader<Trailing: View>(title: String, onClose: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(spacing:10) {
            HStack(alignment:.center,spacing:8) {
                ACPosterTitle(text:title,size:22,animateOverprint:false)
                    .lineLimit(1)
                Spacer(minLength:4)
                trailing()
                Button(action:onClose) {
                    ACCharcoalIcon(glyph:.close,size:12.5)
                        .frame(width:30,height:30)
                        .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .padding(-7)
                .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
                .accessibilityLabel("Close")
                .accessibilityIdentifier("sheetClose")
            }
            ACDoubleRule()
        }
        .padding(.horizontal,18)
        .padding(.top,14)
        .padding(.bottom,6)
    }

    private func ipadPullOutDrawer(panel: IPadDrawerPanel, book: EPUBBook) -> some View {
        let panelW: CGFloat = 320
        let dark = currentPalette.dark
        return ZStack(alignment:.leading) {
            PaperSurface()
                .overlay(Color.rail.opacity(0.45))
                .overlay(alignment:.trailing) {
                    Rectangle().fill(Color.ink.opacity(0.09)).frame(width:0.8)
                }
                .frame(width:panelW)
                .shadow(color:.black.opacity(dark ? 0.42 : 0.10),radius:22,x:6,y:0)
                .ignoresSafeArea()

            Group {
                switch panel {
                case .toc:
                    tocPanelBody(book:book)
                case .highlights:
                    highlightsPanelBody(book:book)
                }
            }
            .frame(width:panelW - 14,alignment:.leading)
            .frame(maxHeight:.infinity,alignment:.topLeading)
            .padding(.leading,7)
        }
        .frame(width:panelW + 30,alignment:.leading)
        .frame(maxHeight:.infinity,alignment:.leading)
        .environment(\.colorScheme,dark ? .dark : .light)
    }

    private func tocPanelBody(book: EPUBBook) -> some View {
        VStack(spacing:0) {
            readerPanelHeader(title:model.localized("目录"),onClose:{ closeDrawers() }) {
                EmptyView()
            }

            if book.toc.isEmpty {
                VStack(spacing:12) {
                    Spacer()
                    ACCutoutArtView(motif:.openSpread,polarity:.roseOnWhite,cornerRadius:14)
                        .frame(width:72,height:72)
                    Spacer()
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:4) {
                        ForEach(book.toc) { item in
                            let isCurrent = item.chapterIndex == chapterIndex
                            Button {
                                let origin = (pageIndex + 1, overallFraction)
                                let targetID = item.fragment.map { "ac-c\(item.chapterIndex)-\($0)" } ?? "ac-ch-\(item.chapterIndex)"
                                chapterIndex = item.chapterIndex
                                jumpSignal = (jumpSignal.id + 1, targetID, nil, nil)
                                closeDrawers()
                                withAnimation(.easeOut(duration:0.18)) {
                                    showChrome = false
                                    returnBookmark = origin
                                }
                            } label: {
                                HStack(spacing:8) {
                                    Capsule(style:.continuous)
                                        .fill(isCurrent ? Color.acPink : Color.clear)
                                        .frame(width:2.5,height:16)
                                    Text(item.title)
                                        .font(.editorial(item.depth == 0 ? 14.5 : 13.5,weight:isCurrent ? .semibold : (item.depth == 0 ? .medium : .regular)))
                                        .foregroundStyle(isCurrent ? Color.ink : Color.ink.opacity(0.80))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength:4)
                                }
                                .padding(.leading,CGFloat(min(3,item.depth)) * 14 + 8)
                                .padding(.trailing,10)
                                .padding(.vertical,8.5)
                                .background {
                                    if isCurrent {
                                        RoundedRectangle(cornerRadius:8,style:.continuous)
                                            .fill(Color.ink.opacity(0.065))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                        }
                    }
                    .padding(.horizontal,16)
                    .padding(.vertical,8)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private func tocSheet(book: EPUBBook) -> some View {
        NavigationStack {
            ZStack {
                PaperSurface()
                tocPanelBody(book:book)
            }
            .toolbar(.hidden,for:.navigationBar)
        }
    }

    private func highlightsPanelBody(book: EPUBBook) -> some View {
        VStack(spacing:0) {
            readerPanelHeader(title:model.localized("高亮与笔记"),onClose:{ closeDrawers() }) {
                Button {
                    closeDrawers()
                    model.openBookNotes(bookTitle:book.title,bookRelativePath:relativePath,author:book.author,bookID:book.bookID)
                } label: {
                    ACCharcoalIcon(glyph:.pageDoc,size:14.5)
                        .frame(width:30,height:30)
                        .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                        .frame(width:44,height:44)
                        .contentShape(Rectangle())
                }
                .padding(-7)
                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                .accessibilityLabel(model.localized("打开书摘笔记"))
            }

            if highlights.isEmpty {
                VStack(spacing:12) {
                    Spacer()
                    ACSpriteLoopView(kind:.eye,height:88,fps:4.5)
                    Spacer()
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                List {
                    ForEach(highlights) { item in
                        Button {
                            let origin = (pageIndex + 1, overallFraction)
                            jumpSignal = (jumpSignal.id + 1, nil, nil, item.id)
                            closeDrawers()
                            withAnimation(.easeOut(duration:0.18)) {
                                showChrome = false
                                returnBookmark = origin
                            }
                        } label: {
                            EPUBHighlightRow(item:item,isDark:currentPalette.dark,localeIdentifier:localeID)
                                .padding(10)
                                .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                                .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top:5,leading:16,bottom:5,trailing:16))
                        .swipeActions(edge:.trailing,allowsFullSwipe:true) {
                            Button(role:.destructive) {
                                guard let root = resolvedVaultRoot else { return }
                                if let res = EPUBHighlightStore.delete(id:item.id,bookID:book.bookID,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root) {
                                    highlights = res.highlights
                                    model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                                }
                            } label: {
                                Label(model.localized("删除"),systemImage:"trash")
                            }
                            .tint(Color.acPink)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private func highlightsSheet(book: EPUBBook) -> some View {
        NavigationStack {
            ZStack {
                PaperSurface()
                highlightsPanelBody(book:book)
            }
            .toolbar(.hidden,for:.navigationBar)
        }
    }

    private func scheduleBookSearch(book: EPUBBook, query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in:.whitespacesAndNewlines)
        if trimmed.isEmpty {
            isSearching = false
            searchHits = []
            return
        }
        isSearching = true
        let input = book.tieredSearchInput()
        searchTask = Task {
            try? await Task.sleep(nanoseconds:160_000_000)
            if Task.isCancelled { return }
            let hits = await TieredSearchEngine.shared.searchBook(input,query:trimmed,limit:80)
            if Task.isCancelled { return }
            await MainActor.run {
                searchHits = hits
                isSearching = false
            }
        }
    }

    private func persistProgress(book: EPUBBook, chapterIndex: Int, fraction: Double, anchor: SemanticAnchor?) {
        let chHref = (chapterIndex >= 0 && chapterIndex < book.chapters.count) ? book.chapters[chapterIndex].relativePath : (anchor?.chapterHref ?? "")
        let resolvedAnchor = anchor ?? SemanticAnchor(chapterHref:chHref,chapterIndex:chapterIndex,chapterFraction:0)
        let progress = BookReadingProgress(
            bookID:book.bookID,
            chapterIndex:chapterIndex,
            scrollFraction:resolvedAnchor.chapterFraction,
            chapterCount:max(1, book.chapters.count),
            lastReadAt:Date(),
            chapterHref:chHref,
            semanticAnchor:resolvedAnchor,
            fractionFallback:fraction
        )
        lastPersistedAt = progress.lastReadAt
        BookStore.saveProgress(
            progress,
            for:book.bookID,
            legacyRelativePath:relativePath,
            root:resolvedVaultRoot
        )
    }

    private func searchSheet(book: EPUBBook) -> some View {
        NavigationStack {
            ZStack {
                PaperSurface()
                VStack(spacing:0) {
                    readerPanelHeader(title:model.localized("查找"),onClose:{ showSearch = false }) {
                        EmptyView()
                    }

                    HStack(spacing:8) {
                        ACCharcoalIcon(glyph:.search,size:14,active:true,tint:.rose)
                        TextField(model.localized("书内搜索…"),text:$searchQuery)
                            .font(.editorial(14))
                            .foregroundStyle(Color.ink)
                            .focused($bookSearchFocused)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit {
                                scheduleBookSearch(book:book,query:searchQuery)
                            }
                        if isSearching {
                            ACPressSpinner(size:14)
                        } else if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                ACCharcoalIcon(glyph:.close,size:12,tint:.muted)
                                    .frame(width:44,height:44)
                                    .contentShape(Rectangle())
                            }
                            .padding(.trailing,-12)
                            .buttonStyle(.plain)
                            .accessibilityLabel(model.localized("清除"))
                        }
                    }
                    .padding(.horizontal,12)
                    .frame(height:44)
                    .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                    .padding(.horizontal,16)
                    .padding(.top,12)
                    .padding(.bottom,10)

                    if searchQuery.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                        VStack(spacing:12) {
                            Spacer()
                            ACSignalArtwork(kind:.portal,height:84)
                            Spacer()
                        }
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else if searchHits.isEmpty && !isSearching {
                        VStack(spacing:12) {
                            Spacer()
                            ACSignalArtwork(kind:.portal,height:84)
                            Spacer()
                        }
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else {
                        ScrollView {
                            LazyVStack(alignment:.leading,spacing:10) {
                                ForEach(searchHits) { hit in
                                    Button {
                                        let origin = (pageIndex + 1, overallFraction)
                                        chapterIndex = hit.chapterIndex
                                        searchJumpSignal = (searchJumpSignal.id + 1, hit.chapterIndex, hit.matchQuote, hit.matchPrefix, hit.textOffset)
                                        showSearch = false
                                        withAnimation(.easeOut(duration:0.18)) {
                                            showChrome = false
                                            returnBookmark = origin
                                        }
                                    } label: {
                                        VStack(alignment:.leading,spacing:6) {
                                            HStack(spacing:6) {
                                                Rectangle()
                                                    .fill(Color.acPink)
                                                    .frame(width:5,height:5)
                                                Text(hit.chapterTitle.isEmpty ? "\(hit.chapterIndex + 1)" : hit.chapterTitle)
                                                    .font(ACFont.tech(10,weight:.bold))
                                                    .foregroundStyle(Color.acPink)
                                                    .lineLimit(1)
                                                Spacer()
                                            }
                                            Text(hit.snippet)
                                                .font(.editorial(13.5))
                                                .foregroundStyle(Color.ink)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                        }
                                        .padding(11)
                                        .frame(maxWidth:.infinity,alignment:.leading)
                                        .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                                        .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                                }
                            }
                            .padding(.horizontal,16)
                            .padding(.vertical,8)
                        }
                        .scrollDismissesKeyboard(.interactively)
                    }
                }
            }
            .toolbar(.hidden,for:.navigationBar)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.08) {
                    bookSearchFocused = true
                }
            }
        }
    }

    private func iosThemeCardColors(_ mode: EPUBThemeMode) -> (bg: Color, fg: Color) {
        let pal = mode.palette(systemDark:scheme == .dark)
        return (readerColor(hex:pal.bg),readerColor(hex:pal.ink))
    }

    private var iosReadingSettingsSheet: some View {
        let accent = model.accentColor
        let pal = iosThemeCardColors(prefs.theme)
        let isCJKBook: Bool = {
            let lang = (book?.language ?? "").trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            if lang.hasPrefix("zh") || lang.hasPrefix("ja") || lang.hasPrefix("ko") { return true }
            if lang.hasPrefix("en") || lang.hasPrefix("fr") || lang.hasPrefix("de") || lang.hasPrefix("es") || lang.hasPrefix("it") || lang.hasPrefix("pt") || lang.hasPrefix("nl") || lang.hasPrefix("sv") || lang.hasPrefix("ru") { return false }
            let sample = (book?.title ?? "") + (book?.chapters.prefix(3).map(\.title).joined() ?? "")
            return sample.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        }()
        let linePresets: [(label: String, value: Double)] = [
            ("紧凑", 1.45),
            ("适中", 1.75),
            ("宽松", 2.05)
        ]

        return NavigationStack {
            ZStack {
                PaperSurface()
                VStack(spacing:0) {
                    readerPanelHeader(title:model.localized("阅读设置"),onClose:{ showAppearance = false }) {
                        EmptyView()
                    }

                    ScrollView {
                        VStack(alignment:.leading,spacing:18) {
                            IOSEPUBPreviewWebView(
                                prefs:effectivePrefs,
                                systemDark:scheme == .dark,
                                fontRevision:fontLoader.revision,
                                isCJK:isCJKBook
                            )
                            .frame(height:172)
                            .background(pal.bg)
                            .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                            .shadow(color:.black.opacity(0.12),radius:16,x:0,y:6)

                            epubSettingSection(title:model.localized("纸张主题")) {
                                LazyVGrid(
                                    columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible(),spacing:10)],
                                    spacing:10
                                ) {
                                    ForEach(EPUBThemeMode.allCases) { mode in
                                        let on = prefs.theme == mode
                                        let tPal = iosThemeCardColors(mode)
                                        Button { prefs.theme = mode } label: {
                                            Group {
                                                if model.language == .simplifiedChinese {
                                                    HStack(alignment:.firstTextBaseline,spacing:1) {
                                                        Text("大")
                                                            .font(fontLoader.swiftUIFont(for:prefs.font,size:19,bold:prefs.boldText))
                                                        Text("小")
                                                            .font(fontLoader.swiftUIFont(for:prefs.font,size:12,bold:prefs.boldText))
                                                    }
                                                } else {
                                                    Text("Aa")
                                                        .font(fontLoader.swiftUIFont(for:prefs.font,size:19,bold:prefs.boldText))
                                                }
                                            }
                                            .foregroundStyle(tPal.fg)
                                            .frame(maxWidth:.infinity)
                                            .frame(height:54)
                                            .background(tPal.bg,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                                            .overlay {
                                                RoundedRectangle(cornerRadius:10,style:.continuous)
                                                    .strokeBorder(on ? Color.acPink : Color.ink.opacity(0.12),lineWidth:on ? 1.6 : 0.8)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                                        .accessibilityLabel(model.localized(mode.label))
                                    }
                                }
                                .padding(12)
                            }

                            epubSettingSection(title:model.localized("文字")) {
                                VStack(spacing:0) {
                                    HStack {
                                        Text(model.localized("字号"))
                                            .font(.editorial(14,weight:.semibold))
                                            .foregroundStyle(Color.ink)
                                        Spacer()
                                        HStack(spacing:8) {
                                            Button {
                                                prefs.fontSize = max(13,prefs.fontSize - 1)
                                            } label: {
                                                Text("−")
                                                    .font(ACFont.tech(15,weight:.bold))
                                                    .foregroundStyle(Color.ink)
                                                    .frame(width:36,height:32)
                                                    .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                                                    .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                                                    .frame(width:44,height:44)
                                                    .contentShape(Rectangle())
                                            }
                                            .padding(-6)
                                            .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))

                                            Text("\(Int(prefs.fontSize.rounded()))")
                                                .font(ACFont.tech(12.5,weight:.bold))
                                                .monospacedDigit()
                                                .foregroundStyle(Color.ink)
                                                .frame(minWidth:28)

                                            Button {
                                                prefs.fontSize = min(30,prefs.fontSize + 1)
                                            } label: {
                                                Text("+")
                                                    .font(ACFont.tech(15,weight:.bold))
                                                    .foregroundStyle(Color.ink)
                                                    .frame(width:36,height:32)
                                                    .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                                                    .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                                                    .frame(width:44,height:44)
                                                    .contentShape(Rectangle())
                                            }
                                            .padding(-6)
                                            .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                        }
                                    }
                                    .padding(.horizontal,14)
                                    .padding(.vertical,11)

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)

                                    NavigationLink {
                                        IOSEPUBFontPickerView(model:model,prefs:$prefs,fontLoader:fontLoader)
                                    } label: {
                                        HStack {
                                            Text(model.localized("字体"))
                                                .font(.editorial(14,weight:.semibold))
                                                .foregroundStyle(Color.ink)
                                            Spacer()
                                            Text(model.localized(prefs.font.label))
                                                .font(ACFont.tech(11,weight:.medium))
                                                .foregroundStyle(Color.ink.opacity(0.62))
                                            ACCharcoalIcon(glyph:.chevronRight,size:11.5,tint:.rose)
                                        }
                                        .padding(.horizontal,14)
                                        .padding(.vertical,12)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8).padding(.horizontal,14)

                                    Toggle(isOn:$prefs.boldText) {
                                        Text(model.localized("粗体文字"))
                                            .font(.editorial(14,weight:.semibold))
                                            .foregroundStyle(Color.ink)
                                    }
                                    .tint(accent)
                                    .padding(.horizontal,14)
                                    .padding(.vertical,9)
                                }
                            }

                            epubSettingSection(title:model.localized("排版与间距")) {
                                VStack(alignment:.leading,spacing:12) {
                                    iosSliderRow(title:"行距",value:$prefs.lineHeight,range:1.20...2.40,step:0.05,display:String(format:"%.2f",prefs.lineHeight))
                                    HStack(spacing:8) {
                                        ForEach(linePresets,id:\.label) { preset in
                                            let on = abs(prefs.lineHeight - preset.value) < 0.04
                                            Button { prefs.lineHeight = preset.value } label: {
                                                Text(model.localized(preset.label))
                                                    .font(ACFont.tech(10.5,weight:.bold))
                                                    .foregroundStyle(on ? ACPalette.onAccent : Color.ink.opacity(0.76))
                                                    .frame(maxWidth:.infinity)
                                                    .padding(.vertical,7)
                                                    .background(on ? ACPalette.mineralIndigoField : ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                                                    .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.ink.opacity(on ? 0 : 0.10),lineWidth:0.8))
                                            }
                                            .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                                        }
                                    }
                                    .padding(.leading,56)
                                    iosSliderRow(title:"字距",value:$prefs.letterSpacing,range:0.0...0.12,step:0.01,display:"\(Int((prefs.letterSpacing * 100).rounded()))%")
                                    iosSliderRow(title:"段距",value:$prefs.paragraphSpacing,range:0.35...1.6,step:0.05,display:String(format:"%.2f",prefs.paragraphSpacing))

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8)

                                    epubSegmentRow(title:model.localized("左右边距"),selection:$prefs.margin,options:EPUBMarginSize.allCases,label:{ model.localized($0.label) })
                                    epubSegmentRow(title:model.localized("上下边距"),selection:$prefs.verticalMargin,options:EPUBMarginSize.allCases,label:{ model.localized($0.label) })

                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8)

                                    Toggle(isOn:$prefs.firstLineIndent) {
                                        Text(model.localized("首行缩进"))
                                            .font(.editorial(14,weight:.semibold))
                                            .foregroundStyle(Color.ink)
                                    }
                                    .tint(accent)
                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8)
                                    Toggle(isOn:$prefs.justify) {
                                        Text(model.localized("两端对齐"))
                                            .font(.editorial(14,weight:.semibold))
                                            .foregroundStyle(Color.ink)
                                    }
                                    .tint(accent)
                                }
                                .padding(14)
                            }

                            if !isPhone {
                                epubSettingSection(title:model.localized("渲染模式")) {
                                    epubSegmentRow(
                                        title:nil,
                                        selection:$prefs.layout,
                                        options:EPUBLayoutMode.allCases,
                                        label:{ model.localized($0.label) }
                                    )
                                    .padding(14)
                                }
                            }

                            if isPhone || prefs.layout != .scroll {
                                epubSettingSection(title:model.localized("翻页动画")) {
                                    epubSegmentRow(title:nil,selection:Binding(get:{ prefs.animation },set:{ prefs.animation = $0 }),options:EPUBPageAnimation.allCases,label:{ model.localized($0.label) })
                                        .padding(14)
                                }
                            }

                            HStack {
                                Spacer()
                                Button {
                                    prefs = EPUBPreferences()
                                } label: {
                                    ACCharcoalIcon(glyph:.refresh,size:15.5,tint:.rose)
                                        .frame(width:44,height:44)
                                        .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                                        .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.acPink.opacity(0.45),lineWidth:0.8))
                                        .shadow(color:.black.opacity(0.12),radius:16,x:0,y:6)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.medium))
                                .accessibilityLabel(model.localized("重置主题"))
                            }
                        }
                        .padding(16)
                        .padding(.bottom,20)
                    }
                }
            }
            .toolbar(.hidden,for:.navigationBar)
        }
    }

    private func epubSettingSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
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
                .background(ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
        }
    }

    private func epubSegmentRow<T: Hashable & Identifiable>(title: String?, selection: Binding<T>, options: [T], label: @escaping (T) -> String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(ACFont.tech(10.5,weight:.bold))
                    .foregroundStyle(Color.ink.opacity(0.68))
            }
            HStack(spacing:6) {
                ForEach(options) { opt in
                    let on = selection.wrappedValue == opt
                    Button {
                        selection.wrappedValue = opt
                    } label: {
                        Text(label(opt))
                            .font(ACFont.tech(10.5,weight:.bold))
                            .foregroundStyle(on ? ACPalette.onAccent : Color.ink.opacity(0.76))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth:.infinity)
                            .padding(.vertical,7)
                            .background(on ? ACPalette.mineralIndigoField : ACPalette.surfaceCard,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                            .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.ink.opacity(on ? 0 : 0.10),lineWidth:0.8))
                    }
                    .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                }
            }
        }
    }

    private func iosSliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, display: String) -> some View {
        let snapped = Binding<Double>(
            get:{ value.wrappedValue },
            set:{ raw in
                let q = (raw / step).rounded() * step
                value.wrappedValue = min(range.upperBound,max(range.lowerBound,q))
            }
        )
        return HStack(spacing:12) {
            Text(model.localized(title)).font(ACFont.tech(10.5,weight:.bold)).foregroundStyle(Color.ink.opacity(0.68)).frame(width:44,alignment:.leading)
            Slider(value:snapped,in:range).tint(model.accentColor)
            Text(display).font(ACFont.tech(10.5,weight:.bold)).monospacedDigit().foregroundStyle(Color.ink.opacity(0.75)).frame(width:38,alignment:.trailing)
        }
    }
}

private struct IOSEPUBFontPickerView: View {
    @ObservedObject var model: AppModel
    @Binding var prefs: EPUBPreferences
    @ObservedObject var fontLoader: EPUBFontLoader
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            PaperSurface()
            VStack(spacing:0) {
                VStack(spacing:10) {
                    HStack(alignment:.center,spacing:10) {
                        Button { dismiss() } label: {
                            ACCharcoalIcon(glyph:.chevronLeft,size:13)
                                .frame(width:28,height:28)
                                .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .padding(-8)
                        .buttonStyle(ACStampPressStyle(depth:1.2,haptic:.light))
                        .accessibilityLabel(model.localized("返回"))

                        ACPosterTitle(text:model.localized("字体"),size:22,animateOverprint:false)
                            .lineLimit(1)

                        Spacer(minLength:8)
                    }
                    ACDoubleRule()
                }
                .padding(.horizontal,18)
                .padding(.top,14)
                .padding(.bottom,6)

                ScrollView {
                    VStack(spacing:0) {
                        ForEach(EPUBFontFamily.allCases) { fam in
                            let on = prefs.font == fam
                            let loading = fontLoader.downloading.contains(fam)
                            Button {
                                prefs.font = fam
                                fontLoader.ensureFont(fam)
                            } label: {
                                HStack {
                                    Text(model.localized(fam.label))
                                        .font(fontLoader.swiftUIFont(for:fam,size:17,bold:false))
                                        .foregroundStyle(Color.ink)
                                    Spacer()
                                    if loading {
                                        ACPressSpinner(size:14)
                                    } else if on {
                                        ACBrushCheckView(size:17)
                                    }
                                }
                                .padding(.horizontal,14)
                                .padding(.vertical,13)
                                .background(on ? Color.wash : Color.canvas)
                                .overlay(alignment:.bottom) {
                                    Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.8)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ACStampPressStyle(depth:1,haptic:.light))
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
                    .padding(16)
                }
            }
        }
        .toolbar(.hidden,for:.navigationBar)
    }
}

private final class IOSEPUBPreviewSchemeHandler: NSObject, WKURLSchemeHandler {
    var html = ""
    private var activeTasks = Set<ObjectIdentifier>()
    private struct PendingTask: @unchecked Sendable { let task: WKURLSchemeTask }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let reqURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        var rel = reqURL.path
        if rel.hasPrefix("/") { rel.removeFirst() }
        if rel.hasPrefix("vendor/fonts/") {
            let fileName = (rel as NSString).lastPathComponent
            let stem = (fileName as NSString).deletingPathExtension
            let ext = (fileName as NSString).pathExtension
            guard (stem == "Newsreader" || stem == "Newsreader-Italic"), ext.lowercased() == "ttf",
                  let fontURL = Bundle.main.url(forResource:stem,withExtension:"ttf",subdirectory:"vendor/fonts")
                    ?? Bundle.main.url(forResource:stem,withExtension:"ttf"),
                  let fontData = try? Data(contentsOf:fontURL) else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let mime = "font/ttf"
            let headers = ["Content-Type":mime,"Cache-Control":"public, max-age=3600"]
            let resp: URLResponse = HTTPURLResponse(url:reqURL,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) ?? URLResponse(url:reqURL,mimeType:mime,expectedContentLength:fontData.count,textEncodingName:nil)
            urlSchemeTask.didReceive(resp)
            urlSchemeTask.didReceive(fontData)
            urlSchemeTask.didFinish()
            return
        }
        if rel.hasPrefix("__acdian_font__/") {
            let rest = String(rel.dropFirst("__acdian_font__/".count))
            let parts = rest.split(separator:"/")
            guard let first = parts.first, let fam = EPUBFontFamily(rawValue:String(first)) else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let isBold = parts.count > 1 && parts[1] == "bold"
            let taskID = ObjectIdentifier(urlSchemeTask as AnyObject)
            activeTasks.insert(taskID)
            let pending = PendingTask(task:urlSchemeTask)
            DispatchQueue.global(qos:.userInitiated).async {
                let data = EPUBFontLoader.shared.extractedFontData(for:fam,bold:isBold)
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    guard let fontData = data else { pending.task.didFailWithError(URLError(.fileDoesNotExist)); return }
                    let mime = "font/ttf"
                    let headers = ["Content-Type":mime,"Cache-Control":"public, max-age=3600"]
                    let resp: URLResponse = HTTPURLResponse(url:reqURL,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) ?? URLResponse(url:reqURL,mimeType:mime,expectedContentLength:fontData.count,textEncodingName:nil)
                    pending.task.didReceive(resp)
                    pending.task.didReceive(fontData)
                    pending.task.didFinish()
                }
            }
            return
        }
        let data = Data(html.utf8)
        let resp = URLResponse(url:reqURL,mimeType:"text/html",expectedContentLength:data.count,textEncodingName:"utf-8")
        urlSchemeTask.didReceive(resp)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        activeTasks.remove(ObjectIdentifier(urlSchemeTask as AnyObject))
    }
}

private struct IOSEPUBPreviewWebView: UIViewRepresentable {
    let prefs: EPUBPreferences
    let systemDark: Bool
    let fontRevision: Int
    let isCJK: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func previewPayloadJSON() -> String {
        let pal = prefs.theme.palette(systemDark:systemDark)
        let marginPx: Int
        switch prefs.margin {
        case .narrow: marginPx = 24
        case .medium: marginPx = 36
        case .wide: marginPx = 52
        }
        let vMarginPx: Int
        switch prefs.verticalMargin {
        case .narrow: vMarginPx = 6
        case .medium: vMarginPx = 18
        case .wide: vMarginPx = 32
        }
        let obj: [String:Any] = [
            "bg": pal.bg,
            "ink": pal.ink,
            "font": prefs.font.cssStack,
            "latinFont": prefs.font.latinCssStack,
            "fontKey": prefs.font.rawValue,
            "isLatin": !isCJK,
            "fontSize": Int(prefs.fontSize.rounded()),
            "lineHeight": prefs.lineHeight,
            "letterSpacing": prefs.letterSpacing,
            "paragraphSpacing": prefs.paragraphSpacing,
            "margin": marginPx,
            "vMargin": vMarginPx,
            "indent": prefs.firstLineIndent,
            "justify": prefs.justify,
            "bold": prefs.boldText,
            "fontCSS": EPUBFontLoader.shared.fontFaceCSS(for:prefs.font)
        ]
        guard let data = try? JSONSerialization.data(withJSONObject:obj),
              let str = String(data:data,encoding:.utf8) else { return "{}" }
        return str
    }

    private func buildHTML() -> String {
        let initialJSON = previewPayloadJSON().replacingOccurrences(of:"</",with:"<\\/")
        let p1 = isCJK
            ? "历史总是表现为细节的，而对历史细节的考证，也为我们理解更宏大的时代脉络提供了坚实的基础。"
            : "Typography shapes the rhythm of reading, giving each line room to breathe on the page."
        let p2 = isCJK
            ? "调节字体、行距、段距、页边距与首行缩进时，这里会与正文保持完全一致的排版效果。"
            : "Adjust font, line height, paragraph gap, margins, indent, and alignment to preview the exact book layout."
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style id="pv-fonts"></style>
        <style>
        @font-face {
          font-family: "Newsreader";
          src: url("vendor/fonts/Newsreader.ttf") format("truetype");
          font-weight: 200 800;
          font-style: normal;
          font-display: block;
        }
        @font-face {
          font-family: "Newsreader";
          src: url("vendor/fonts/Newsreader-Italic.ttf") format("truetype");
          font-weight: 200 800;
          font-style: italic;
          font-display: block;
        }
        html, body {
          margin: 0;
          padding: 0;
          overflow: hidden;
          -webkit-font-smoothing: antialiased;
          text-rendering: optimizeLegibility;
        }
        #pv-wrap {
          box-sizing: border-box;
          padding-top: 6px;
          padding-bottom: 12px;
          font-synthesis: none;
        }
        p {
          margin: 0;
          padding: 0;
          overflow-wrap: break-word;
        }
        p:last-child { margin-bottom: 0 !important; }
        </style>
        </head><body>
        <div id="pv-wrap"><p>\(p1)</p><p>\(p2)</p></div>
        <script>
        window.applyPreview = function(p) {
          var fs = document.getElementById('pv-fonts');
          if (fs && typeof p.fontCSS === 'string' && fs.textContent !== p.fontCSS) fs.textContent = p.fontCSS;
          var isLatin = !!p.isLatin;
          document.documentElement.lang = isLatin ? 'en' : 'zh-Hans';
          document.documentElement.style.background = p.bg;
          document.body.style.background = p.bg;
          var wrap = document.getElementById('pv-wrap');
          wrap.style.paddingLeft = p.margin + 'px';
          wrap.style.paddingRight = p.margin + 'px';
          wrap.style.paddingTop = (p.vMargin || 12) + 'px';
          wrap.style.paddingBottom = (p.vMargin || 12) + 'px';
          wrap.style.fontFamily = isLatin ? (p.latinFont || p.font) : p.font;
          wrap.style.fontSize = p.fontSize + 'px';
          var baseLH = (typeof p.lineHeight === 'number' && !isNaN(p.lineHeight)) ? p.lineHeight : 1.92;
          var effLH = isLatin ? Math.max(1.2, Math.min(2.4, Number((baseLH - 0.22).toFixed(2)))) : baseLH;
          wrap.style.lineHeight = String(effLH);
          var rawLS = typeof p.letterSpacing === 'number' ? p.letterSpacing : 0;
          var effLS = isLatin ? ((rawLS && Math.abs(rawLS - 0.02) > 0.001) ? (rawLS + 'em') : '0') : (rawLS + 'em');
          wrap.style.letterSpacing = effLS;
          wrap.style.color = p.ink;
          wrap.style.textAlign = isLatin ? 'left' : (p.justify ? 'justify' : 'left');
          wrap.style.fontWeight = p.bold ? '600' : '400';
          wrap.style.webkitTextStroke = '0';
          wrap.style.fontSynthesis = 'none';
          wrap.style.wordBreak = isLatin ? 'normal' : 'break-word';
          wrap.style.lineBreak = isLatin ? 'auto' : 'strict';
          wrap.style.fontKerning = isLatin ? 'normal' : 'auto';
          wrap.style.fontVariantLigatures = isLatin ? 'common-ligatures' : 'normal';
          var paraGap = isLatin ? (p.paragraphSpacing * 0.72) : p.paragraphSpacing;
          var indentVal = p.indent ? (isLatin ? '1.25em' : '2em') : '0';
          var ps = wrap.querySelectorAll('p');
          for (var i = 0; i < ps.length; i++) {
            ps[i].style.marginBottom = paraGap + 'em';
            ps[i].style.textIndent = (isLatin && i === 0) ? '0' : indentVal;
          }
        };
        window.applyPreview(\(initialJSON));
        </script>
        </body></html>
        """
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let handler = IOSEPUBPreviewSchemeHandler()
        handler.html = buildHTML()
        context.coordinator.handler = handler
        config.setURLSchemeHandler(handler,forURLScheme:"acdian-epub")
        let wv = WKWebView(frame:.zero,configuration:config)
        let bgColor = readerUIColor(hex:prefs.theme.palette(systemDark:systemDark).bg)
        wv.isOpaque = true
        wv.backgroundColor = bgColor
        wv.scrollView.backgroundColor = bgColor
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.isUserInteractionEnabled = false
        context.coordinator.lastPrefs = prefs
        context.coordinator.lastDark = systemDark
        context.coordinator.lastRev = fontRevision
        context.coordinator.lastIsCJK = isCJK
        if let url = URL(string:"acdian-epub://book/preview.html") {
            wv.load(URLRequest(url:url))
        }
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        let c = context.coordinator
        guard c.lastPrefs != prefs || c.lastDark != systemDark || c.lastRev != fontRevision || c.lastIsCJK != isCJK else { return }
        c.lastPrefs = prefs
        c.lastDark = systemDark
        c.lastRev = fontRevision
        c.lastIsCJK = isCJK
        let bgColor = readerUIColor(hex:prefs.theme.palette(systemDark:systemDark).bg)
        wv.backgroundColor = bgColor
        wv.scrollView.backgroundColor = bgColor
        let json = previewPayloadJSON()
        wv.evaluateJavaScript("window.applyPreview && window.applyPreview(\(json))")
    }

    final class Coordinator {
        var handler: IOSEPUBPreviewSchemeHandler?
        var lastPrefs: EPUBPreferences?
        var lastDark: Bool = false
        var lastRev: Int = -1
        var lastIsCJK: Bool = true
    }
}
