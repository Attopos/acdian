import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Color {
    static let acPink = adaptive(
        dark:NSColor(red:ACPalette.magentaDark.0,green:ACPalette.magentaDark.1,blue:ACPalette.magentaDark.2,alpha:1),
        light:NSColor(red:ACPalette.magentaLight.0,green:ACPalette.magentaLight.1,blue:ACPalette.magentaLight.2,alpha:1)
    )
    static func adaptive(dark: NSColor, light: NSColor) -> Color { Color(nsColor:NSColor(name:nil) { $0.bestMatch(from:[.darkAqua,.aqua]) == .aqua ? light : dark }) }
    static let canvas = adaptive(
        dark:NSColor(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2,alpha:1),
        light:NSColor(red:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2,alpha:1)
    )
    static let rail = adaptive(
        dark:NSColor(red:ACPalette.railDark.0,green:ACPalette.railDark.1,blue:ACPalette.railDark.2,alpha:1),
        light:NSColor(red:ACPalette.railLight.0,green:ACPalette.railLight.1,blue:ACPalette.railLight.2,alpha:1)
    )
    static let faint = adaptive(
        dark:NSColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:0.09),
        light:NSColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:0.085)
    )
    static let ink = adaptive(
        dark:NSColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:1),
        light:NSColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:1)
    )
    static let wash = adaptive(
        dark:NSColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:0.06),
        light:NSColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:0.042)
    )
}
private struct EditorialFontKey: Hashable {
    let size: Int
    let weight: Int
}
extension Font {
    private static var editorialCache: [EditorialFontKey:Font] = [:]
    static func editorial(_ size: CGFloat, weight: NSFont.Weight = .regular) -> Font {
        ACFontRegistration.registerBundledFontsIfNeeded()
        let key = EditorialFontKey(size:Int((size * 10).rounded()),weight:Int((weight.rawValue * 1000).rounded()))
        if let cached = editorialCache[key] { return cached }
        let base = NSFont.systemFont(ofSize:size,weight:weight)
        let cjkName: String
        switch weight {
        case .bold, .heavy, .black: cjkName = "NotoSerifSC-SemiBold"
        case .semibold: cjkName = "NotoSerifSC-SemiBold"
        case .medium: cjkName = "NotoSerifSC-Medium"
        default: cjkName = "NotoSerifSC-Regular"
        }
        let fallbackSerif = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        let newsreaderBase = NSFontDescriptor(fontAttributes: [
            .family: "Newsreader",
            .traits: [NSFontDescriptor.TraitKey.weight: weight]
        ]).addingAttributes([
            .cascadeList: [
                NSFontDescriptor(name:cjkName,size:size),
                NSFontDescriptor(name:"STSongti-SC-Regular",size:size),
                fallbackSerif
            ]
        ])
        let resolvedFont: NSFont
        if let nr = NSFont(descriptor:newsreaderBase,size:size), nr.familyName?.contains("Newsreader") == true {
            resolvedFont = nr
        } else {
            let desc = fallbackSerif.addingAttributes([.cascadeList:[NSFontDescriptor(name:cjkName,size:size)]])
            resolvedFont = NSFont(descriptor:desc,size:size) ?? base
        }
        let font = Font(resolvedFont)
        editorialCache[key] = font
        return font
    }
}
enum ACMotion {
    static let silk = Animation.timingCurve(0.22,1,0.36,1,duration:0.32)
    static let slow = Animation.timingCurve(0.22,1,0.36,1,duration:0.38)
    static let gentle = Animation.timingCurve(0.25,0.1,0.25,1,duration:0.26)
    static let overlay = Animation.spring(response:0.32,dampingFraction:0.88,blendDuration:0.08)
}
struct PaperSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        let dark = colorScheme == .dark
        ZStack {
            Color.canvas
            if let tile = ACPrintAssets.paperTile(dark: dark) {
                Image(nsImage: tile)
                    .resizable(resizingMode: .tile)
                    .opacity(dark ? 0.44 : 0.32)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
final class BookScrollState: ObservableObject {
    @Published private(set) var isScrollable = false
    private(set) var visibleRatio: CGFloat = 1
    private(set) var fraction: CGFloat = 0
    private(set) var offsetY: CGFloat = 0
    weak var scrollView: NSScrollView?
    private var listeners: [UUID: (CGFloat, CGFloat) -> Void] = [:]

    func addListener(_ handler: @escaping (CGFloat, CGFloat) -> Void) -> UUID {
        let id = UUID()
        listeners[id] = handler
        return id
    }

    func removeListener(_ id: UUID) {
        listeners.removeValue(forKey:id)
    }

    func update(fraction nextFrac: CGFloat, offsetY nextOff: CGFloat, visibleRatio nextRatio: CGFloat) {
        visibleRatio = nextRatio
        let nextScrollable = nextRatio < 0.995
        if nextScrollable != isScrollable {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isScrollable != nextScrollable else { return }
                self.isScrollable = nextScrollable
            }
        }
        let scrollChanged = abs(fraction - nextFrac) > 0.0005 || abs(offsetY - nextOff) > 0.25
        if scrollChanged {
            fraction = nextFrac
            offsetY = nextOff
            for listener in listeners.values {
                listener(nextFrac,nextOff)
            }
        }
    }

    func scrollTo(fraction target: CGFloat) {
        guard let sv = scrollView, let doc = sv.documentView else { return }
        let maxOffset = max(0,doc.bounds.height - sv.contentView.bounds.height)
        let y = min(maxOffset,max(0,target * maxOffset))
        sv.contentView.scroll(to:NSPoint(x:sv.contentView.bounds.origin.x,y:y))
        sv.reflectScrolledClipView(sv.contentView)
    }
}
private struct BookScrollAttach: NSViewRepresentable {
    let state: BookScrollState
    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.state = state
        return view
    }
    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.state = state
        nsView.attachIfNeeded()
    }
    static func dismantleNSView(_ nsView: ObserverView, coordinator: ()) {
        nsView.detach()
    }
    final class ObserverView: NSView {
        weak var state: BookScrollState?
        private weak var observedScroll: NSScrollView?
        private var boundsToken: NSObjectProtocol?
        private var frameToken: NSObjectProtocol?
        private var scrollFrameToken: NSObjectProtocol?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { attachIfNeeded() } else { detach() }
        }
        override func layout() {
            super.layout()
            attachIfNeeded()
        }
        func attachIfNeeded() {
            var cursor: NSView? = superview
            while let v = cursor, !(v is NSScrollView) { cursor = v.superview }
            guard let sv = cursor as? NSScrollView else { return }
            if observedScroll === sv {
                suppress(sv)
                updateMetrics(sv)
                return
            }
            detach()
            observedScroll = sv
            state?.scrollView = sv
            suppress(sv)
            sv.contentView.postsBoundsChangedNotifications = true
            boundsToken = NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:sv.contentView,queue:.main) { [weak self, weak sv] _ in
                if let sv { self?.updateMetrics(sv) }
            }
            sv.postsFrameChangedNotifications = true
            scrollFrameToken = NotificationCenter.default.addObserver(forName:NSView.frameDidChangeNotification,object:sv,queue:.main) { [weak self, weak sv] _ in
                if let sv { self?.updateMetrics(sv) }
            }
            if let doc = sv.documentView {
                doc.postsFrameChangedNotifications = true
                frameToken = NotificationCenter.default.addObserver(forName:NSView.frameDidChangeNotification,object:doc,queue:.main) { [weak self, weak sv] _ in
                    if let sv { self?.updateMetrics(sv) }
                }
            }
            updateMetrics(sv)
        }
        private func suppress(_ sv: NSScrollView) {
            if sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
            if !sv.autohidesScrollers { sv.autohidesScrollers = true }
            if sv.hasVerticalScroller { sv.hasVerticalScroller = false }
            if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }
            if sv.verticalScroller?.isHidden == false { sv.verticalScroller?.isHidden = true }
            if sv.horizontalScroller?.isHidden == false { sv.horizontalScroller?.isHidden = true }
        }
        private func updateMetrics(_ sv: NSScrollView) {
            suppress(sv)
            guard let doc = sv.documentView else { return }
            let docH = doc.bounds.height
            let visH = sv.contentView.bounds.height
            guard visH > 1 else { return }
            let ratio: CGFloat = docH <= visH + 1 ? 1 : min(1,visH / docH)
            let maxOff = max(0,docH - visH)
            let off = max(0,sv.contentView.bounds.origin.y)
            let frac: CGFloat = maxOff > 1 ? min(1,max(0,off / maxOff)) : 0
            state?.update(fraction:frac,offsetY:off,visibleRatio:ratio)
        }
        func detach() {
            if let t = boundsToken { NotificationCenter.default.removeObserver(t) }
            if let t = frameToken { NotificationCenter.default.removeObserver(t) }
            if let t = scrollFrameToken { NotificationCenter.default.removeObserver(t) }
            boundsToken = nil; frameToken = nil; scrollFrameToken = nil; observedScroll = nil
        }
        deinit { detach() }
    }
}
struct BookOrnamentScrollbar: View {
    @ObservedObject var state: BookScrollState
    let accent: Color
    var inset: CGFloat = 22
    var trailing: CGFloat = 6

    var body: some View {
        if state.isScrollable {
            BookScrollbarTrackView(state:state,accent:NSColor(accent),inset:inset)
                .frame(width:16)
                .padding(.trailing,trailing)
        }
    }
}

private struct BookScrollbarTrackView: NSViewRepresentable {
    let state: BookScrollState
    let accent: NSColor
    let inset: CGFloat

    func makeNSView(context: Context) -> TrackView {
        let view = TrackView()
        view.configure(state:state,accent:accent,inset:inset)
        return view
    }

    func updateNSView(_ nsView: TrackView, context: Context) {
        nsView.configure(state:state,accent:accent,inset:inset)
    }

    final class TrackView: NSView {
        private weak var state: BookScrollState?
        private var listenerID: UUID?
        private var accentColor: NSColor = .systemPink
        private var insetValue: CGFloat = 22
        private var hovering = false
        private var dragging = false
        private var fraction: CGFloat = 0
        private var trackingArea: NSTrackingArea?

        private let lineLayer = CALayer()
        private let topDiamond = CALayer()
        private let bottomDiamond = CALayer()
        private let haloLayer = CALayer()
        private let beadLayer = CALayer()

        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override init(frame frameRect: NSRect) {
            super.init(frame:frameRect)
            wantsLayer = true
            guard let root = layer else { return }
            root.masksToBounds = false
            let rot45 = CATransform3DMakeRotation(.pi / 4,0,0,1)
            topDiamond.transform = rot45
            bottomDiamond.transform = rot45
            haloLayer.transform = rot45
            beadLayer.transform = rot45
            haloLayer.cornerRadius = 0
            haloLayer.borderWidth = 1
            haloLayer.bounds = CGRect(x:0,y:0,width:12,height:12)
            root.addSublayer(lineLayer)
            root.addSublayer(topDiamond)
            root.addSublayer(bottomDiamond)
            root.addSublayer(haloLayer)
            root.addSublayer(beadLayer)
        }

        required init?(coder: NSCoder) { nil }

        deinit {
            if let id = listenerID { state?.removeListener(id) }
        }

        func configure(state: BookScrollState, accent: NSColor, inset: CGFloat) {
            if self.state !== state {
                if let id = listenerID { self.state?.removeListener(id) }
                self.state = state
                self.fraction = state.fraction
                listenerID = state.addListener { [weak self] frac, _ in
                    self?.setFraction(frac)
                }
            }
            accentColor = accent
            insetValue = inset
            layoutLayers(animated:false)
        }

