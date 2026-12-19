import SwiftUI
import UIKit
import WebKit
import Metal

final class IOSEPUBNativeWebView: WKWebView {
    var highlightActionTitle = "Highlight"
    var onHighlightAction: (() -> Void)?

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

final class IOSEPUBHostView: UIView {
    let webView: IOSEPUBNativeWebView
    let curlView: EPUBPageCurlView
    var onSafeAreaChanged: ((CGFloat, CGFloat) -> Void)?
    private var lastSafeTop: CGFloat = -1
    private var lastSafeBot: CGFloat = -1
    private var lastLayoutWidth: CGFloat = 0
    private var stableSafeTop: CGFloat = 0
    private var stableSafeBot: CGFloat = 0

    init(configuration: WKWebViewConfiguration) {
        self.webView = IOSEPUBNativeWebView(frame:.zero,configuration:configuration)
        self.curlView = EPUBPageCurlView(frame:.zero)
        super.init(frame:.zero)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        webView.isFindInteractionEnabled = true
        webView.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        curlView.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        addSubview(webView)
        addSubview(curlView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        webView.frame = bounds
        curlView.frame = bounds
        notifySafeAreaIfNeeded()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        notifySafeAreaIfNeeded()
    }

    private func notifySafeAreaIfNeeded() {
        if abs(bounds.width - lastLayoutWidth) > 1 {
            lastLayoutWidth = bounds.width
            stableSafeTop = 0
            stableSafeBot = 0
        }
        if safeAreaInsets.top > 0.5 { stableSafeTop = max(stableSafeTop,safeAreaInsets.top) }
        if safeAreaInsets.bottom > 0.5 { stableSafeBot = max(stableSafeBot,safeAreaInsets.bottom) }
        let top = stableSafeTop > 0 ? stableSafeTop : safeAreaInsets.top
        let bot = stableSafeBot > 0 ? stableSafeBot : safeAreaInsets.bottom
        if abs(top - lastSafeTop) > 0.5 || abs(bot - lastSafeBot) > 0.5 {
            lastSafeTop = top
            lastSafeBot = bot
            onSafeAreaChanged?(top,bot)
        }
    }
}

struct IOSEPUBWebView: UIViewRepresentable {
    let book: EPUBBook
    let jumpSignal: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)
    let highlightsJSON: String
    let uiLabels: [String:String]
    let prefs: EPUBPreferences
    let systemDark: Bool
    let accentHex: String
    let showChrome: Bool
    let fontRevision: Int
    let findSignal: Int
    let onReady: () -> Void
    let onMetrics: (Int, Int, Int, Double) -> Void
    let onToggleChrome: () -> Void
    let onInternalJump: (Int, Double) -> Void
    let onHighlightTap: (String, String) -> Void
    let onHighlightAdd: (String?, Int, Int, Int, String, Int, String, EPUBHighlightColor, String) -> Void
    let onHighlightDelete: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent:self) }

    func makeUIView(context: Context) -> IOSEPUBHostView {
        let config = WKWebViewConfiguration()
        let handler = EPUBSchemeHandler()
        handler.bookRoot = book.extractedRoot
        handler.prefs = prefs
        handler.systemDark = systemDark
        handler.accentHex = accentHex
        handler.bookTitle = book.title
        handler.uiLabels = uiLabels
        handler.initialFraction = jumpSignal.fraction ?? 0
        handler.initialChromeVisible = showChrome
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let win = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first {
            handler.initialSafeTop = Int(win.safeAreaInsets.top.rounded())
            handler.initialSafeBot = Int(win.safeAreaInsets.bottom.rounded())
        }
        context.coordinator.schemeHandler = handler
        config.setURLSchemeHandler(handler,forURLScheme:"acdian-epub")
        config.userContentController.add(context.coordinator,name:"acdianEpub")

        let host = IOSEPUBHostView(configuration:config)
        host.webView.highlightActionTitle = uiLabels["highlight"] ?? "Highlight"
        host.webView.onHighlightAction = { [weak wv = host.webView] in
            wv?.evaluateJavaScript("window.acdianEpubHighlightSelection && window.acdianEpubHighlightSelection()")
        }
        host.webView.navigationDelegate = context.coordinator
        host.webView.highlightActionTitle = uiLabels["highlight"] ?? "Highlight"
        host.webView.scrollView.isScrollEnabled = prefs.layout == .scroll
        host.webView.scrollView.bounces = prefs.layout == .scroll
        host.onSafeAreaChanged = { [weak coord = context.coordinator] top, bot in
            coord?.pushSafeArea(top:top,bottom:bot)
        }

        let pan = UIPanGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        host.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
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
        c.schemeHandler?.bookRoot = book.extractedRoot
        c.schemeHandler?.prefs = prefs
        c.schemeHandler?.systemDark = systemDark
        c.schemeHandler?.accentHex = accentHex
        c.schemeHandler?.bookTitle = book.title
        c.schemeHandler?.uiLabels = uiLabels
        host.webView.highlightActionTitle = uiLabels["highlight"] ?? "Highlight"
        host.webView.scrollView.isScrollEnabled = prefs.layout == .scroll
        host.webView.scrollView.bounces = prefs.layout == .scroll

        let loaded = c.loadBookIfNeeded(book:book,initialJump:jumpSignal)
        if !loaded {
            let fontChanged = c.lastPrefs.font != prefs.font
            if c.lastPrefs != prefs || c.lastSystemDark != systemDark || c.lastAccent != accentHex || c.lastUILabels != uiLabels {
                c.lastPrefs = prefs
                c.lastSystemDark = systemDark
                c.lastAccent = accentHex
                c.lastUILabels = uiLabels
                c.invalidatePrecache()
                if fontChanged {
                    let css = EPUBFontLoader.shared.fontFaceCSS(for:prefs.font)
                    if let data = try? JSONSerialization.data(withJSONObject:[css]),
                       let arr = String(data:data,encoding:.utf8) {
                        host.webView.evaluateJavaScript("window.acdianEpubRefreshFonts && window.acdianEpubRefreshFonts((\(arr))[0])")
                    }
                }
                if let json = c.schemeHandler?.prefsJSON() {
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
                c.invalidatePrecache()
                let css = EPUBFontLoader.shared.fontFaceCSS(for:prefs.font)
                if let data = try? JSONSerialization.data(withJSONObject:[css]),
                   let arr = String(data:data,encoding:.utf8) {
                    host.webView.evaluateJavaScript("window.acdianEpubRefreshFonts && window.acdianEpubRefreshFonts((\(arr))[0])")
                } else {
                    host.webView.evaluateJavaScript("window.acdianEpubRefreshFonts && window.acdianEpubRefreshFonts()")
                }
            }
            if c.lastFindSignal != findSignal {
                c.lastFindSignal = findSignal
                host.webView.findInteraction?.presentFindNavigator(showingReplace:false)
            }
            if c.lastHighlightsJSON != highlightsJSON {
                c.lastHighlightsJSON = highlightsJSON
                c.invalidatePrecache()
                c.pushHighlights(highlightsJSON)
            }
            if c.lastJumpID != jumpSignal.id {
                c.lastJumpID = jumpSignal.id
                c.applyJump(jumpSignal)
            }
        }
    }

    static func dismantleUIView(_ host: IOSEPUBHostView, coordinator: Coordinator) {
        host.curlView.hideAndRelease()
        host.webView.configuration.userContentController.removeScriptMessageHandler(forName:"acdianEpub")
        host.webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, UIGestureRecognizerDelegate {
        var parent: IOSEPUBWebView
        weak var hostView: IOSEPUBHostView?
        weak var webView: WKWebView?
        weak var curlView: EPUBPageCurlView?
        var schemeHandler: EPUBSchemeHandler?
        var loadedBookRoot: URL?
        var pendingJumpAfterReady: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)?
        var lastPrefs: EPUBPreferences
        var lastSystemDark: Bool
        var lastAccent: String
        var lastUILabels: [String:String]
        var lastHighlightsJSON: String
        var lastJumpID: Int
        var lastShowChrome: Bool
        var lastFontRevision: Int
        var lastFindSignal: Int
        private let pageHaptic = UIImpactFeedbackGenerator(style:.light)

        private var isReady = false
        private var pendingSafeArea: (CGFloat, CGFloat)?
        private var curlSessionID = 0
        private var lastReportedPage = 0
        private var cachedCurTex: (page: Int, size: CGSize, tex: MTLTexture)?
        private var precacheWork: DispatchWorkItem?
        private let precacheQueue = DispatchQueue(label:"acdian.epub.precache",qos:.utility)
        private var activePan: (sid: Int, forward: Bool, origin: Int, target: Int, ready: Bool, progress: Float, angle: Float, pendingEnd: Bool, pendingCommit: Bool, pendingVelocity: CGFloat)?

        func invalidatePrecache() {
            precacheWork?.cancel()
            precacheWork = nil
            cachedCurTex = nil
        }

        func schedulePrecache(forPage page: Int? = nil) {
            precacheWork?.cancel()
            guard isReady, parent.prefs.animation == .curl, !parent.showChrome, activePan == nil else { return }
            let targetPage = page ?? lastReportedPage
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isReady, self.parent.prefs.animation == .curl, !self.parent.showChrome, self.activePan == nil,
                      let webView = self.webView, let curlView = self.curlView, curlView.isReady else { return }
                let snapSize = webView.bounds.size
                guard snapSize.width > 10, snapSize.height > 10 else { return }
                let cfg = WKSnapshotConfiguration()
                cfg.afterScreenUpdates = false
                webView.takeSnapshot(with:cfg) { [weak self, weak curlView] img, _ in
                    guard let self, let curlView, !self.parent.showChrome, self.activePan == nil,
                          self.lastReportedPage == targetPage, let img else { return }
                    self.precacheQueue.async { [weak self, weak curlView] in
                        guard let curlView, let tex = curlView.makeTexture(from:img) else { return }
                        DispatchQueue.main.async { [weak self] in
                            guard let self, !self.parent.showChrome, self.activePan == nil,
                                  self.lastReportedPage == targetPage else { return }
                            self.cachedCurTex = (targetPage, snapSize, tex)
                        }
                    }
                }
            }
            precacheWork = work
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.35,execute:work)
        }

        init(parent: IOSEPUBWebView) {
            self.parent = parent
            self.lastPrefs = parent.prefs
            self.lastSystemDark = parent.systemDark
            self.lastAccent = parent.accentHex
            self.lastUILabels = parent.uiLabels
            self.lastHighlightsJSON = parent.highlightsJSON
            self.lastJumpID = parent.jumpSignal.id
            self.lastShowChrome = parent.showChrome
            self.lastFontRevision = parent.fontRevision
            self.lastFindSignal = parent.findSignal
        }

        @discardableResult
        func loadBookIfNeeded(book: EPUBBook, initialJump: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)) -> Bool {
            if loadedBookRoot == book.extractedRoot { return false }
            loadedBookRoot = book.extractedRoot
            pendingJumpAfterReady = (initialJump.elementID != nil || initialJump.highlightID != nil) ? initialJump : nil
            isReady = false
            invalidatePrecache()
            schemeHandler?.initialFraction = initialJump.fraction ?? 0
            schemeHandler?.initialChromeVisible = parent.showChrome
            lastPrefs = parent.prefs
            lastSystemDark = parent.systemDark
            lastAccent = parent.accentHex
            lastUILabels = parent.uiLabels
            lastHighlightsJSON = parent.highlightsJSON
            lastJumpID = initialJump.id
            curlView?.hideAndRelease()
            if let url = URL(string:"acdian-epub://book/\(book.unifiedHTMLPath)") {
                webView?.load(URLRequest(url:url))
            }
            return true
        }

        func pushSafeArea(top: CGFloat, bottom: CGFloat) {
            pendingSafeArea = (top,bottom)
            guard isReady else { return }
            webView?.evaluateJavaScript("window.acdianEpubSetSafeArea && window.acdianEpubSetSafeArea(\(Int(top.rounded())),\(Int(bottom.rounded())))")
        }

        func pushHighlights(_ json: String) {
            webView?.evaluateJavaScript("window.acdianEpubSetHighlights && window.acdianEpubSetHighlights(\(json))")
        }

        func applyJump(_ jump: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)) {
            if let hlID = jump.highlightID, !hlID.isEmpty {
                let escaped = hlID.replacingOccurrences(of:"'",with:"\\'")
                webView?.evaluateJavaScript("window.acdianEpubJumpHighlight && window.acdianEpubJumpHighlight('\(escaped)')")
            } else if let elID = jump.elementID, !elID.isEmpty {
                let escaped = elID.replacingOccurrences(of:"'",with:"\\'")
                webView?.evaluateJavaScript("window.acdianEpubJumpElement && window.acdianEpubJumpElement('\(escaped)')")
            } else if let frac = jump.fraction {
                webView?.evaluateJavaScript("window.acdianEpubJumpFraction && window.acdianEpubJumpFraction(\(frac))")
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if let pan = gestureRecognizer as? UIPanGestureRecognizer {
                guard parent.prefs.layout != .scroll, activePan == nil else { return false }
                let vel = pan.velocity(in:hostView)
                return abs(vel.x) > abs(vel.y) * 1.15 && abs(vel.x) > 10
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer is UITapGestureRecognizer { return true }
            return false
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, let hostView, let webView, activePan == nil else { return }
            let loc = gr.location(in:hostView)
            let w = max(1,hostView.bounds.width)
            let h = max(1,hostView.bounds.height)
            let xRatio = Double(loc.x / w)
            let yRatio = Double(loc.y / h)
            webView.evaluateJavaScript("window.acdianEpubHandleTap && window.acdianEpubHandleTap(\(xRatio), \(yRatio))")
        }

        @objc func handlePan(_ gr: UIPanGestureRecognizer) {
            guard let hostView, let webView, let curlView else { return }
            let w = max(240,hostView.bounds.width)
            let h = max(240,hostView.bounds.height)
            let tx = gr.translation(in:hostView).x
            let vx = gr.velocity(in:hostView).x
            let locY = gr.location(in:hostView).y
            let yNorm = Float((locY / h) - 0.5)
            let angle = max(-0.24,min(0.24,-yNorm * 0.42))

            switch gr.state {
            case .began:
                let forward = vx <= 0
                if parent.prefs.animation != .curl {
                    webView.evaluateJavaScript("window.acdianEpubTurn && window.acdianEpubTurn(\(forward ? 1 : -1))")
                    return
                }
                guard curlView.isReady else {
                    webView.evaluateJavaScript("window.acdianEpubTurn && window.acdianEpubTurn(\(forward ? 1 : -1))")
                    return
                }
                curlSessionID += 1
                let sid = curlSessionID
                let initP: Float = forward ? 0.0 : 1.0
                activePan = (sid,forward,0,0,false,initP,angle,false,false,0)
                webView.evaluateJavaScript("window.acdianEpubBeginPan && window.acdianEpubBeginPan(\(forward ? "true" : "false"))") { [weak self] result, _ in
                    guard let self, var pan = self.activePan, pan.sid == sid else { return }
                    guard let dict = result as? [String:Any],
                          let origin = dict["originSpread"] as? Int,
                          let target = dict["targetSpread"] as? Int else {
                        self.activePan = nil
                        return
                    }
                    let isSpread = dict["isSpread"] as? Bool ?? false
                    let isDark = dict["isDark"] as? Bool ?? false
                    pan.origin = origin
                    pan.target = target
                    self.activePan = pan
                    self.captureAndPreparePan(sid:sid,forward:forward,origin:origin,target:target,isSpread:isSpread,isDark:isDark)
                }

            case .changed:
                guard var pan = activePan else { return }
                let span = max(180,w * 0.72)
                let moved = pan.forward ? Float(min(1,max(0,-tx / span))) : Float(min(1,max(0,tx / span)))
                pan.progress = pan.forward ? moved : (1.0 - moved)
                pan.angle = angle
                activePan = pan
                if pan.ready {
                    curlView.updateInteractive(progress:pan.progress,angle:pan.angle)
                }

            case .ended, .cancelled, .failed:
                guard var pan = activePan else { return }
                let moved = pan.forward ? pan.progress : (1.0 - pan.progress)
                let flicked = (pan.forward && vx < -340) || (!pan.forward && vx > 340)
                let commit = (gr.state == .ended) && (moved >= 0.22 || flicked)
                if pan.ready {
                    finishPan(pan:pan,commit:commit,velocityX:vx)
                } else {
                    pan.pendingEnd = true
                    pan.pendingCommit = commit
                    pan.pendingVelocity = vx
                    activePan = pan
                }

            default:
                break
            }
        }

        private func withCurrentTexture(origin: Int, isSpread: Bool, completion: @escaping (MTLTexture?) -> Void) {
            guard let webView, let curlView else { completion(nil); return }
            let expectedPage = isSpread ? origin * 2 : origin
            if let cached = cachedCurTex, cached.page == expectedPage, cached.size == webView.bounds.size {
                cachedCurTex = nil
                completion(cached.tex)
                return
            }
            let curCfg = WKSnapshotConfiguration()
            curCfg.afterScreenUpdates = false
            webView.takeSnapshot(with:curCfg) { img, _ in
                guard let img, let tex = curlView.makeTexture(from:img) else { completion(nil); return }
                completion(tex)
            }
        }

        private func captureAndPreparePan(sid: Int, forward: Bool, origin: Int, target: Int, isSpread: Bool, isDark: Bool) {
            guard let webView, let curlView else { return }
            precacheWork?.cancel()
            withCurrentTexture(origin:origin,isSpread:isSpread) { [weak self] curTex in
                guard let self, self.curlSessionID == sid, let curTex else {
                    self?.activePan = nil
                    webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(origin), false)")
                    return
                }
                curlView.prepare(front:curTex,back:curTex,initialProgress:0,angle:0,isSpread:isSpread,isDark:isDark)
                webView.evaluateJavaScript("window.acdianEpubPreviewSpread && window.acdianEpubPreviewSpread(\(target))") { [weak self] _, _ in
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.004) { [weak self] in
                        guard let self, self.curlSessionID == sid else { return }
                        let destCfg = WKSnapshotConfiguration()
                        destCfg.afterScreenUpdates = true
                        webView.takeSnapshot(with:destCfg) { [weak self] destImg, _ in
                            guard let self, self.curlSessionID == sid, var pan = self.activePan, pan.sid == sid,
                                  let destImg, let destTex = curlView.makeTexture(from:destImg) else {
                                curlView.hideAndRelease()
                                self?.activePan = nil
                                webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(origin), false)")
                                return
                            }
                            let front = forward ? curTex : destTex
                            let back = forward ? destTex : curTex
                            curlView.prepare(front:front,back:back,initialProgress:pan.progress,angle:pan.angle,isSpread:isSpread,isDark:isDark)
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

        private func finishPan(pan: (sid: Int, forward: Bool, origin: Int, target: Int, ready: Bool, progress: Float, angle: Float, pendingEnd: Bool, pendingCommit: Bool, pendingVelocity: CGFloat), commit: Bool, velocityX: CGFloat) {
            guard let webView, let curlView else { activePan = nil; return }
            let endP: Float = commit ? (pan.forward ? 1.0 : 0.0) : (pan.forward ? 0.0 : 1.0)
            let rem = Double(abs(endP - pan.progress))
            let span = Double(max(180, (hostView?.bounds.width ?? 390) * 0.72))
            let baseDur = max(0.12, min(0.28, rem * 0.26))
            let vel = Double(abs(velocityX))
            let dur = (commit && vel > 260) ? max(0.11, min(baseDur, (rem * span) / (vel * 1.25))) : baseDur
            curlView.animate(to:endP,duration:dur) { [weak self] in
                guard let self, self.curlSessionID == pan.sid else { return }
                self.activePan = nil
                if commit {
                    self.pageHaptic.impactOccurred(intensity:0.55)
                    curlView.hideAndRelease()
                    webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(pan.target), true)")
                } else {
                    webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(pan.origin), false)") { [weak self] _, _ in
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.012) { [weak self] in
                            guard let self, self.curlSessionID == pan.sid else { return }
                            curlView.hideAndRelease()
                            self.schedulePrecache()
                        }
                    }
                }
            }
        }

        private func handleCurlTurn(forward: Bool, origin: Int, target: Int, isSpread: Bool, isDark: Bool) {
            guard let webView, let curlView, curlView.isReady else {
                webView?.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                return
            }
            curlSessionID += 1
            let sid = curlSessionID
            precacheWork?.cancel()
            withCurrentTexture(origin:origin,isSpread:isSpread) { [weak self] curTex in
                guard let self, self.curlSessionID == sid, let curTex else {
                    webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                    return
                }
                curlView.prepare(front:curTex,back:curTex,initialProgress:0,angle:0,isSpread:isSpread,isDark:isDark)
                webView.evaluateJavaScript("window.acdianEpubPreviewSpread && window.acdianEpubPreviewSpread(\(target))") { [weak self] _, _ in
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.004) { [weak self] in
                        guard let self, self.curlSessionID == sid else { return }
                        let destCfg = WKSnapshotConfiguration()
                        destCfg.afterScreenUpdates = true
                        webView.takeSnapshot(with:destCfg) { [weak self] destImg, _ in
                            guard let self, self.curlSessionID == sid, let destImg, let destTex = curlView.makeTexture(from:destImg) else {
                                curlView.hideAndRelease()
                                webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                                return
                            }
                            let front = forward ? curTex : destTex
                            let back = forward ? destTex : curTex
                            let startP: Float = forward ? 0.0 : 1.0
                            let endP: Float = forward ? 1.0 : 0.0
                            let angle: Float = forward ? -0.09 : 0.07
                            curlView.prepare(front:front,back:back,initialProgress:startP,angle:angle,isSpread:isSpread,isDark:isDark)
                            curlView.animate(to:endP,duration:0.26) { [weak self] in
                                guard let self, self.curlSessionID == sid else { return }
                                self.pageHaptic.impactOccurred(intensity:0.5)
                                curlView.hideAndRelease()
                                webView.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), true)")
                            }
                        }
                    }
                }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String:Any], let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                isReady = true
                if let sa = pendingSafeArea { pushSafeArea(top:sa.0,bottom:sa.1) }
                if lastHighlightsJSON != "[]" { pushHighlights(lastHighlightsJSON) }
                if let jump = pendingJumpAfterReady {
                    pendingJumpAfterReady = nil
                    applyJump(jump)
                }
                parent.onReady()
            case "metrics":
                let pIdx = body["pageIndex"] as? Int ?? 0
                let pCnt = max(1,body["pageCount"] as? Int ?? 1)
                let chIdx = body["chapterIndex"] as? Int ?? 0
                let frac = body["fraction"] as? Double ?? 0
                lastReportedPage = pIdx
                schedulePrecache(forPage:pIdx)
                parent.onMetrics(pIdx,pCnt,chIdx,frac)
            case "toggleChrome":
                parent.onToggleChrome()
            case "internalJump":
                let fromPage = body["fromPage"] as? Int ?? 1
                let fromFrac = body["fromFraction"] as? Double ?? 0
                parent.onInternalJump(fromPage,fromFrac)
            case "curlTurn":
                let forward = body["forward"] as? Bool ?? true
                let origin = body["originSpread"] as? Int ?? 0
                let target = body["targetSpread"] as? Int ?? 0
                let isSpread = body["isSpread"] as? Bool ?? false
                let isDark = body["isDark"] as? Bool ?? false
                handleCurlTurn(forward:forward,origin:origin,target:target,isSpread:isSpread,isDark:isDark)
            case "highlightAdd":
                let customID = body["id"] as? String
                let chIdx = body["chapterIndex"] as? Int ?? 0
                let startOff = body["startOffset"] as? Int ?? 0
                let endOff = body["endOffset"] as? Int ?? 0
                let ctxPrefix = body["contextPrefix"] as? String ?? ""
                let pageNum = body["pageNumber"] as? Int ?? 1
                let text = body["text"] as? String ?? ""
                let color = EPUBHighlightColor(rawValue:body["color"] as? String ?? "pink") ?? .pink
                let note = body["note"] as? String ?? ""
                parent.onHighlightAdd(customID,chIdx,startOff,endOff,ctxPrefix,pageNum,text,color,note)
            case "highlightTap":
                if let id = body["id"] as? String {
                    let text = body["text"] as? String ?? ""
                    parent.onHighlightTap(id,text)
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
                if let href = body["href"] as? String, let url = URL(string:href) {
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
    @State private var jumpSignal: (id: Int, elementID: String?, fraction: Double?, highlightID: String?) = (0, nil, nil, nil)
    @State private var highlights: [EPUBHighlight] = []
    @State private var highlightsJSON = "[]"
    @State private var showChrome = false
    @State private var showTOC = false
    @State private var showHighlights = false
    @State private var showAppearance = false
    @State private var tappedHighlight: (id: String, text: String)?
    @State private var tocFilter = ""
    @State private var prefs = EPUBPreferences.load()
    @State private var findSignal = 0
    @State private var returnBookmark: (page: Int, fraction: Double)?
    @State private var scrubOrigin: (page: Int, fraction: Double)?
    @ObservedObject private var fontLoader = EPUBFontLoader.shared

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

    private var readerBackground: Color {
        switch prefs.theme {
        case .paper: return Color(red:0.937,green:0.890,blue:0.808)
        case .auto: return scheme == .dark ? Color(red:0.090,green:0.086,blue:0.078) : Color(red:0.980,green:0.973,blue:0.953)
        case .white: return .white
        case .night: return Color(red:0.078,green:0.078,blue:0.075)
        }
    }

    private var accentHex: String {
        model.accentHex(dark:scheme == .dark)
    }

    private var localeID: String { model.language.rawValue }

    var body: some View {
        ZStack {
            readerBackground.ignoresSafeArea()
            if let book {
                IOSEPUBWebView(
                    book:book,
                    jumpSignal:jumpSignal,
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
                        withAnimation(.easeOut(duration:0.16)) { webReady = true }
                    },
                    onMetrics:{ pIdx, pCnt, chIdx, frac in
                        pageIndex = pIdx
                        pageCount = pCnt
                        chapterIndex = chIdx
                        overallFraction = frac
                        BookStore.saveProgress(
                            BookReadingProgress(chapterIndex:0,scrollFraction:frac,chapterCount:1000,lastReadAt:Date()),
                            for:relativePath,
                            root:model.index?.root
                        )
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
                    onHighlightAdd:{ customID, chIdx, startOff, endOff, ctxPrefix, pageNum, text, color, note in
                        guard let root = model.index?.root else { return }
                        let chTitle = (chIdx >= 0 && chIdx < book.chapters.count) ? book.chapters[chIdx].title : ""
                        let hlID = customID ?? ("hl_" + String(UUID().uuidString.prefix(8)).lowercased())
                        let item = EPUBHighlight(
                            id:hlID,
                            bookRelativePath:relativePath,
                            chapterIndex:chIdx,
                            chapterTitle:chTitle,
                            pageNumber:pageNum,
                            startOffset:startOff,
                            endOffset:endOff,
                            contextPrefix:ctxPrefix,
                            text:text,
                            note:note,
                            color:color,
                            createdAt:Date()
                        )
                        let res = EPUBHighlightStore.upsert(item,bookTitle:book.title,author:book.author,root:root)
                        highlights = res.highlights
                        model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                    },
                    onHighlightDelete:{ id in
                        guard let root = model.index?.root else { return }
                        let res = EPUBHighlightStore.delete(id:id,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root)
                        highlights = res.highlights
                        model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                    }
                )
                .ignoresSafeArea()
                .opacity(webReady ? 1 : 0)

                if !webReady {
                    VStack(spacing:12) {
                        ProgressView()
                        Text(model.localized("正在打开电子书…")).font(.footnote).foregroundStyle(.secondary)
                    }
                    .transition(.opacity)
                }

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
                        .padding(.bottom,showChrome ? 62 : 14)
                    }
                    .transition(.move(edge:.bottom).combined(with:.opacity))
                }
            } else if let loadError {
                VStack(spacing:14) {
                    Image(systemName:"book.closed").font(.system(size:40,weight:.ultraLight)).foregroundStyle(Color.acPink)
                    Text(loadError).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(24)
            } else {
                VStack(spacing:12) {
                    ProgressView()
                    Text(model.localized("正在打开电子书…")).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .toolbar(.hidden,for:.navigationBar)
        .statusBarHidden(!showChrome)
        .persistentSystemOverlays(!showChrome ? .hidden : .automatic)
        .onChange(of:showChrome) { _, visible in
            (model.services as? IOSPlatformServices)?.readerStatusBarHidden = !visible
        }
        .confirmationDialog(
            "",
            isPresented:Binding(get:{ tappedHighlight != nil },set:{ if !$0 { tappedHighlight = nil } }),
            titleVisibility:.hidden
        ) {
            if let hl = tappedHighlight {
                Button(model.localized("复制")) {
                    if !hl.text.isEmpty { UIPasteboard.general.string = hl.text }
                    tappedHighlight = nil
                }
                Button(model.localized("删除高亮"),role:.destructive) {
                    if let root = model.index?.root, let book {
                        let res = EPUBHighlightStore.delete(id:hl.id,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root)
                        highlights = res.highlights
                        model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                    }
                    tappedHighlight = nil
                }
                Button(model.localized("取消"),role:.cancel) {
                    tappedHighlight = nil
                }
            }
        }
        .onChange(of:prefs) { _, updated in
            updated.save()
            fontLoader.ensureFont(updated.font)
        }
        .onAppear {
            (model.services as? IOSPlatformServices)?.readerStatusBarHidden = !showChrome
            fontLoader.preloadCommonFonts()
            fontLoader.ensureFont(prefs.font)
        }
        .onDisappear {
            (model.services as? IOSPlatformServices)?.readerStatusBarHidden = false
        }
        .onChange(of:model.index?.root) { _, root in
            guard let root, highlights.isEmpty else { return }
            let relPath = relativePath
            Task.detached(priority:.utility) {
                BookStore.syncProgressFromVault(root:root)
                let hls = EPUBHighlightStore.load(bookRelativePath:relPath,root:root)
                await MainActor.run { if !hls.isEmpty { highlights = hls } }
            }
        }
        .onChange(of:model.anchor) { _, next in
            if next.hasPrefix("hl=") {
                let hlID = String(next.dropFirst(3))
                jumpSignal = (jumpSignal.id + 1, nil, nil, hlID)
                model.anchor = ""
            }
        }
        .sheet(isPresented:$showTOC) {
            if let book {
                tocSheet(book:book)
                    .presentationDetents([.medium,.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented:$showHighlights) {
            if let book {
                highlightsSheet(book:book)
                    .presentationDetents([.medium,.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented:$showAppearance) {
            iosReadingSettingsSheet
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sensoryFeedback(.selection,trigger:prefs)
        .onChange(of:highlights) { _, updated in
            highlightsJSON = EPUBHighlightStore.jsonString(for:updated)
        }
        .task(id:url) {
            loadError = nil
            webReady = false
            fontLoader.ensureFont(prefs.font)
            do {
                try await ReaderFiles.materialize(url)
                let root = model.index?.root
                let relPath = relativePath
                let loaded = try await Task.detached(priority:.userInitiated) {
                    try EPUBParser.openBook(at:url)
                }.value
                let anchorHL: String? = model.anchor.hasPrefix("hl=") ? String(model.anchor.dropFirst(3)) : nil
                if anchorHL != nil { model.anchor = "" }
                let saved = BookStore.progress(for:relativePath)
                let startFrac = saved.map { $0.chapterCount == 1000 ? $0.scrollFraction : $0.overallFraction } ?? 0
                overallFraction = startFrac
                if let anchorHL {
                    jumpSignal = (jumpSignal.id + 1, nil, nil, anchorHL)
                } else {
                    jumpSignal = (jumpSignal.id + 1, nil, startFrac > 0.001 ? startFrac : nil, nil)
                }
                book = loaded
                if let root {
                    Task.detached(priority:.utility) {
                        BookStore.syncProgressFromVault(root:root)
                        let hls = EPUBHighlightStore.load(bookRelativePath:relPath,root:root)
                        await MainActor.run {
                            if !hls.isEmpty { highlights = hls }
                        }
                    }
                }
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    private func topOverlay(book: EPUBBook) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        let fg: Color = isDarkTheme ? Color(white:0.92) : Color(red:0.18,green:0.15,blue:0.12)
        let stroke: Color = isDarkTheme ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
        return ZStack {
            Text(book.title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(fg.opacity(0.72))
                .lineLimit(1)
                .padding(.horizontal,64)

            HStack {
                Button {
                    (model.services as? IOSPlatformServices)?.readerStatusBarHidden = false
                    model.openBookLibrary()
                } label: {
                    Image(systemName:"xmark")
                        .font(.system(size:14,weight:.semibold))
                        .foregroundStyle(fg)
                        .frame(width:38,height:38)
                        .background(.ultraThinMaterial,in:Circle())
                        .overlay(Circle().strokeBorder(stroke,lineWidth:0.6))
                        .shadow(color:.black.opacity(isDarkTheme ? 0.28 : 0.08),radius:8,y:2)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    showHighlights = true
                } label: {
                    ZStack(alignment:.topTrailing) {
                        Image(systemName:highlights.isEmpty ? "bookmark" : "bookmark.fill")
                            .font(.system(size:14,weight:.semibold))
                            .foregroundStyle(highlights.isEmpty ? fg : model.accentColor)
                            .frame(width:38,height:38)
                            .background(.ultraThinMaterial,in:Circle())
                            .overlay(Circle().strokeBorder(stroke,lineWidth:0.6))
                            .shadow(color:.black.opacity(isDarkTheme ? 0.28 : 0.08),radius:8,y:2)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal,18)
        .padding(.top,4)
    }

    private func bottomOverlay(book: EPUBBook) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        let fg: Color = isDarkTheme ? Color(white:0.92) : Color(red:0.18,green:0.15,blue:0.12)
        let stroke: Color = isDarkTheme ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
        return ZStack {
            VStack(spacing:7) {
                if pageCount > 1 {
                    GeometryReader { geo in
                        let w = max(1,geo.size.width)
                        let pct = min(1,max(0,overallFraction))
                        ZStack(alignment:.leading) {
                            Capsule()
                                .fill(fg.opacity(isDarkTheme ? 0.22 : 0.16))
                                .frame(height:4.5)
                            Capsule()
                                .fill(fg.opacity(0.85))
                                .frame(width:max(8,w * pct),height:4.5)
                        }
                        .frame(maxHeight:.infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance:0)
                                .onChanged { g in
                                    if scrubOrigin == nil {
                                        scrubOrigin = (pageIndex + 1, overallFraction)
                                    }
                                    let next = min(1,max(0,Double(g.location.x / w)))
                                    overallFraction = next
                                    jumpSignal = (jumpSignal.id + 1, nil, next, nil)
                                }
                                .onEnded { _ in
                                    if let origin = scrubOrigin, abs(origin.fraction - overallFraction) > 0.015 {
                                        withAnimation(.easeOut(duration:0.2)) {
                                            returnBookmark = origin
                                        }
                                    }
                                    scrubOrigin = nil
                                }
                        )
                    }
                    .frame(width:190,height:18)
                }

                Text("\(pageIndex + 1) / \(pageCount)")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(fg.opacity(0.62))
            }

            HStack {
                Spacer()
                Menu {
                    Button {
                        showTOC = true
                    } label: {
                        Label(model.localized("目录"),systemImage:"list.bullet.rectangle")
                    }

                    Button {
                        withAnimation(.easeOut(duration:0.16)) { showChrome = false }
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.14) {
                            findSignal += 1
                        }
                    } label: {
                        Label(model.localized("查找"),systemImage:"magnifyingglass")
                    }

                    Divider()

                    Button {
                        showAppearance = true
                    } label: {
                        Label(model.localized("主题与设置"),systemImage:"textformat.size")
                    }
                } label: {
                    Image(systemName:"ellipsis")
                        .font(.system(size:16,weight:.semibold))
                        .foregroundStyle(fg)
                        .frame(width:44,height:44)
                        .background(.ultraThinMaterial,in:Circle())
                        .overlay(Circle().strokeBorder(stroke,lineWidth:0.6))
                        .shadow(color:.black.opacity(isDarkTheme ? 0.30 : 0.10),radius:10,y:3)
                }
            }
        }
        .padding(.horizontal,18)
        .padding(.bottom,6)
    }

    private func returnBookmarkPill(page: Int, fraction: Double) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        let fg: Color = isDarkTheme ? Color(white:0.92) : Color(red:0.18,green:0.15,blue:0.12)
        let stroke: Color = isDarkTheme ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
        return HStack(spacing:4) {
            Button {
                jumpSignal = (jumpSignal.id + 1, nil, fraction, nil)
                withAnimation(.easeOut(duration:0.18)) { returnBookmark = nil }
            } label: {
                HStack(spacing:5) {
                    Image(systemName:"arrow.uturn.backward")
                        .font(.system(size:11,weight:.semibold))
                    Text(model.language.localized("返回第 %@ 页",arguments:[model.language.number(page)]))
                        .font(.caption.weight(.medium).monospacedDigit())
                }
                .foregroundStyle(fg)
                .padding(.leading,12)
                .padding(.vertical,8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeOut(duration:0.18)) { returnBookmark = nil }
            } label: {
                Image(systemName:"xmark")
                    .font(.system(size:10,weight:.bold))
                    .foregroundStyle(fg.opacity(0.55))
                    .padding(.trailing,10)
                    .padding(.leading,4)
                    .padding(.vertical,8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(.ultraThinMaterial,in:Capsule())
        .overlay(Capsule().strokeBorder(stroke,lineWidth:0.6))
        .shadow(color:.black.opacity(isDarkTheme ? 0.30 : 0.10),radius:10,y:3)
    }

    private func tocSheet(book: EPUBBook) -> some View {
        let needle = tocFilter.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        let filtered = needle.isEmpty ? book.toc : book.toc.filter { $0.title.lowercased().contains(needle) }
        return NavigationStack {
            VStack(spacing:0) {
                HStack(spacing:8) {
                    Image(systemName:"magnifyingglass")
                        .font(.system(size:14,weight:.medium))
                        .foregroundStyle(.secondary)
                    TextField(model.localized("筛选目录…"),text:$tocFilter)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !tocFilter.isEmpty {
                        Button { tocFilter = "" } label: {
                            Image(systemName:"xmark.circle.fill")
                                .font(.system(size:14))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal,12)
                .frame(height:36)
                .background(Color.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:10,style:.continuous))
                .padding(.horizontal,16)
                .padding(.top,8)
                .padding(.bottom,10)

                Divider()

                List(filtered) { item in
                    let isCurrent = item.chapterIndex == chapterIndex
                    Button {
                        let origin = (pageIndex + 1, overallFraction)
                        let targetID = item.fragment.map { "ac-c\(item.chapterIndex)-\($0)" } ?? "ac-ch-\(item.chapterIndex)"
                        chapterIndex = item.chapterIndex
                        jumpSignal = (jumpSignal.id + 1, targetID, nil, nil)
                        showTOC = false
                        withAnimation(.easeOut(duration:0.18)) {
                            showChrome = false
                            returnBookmark = origin
                        }
                    } label: {
                        Text(item.title)
                            .font(item.depth == 0 ? .subheadline.weight(isCurrent ? .semibold : .medium) : .subheadline)
                            .foregroundStyle(isCurrent ? Color.acPink : Color.ink)
                            .padding(.leading,CGFloat(min(3,item.depth)) * 16)
                            .lineLimit(2)
                    }
                }
                .listStyle(.plain)
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(model.localized("目录"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarTrailing) {
                    Button(model.localized("完成")) { showTOC = false }
                }
            }
        }
    }

    private func highlightsSheet(book: EPUBBook) -> some View {
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        return NavigationStack {
            Group {
                if highlights.isEmpty {
                    VStack(spacing:12) {
                        Image(systemName:"highlighter")
                            .font(.system(size:32,weight:.ultraLight))
                            .foregroundStyle(.secondary)
                        Text(model.localized("暂无高亮"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    List {
                        ForEach(highlights) { item in
                            Button {
                                let origin = (pageIndex + 1, overallFraction)
                                jumpSignal = (jumpSignal.id + 1, nil, nil, item.id)
                                showHighlights = false
                                withAnimation(.easeOut(duration:0.18)) {
                                    showChrome = false
                                    returnBookmark = origin
                                }
                            } label: {
                                EPUBHighlightRow(item:item,isDark:isDarkTheme,localeIdentifier:localeID)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge:.trailing,allowsFullSwipe:true) {
                                Button(role:.destructive) {
                                    guard let root = model.index?.root else { return }
                                    let res = EPUBHighlightStore.delete(id:item.id,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root)
                                    highlights = res.highlights
                                    model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                                } label: {
                                    Label(model.localized("删除"),systemImage:"trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle(model.localized("高亮与笔记"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    Button {
                        showHighlights = false
                        model.openBookNotes(bookTitle:book.title,bookRelativePath:relativePath,author:book.author)
                    } label: {
                        Image(systemName:"doc.text")
                    }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Button(model.localized("完成")) { showHighlights = false }
                }
            }
        }
    }

    private func iosThemeCardColors(_ mode: EPUBThemeMode) -> (bg: Color, fg: Color) {
        switch mode {
        case .paper: return (Color(red:0.937,green:0.890,blue:0.808),Color(red:0.21,green:0.18,blue:0.16))
        case .auto: return scheme == .dark ? (Color(red:0.14,green:0.14,blue:0.13),Color(white:0.90)) : (Color(red:0.98,green:0.97,blue:0.95),Color(red:0.15,green:0.14,blue:0.13))
        case .white: return (.white,Color(red:0.11,green:0.11,blue:0.12))
        case .night: return (Color(red:0.12,green:0.12,blue:0.115),Color(white:0.88))
        }
    }

    private var iosReadingSettingsSheet: some View {
        let accent = model.accentColor
        let pal = iosThemeCardColors(prefs.theme)
        let isDarkTheme = prefs.theme.palette(systemDark:scheme == .dark).dark
        let cardBorder: Color = isDarkTheme ? Color.white.opacity(0.14) : Color.black.opacity(0.12)
        let isCJKBook: Bool = {
            let sample = (book?.title ?? "") + (book?.chapters.prefix(3).map(\.title).joined() ?? "")
            return sample.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        }()
        let linePresets: [(label: String, value: Double)] = [
            ("紧凑", 1.45),
            ("适中", 1.75),
            ("宽松", 2.05)
        ]

        return NavigationStack {
            VStack(spacing:0) {
                VStack(spacing:0) {
                    HStack {
                        Button { showAppearance = false } label: {
                            Image(systemName:"xmark")
                                .font(.system(size:14,weight:.semibold))
                                .foregroundStyle(pal.fg.opacity(0.8))
                                .frame(width:32,height:32)
                                .background(pal.fg.opacity(0.08),in:Circle())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Text(model.localized("阅读设置"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(pal.fg)

                        Spacer()

                        Button { showAppearance = false } label: {
                            Image(systemName:"checkmark")
                                .font(.system(size:14,weight:.bold))
                                .foregroundStyle(.white)
                                .frame(width:32,height:32)
                                .background(accent,in:Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal,18)
                    .padding(.top,14)
                    .padding(.bottom,8)

                    IOSEPUBPreviewWebView(
                        prefs:effectivePrefs,
                        systemDark:scheme == .dark,
                        fontRevision:fontLoader.revision,
                        isCJK:isCJKBook
                    )
                    .frame(height:186)
                }
                .background(pal.bg)

                Form {
                    Section(model.localized("纸张主题")) {
                        HStack(spacing:8) {
                            ForEach(EPUBThemeMode.allCases) { mode in
                                let on = prefs.theme == mode
                                let tPal = iosThemeCardColors(mode)
                                Button { prefs.theme = mode } label: {
                                    VStack(spacing:2) {
                                        Text("Aa")
                                            .font(fontLoader.swiftUIFont(for:prefs.font,size:15,bold:prefs.boldText))
                                            .foregroundStyle(tPal.fg)
                                        Text(model.localized(mode.label))
                                            .font(.caption2.weight(on ? .semibold : .regular))
                                            .lineLimit(1)
                                            .foregroundStyle(tPal.fg.opacity(0.78))
                                    }
                                    .frame(maxWidth:.infinity)
                                    .frame(height:48)
                                    .background(tPal.bg,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius:10,style:.continuous)
                                            .strokeBorder(on ? accent : cardBorder,lineWidth:on ? 2 : 0.8)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .listRowInsets(EdgeInsets(top:10,leading:12,bottom:10,trailing:12))
                    }

                    Section(model.localized("文字")) {
                        Stepper(value:$prefs.fontSize,in:13...30,step:1) {
                            HStack {
                                Text(model.localized("字号"))
                                Spacer()
                                Text("\(Int(prefs.fontSize.rounded()))")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        NavigationLink {
                            List {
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
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            if loading {
                                                ProgressView().controlSize(.small)
                                            } else if on {
                                                Image(systemName:"checkmark")
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(accent)
                                            }
                                        }
                                    }
                                }
                            }
                            .navigationTitle(model.localized("字体"))
                            .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            HStack {
                                Text(model.localized("字体"))
                                Spacer()
                                Text(model.localized(prefs.font.label))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Toggle(model.localized("粗体文字"),isOn:$prefs.boldText).tint(accent)
                    }

                    Section(model.localized("排版与间距")) {
                        NavigationLink {
                            Form {
                                Section {
                                    ForEach(linePresets,id:\.label) { preset in
                                        let on = abs(prefs.lineHeight - preset.value) < 0.04
                                        Button { prefs.lineHeight = preset.value } label: {
                                            HStack {
                                                Text(model.localized(preset.label))
                                                    .foregroundStyle(.primary)
                                                Spacer()
                                                Text(String(format:"%.2f",preset.value))
                                                    .font(.footnote.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                if on {
                                                    Image(systemName:"checkmark")
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(accent)
                                                }
                                            }
                                        }
                                    }
                                }
                                Section {
                                    iosSliderRow(title:"行距",value:$prefs.lineHeight,range:1.20...2.40,step:0.05,display:String(format:"%.2f",prefs.lineHeight))
                                }
                            }
                            .navigationTitle(model.localized("行距"))
                            .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            HStack {
                                Text(model.localized("行距"))
                                Spacer()
                                Text(String(format:"%.2f",prefs.lineHeight))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        iosSliderRow(title:"字距",value:$prefs.letterSpacing,range:0.0...0.12,step:0.01,display:"\(Int((prefs.letterSpacing * 100).rounded()))%")
                        iosSliderRow(title:"段距",value:$prefs.paragraphSpacing,range:0.35...1.6,step:0.05,display:String(format:"%.2f",prefs.paragraphSpacing))
                        Picker(model.localized("左右边距"),selection:$prefs.margin) {
                            ForEach(EPUBMarginSize.allCases) { m in
                                Text(model.localized(m.label)).tag(m)
                            }
                        }
                        Picker(model.localized("上下边距"),selection:$prefs.verticalMargin) {
                            ForEach(EPUBMarginSize.allCases) { m in
                                Text(model.localized(m.label)).tag(m)
                            }
                        }
                    }

                    Section {
                        Picker(model.localized("翻页动画"),selection:Binding(get:{ prefs.animation },set:{ prefs.animation = $0 })) {
                            ForEach(EPUBPageAnimation.allCases) { anim in
                                Text(model.localized(anim.label)).tag(anim)
                            }
                        }
                        Toggle(model.localized("首行缩进"),isOn:$prefs.firstLineIndent).tint(accent)
                        Toggle(model.localized("两端对齐"),isOn:$prefs.justify).tint(accent)
                    }

                    Section {
                        Button(role:.destructive) {
                            prefs = EPUBPreferences()
                        } label: {
                            Text(model.localized("重置主题"))
                                .frame(maxWidth:.infinity,alignment:.center)
                        }
                    }
                }
            }
            .toolbar(.hidden,for:.navigationBar)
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
            Text(model.localized(title)).font(.caption.weight(.medium)).foregroundStyle(.secondary).frame(width:44,alignment:.leading)
            Slider(value:snapped,in:range).tint(model.accentColor)
            Text(display).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width:36,alignment:.trailing)
        }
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
        if rel.hasPrefix("__acdian_font__/") {
            let key = String(rel.dropFirst("__acdian_font__/".count))
            guard let fam = EPUBFontFamily(rawValue:key),
                  let fontURL = EPUBFontLoader.shared.fontFileURL(for:fam) else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let ext = fontURL.pathExtension.lowercased()
            let mime = ext == "ttc" ? "font/collection" : (ext == "otf" ? "font/otf" : "font/ttf")
            let taskID = ObjectIdentifier(urlSchemeTask as AnyObject)
            activeTasks.insert(taskID)
            let pending = PendingTask(task:urlSchemeTask)
            let cacheKey = fontURL.path as NSString
            DispatchQueue.global(qos:.userInitiated).async {
                let data: Data?
                if let hit = EPUBSchemeHandler.fontDataCache.object(forKey:cacheKey) {
                    data = hit as Data
                } else if let loaded = try? Data(contentsOf:fontURL,options:.mappedIfSafe) {
                    EPUBSchemeHandler.fontDataCache.setObject(loaded as NSData,forKey:cacheKey,cost:loaded.count)
                    data = loaded
                } else {
                    data = nil
                }
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    guard let fontData = data else { pending.task.didFailWithError(URLError(.fileDoesNotExist)); return }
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
            "fontSize": Int(prefs.fontSize.rounded()),
            "lineHeight": prefs.lineHeight,
            "letterSpacing": prefs.letterSpacing,
            "paragraphSpacing": prefs.paragraphSpacing,
            "margin": marginPx,
            "vMargin": vMarginPx,
            "indent": prefs.firstLineIndent,
            "justify": prefs.justify,
            "bold": prefs.boldText,
            "fontCSS": EPUBFontLoader.shared.fontFaceCSS()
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
        }
        p {
          margin: 0;
          padding: 0;
          word-break: break-word;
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
          document.documentElement.style.background = p.bg;
          document.body.style.background = p.bg;
          var wrap = document.getElementById('pv-wrap');
          wrap.style.paddingLeft = p.margin + 'px';
          wrap.style.paddingRight = p.margin + 'px';
          wrap.style.paddingTop = (p.vMargin || 12) + 'px';
          wrap.style.paddingBottom = (p.vMargin || 12) + 'px';
          wrap.style.fontFamily = p.font;
          wrap.style.fontSize = p.fontSize + 'px';
          wrap.style.lineHeight = String(p.lineHeight);
          wrap.style.letterSpacing = p.letterSpacing + 'em';
          wrap.style.color = p.ink;
          wrap.style.textAlign = p.justify ? 'justify' : 'left';
          wrap.style.fontWeight = p.bold ? '700' : '500';
          wrap.style.webkitTextStroke = (p.bold ? '0.34px' : '0.16px') + ' currentColor';
          var ps = wrap.querySelectorAll('p');
          for (var i = 0; i < ps.length; i++) {
            ps[i].style.marginBottom = p.paragraphSpacing + 'em';
            ps[i].style.textIndent = p.indent ? '2em' : '0';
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
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.isUserInteractionEnabled = false
        context.coordinator.lastPrefs = prefs
        context.coordinator.lastDark = systemDark
        context.coordinator.lastRev = fontRevision
        if let url = URL(string:"acdian-epub://book/preview.html") {
            wv.load(URLRequest(url:url))
        }
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        let c = context.coordinator
        guard c.lastPrefs != prefs || c.lastDark != systemDark || c.lastRev != fontRevision else { return }
        c.lastPrefs = prefs
        c.lastDark = systemDark
        c.lastRev = fontRevision
        let json = previewPayloadJSON()
        wv.evaluateJavaScript("window.applyPreview && window.applyPreview(\(json))")
    }

    final class Coordinator {
        var handler: IOSEPUBPreviewSchemeHandler?
        var lastPrefs: EPUBPreferences?
        var lastDark: Bool = false
        var lastRev: Int = -1
    }
}