        private func setFraction(_ next: CGFloat) {
            fraction = next
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let pad = min(insetValue,max(6,bounds.height * 0.12))
            let trackH = max(24,bounds.height - pad * 2)
            let y = pad + fraction * trackH
            let cx = bounds.width / 2
            haloLayer.position = CGPoint(x:cx,y:y)
            beadLayer.position = CGPoint(x:cx,y:y)
            CATransaction.commit()
        }

        override func layout() {
            super.layout()
            layoutLayers(animated:false)
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            layoutLayers(animated:false)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea { removeTrackingArea(trackingArea) }
            let area = NSTrackingArea(rect:bounds,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
            addTrackingArea(area)
            trackingArea = area
        }

        private func layoutLayers(animated: Bool) {
            guard bounds.height > 1 else { return }
            let dark = effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
            let ink = dark ? NSColor(white:0.93,alpha:1) : NSColor(white:0.12,alpha:1)
            let lit = hovering || dragging
            let pad = min(insetValue,max(6,bounds.height * 0.12))
            let trackH = max(24,bounds.height - pad * 2)
            let cx = bounds.width / 2
            let beadY = pad + fraction * trackH
            let beadSize: CGFloat = lit ? 7 : 5.5

            CATransaction.begin()
            CATransaction.setDisableActions(!animated)
            CATransaction.setAnimationDuration(0.14)
            lineLayer.frame = CGRect(x:cx - 0.4,y:pad + 2,width:0.8,height:max(0,trackH - 4))
            lineLayer.backgroundColor = ink.withAlphaComponent(lit ? 0.15 : 0.08).cgColor
            topDiamond.bounds = CGRect(x:0,y:0,width:3,height:3)
            topDiamond.position = CGPoint(x:cx,y:pad + 1.5)
            topDiamond.backgroundColor = ink.withAlphaComponent(lit ? 0.24 : 0.13).cgColor
            bottomDiamond.bounds = CGRect(x:0,y:0,width:3,height:3)
            bottomDiamond.position = CGPoint(x:cx,y:pad + trackH - 1.5)
            bottomDiamond.backgroundColor = ink.withAlphaComponent(lit ? 0.24 : 0.13).cgColor
            haloLayer.position = CGPoint(x:cx,y:beadY)
            haloLayer.backgroundColor = accentColor.withAlphaComponent(lit ? 0.18 : 0).cgColor
            haloLayer.borderColor = ink.withAlphaComponent(lit ? 0.45 : 0).cgColor
            beadLayer.bounds = CGRect(x:0,y:0,width:beadSize,height:beadSize)
            beadLayer.position = CGPoint(x:cx,y:beadY)
            beadLayer.backgroundColor = accentColor.withAlphaComponent(lit ? 0.95 : 0.65).cgColor
            CATransaction.commit()
        }

        override func mouseEntered(with event: NSEvent) {
            hovering = true
            layoutLayers(animated:true)
        }

        override func mouseExited(with event: NSEvent) {
            hovering = false
            layoutLayers(animated:true)
        }

        override func mouseDown(with event: NSEvent) {
            dragging = true
            layoutLayers(animated:true)
            jump(to:event)
        }

        override func mouseDragged(with event: NSEvent) {
            jump(to:event)
        }

        override func mouseUp(with event: NSEvent) {
            dragging = false
            layoutLayers(animated:true)
        }

        private func jump(to event: NSEvent) {
            let pt = convert(event.locationInWindow,from:nil)
            let pad = min(insetValue,max(6,bounds.height * 0.12))
            let trackH = max(24,bounds.height - pad * 2)
            let target = trackH > 0 ? (pt.y - pad) / trackH : 0
            state?.scrollTo(fraction:min(1,max(0,target)))
        }
    }
}
struct BookScrollView<Content: View>: View {
    let accent: Color
    let inset: CGFloat
    let trailing: CGFloat
    let content: Content
    @StateObject private var scroll = BookScrollState()
    init(accent: Color = .acPink, inset: CGFloat = 14, trailing: CGFloat = 4, @ViewBuilder content: () -> Content) {
        self.accent = accent
        self.inset = inset
        self.trailing = trailing
        self.content = content()
    }
    var body: some View {
        TrackedBookScrollView(state:scroll,accent:accent,inset:inset,trailing:trailing) { content }
    }
}
struct TrackedBookScrollView<Content: View>: View {
    let state: BookScrollState
    let accent: Color
    let inset: CGFloat
    let trailing: CGFloat
    let content: Content
    init(state: BookScrollState, accent: Color = .acPink, inset: CGFloat = 14, trailing: CGFloat = 4, @ViewBuilder content: () -> Content) {
        self.state = state
        self.accent = accent
        self.inset = inset
        self.trailing = trailing
        self.content = content()
    }
    var body: some View {
        ScrollView {
            content.trackBookScroll(state)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment:.trailing) {
            BookOrnamentScrollbar(state:state,accent:accent,inset:inset,trailing:trailing)
        }
    }
}
extension View {
    func trackBookScroll(_ state: BookScrollState) -> some View {
        background(BookScrollAttach(state:state).allowsHitTesting(false))
    }
    func suppressSystemScrollers() -> some View {
        background(SystemScrollerSuppressor().allowsHitTesting(false))
    }
}
private struct SystemScrollerSuppressor: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ nsView: Probe, context: Context) { nsView.apply() }
    final class Probe: NSView {
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
        override func layout() { super.layout(); apply() }
        func apply() {
            var cursor: NSView? = superview
            while let v = cursor, !(v is NSScrollView) { cursor = v.superview }
            guard let sv = cursor as? NSScrollView else { return }
            if sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
            sv.autohidesScrollers = true
            sv.hasVerticalScroller = false
            sv.hasHorizontalScroller = false
            sv.verticalScroller?.isHidden = true
            sv.horizontalScroller?.isHidden = true
        }
    }
}
struct ACdianGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var strokes = Path()
        strokes.move(to:CGPoint(x:196,y:742)); strokes.addLine(to:CGPoint(x:328,y:318))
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
        let fit = CGAffineTransform(translationX:-55,y:-55).concatenating(CGAffineTransform(scaleX:scale,y:scale)).concatenating(CGAffineTransform(translationX:rect.minX,y:rect.minY))
        return strokes.strokedPath(StrokeStyle(lineWidth:112,lineCap:.round,lineJoin:.round)).applying(mark).applying(fit)
    }
}
extension AppIconStyle {
    static let ink = Color(.sRGB,red:0.106,green:0.090,blue:0.094,opacity:1)
    var tile: Color { self == .pink ? .acPink : Self.ink }
    var glyph: Color { self == .pink ? Self.ink : .acPink }
}
struct BrandMark: View {
    var size: CGFloat = 36
    var style: AppIconStyle = .pink
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        let corner = size * 211 / 914
        ZStack {
            RoundedRectangle(cornerRadius:corner).fill(style.tile)
            ACdianGlyph().fill(style.glyph)
        }
        .overlay { if style == .black && colorScheme == .dark { RoundedRectangle(cornerRadius:corner).strokeBorder(Color.white.opacity(0.10),lineWidth:1) } }
        .frame(width:size,height:size)
    }
}
private struct DispatchToast: Equatable {
    let id = UUID()
    let visual: ACFeedbackVisual
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var blindBoxState = BlindBoxOverlayState.shared
    @Environment(\.openSettings) private var openSettings
    @State private var dragSplitFraction: CGFloat? = nil
    @State private var dispatchToast: DispatchToast? = nil
    @State private var toastDismissTask: DispatchWorkItem? = nil
    private var stageKey: String {
        if model.selected != nil, !model.showingTrash, !model.showingMarket { return "page" }
        if model.showingTrash { return "trash" }
        if model.showingMarket { return "market" }
        return "home"
    }
    private var overlayKey: String {
        switch model.activeOverlay {
        case .jump: return "jump"
        case .search: return "search"
        case .ai: return "ai"
        case .settings: return "settings"
        case .stickers: return "stickers"
        case .clip: return "clip"
        case nil: return "none"
        }
    }
    private static let sheetTurnTransition: AnyTransition = .asymmetric(
        insertion: .opacity.combined(with: .offset(x: 14)).combined(with: .scale(scale: 0.992, anchor: .leading)),
        removal: .opacity.combined(with: .offset(x: -10))
    )
    private var drawerTopInset: CGFloat {
        if model.focusMode { return 0 }
        if model.selected != nil, !model.showingTrash, !model.showingMarket,
           DocumentKernel.shared.capabilities(for: model.selected).contains(.hidesTabStrip) {
            return 0
        }
        return TabStrip.height
    }
    var body: some View {
        HStack(spacing:0) {
            if model.sidebarPinned && !model.focusMode {
                ClaudeSidebarColumn(isDocked:true)
                    .frame(width:ACLayout.claudeSidebarWidth)
                Rectangle()
                    .fill(Color.ink.opacity(0.08))
                    .frame(width:0.75)
                    .ignoresSafeArea()
            }
            ZStack {
                if model.selected != nil, !model.showingTrash, !model.showingMarket {
                    pageColumns
                        .transition(Self.sheetTurnTransition)
                } else {
                    VStack(spacing:0) {
                        if !model.focusMode {
                            TabStrip().frame(height:TabStrip.height)
                                .modifier(ChromeFadeModifier(chrome:model.chrome,slide:true))
                        }
                        if model.showingTrash { TrashView(model:model).transition(Self.sheetTurnTransition) }
                        else if model.showingMarket { ComponentMarketView().transition(Self.sheetTurnTransition) }
                        else { HomeArea().transition(Self.sheetTurnTransition) }
                    }
                    .transition(Self.sheetTurnTransition)
                }
            }
            .animation(ACPaperMotion.sheetTurn,value:stageKey)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .ignoresSafeArea(.container,edges:.top)
        .overlay(alignment:.leading) {
            if !model.sidebarPinned && !model.focusMode && !model.imageViewerOpen {
                ClaudeFloatingSidebarOverlay(topInset:drawerTopInset)
            }
        }
        .overlay {
            BlindBoxOverlayHost()
        }
        .overlay {
            CalendarCaptureSheetHost()
        }
        .overlay {
            ZStack {
                switch model.activeOverlay {
                case .jump: QuickJumpView().transition(.opacity)
                case .search: VaultSearchView().transition(.opacity)
                case .ai: AISummaryOverlay().transition(.opacity)
                case .settings: EmptyView()
                case .stickers: StickerLibraryOverlay().transition(.opacity)
                case .clip: QuickClipOverlay().transition(.opacity)
                case nil: EmptyView()
                }
            }
            .animation(ACMotion.overlay,value:overlayKey)
        }
        .overlay(alignment:.bottomTrailing) {
            VStack(alignment:.trailing,spacing:10) {
                if let urlStr = model.sniffedClipboardURL,
                   model.activeOverlay == nil,
                   !blindBoxState.isOpen,
                   !model.focusMode {
                    ACClipboardClipBanner(
                        urlString: urlStr,
                        actionLabel: model.localized("剪藏"),
                        onClip: { model.acceptSniffedClipboardURL() },
                        onDismiss: { model.dismissSniffedClipboardURL() }
                    )
                    .transition(.asymmetric(
                        insertion:.opacity.combined(with:.move(edge:.bottom)).combined(with:.scale(scale:0.96,anchor:.bottomTrailing)),
                        removal:.opacity.combined(with:.offset(y:10))
                    ))
                }
                if let toast = dispatchToast {
                    ACDispatchToastView(visual:toast.visual)
                        .id(toast.id)
                        .allowsHitTesting(false)
                        .transition(.asymmetric(
                            insertion:.opacity.combined(with:.move(edge:.bottom)).combined(with:.scale(scale:0.96,anchor:.bottomTrailing)),
                            removal:.opacity.combined(with:.offset(y:10))
                        ))
                }
            }
            .padding(.trailing,24)
            .padding(.bottom,22)
            .animation(ACPaperMotion.stampPress,value:dispatchToast)
            .animation(ACPaperMotion.stampPress,value:model.sniffedClipboardURL)
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            model.checkClipboardForWebURL()
        }
        .onChange(of:model.status) { _, next in
            presentDispatchToastIfNeeded(for:next)
        }
        .onChange(of:model.selected?.id) { _, newID in
            if newID != nil, model.editingStickers { model.editingStickers = false }
        }
        .onChange(of:model.focusMode) { _, focused in
            if focused && blindBoxState.isOpen { blindBoxState.close() }
        }
        .onChange(of:model.editingStickers) { _, editing in
            if editing && blindBoxState.isOpen { blindBoxState.close() }
        }
        .onChange(of:blindBoxState.isOpen) { _, open in
            if open {
                if model.activeOverlay != nil { model.activeOverlay = nil }
                if model.editingStickers { model.editingStickers = false }
            }
        }
        .onChange(of:model.activeOverlay) { oldValue, newValue in
            if newValue != nil && model.sniffedClipboardURL != nil {
                model.dismissSniffedClipboardURL()
            }
            if newValue != nil && blindBoxState.isOpen {
                blindBoxState.close()
            }
            if newValue == .settings {
                model.activeOverlay = nil
                openSettings()
                return
            }
            if oldValue != nil, newValue == nil, stageKey == "page" {
                DispatchQueue.main.async {
                    if model.splitFocused, DocumentKernel.shared.capabilities(for: model.splitEntry).contains(.editableText) {
                        SplitEditorHost.shared.focusEditor()
                    } else if !model.splitFocused, DocumentKernel.shared.capabilities(for: model.selected).contains(.editableText), !model.isDraft {
                        model.editorFocus?()
                    }
                }
            }
        }
        .onDisappear {
            toastDismissTask?.cancel()
            toastDismissTask = nil
        }
        .onDrop(of:[.url,.fileURL],isTargeted:nil) { providers in
            handleWindowDrop(providers)
        }
        .background(PaperSurface()).tint(model.accentColor)
        .environment(\.locale,model.language.locale)
        .frame(minWidth:680,minHeight:540)
        .alert("ACdian",isPresented:Binding(get:{model.error != nil},set:{if !$0 { model.error = nil }})) { Button(model.localized("好"),role:.cancel) { model.error = nil } } message: { Text(model.error ?? "") }
    }
    private func extractStatusTemplateArg(_ value: String, template: String) -> String? {
        let sentinel = "__AC_SENTINEL__"
        let rendered = model.language.localized(template,arguments:[sentinel])
        let parts = rendered.components(separatedBy:sentinel)
        guard parts.count == 2 else { return nil }
        let prefix = parts[0]
        let suffix = parts[1]
        guard value.hasPrefix(prefix), value.hasSuffix(suffix), value.count >= prefix.count + suffix.count else { return nil }
        let start = value.index(value.startIndex,offsetBy:prefix.count)
        let end = value.index(value.endIndex,offsetBy:-suffix.count)
        return String(value[start..<end])
    }
    private func resolveDispatchToast(for status: String) -> (visual: ACFeedbackVisual, duration: TimeInterval)? {
        let trimmed = status.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == model.localized("页面已刷新")
            || trimmed == model.localized("文件已移到垃圾桶")
            || trimmed == model.localized("未被引用的附件已移到垃圾桶")
            || trimmed == model.localized("剪藏完成") {
            return (.birdsCheck, 1.45)
        }
        if trimmed == model.localized("已复制 1 个项目") {
            return (.birdsCheck, 1.55)
        }
        if let rawCount = extractStatusTemplateArg(trimmed,template:"已复制 %@ 个项目") {
            let digits = rawCount.filter(\.isNumber)
            let count = Int(digits) ?? 1
            return (count > 1 ? .birdsCount(count) : .birdsCheck, 1.55)
        }
        if trimmed == model.localized("已加入后台抓取") {
            return (.eyeLoop, 18.0)
        }
        if let fileName = extractStatusTemplateArg(trimmed,template:"正在从 iCloud 下载 %@…") {
            return (.pagesFile(fileName), 3.2)
        }
        if trimmed == model.localized("无法自动保存") {
            return (.error(trimmed), 3.6)
        }
        if trimmed == model.localized("部分项目仍在 iCloud 同步，稍后会自动删除") {
            return (.error(trimmed), 3.2)
        }
        return nil
    }
    private func handleWindowDrop(_ providers: [NSItemProvider]) -> Bool {
        let dedicatedDropSurface = model.isShowingBookLibrary || model.showingStickerLibrary
        let items = providers.filter { provider in
            let isFile = provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            let isURL = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
            if dedicatedDropSurface {
                return isURL && !isFile
            }
            return isURL || isFile
        }
        guard !items.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in items {
            group.enter()
            _ = provider.loadObject(ofClass:URL.self) { url, _ in
                if let url {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue:.main) {
            guard !urls.isEmpty else { return }
            let filtered = urls.filter { url in
                if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" || scheme == "acdian" {
                    return true
                }
                guard url.isFileURL else { return false }
                let ext = url.pathExtension.lowercased()
                return ext == "md" || ext == "markdown" || ext == "txt" || BookStore.bookExtensions.contains(ext) || !dedicatedDropSurface
            }
            if !filtered.isEmpty {
                model.clipDroppedURLs(filtered)
            }
        }
        return true
    }
    private func presentDispatchToastIfNeeded(for status: String) {
        guard let meta = resolveDispatchToast(for:status) else {
            if let current = dispatchToast?.visual {
                switch current {
                case .eyeLoop, .pagesFile:
                    toastDismissTask?.cancel()
                    withAnimation(ACMotion.gentle) {
                        dispatchToast = nil
                    }
                default:
                    break
                }
            }
            return
        }
        toastDismissTask?.cancel()
        let next = DispatchToast(visual:meta.visual)
        withAnimation(ACPaperMotion.stampPress) {
            dispatchToast = next
        }
        let targetID = next.id
        let task = DispatchWorkItem {
            guard dispatchToast?.id == targetID else { return }
            withAnimation(ACMotion.gentle) {
                dispatchToast = nil
            }
        }
        toastDismissTask = task
        DispatchQueue.main.asyncAfter(deadline:.now() + meta.duration,execute:task)
    }
    private var pageColumns: some View {
        GeometryReader { geometry in
            let available = geometry.size.width
            let split = model.splitEntry
            let least = min(320,available / 2)
            let fraction = dragSplitFraction ?? model.splitFraction
            let leftWidth = split == nil ? available : min(max(available * fraction,least),available - least)
            let order = split == nil ? ["main"] : model.splitOnLeft ? ["split","main"] : ["main","split"]
            HStack(spacing:0) {
                ForEach(order,id:\.self) { side in
                    let left = side == order[0]
                    pageColumn(split,main:side == "main",atWindowEdge:left).frame(width:left ? leftWidth : max(0,available - leftWidth))
                }
            }
            .overlay(alignment:.topLeading) { if split != nil { SplitDivider(width:available,leftWidth:leftWidth,dragFraction:$dragSplitFraction).offset(x:leftWidth - 5) } }
        }
    }
    @ViewBuilder private func pageColumn(_ split: VaultEntry?, main: Bool, atWindowEdge: Bool) -> some View {
        VStack(spacing:0) {
            if main {
                if !model.focusMode && !DocumentKernel.shared.capabilities(for: model.selected).contains(.hidesTabStrip) {
                    TabStrip(atWindowEdge:atWindowEdge).frame(height:TabStrip.height)
                        .modifier(ChromeFadeModifier(chrome:model.chrome,slide:true))
                }
                documentBody
            }
            else if let split {
                if !model.focusMode {
                    if atWindowEdge && !model.sidebarPinned {
                        HStack(spacing:0) {
                            WindowEdgeBrandControls(showDivider:true,dividerTrailing:2)
                                .padding(.leading,model.fullScreen ? 14 : 80)
                                .frame(height:TabStrip.height)
                                .background {
                                    ZStack(alignment:.bottom) {
                                        Color.canvas.opacity(0.65)
                                        Rectangle().fill(Color.ink.opacity(0.075)).frame(height:0.75)
                                    }
                                }
                            SplitTabBar(entry:split,atWindowEdge:false)
                        }
                        .frame(height:TabStrip.height)
                        .modifier(ChromeFadeModifier(chrome:model.chrome,slide:true))
                    } else {
                        SplitTabBar(entry:split,atWindowEdge:false).frame(height:TabStrip.height)
                            .modifier(ChromeFadeModifier(chrome:model.chrome,slide:true))
                    }
                }
                SplitPane(entry:split)
            }
        }
        .frame(maxHeight:.infinity)
        .background(PaneClickWatcher { if model.splitFocused == main { model.splitFocused = !main } })
    }
    @ViewBuilder private var documentBody: some View {
        if let file = model.selected {
            DocumentKernel.shared.primaryView(for: file, model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    struct OutlineLayout { var reserve: CGFloat = 0; var shift: CGFloat; var outline: CGFloat?; var edge: CGFloat = 0 }
    static func outlineLayout(_ width: CGFloat, shift: CGFloat, showOutline: Bool, push: Bool = true) -> OutlineLayout {
        OutlineLayout(shift:shift,outline:nil,edge:pageSide(width))
    }
    private var centerShift: CGFloat { 0 }
    static func pageLeft(_ width: CGFloat, shift: CGFloat, wide: Bool = false) -> CGFloat {
        let col: CGFloat = wide ? min(1260,max(0,width - 32)) : 876
        return max(0,((width - col) / 2 - shift).rounded(.down))
    }
    static func pageSide(_ width: CGFloat) -> CGFloat { width > 700 ? 58 : width > 450 ? 28 : 19 }
}

private struct WindowEdgeBrandControls: View {
    @EnvironmentObject var model: AppModel
    var showDivider: Bool = false
    var dividerTrailing: CGFloat = 10
    @State private var brandHovering = false
    @State private var sidebarToggleHovering = false

    var body: some View {
        HStack(alignment:.center,spacing:0) {
            Button {
                model.splitFocused = false
                model.goHome()
            } label: {
                BrandMark(size:23,style:model.iconStyle)
                    .scaleEffect(brandHovering ? 1.05 : 1)
                    .frame(width:28,height:28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { brandHovering = $0 }
            .animation(ACMotion.gentle,value:brandHovering)
            .help("ACdian")
            .padding(.trailing,4)

            Button {
                model.toggleSidebarPinned()
            } label: {
                ACCharcoalIcon(glyph:.sidebar,size:15,hovered:sidebarToggleHovering)
                    .frame(width:28,height:28)
                    .background(
                        RoundedRectangle(cornerRadius:7,style:.continuous)
                            .fill(sidebarToggleHovering ? Color.wash : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
            }
            .buttonStyle(.plain)
            .onHover { sidebarToggleHovering = $0 }
            .animation(ACMotion.gentle,value:sidebarToggleHovering)
            .help(model.localized("固定侧边栏") + " ⌘\\")
            .accessibilityLabel(model.localized("固定侧边栏"))

            if showDivider {
                Rectangle()
                    .fill(Color.ink.opacity(0.11))
                    .frame(width:1,height:15)
                    .padding(.leading,8)
                    .padding(.trailing,dividerTrailing)
            }
        }
    }
}

struct TabStrip: View {
    @EnvironmentObject var model: AppModel
    var atWindowEdge = true
    @State private var hoveredID: UUID?
    @State private var outlineHovering = false
    @State private var scrolledPastTitle = false
    @State private var scrollListenerID: UUID? = nil
    @State private var breadcrumbModHovering = false
    @State private var breadcrumbTitleHovering = false
    static let height: CGFloat = ACLayout.topbarHeight
    static let gap: CGFloat = 12
    var body: some View {
        let multiTab = model.tabs.count >= 2
        let singleDocActive = !multiTab && model.selected != nil && !model.showingTrash && !model.showingMarket
        let showRunningBreadcrumb = singleDocActive && scrolledPastTitle
        let showChromeBar = multiTab || showRunningBreadcrumb
        let showLeftControls = !model.sidebarPinned && atWindowEdge
        let showOutlineButton = model.selected?.ext == "md" && !model.headings.isEmpty && !model.showingTrash && !model.showingMarket
        GeometryReader { geometry in
            let leading: CGFloat = (model.sidebarPinned && atWindowEdge) ? 14 : (!atWindowEdge || model.fullScreen ? 14 : 80)
            let leftReserve: CGFloat = showLeftControls ? (multiTab ? 82 : 64) : 0
            let rightReserve: CGFloat = showOutlineButton ? 88 : 16
            let count = CGFloat(max(1, model.tabs.count))
            let tabGap: CGFloat = 4
            let gapTotal = max(0, CGFloat(model.tabs.count - 1)) * tabGap
            let room = max(ChromeTab.minWidth, geometry.size.width - leading - leftReserve - rightReserve - gapTotal)
            let width = multiTab ? min(ChromeTab.maxWidth, max(ChromeTab.minWidth, room / count)) : 0
            let activeID: UUID? = model.selected != nil && !model.showingTrash && !model.showingMarket ? model.activeTabID : nil
            HStack(alignment: .center, spacing: 0) {
                if showLeftControls {
                    WindowEdgeBrandControls(showDivider: multiTab || showRunningBreadcrumb)
                }

                if multiTab {
                    HStack(alignment: .center, spacing: tabGap) {
                        ForEach(model.tabs) { tab in
                            TabButton(tab: tab, active: tab.id == activeID, dimmed: model.splitEntry != nil && model.splitFocused, separator: false, width: width, hovered: $hoveredID)
                                .zIndex(tab.id == activeID ? 2 : tab.id == hoveredID ? 1 : 0)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                } else if showRunningBreadcrumb {
                    HStack(alignment: .center, spacing: 6) {
                        if let sel = model.selected, let mod = model.module(containing: sel.relativePath) {
                            Button {
                                model.splitFocused = false
                                model.showModuleHome(mod.id, section: nil)
                            } label: {
                                Text(mod.name)
                                    .font(.editorial(12.5, weight: .regular))
                                    .foregroundStyle(Color.ink.opacity(breadcrumbModHovering ? 0.86 : 0.48))
                                    .lineLimit(1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { breadcrumbModHovering = $0 }
                            .animation(ACMotion.gentle, value: breadcrumbModHovering)

                            Text("/")
                                .font(ACFont.mono(11))
                                .foregroundStyle(Color.ink.opacity(0.24))
                        }

                        Button {
                            model.splitFocused = false
                            model.anchor = "#"
                        } label: {
                            Text(model.selected.map(AppModel.editableName) ?? "")
                                .font(.editorial(13.5, weight: .medium))
                                .foregroundStyle(breadcrumbTitleHovering ? Color.ink : Color.ink.opacity(0.86))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { breadcrumbTitleHovering = $0 }
                        .animation(ACMotion.gentle, value: breadcrumbTitleHovering)
                    }
                    .transition(.opacity.combined(with: .offset(y: -3)))
                }

                Spacer(minLength: 8)

                if showOutlineButton {
                    Button {
                        if !model.showOutline {
                            model.showOutline = true
                            DispatchQueue.main.async {
                                NotificationCenter.default.post(name: Notification.Name("acdianToggleOutlineDrawer"), object: nil)
                            }
                        } else {
                            NotificationCenter.default.post(name: Notification.Name("acdianToggleOutlineDrawer"), object: nil)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            ACCharcoalIcon(glyph: .outline, size: 13.5, hovered: outlineHovering)
                            Text(model.localized("目录"))
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(outlineHovering ? Color.ink : Color.ink.opacity(0.66))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(outlineHovering ? Color.wash : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .onHover { outlineHovering = $0 }
                    .animation(ACMotion.gentle, value: outlineHovering)
                    .help(model.localized("显示或隐藏目录") + " ⇧⌘L")
                    .accessibilityLabel(model.localized("目录"))
                    .padding(.trailing, 14)
                }
            }
            .padding(.leading, leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .background {
            if showChromeBar {
                ZStack(alignment: .bottom) {
                    Color.canvas.opacity(0.74)
                    Rectangle().fill(Color.ink.opacity(0.075)).frame(height: 0.75)
                }
            } else {
                Color.clear
            }
        }
        .contentShape(Rectangle())
        .clipped()
        .onAppear {
            scrolledPastTitle = model.pageScrollTracker.top > 52
            if let existing = scrollListenerID {
                model.pageScrollTracker.removeListener(existing)
            }
            scrollListenerID = model.pageScrollTracker.addListener { top, _ in
                let past = top > 52
                if past != scrolledPastTitle {
                    withAnimation(ACMotion.gentle) {
                        scrolledPastTitle = past
                    }
                }
            }
        }
        .onDisappear {
            if let id = scrollListenerID {
                model.pageScrollTracker.removeListener(id)
                scrollListenerID = nil
            }
        }
        .onChange(of: model.selected?.id) { _, _ in
            scrolledPastTitle = model.pageScrollTracker.top > 52
        }
    }
}
struct TabButton: View {
    @EnvironmentObject var model: AppModel
    let tab: PageTab
    let active: Bool
    var dimmed = false
    var separator = false
    var width: CGFloat = ChromeTab.maxWidth
    @Binding var hovered: UUID?
    var body: some View {
        let hovering = hovered == tab.id
        ChromeTab(title:model.tabTitle(tab),symbol:FileRow.symbol(ext:((tab.path ?? "x.md") as NSString).pathExtension.lowercased()),active:active,dimmed:dimmed,hovering:hovering,separator:separator,width:width,accent:model.accentColor,closeLabel:model.localized("关闭标签页")) { model.closeTab(tab.id) }
            .onTapGesture {
                model.splitFocused = false
                model.showingTrash = false
                model.showingMarket = false
                model.selectTab(tab.id)
            }
            .onHover { inside in if inside { hovered = tab.id } else if hovered == tab.id { hovered = nil } }
            .help(tab.path ?? "")
    }
}
struct ChromeTab: View {
    static let height: CGFloat = 32
    static let flare: CGFloat = 0
    static let overlap: CGFloat = 0
    static let maxWidth: CGFloat = 236
    static let minWidth: CGFloat = 76
    static let newTabWidth: CGFloat = 28
    let title: String
    let symbol: String
    let active: Bool
    var dimmed = false
    var hovering = false
    var separator = false
    var width: CGFloat = maxWidth
    var accent: Color = .acPink
    let closeLabel: String
    let close: () -> Void
    @State private var closeHovering = false
    var body: some View {
        let showClose = active || hovering
        HStack(spacing:7) {
            if active {
                Circle()
                    .fill(dimmed ? Color.ink.opacity(0.28) : Color.acPink)
                    .frame(width:5,height:5)
            }
            Text(title)
                .font(.editorial(13.5,weight:active ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth:.infinity,alignment:.leading)
            if showClose {
                Button(action:close) {
                    ACCharcoalIcon(glyph:.close,size:10.5,hovered:closeHovering)
                        .frame(width:18,height:18)
                        .background(
                            Circle()
                                .fill(closeHovering ? Color.ink.opacity(0.10) : Color.clear)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { closeHovering = $0 }
                .accessibilityLabel(closeLabel)
            }
        }
        .foregroundStyle(active && !dimmed ? Color.ink : (hovering ? Color.ink.opacity(0.88) : Color.ink.opacity(0.56)))
        .padding(.leading,11)
        .padding(.trailing,8)
        .frame(width:width,height:Self.height)
        .background {
            if active {
                RoundedRectangle(cornerRadius:8,style:.continuous)
                    .fill(ACPalette.surfaceCard)
                    .shadow(color:.black.opacity(dimmed ? 0 : 0.035),radius:4,y:1)
            } else if hovering {
                RoundedRectangle(cornerRadius:8,style:.continuous)
                    .fill(Color.wash)
            }
        }
        .overlay {
            if active {
                RoundedRectangle(cornerRadius:8,style:.continuous)
                    .strokeBorder(Color.ink.opacity(0.08),lineWidth:0.75)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
        .animation(ACPaperMotion.ticketTug,value:active)
        .animation(ACPaperMotion.ticketTug,value:hovering)
    }
}
struct TaggedTitle: View {
    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    var body: some View {
        Text(name).font(.system(size:size,weight:weight)).lineLimit(1)
    }
}
struct DraftTitleView: View {
    @ObservedObject var model: AppModel
    var side: CGFloat = 58
    var left: CGFloat = 0
    @FocusState private var titleFocused: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            TextField("",text:$model.draftTitle,prompt:Text(model.localized("新建页面")).foregroundColor(Color.primary.opacity(0.25)))
                .textFieldStyle(.plain)
                .font(.system(size:model.fontSize * 2.125,weight:.bold,design:.serif))
                .foregroundStyle(Color.ink)
                .focused($titleFocused)
                .accessibilityLabel(model.localized("新建页面"))
                .accessibilityIdentifier("draftTitle")
                .onSubmit { titleFocused = false; model.editorFocus?() }
                .onChange(of:titleFocused) { _,focused in if !focused { model.draftTitleEnded() } }
        }
        .padding(.horizontal,side).padding(.top,44).padding(.bottom,8)
        .frame(maxWidth:model.widePage ? 1260 : 876,alignment:.leading)
        .padding(.leading,left)
        .frame(maxWidth:.infinity,alignment:.leading)
        .onAppear { titleFocused = true }
    }
}


struct HomeArea: View {
    @EnvironmentObject var model: AppModel
    private static let sheetTurnTransition: AnyTransition = .asymmetric(
        insertion: .opacity.combined(with: .offset(x: 14)).combined(with: .scale(scale: 0.992, anchor: .leading)),
        removal: .opacity.combined(with: .offset(x: -10))
    )
    var body: some View {
        let key = model.activeModule?.id ?? "launcher"
        ZStack {
            if let module = model.activeModule {
                if module.kind == .attachments { AttachmentsView(module:module).id(key).transition(Self.sheetTurnTransition) }
                else if module.kind == .books { BookLibraryPage().id(key).transition(Self.sheetTurnTransition) }
                else if let home = module.home, home.hasSuffix("." + ComponentStore.fileExtension), let file = model.index?.files.first(where: { $0.relativePath == home }) { ComponentPage(file:file).id(file.id).transition(Self.sheetTurnTransition) }
                else { ModuleHomeView(module:module).id(key).transition(Self.sheetTurnTransition) }
            } else { LauncherView().id(key).transition(Self.sheetTurnTransition) }
        }
        .animation(ACPaperMotion.sheetTurn,value:key)
    }
}
enum FileRow {
    static func symbol(ext: String) -> String { if ext == "md" { return "doc.text" }; if ext == "epub" { return "book.closed" }; if ext == "pdf" { return "doc.richtext" }; if MediaKinds.images.contains(ext) { return "photo" }; if MediaKinds.videos.contains(ext) { return "film" }; if ext == ComponentStore.fileExtension { return "rectangle.grid.2x2" }; return "doc" }
}
struct MoveToMenu: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    var body: some View {
        let parent = (entry.relativePath as NSString).deletingLastPathComponent
        Menu {
            ForEach(model.presentModules.filter { $0.kind != .books }) { module in
                if let folder = model.index.flatMap({ AppModel.entry(module.folder,in:$0.entries) }) {
                    MoveFolderMenu(folder:folder,title:module.name,moving:entry)
                }
            }
            Divider()
            Button(model.localized("顶层")) { model.movePage(entry.relativePath,to:PageDropTarget(folder:"")) }.disabled(parent.isEmpty)
        } label: { Label(model.localized("移动到"),systemImage:"folder") }
    }
}
struct MoveFolderMenu: View {
    @EnvironmentObject var model: AppModel
    let folder: VaultEntry
    let title: String
    let moving: VaultEntry
    var body: some View {
        let path = folder.relativePath
        let blocked = path == moving.relativePath || path.hasPrefix(moving.relativePath + "/")
        let here = path == (moving.relativePath as NSString).deletingLastPathComponent
        let subfolders = (folder.children ?? []).filter { $0.isDirectory && $0.relativePath != moving.relativePath }
        if blocked { EmptyView() }
        else if subfolders.isEmpty {
            Button(title) { model.movePage(moving.relativePath,to:PageDropTarget(folder:path)) }.disabled(here)
        } else {
            Menu(title) {
                Button(model.localized("移到这里")) { model.movePage(moving.relativePath,to:PageDropTarget(folder:path)) }.disabled(here)
                Divider()
                ForEach(subfolders) { child in AnyView(MoveFolderMenu(folder:child,title:child.name,moving:moving)) }
            }
        }
    }
}
struct TrashView: View {
    @ObservedObject var model: AppModel
    @State private var emptyHovered = false
    @State private var showFindBar = false
    @State private var findQuery = ""
    @FocusState private var findFocused: Bool

    private var filteredEntries: [PageTrash.Entry] {
        let needle = showFindBar ? AppModel.searchFold(findQuery.trimmingCharacters(in:.whitespacesAndNewlines)) : ""
        guard !needle.isEmpty else { return model.trashEntries }
        return model.trashEntries.filter {
            AppModel.searchFold($0.name).contains(needle)
                || AppModel.searchFold($0.originalRelativePath).contains(needle)
        }
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            findQuery = ""
        }
        findFocused = false
    }

    var body: some View {
        let entries = filteredEntries
        VStack(alignment:.leading,spacing:0) {
            HStack(alignment:.center,spacing:16) {
                Text(model.localized("垃圾桶"))
                    .font(.editorial(34,weight:.regular))
                    .tracking(-0.6)
                    .foregroundStyle(Color.ink)
                Spacer()
                if !model.trashEntries.isEmpty {
                    Button(role:.destructive) { model.confirmEmptyTrash() } label: {
                        ACCharcoalIcon(glyph:.trashSlash,size:15.5,hovered:emptyHovered,tint:emptyHovered ? .rose : .ink)
                            .frame(width:36,height:34)
                            .background(
                                RoundedRectangle(cornerRadius:9,style:.continuous)
                                    .fill(emptyHovered ? Color.acPink.opacity(0.12) : ACPalette.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius:9,style:.continuous)
                                    .strokeBorder(emptyHovered ? Color.acPink.opacity(0.38) : Color.ink.opacity(0.09),lineWidth:0.8)
                            )
                            .shadow(color:.black.opacity(0.04),radius:8,y:2)
                            .contentShape(RoundedRectangle(cornerRadius:9,style:.continuous))
                    }
                    .buttonStyle(ACStampPressStyle())
                    .onHover { emptyHovered = $0 }
                    .animation(ACPaperMotion.ticketTug,value:emptyHovered)
                    .help(model.localized("清空垃圾桶…"))
                    .accessibilityLabel(model.localized("清空垃圾桶…"))
                    .accessibilityIdentifier("emptyTrash")
                }
            }
            .padding(.bottom,18)

            if model.trashEntries.isEmpty {
                ACSpriteLoopView(kind:.birds,height:118,fps:5.0)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if entries.isEmpty {
                ACSignalArtwork(kind:.stack,height:96)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                BookScrollView(accent:model.accentColor,inset:16,trailing:6) {
                    LazyVStack(spacing:3) {
                        ForEach(entries) { entry in
                            TrashIndexRow(entry:entry,model:model)
                        }
                    }
                    .padding(.bottom,24)
                }
            }
        }
        .padding(.horizontal,36)
        .padding(.top,28)
        .padding(.bottom,20)
        .frame(maxWidth:880,maxHeight:.infinity,alignment:.topLeading)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .background(PaperSurface())
        .overlay(alignment:.topTrailing) {
            if showFindBar {
                ACFloatingFindBar(
                    query:$findQuery,
                    placeholder:model.localized("在页面中查找"),
                    matchCount:entries.count,
                    isFocused:$findFocused,
                    onClose:closeFindBar
                )
                .padding(.top,14)
                .padding(.trailing,24)
                .transition(.move(edge:.top).combined(with:.opacity))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { _ in
            guard model.showingTrash else { return }
            withAnimation(ACMotion.silk) { showFindBar = true }
            DispatchQueue.main.async { findFocused = true }
        }
    }
}

private struct TrashFolderShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let x: (CGFloat) -> CGFloat = { rect.minX + $0 * w / 24 }
        let y: (CGFloat) -> CGFloat = { rect.minY + $0 * h / 24 }
        var p = Path()
        p.move(to:CGPoint(x:x(3.8),y:y(6.2)))
        p.addLine(to:CGPoint(x:x(10.2),y:y(6.2)))
        p.addLine(to:CGPoint(x:x(12.2),y:y(8.8)))
        p.addLine(to:CGPoint(x:x(20.2),y:y(8.8)))
        p.addLine(to:CGPoint(x:x(20.2),y:y(18.6)))
        p.addLine(to:CGPoint(x:x(3.8),y:y(18.6)))
        p.closeSubpath()
        p.move(to:CGPoint(x:x(3.8),y:y(10.6)))
        p.addLine(to:CGPoint(x:x(20.2),y:y(10.6)))
        return p
    }
}

private struct TrashFolderGlyph: View {
    var active: Bool = false
    var size: CGFloat = 17

    var body: some View {
        TrashFolderShape()
            .stroke(
                active ? Color.acPink : Color.ink.opacity(0.76),
                style:StrokeStyle(lineWidth:1.6,lineCap:.round,lineJoin:.round)
            )
            .frame(width:size,height:size)
            .animation(ACPaperMotion.ticketTug,value:active)
    }
}

private struct TrashIndexRow: View {
    let entry: PageTrash.Entry
    @ObservedObject var model: AppModel
    @State private var hovered = false
    @State private var restoreHovered = false
    @State private var restoring = false
    @State private var exiting = false

    private func triggerRestore() {
        guard !restoring else { return }
        withAnimation(ACPaperMotion.stampPress) {
            restoring = true
        }
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.10) {
            withAnimation(.easeIn(duration:0.16)) {
                exiting = true
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.26) {
            let ok = model.restoreFromTrash(entry)
            if !ok {
                withAnimation(ACMotion.gentle) {
                    exiting = false
                    restoring = false
                }
            }
        }
    }

    var body: some View {
        let lit = hovered || restoring
        HStack(spacing:14) {
            Group {
                if entry.isDirectory {
                    ACCharcoalIcon(glyph:.folder,size:17,hovered:lit,tint:restoring ? .rose : .ink)
                } else {
                    ACCharcoalIcon(glyph:.pageDoc,size:17,hovered:lit,tint:restoring ? .rose : .ink)
                }
            }
            .frame(width:26,height:26)

            VStack(alignment:.leading,spacing:4) {
                Text(entry.name)
                    .font(.editorial(15.5,weight:.semibold))
                    .foregroundStyle(lit ? Color.ink : Color.ink.opacity(0.86))
                    .lineLimit(1)
                Text("\(entry.originalRelativePath)  ·  \(model.trashDaysRemaining(entry))d")
                    .font(ACFont.tech(10.5,weight:.regular))
                    .foregroundStyle(Color.ink.opacity(lit ? 0.68 : 0.52))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength:12)

            if restoring {
                ACBrushCheckView(size:16,animated:true)
                    .frame(width:28,height:26)
            } else {
                ACDateStamp(text:model.language.modifiedDate(entry.deletedAt),accent:false,compact:true)

                Button { triggerRestore() } label: {
                    ACCharcoalIcon(glyph:.restore,size:14,hovered:restoreHovered,tint:restoreHovered ? .rose : .ink)
                        .frame(width:28,height:26)
                        .background(
                            RoundedRectangle(cornerRadius:7,style:.continuous)
                                .fill(restoreHovered ? Color.ink.opacity(0.07) : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
                }
                .buttonStyle(ACStampPressStyle(depth:1.0))
                .onHover { restoreHovered = $0 }
                .animation(ACMotion.gentle,value:restoreHovered)
                .help(model.localized("恢复"))
                .accessibilityLabel(model.localized("恢复"))
                .accessibilityIdentifier("restore-\(entry.id.uuidString)")
            }
        }
        .padding(.horizontal,14)
        .padding(.vertical,11)
        .background {
            if lit {
                RoundedRectangle(cornerRadius:10,style:.continuous)
                    .fill(Color.wash)
            }
        }
        .animation(ACMotion.gentle,value:lit)
        .offset(x:exiting ? 44 : 0)
        .opacity(exiting ? 0 : 1)
        .contentShape(RoundedRectangle(cornerRadius:10,style:.continuous))
        .onHover { hovered = $0 }
        .contextMenu {
            Button(model.localized("恢复")) { triggerRestore() }
            Divider()
            Button(model.localized("清空垃圾桶…"),role:.destructive) { model.confirmEmptyTrash() }
        }
    }
}

struct SettingsPanel: View {
    enum Section: String, CaseIterable, Identifiable {
        case general, ai, shortcuts
        var id: String { rawValue }
        var glyph: ACCharcoalGlyph {
            switch self {
            case .general: return .sliders
            case .ai: return .sparkStar
            case .shortcuts: return .terminalPrompt
            }
        }
        var label: String {
            switch self {
            case .general: return "通用"
            case .ai: return "AI"
            case .shortcuts: return "快捷键"
            }
        }
    }
    @EnvironmentObject var model: AppModel
    let onClose: () -> Void
    var showCloseButton = true
    @State private var section: Section = .general
    @State private var hoveredSection: Section? = nil
    @State private var closeHovered = false
    @State private var confirmingMove = false
    @State private var apiKey = ""
    @State private var geminiKey = ""
    @State private var expandedProvider: AIProviderKind? = nil
    @State private var customModelProviders: Set<AIProviderKind> = []
    @State private var baseURLProviders: Set<AIProviderKind> = []
    @State private var promptSheetScenario: AIScenario? = nil
    @State private var testingAI = false
    @State private var aiTestNote: String?
    @State private var aiTestOK = false
    @State private var testingGemini = false
    @State private var geminiTestNote: String?
    @State private var geminiTestOK = false

    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                VStack(alignment:.leading,spacing:4) {
                    ForEach(Section.allCases) { item in
                        let active = section == item
                        let isHover = hoveredSection == item && !active
                        Button { withAnimation(ACMotion.gentle) { section = item } } label: {
                            HStack(spacing:9) {
                                ACCharcoalIcon(glyph:item.glyph,size:14.5,active:active,hovered:isHover)
                                    .frame(width:16)
                                Text(model.localized(item.label))
                                    .font(ACFont.tech(12,weight:active ? .bold : .medium))
                                    .tracking(0.2)
                                    .foregroundStyle(active ? Color.ink : (isHover ? Color.ink : Color.ink.opacity(0.68)))
                                    .lineLimit(1)
                                Spacer(minLength:4)
                            }
                            .padding(.horizontal,12)
                            .padding(.vertical,9)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background {
                                if active {
                                    RoundedRectangle(cornerRadius:8,style:.continuous)
                                        .fill(Color.ink.opacity(0.075))
                                } else if isHover {
                                    RoundedRectangle(cornerRadius:8,style:.continuous)
                                        .fill(Color.wash)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                        .onHover { hoveredSection = $0 ? item : (hoveredSection == item ? nil : hoveredSection) }
                    }
                }
                .padding(.horizontal,12)
                .padding(.top,18)

                Spacer(minLength:8)
            }
            .frame(width:168)
            .frame(maxHeight:.infinity,alignment:.topLeading)
            .background(Color.rail.opacity(0.38))

            Rectangle().fill(Color.ink.opacity(0.08)).frame(width:0.8)

            VStack(spacing:0) {
                HStack(alignment:.center,spacing:10) {
                    ACPosterTitle(text:model.localized(section.label),size:26,animateOverprint:false)
                    Spacer()
                    if showCloseButton {
                        Button(action:onClose) {
                            ACCharcoalIcon(glyph:.close,size:11.5,hovered:closeHovered)
                                .frame(width:26,height:26)
                                .background(Circle().fill(Color.ink.opacity(closeHovered ? 0.10 : 0.06)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .onHover { closeHovered = $0 }
                        .help("Esc")
                    }
                }
                .padding(.horizontal,20)
                .padding(.top,16)
                .padding(.bottom,12)

                Rectangle()
                    .fill(Color.ink.opacity(0.08))
                    .frame(height:0.8)
                    .padding(.horizontal,20)

                BookScrollView(accent:.acPink,inset:12,trailing:4) {
                    VStack(alignment:.leading,spacing:16) {
                        switch section {
                        case .general: generalSection
                        case .ai: aiSection
                        case .shortcuts: shortcutsSection
                        }
                    }
                    .padding(.horizontal,20)
                    .padding(.vertical,16)
                    .id(section.id)
                    .transition(.opacity)
                    .animation(ACMotion.gentle,value:section)
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .tint(.acPink)
        .onAppear {
            apiKey = AIKeychain.load(vaultRoot:model.index?.root)
            geminiKey = AIKeychain.load(named:"gemini-key",vaultRoot:model.index?.root)
            var expandedURLs: Set<AIProviderKind> = []
            if !model.aiBaseURL.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { expandedURLs.insert(.deepseek) }
            if !model.geminiBaseURL.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { expandedURLs.insert(.gemini) }
            baseURLProviders = expandedURLs
        }
        .sheet(item:$promptSheetScenario) { scenario in
            promptsSheet(for:scenario)
        }
        .alert(model.localized("移动页面到 iCloud？"),isPresented:$confirmingMove) {
            Button(model.localized("移动")) { model.movePagesToICloud() }
            Button(model.localized("取消"),role:.cancel) {}
        } message: { Text(model.localized("把所有页面复制到 iCloud 云盘，校验每个文件后改用 iCloud 里的这份。原文件夹保持不动，作为备份。")) }
    }
    private func sectionHeader(_ title: String) -> some View {
        HStack(spacing:6) {
            Circle().fill(Color.acPink).frame(width:5,height:5)
            Text(title.uppercased())
                .font(ACFont.tech(10.5,weight:.semibold))
                .tracking(1.0)
                .foregroundStyle(Color.ink.opacity(0.56))
        }
    }
    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment:.leading,spacing:0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius:10,style:.continuous)
                .fill(ACPalette.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius:10,style:.continuous)
                .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
    }
    private func settingsRow<Content: View>(_ label: String, @ViewBuilder trailing: () -> Content) -> some View {
        HStack(spacing:10) {
            Text(label)
                .font(.editorial(13,weight:.medium))
                .foregroundStyle(Color.ink)
            Spacer(minLength:10)
            trailing()
        }
        .padding(.horizontal,14)
        .frame(minHeight:42)
    }
    private var cardDivider: some View {
        Rectangle().fill(Color.ink.opacity(0.075)).frame(height:0.8)
    }
    @ViewBuilder private var generalSection: some View {
        let langs: [(AppLanguage, String)] = [
            (.simplifiedChinese, "中文"),
            (.english, "EN"),
            (.spanish, "ES")
        ]
        settingsCard {
            settingsRow(model.localized("外观")) {
                HStack(spacing:2) {
                    ForEach(AppAppearance.allCases) { option in
                        let selected = model.appearance == option
                        Button {
                            withAnimation(ACMotion.gentle) { model.appearance = option }
                        } label: {
                            Text(model.localized(option.title))
                                .font(ACFont.tech(11,weight:selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color.ink : Color.ink.opacity(0.58))
                                .frame(minWidth:36,minHeight:24)
                                .padding(.horizontal,8)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius:6,style:.continuous)
                                            .fill(ACPalette.surfaceCard)
                                            .shadow(color:.black.opacity(0.05),radius:3,y:1)
                                    }
                                }
                                .overlay {
                                    if selected {
                                        RoundedRectangle(cornerRadius:6,style:.continuous)
                                            .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.75)
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                        }
                        .buttonStyle(.plain)
                        .help(model.localized(option.title))
                        .accessibilityLabel(model.localized(option.title))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius:8,style:.continuous)
                        .fill(Color.ink.opacity(0.055))
                )
            }
            cardDivider
            settingsRow(model.localized("语言")) {
                HStack(spacing:2) {
                    ForEach(langs,id:\.0.id) { item in
                        let selected = model.language == item.0
                        Button {
                            AppDelegate.switchLanguage(to:item.0,model:model)
                        } label: {
                            Text(item.1)
                                .font(ACFont.tech(11,weight:selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color.ink : Color.ink.opacity(0.58))
                                .frame(minWidth:36,minHeight:24)
                                .padding(.horizontal,6)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius:6,style:.continuous)
                                            .fill(ACPalette.surfaceCard)
                                            .shadow(color:.black.opacity(0.05),radius:3,y:1)
                                    }
                                }
                                .overlay {
                                    if selected {
                                        RoundedRectangle(cornerRadius:6,style:.continuous)
                                            .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.75)
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                        }
                        .buttonStyle(.plain)
                        .help(item.0.name)
                        .accessibilityLabel(item.0.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius:8,style:.continuous)
                        .fill(Color.ink.opacity(0.055))
                )
            }
            cardDivider
            settingsRow(model.localized("图标")) {
                HStack(spacing:8) {
                    ForEach(AppIconStyle.allCases) { style in
                        let selected = model.iconStyle == style
                        Button { model.iconStyle = style } label: {
                            BrandMark(size:22,style:style)
                                .padding(3.5)
                                .background(
                                    RoundedRectangle(cornerRadius:8,style:.continuous)
                                        .fill(Color.ink.opacity(selected ? 0.06 : 0.02))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius:8,style:.continuous)
                                        .strokeBorder(selected ? Color.acPink : Color.ink.opacity(0.10),lineWidth:selected ? 1.5 : 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(model.localized(style.title))
                        .accessibilityLabel(model.localized(style.title))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
        let root = model.index?.root
        let usingICloud = root.map { VaultIndex.contains($0,in:model.iCloudTarget) || $0.standardizedFileURL.path == model.iCloudTarget.standardizedFileURL.path } ?? false
        settingsCard {
            settingsRow(model.localized("数据位置")) {
                HStack(spacing:7) {
                    HStack(spacing:5) {
                        ACCharcoalIcon(glyph:usingICloud ? .icloud : .folder,size:14,tint:.muted)
                        Text(model.localized(usingICloud ? "iCloud 云盘" : "本地"))
                            .font(ACFont.tech(11,weight:.medium))
                            .foregroundStyle(Color.ink.opacity(0.72))
                    }
                    if model.movingToICloud {
                        ACPressSpinner(size:13)
                    } else if model.canMoveToICloud {
                        Button { confirmingMove = true } label: {
                            ACCharcoalIcon(glyph:.icloud,size:14)
                                .frame(width:26,height:26)
                                .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(Color.ink.opacity(0.055)))
                                .overlay(RoundedRectangle(cornerRadius:7,style:.continuous).strokeBorder(Color.ink.opacity(0.09),lineWidth:0.8))
                                .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                        .buttonStyle(.plain)
                        .help(model.localized("移到 iCloud…"))
                        .accessibilityLabel(model.localized("移到 iCloud…"))
                    }
                    if let root {
                        Button { NSWorkspace.shared.activateFileViewerSelecting([root]) } label: {
                            ACCharcoalIcon(glyph:.folder,size:14)
                                .frame(width:26,height:26)
                                .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(Color.ink.opacity(0.055)))
                                .overlay(RoundedRectangle(cornerRadius:7,style:.continuous).strokeBorder(Color.ink.opacity(0.09),lineWidth:0.8))
                                .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                        .buttonStyle(.plain)
                        .help(model.localized("在 Finder 中显示"))
                    }
                }
            }
            if let backup = model.pagesBackupPath {
                cardDivider
                settingsRow(model.localized("原本地备份")) {
                    HStack(spacing:6) {
                        Text(backup)
                            .font(ACFont.tech(10.5))
                            .foregroundStyle(Color.ink.opacity(0.56))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth:260,alignment:.trailing)
                        Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:backup)]) } label: {
                            ACCharcoalIcon(glyph:.folder,size:14)
                                .frame(width:26,height:26)
                                .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(Color.ink.opacity(0.055)))
                                .overlay(RoundedRectangle(cornerRadius:7,style:.continuous).strokeBorder(Color.ink.opacity(0.09),lineWidth:0.8))
                                .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                        .buttonStyle(.plain)
                        .help(model.localized("在 Finder 中显示"))
                    }
                }
            }
        }
    }
    @ViewBuilder private var aiSection: some View {
        settingsCard {
            macProviderRow(
                .deepseek,
                activeModel:model.aiModel.isEmpty ? AIConfig.defaultModel : model.aiModel
            ) {
                macKeyRow(
                    placeholder:"sk-...",
                    key:$apiKey,
                    testing:testingAI,
                    testOK:aiTestOK,
                    testNote:aiTestNote,
                    onChange:{ value in aiTestNote = nil; aiTestOK = false; model.saveAIKey(value) },
                    onTest:{ runAITest() }
                )
                macModelRow(provider:.deepseek,selection:$model.aiModel,placeholder:AIConfig.defaultModel)
                macProviderFooter(provider:.deepseek,baseURL:$model.aiBaseURL,urlPlaceholder:AIConfig.defaultBaseURL)
            }
            cardDivider
            macProviderRow(
                .gemini,
                activeModel:model.geminiModel.isEmpty ? AIService.defaultGeminiModel : model.geminiModel
            ) {
                macKeyRow(
                    placeholder:"AIza...",
                    key:$geminiKey,
                    testing:testingGemini,
                    testOK:geminiTestOK,
                    testNote:geminiTestNote,
                    onChange:{ value in geminiTestNote = nil; geminiTestOK = false; model.saveGeminiKey(value) },
                    onTest:{ runGeminiTest() }
                )
                macModelRow(provider:.gemini,selection:$model.geminiModel,placeholder:AIService.defaultGeminiModel)
                macProviderFooter(provider:.gemini,baseURL:$model.geminiBaseURL,urlPlaceholder:AIService.defaultGeminiBaseURL)
            }
        }
        VStack(alignment:.leading,spacing:7) {
            sectionHeader(model.localized("提示词"))
            settingsCard {
                ForEach(Array(AIScenario.allCases.enumerated()),id:\.element.id) { idx, scenario in
                    if idx > 0 { cardDivider }
                    Button { promptSheetScenario = scenario } label: {
                        HStack(spacing:10) {
                            Text(model.localized(scenario.title))
                                .font(.editorial(13,weight:.medium))
                                .foregroundStyle(Color.ink)
                            Spacer(minLength:8)
                            ACCharcoalIcon(glyph:.chevronRight,size:12,tint:.muted)
                        }
                        .padding(.horizontal,13)
                        .frame(minHeight:38)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private func macProviderRow<Content: View>(
        _ provider: AIProviderKind,
        activeModel: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isExpanded = expandedProvider == provider
        VStack(alignment:.leading,spacing:0) {
            Button {
                withAnimation(.spring(response:0.24,dampingFraction:0.86)) {
                    expandedProvider = isExpanded ? nil : provider
                }
            } label: {
                HStack(spacing:10) {
                    AIProviderLogo(provider:provider,size:19)
                    Text(provider.name)
                        .font(.editorial(13,weight:.semibold))
                        .foregroundStyle(Color.ink)
                    Spacer(minLength:8)
                    Text(activeModel)
                        .font(ACFont.tech(10.5,weight:.medium))
                        .foregroundStyle(Color.ink.opacity(0.58))
                        .lineLimit(1)
                    ACCharcoalIcon(glyph:.chevronRight,size:12,tint:isExpanded ? .rose : .muted)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal,13)
                .frame(minHeight:40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Rectangle().fill(Color.ink.opacity(0.075)).frame(height:0.8)
                VStack(alignment:.leading,spacing:10) {
                    content()
                }
                .padding(.horizontal,14)
                .padding(.vertical,12)
                .background(Color.ink.opacity(0.024))
            }
        }
    }

    @ViewBuilder private func macKeyRow(
        placeholder: String,
        key: Binding<String>,
        testing: Bool,
        testOK: Bool,
        testNote: String?,
        onChange: @escaping (String) -> Void,
        onTest: @escaping () -> Void
    ) -> some View {
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:8) {
                ACCharcoalIcon(glyph:.shield,size:13.5,tint:.muted)
                    .frame(width:24,alignment:.center)
                    .help("API Key")
                SecureField(placeholder,text:key)
                    .textFieldStyle(.plain)
                    .font(ACFont.tech(11.5))
                    .padding(.horizontal,9)
                    .padding(.vertical,6)
                    .background(
                        RoundedRectangle(cornerRadius:8,style:.continuous)
                            .fill(Color.canvas.opacity(0.75))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:8,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
                    )
                    .onChange(of:key.wrappedValue) { _, value in onChange(value) }
                if !key.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    Button(action:onTest) {
                        Group {
                            if testing {
                                ACPressSpinner(size:13)
                            } else if testNote != nil {
                                if testOK {
                                    ACBrushCheckView(size:14,animated:true)
                                } else {
                                    ACCharcoalIcon(glyph:.close,size:12,tint:.rose)
                                }
                            } else {
                                ACCharcoalIcon(glyph:.refresh,size:13.5)
                            }
                        }
                        .frame(width:26,height:26)
                        .background(RoundedRectangle(cornerRadius:7,style:.continuous).fill(Color.ink.opacity(0.05)))
                        .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.0))
                    .disabled(testing)
                    .help(model.localized("测试连接"))
                }
            }
            if let note = testNote, !testOK {
                Text(note)
                    .font(ACFont.tech(10.5))
                    .foregroundStyle(Color.acPink)
                    .padding(.leading,32)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
    }

    @ViewBuilder private func macModelRow(provider: AIProviderKind, selection: Binding<String>, placeholder: String) -> some View {
        let current = selection.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let isCustom = customModelProviders.contains(provider) || (!current.isEmpty && !provider.presets.contains(current))
        let displayLabel = isCustom ? model.localized("自定义…") : (current.isEmpty ? (provider.presets.first ?? "") : current)
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                ACCharcoalIcon(glyph:.terminalPrompt,size:13.5,tint:.muted)
                    .frame(width:24,alignment:.center)
                    .help(model.localized("模型"))
                Menu {
                    ForEach(provider.presets,id:\.self) { item in
                        Button {
                            customModelProviders.remove(provider)
                            selection.wrappedValue = item
                        } label: {
                            if !isCustom && (current.isEmpty ? provider.presets.first : current) == item {
                                Label(item,systemImage:"checkmark")
                            } else {
                                Text(item)
                            }
                        }
                    }
                    Divider()
                    Button {
                        customModelProviders.insert(provider)
                    } label: {
                        if isCustom {
                            Label(model.localized("自定义…"),systemImage:"checkmark")
                        } else {
                            Text(model.localized("自定义…"))
                        }
                    }
                } label: {
                    HStack(spacing:8) {
                        Text(displayLabel)
                            .font(ACFont.tech(11.5,weight:.medium))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                        Spacer(minLength:4)
                        ACCharcoalIcon(glyph:.chevronDown,size:11.5,tint:.muted)
                    }
                    .padding(.horizontal,9)
                    .frame(height:28)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .background(
                        RoundedRectangle(cornerRadius:8,style:.continuous)
                            .fill(Color.canvas.opacity(0.75))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:8,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
                    )
                    .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
            }
            if isCustom {
                HStack(spacing:8) {
                    Color.clear.frame(width:24,height:1)
                    TextField(placeholder,text:selection)
                        .textFieldStyle(.plain)
                        .font(ACFont.tech(11.5))
                        .padding(.horizontal,9)
                        .padding(.vertical,6)
                        .background(
                            RoundedRectangle(cornerRadius:8,style:.continuous)
                                .fill(Color.canvas.opacity(0.75))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius:8,style:.continuous)
                                .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
                        )
                }
            }
        }
    }

    @ViewBuilder private func macProviderFooter(
        provider: AIProviderKind,
        baseURL: Binding<String>,
        urlPlaceholder: String
    ) -> some View {
        let showBaseURL = baseURLProviders.contains(provider)
        HStack(spacing:8) {
            Button {
                withAnimation(.easeInOut(duration:0.16)) {
                    if showBaseURL { baseURLProviders.remove(provider) }
                    else { baseURLProviders.insert(provider) }
                }
            } label: {
                ACCharcoalIcon(glyph:.link,size:13.5,active:showBaseURL,tint:showBaseURL ? .rose : .muted)
                    .frame(width:24,height:24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.localized("接口地址"))
            .accessibilityLabel(model.localized("接口地址"))

            if showBaseURL {
                TextField(urlPlaceholder,text:baseURL)
                    .textFieldStyle(.plain)
                    .font(ACFont.tech(11.5))
                    .padding(.horizontal,9)
                    .padding(.vertical,6)
                    .background(
                        RoundedRectangle(cornerRadius:8,style:.continuous)
                            .fill(Color.canvas.opacity(0.75))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:8,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
                    )
            } else {
                Button {
                    withAnimation(.easeInOut(duration:0.16)) {
                        _ = baseURLProviders.insert(provider)
                    }
                } label: {
                    Text(model.localized("接口地址"))
                        .font(ACFont.tech(11,weight:.medium))
                        .foregroundStyle(Color.ink.opacity(0.55))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength:0)
            }
        }
    }

    @ViewBuilder private func promptsSheet(for scenario: AIScenario) -> some View {
        VStack(alignment:.leading,spacing:0) {
            ACPrintSheetHeader(
                code:"",
                title:model.localized(scenario.title),
                collage:.pressGears,
                onClose:{ promptSheetScenario = nil }
            )
            VStack(alignment:.leading,spacing:12) {
                TextEditor(text:model.promptBinding(for:scenario))
                    .scrollContentBackground(.hidden)
                    .font(ACFont.tech(12))
                    .padding(10)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(
                        RoundedRectangle(cornerRadius:10,style:.continuous)
                            .fill(ACPalette.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:10,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
                    )
                if model.isCustomPrompt(for:scenario) {
                    HStack(spacing:10) {
                        Button { model.resetPrompt(for:scenario) } label: {
                            Text(model.localized("恢复默认"))
                                .font(ACFont.tech(10.5,weight:.semibold))
                                .foregroundStyle(Color.acPink)
                                .padding(.horizontal,10)
                                .padding(.vertical,5.5)
                                .background(
                                    RoundedRectangle(cornerRadius:8,style:.continuous)
                                        .fill(Color.acPink.opacity(0.10))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius:8,style:.continuous)
                                        .strokeBorder(Color.acPink.opacity(0.32),lineWidth:0.8)
                                )
                                .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                        Spacer()
                    }
                }
            }
            .padding(18)
        }
        .frame(width:460,height:350)
        .background(PaperSurface())
        .tint(.acPink)
    }

    private func runGeminiTest() {
        testingGemini = true
        geminiTestNote = nil
        let key = model.geminiAPIKey, gm = model.geminiModel, base = model.geminiBaseURL
        Task {
            do {
                let reply = try await AIService.pingGemini(apiKey:key,model:gm,baseURL:base)
                geminiTestOK = true
                geminiTestNote = "✓ \(reply)"
            } catch {
                geminiTestOK = false
                geminiTestNote = error.localizedDescription
            }
            testingGemini = false
        }
    }
    @ViewBuilder private var shortcutsSection: some View {
        let items: [(String, String)] = [
            (model.localized("跳转到页面…"),"⌘ O"),
            (model.localized("搜索全部页面"),"⇧ ⌘ F"),
            (model.localized("新建页面"),"⌘ N"),
            (model.localized("添加批注"),"⌘ L"),
            (model.localized("问 DeepSeek"),"⌘ E"),
            (model.localized("沉浸阅读模式"),"⇧ ⌘ \\"),
            (model.localized("反向链接"),"⇧ ⌘ B"),
            (model.localized("打开设置"),"⌘ ,")
        ]
        settingsCard {
            ForEach(Array(items.enumerated()),id:\.offset) { idx, item in
                if idx > 0 { cardDivider }
                settingsRow(item.0) {
                    Text(item.1)
                        .font(ACFont.tech(10.5,weight:.semibold))
                        .tracking(0.5)
                        .foregroundStyle(Color.ink.opacity(0.72))
                        .padding(.horizontal,8)
                        .padding(.vertical,3.5)
                        .background(
                            RoundedRectangle(cornerRadius:6,style:.continuous)
                                .fill(Color.ink.opacity(0.055))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius:6,style:.continuous)
                                .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.8)
                        )
                }
            }
        }
    }
    private func runAITest() {
        testingAI = true; aiTestNote = nil
        let config = model.aiConfig
        Task {
            do {
                _ = try await AIService.complete(config:config,system:"Reply with OK.",user:"Ping")
                await MainActor.run { testingAI = false; aiTestOK = true; aiTestNote = model.localized("连接正常") }
            } catch {
                await MainActor.run { testingAI = false; aiTestOK = false; aiTestNote = error.localizedDescription }
            }
        }
    }
}
struct SettingsSegments<Option: Identifiable & Equatable>: View {
    let options: [Option]
    let selection: Option
    let title: (Option) -> String
    let choose: (Option) -> Void
    var accent: Color = .acPink
    var body: some View {
        HStack(spacing:2) {
            ForEach(options) { option in
                let selected = option == selection
                Button { if !selected { choose(option) } } label: {
                    Text(title(option))
                        .font(ACFont.tech(11.5,weight:selected ? .semibold : .medium))
                        .tracking(0.3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal,8)
                        .frame(maxWidth:.infinity)
                        .padding(.vertical,6)
                        .foregroundStyle(selected ? Color.ink : Color.ink.opacity(0.60))
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius:7,style:.continuous)
                                    .fill(ACPalette.surfaceCard)
                                    .shadow(color:.black.opacity(0.05),radius:3,y:1)
                            }
                        }
                        .overlay {
                            if selected {
                                RoundedRectangle(cornerRadius:7,style:.continuous)
                                    .strokeBorder(Color.ink.opacity(0.09),lineWidth:0.75)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius:9,style:.continuous)
                .fill(Color.ink.opacity(0.055))
        )
    }
}

struct OutlineSidebarOverlay: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let height: CGFloat
    @State private var open = false
    @State private var mounted = false
    @State private var openProgress: CGFloat = 0
    @State private var animToken = UUID()
    @State private var hoverEdge = false
    @State private var hoverPanel = false
    @State private var hovered: Int?
    @State private var closeTask: DispatchWorkItem?
    @State private var openWork: DispatchWorkItem?

    @ViewBuilder
    private func outlineSheet(drawerWidth: CGFloat) -> some View {
        let dark = colorScheme == .dark
        ZStack(alignment:.leading) {
            PaperSurface()
                .overlay(Color.rail.opacity(0.45))
                .clipped()
                .overlay(alignment:.leading) {
                    Rectangle()
                        .fill(Color.ink.opacity(0.09))
                        .frame(width:0.8)
                }

            OutlineSidebarPanel(model:model,chrome:model.chrome,title:title,hovered:$hovered)
                .frame(width:drawerWidth)
                .frame(maxHeight:.infinity)
        }
        .frame(width:drawerWidth)
        .frame(maxHeight:.infinity)
        .compositingGroup()
        .shadow(color:.black.opacity(dark ? 0.38 : 0.08),radius:22,x:-6,y:0)
    }

    var body: some View {
        let drawerWidth: CGFloat = ACLayout.outlineWidth
        ZStack(alignment:.trailing) {
            Color.clear
                .frame(width:ACLayout.edgeTriggerWidth,height:min(max(120,height - 80),720))
                .contentShape(Rectangle())
                .overlay(alignment:.trailing) {
                    Capsule()
                        .fill(Color.ink.opacity(open ? 0 : 0.18))
                        .frame(width:3,height:28)
                        .padding(.trailing,4)
                        .animation(ACMotion.gentle,value:open)
                }
                .onHover { inside in
                    hoverEdge = inside
                    syncHover()
                }
            if mounted {
                ACPaperPullOutDrawer(
                    progress:openProgress,
                    edge:.trailing,
                    bodyWidth:drawerWidth,
                    tornOverhang:0,
                    height:height
                ) {
                    outlineSheet(drawerWidth:drawerWidth)
                }
                .frame(width:drawerWidth,height:height,alignment:.trailing)
                .contentShape(Rectangle())
                .allowsHitTesting(open)
                .onHover { inside in
                    hoverPanel = inside
                    syncHover()
                }
            }
        }
        .frame(maxHeight:.infinity,alignment:.trailing)
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianToggleOutlineDrawer"))) { _ in
            guard model.activeOverlay == nil && !model.editingStickers else { return }
            cancelClose()
            if open {
                closeImmediately()
            } else {
                open = true
            }
        }
        .onChange(of:open) { _, isOpen in
            let token = UUID()
            animToken = token
            openWork?.cancel()
            openWork = nil
            if isOpen {
                mounted = true
                let work = DispatchWorkItem {
                    guard animToken == token, open else { return }
                    withAnimation(ACPaperMotion.sheetPull) {
                        openProgress = 1
                    }
                }
                openWork = work
                DispatchQueue.main.async(execute:work)
            } else {
                withAnimation(ACPaperMotion.sheetPull) {
                    openProgress = 0
                } completion: {
                    if animToken == token && !open {
                        mounted = false
                    }
                }
            }
        }
        .onChange(of:model.activeOverlay != nil || model.editingStickers) { _, blocked in
            if blocked && open {
                closeImmediately()
            }
        }
        .onDisappear {
            cancelClose()
            openWork?.cancel()
            openWork = nil
            open = false
            mounted = false
            openProgress = 0
            hoverEdge = false
            hoverPanel = false
            hovered = nil
        }
    }

    private func syncHover() {
        if hoverEdge || hoverPanel {
            guard model.activeOverlay == nil && !model.editingStickers else { return }
            cancelClose()
            if !open { open = true }
        } else {
            scheduleClose()
        }
    }

    private func cancelClose() {
        closeTask?.cancel()
        closeTask = nil
    }

    private func scheduleClose() {
        cancelClose()
        let task = DispatchWorkItem {
            guard !hoverEdge && !hoverPanel else { return }
            openWork?.cancel()
            openWork = nil
            open = false
            hovered = nil
        }
        closeTask = task
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.24,execute:task)
    }

    private func closeImmediately() {
        cancelClose()
        openWork?.cancel()
        openWork = nil
        hoverEdge = false
        hoverPanel = false
        open = false
        hovered = nil
    }
}

private struct OutlineSidebarPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var chrome: EditorChromeState
    let title: String
    @Binding var hovered: Int?
    private struct Row { let index: Int; let title: String; let level: Int }
    private var rows: [Row] {
        [Row(index:-1,title:title.isEmpty ? model.localized("新建页面") : title,level:1)]
        + model.headings.enumerated().map { Row(index:$0.offset,title:$0.element.title,level:$0.element.level) }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            Text(model.localized("目录"))
                .font(.system(size:11,weight:.medium))
                .foregroundStyle(Color.ink.opacity(0.44))
                .padding(.horizontal,16)
                .padding(.top,14)
                .padding(.bottom,8)

            BookScrollView(accent:Color.acPink,inset:8,trailing:3) {
                VStack(alignment:.leading,spacing:0) {
                    ForEach(rows,id:\.index) { row in
                        let active = row.index == chrome.activeHeading
                        let isHover = hovered == row.index && !active
                        let indent: CGFloat = row.level <= 2 ? 0 : 10
                        Button {
                            model.anchor = row.index < 0 ? "#" : "#heading-index:\(row.index)"
                            model.activeHeading = row.index
                        } label: {
                            HStack(spacing:0) {
                                Text(row.title)
                                    .font(.system(size:12.5,weight:active ? .medium : .regular))
                                    .foregroundStyle(active ? Color.ink : (isHover ? Color.ink.opacity(0.88) : Color.ink.opacity(0.60)))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength:4)
                            }
                            .padding(.leading,11 + indent)
                            .padding(.trailing,10)
                            .padding(.vertical,5.5)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .overlay(alignment:.leading) {
                                if active {
                                    Capsule(style:.continuous)
                                        .fill(Color.acPink)
                                        .frame(width:2)
                                        .padding(.vertical,2.5)
                                        .offset(x:-0.5)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover {
                            hovered = $0 ? row.index : (hovered == row.index ? nil : hovered)
                        }
                    }
                }
                .overlay(alignment:.leading) {
                    Rectangle()
                        .fill(Color.ink.opacity(0.09))
                        .frame(width:1)
                        .padding(.vertical,3)
                }
                .padding(.leading,16)
                .padding(.trailing,10)
                .padding(.bottom,16)
            }
        }
    }
}

private struct ChromeFadeModifier: ViewModifier {
    @ObservedObject var chrome: EditorChromeState
    let slide: Bool
    func body(content: Content) -> some View {
        content
            .opacity(chrome.chromeOpacity)
            .offset(y:slide ? (1 - chrome.chromeOpacity) * -6 : 0)
    }
}

struct CommentAwareTrailingPadding: ViewModifier {
    @ObservedObject var chrome: EditorChromeState
    func body(content: Content) -> some View {
        content.padding(.trailing,chrome.commentTextLeft != nil ? 46 : 18)
    }
}

struct PDFControlsBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var chrome: EditorChromeState
    var body: some View {
        HStack(spacing:8) {
            Button { model.pdfPage = max(1,chrome.pdfPage-1) } label: {
                ACCharcoalIcon(glyph:.chevronLeft,size:13)
                    .frame(width:24,height:24)
                    .contentShape(Rectangle())
            }
            .disabled(chrome.pdfPage <= 1)
            .opacity(chrome.pdfPage <= 1 ? 0.35 : 1)
            .help(model.localized("上一页"))

            Text("\(model.language.number(chrome.pdfPage)) / \(model.language.number(chrome.pdfPageCount))")
                .font(ACFont.tech(11.5,weight:.semibold))
                .tracking(0.4)
                .monospacedDigit()
                .foregroundStyle(Color.ink.opacity(0.78))
                .frame(minWidth:52)

            Button { model.pdfPage = min(chrome.pdfPageCount,chrome.pdfPage+1) } label: {
                ACCharcoalIcon(glyph:.chevronRight,size:13)
                    .frame(width:24,height:24)
                    .contentShape(Rectangle())
            }
            .disabled(chrome.pdfPage >= chrome.pdfPageCount)
            .opacity(chrome.pdfPage >= chrome.pdfPageCount ? 0.35 : 1)
            .help(model.localized("下一页"))

            Rectangle()
                .fill(Color.ink.opacity(0.10))
                .frame(width:0.8,height:14)

            Button { model.pdfZoomAction -= 1 } label: {
                ACCharcoalIcon(glyph:.minus,size:13)
                    .frame(width:24,height:24)
                    .contentShape(Rectangle())
            }
            .help(model.localized("缩小"))

            Button { model.pdfZoomAction += 1 } label: {
                ACCharcoalIcon(glyph:.plus,size:13)
                    .frame(width:24,height:24)
                    .contentShape(Rectangle())
            }
            .help(model.localized("放大"))
        }
        .foregroundStyle(Color.ink.opacity(0.78))
        .buttonStyle(ACStampPressStyle(depth: 1.2))
        .padding(.horizontal,12)
        .padding(.vertical,6)
        .background(
            RoundedRectangle(cornerRadius:11,style:.continuous)
                .fill(ACPalette.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius:11,style:.continuous)
                .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
        )
        .shadow(color:.black.opacity(0.08),radius:14,y:4)
        .padding(16)
        .opacity(chrome.chromeOpacity)
    }
}
