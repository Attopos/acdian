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
        dark:NSColor(red:0.937,green:0.914,blue:0.863,alpha:0.14),
        light:NSColor(red:0.067,green:0.063,blue:0.063,alpha:0.16)
    )
    static let ink = adaptive(
        dark:NSColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:1),
        light:NSColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:1)
    )
    static let wash = adaptive(
        dark:NSColor(red:0.937,green:0.914,blue:0.863,alpha:0.075),
        light:NSColor(red:0.067,green:0.063,blue:0.063,alpha:0.065)
    )
}
private struct EditorialFontKey: Hashable {
    let size: Int
    let weight: Int
}
extension Font {
    private static var editorialCache: [EditorialFontKey:Font] = [:]
    static func editorial(_ size: CGFloat, weight: NSFont.Weight = .regular) -> Font {
        let key = EditorialFontKey(size:Int((size * 10).rounded()),weight:Int((weight.rawValue * 1000).rounded()))
        if let cached = editorialCache[key] { return cached }
        let base = NSFont.systemFont(ofSize:size,weight:weight)
        let serifDesc = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        let cjkName: String
        switch weight {
        case .bold, .heavy, .black: cjkName = "NotoSerifSC-Bold"
        case .semibold: cjkName = "NotoSerifSC-SemiBold"
        case .medium: cjkName = "NotoSerifSC-Medium"
        default: cjkName = "NotoSerifSC-Regular"
        }
        let desc = serifDesc.addingAttributes([.cascadeList:[NSFontDescriptor(name:cjkName,size:size)]])
        let font = Font(NSFont(descriptor:desc,size:size) ?? base)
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
                    .opacity(dark ? 0.84 : 0.96)
            }
            if dark {
                RadialGradient(
                    colors: [Color(.sRGB, red: 0.94, green: 0.91, blue: 0.86, opacity: 0.035), .clear],
                    center: UnitPoint(x: 0.5, y: 0.14),
                    startRadius: 36,
                    endRadius: 740
                )
            } else {
                RadialGradient(
                    colors: [.clear, Color(.sRGB, red: 0.30, green: 0.24, blue: 0.17, opacity: 0.06)],
                    center: .center,
                    startRadius: 240,
                    endRadius: 960
                )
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
    static let ink = Color(.sRGB,red:0x14/255.0,green:0x12/255.0,blue:0x17/255.0,opacity:1)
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
    let text: String
    let badge: String
    let isError: Bool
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
        case nil: return "none"
        }
    }
    private static let sheetTurnTransition: AnyTransition = .asymmetric(
        insertion: .opacity.combined(with: .offset(x: 14)).combined(with: .scale(scale: 0.992, anchor: .leading)),
        removal: .opacity.combined(with: .offset(x: -10))
    )
    var body: some View {
        VStack(spacing:0) {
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
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .ignoresSafeArea(.container,edges:.top)
        .overlay(alignment:.leading) {
            if !model.focusMode && !model.imageViewerOpen {
                ModuleDrawerOverlay()
            }
        }
        .overlay {
            BlindBoxOverlayHost()
        }
        .overlay {
            ZStack {
                switch model.activeOverlay {
                case .jump: QuickJumpView().transition(.opacity)
                case .search: VaultSearchView().transition(.opacity)
                case .ai: AISummaryOverlay().transition(.opacity)
                case .settings: EmptyView()
                case .stickers: StickerLibraryOverlay().transition(.opacity)
                case nil: EmptyView()
                }
            }
            .animation(ACMotion.overlay,value:overlayKey)
        }
        .overlay(alignment:.bottomTrailing) {
            Group {
                if let toast = dispatchToast {
                    ACDispatchToastView(text:toast.text,badge:toast.badge,isError:toast.isError)
                        .id(toast.id)
                        .padding(.trailing,24)
                        .padding(.bottom,22)
                        .transition(.asymmetric(
                            insertion:.opacity.combined(with:.move(edge:.bottom)).combined(with:.scale(scale:0.96,anchor:.bottomTrailing)),
                            removal:.opacity.combined(with:.offset(y:10))
                        ))
                }
            }
            .animation(ACPaperMotion.stampPress,value:dispatchToast)
            .allowsHitTesting(false)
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
        .background(PaperSurface()).tint(model.accentColor)
        .environment(\.locale,model.language.locale)
        .frame(minWidth:680,minHeight:540)
        .alert("ACdian",isPresented:Binding(get:{model.error != nil},set:{if !$0 { model.error = nil }})) { Button(model.localized("好"),role:.cancel) { model.error = nil } } message: { Text(model.error ?? "") }
    }
    private func matchesStatusTemplate(_ value: String, template: String) -> Bool {
        let sentinel = "__AC_SENTINEL__"
        let rendered = model.language.localized(template,arguments:[sentinel])
        let parts = rendered.components(separatedBy:sentinel)
        guard parts.count == 2 else { return false }
        let prefix = parts[0]
        let suffix = parts[1]
        return value.hasPrefix(prefix) && value.hasSuffix(suffix) && value.count >= prefix.count + suffix.count
    }
    private func resolveDispatchToast(for status: String) -> (badge: String, isError: Bool)? {
        let trimmed = status.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == model.localized("无法自动保存") { return ("ERROR", true) }
        if trimmed == model.localized("文件已移到垃圾桶") { return ("TRASHED", false) }
        if trimmed == model.localized("文件已恢复") { return ("RESTORED", false) }
        if trimmed == model.localized("垃圾桶已清空") { return ("CLEARED", false) }
        if trimmed == model.localized("部分项目仍在 iCloud 同步，稍后会自动删除") { return ("SYNCING", false) }
        if trimmed == model.localized("未被引用的附件已移到垃圾桶") { return ("CLEANED", false) }
        if trimmed == model.localized("已复制 1 个项目") { return ("IMPORTED", false) }
        if trimmed == model.localized("页面已刷新") { return ("SYNCED", false) }
        if matchesStatusTemplate(trimmed,template:"已复制 %@ 个项目") { return ("IMPORTED", false) }
        if matchesStatusTemplate(trimmed,template:"正在从 iCloud 下载 %@…") { return ("ICLOUD", false) }
        return nil
    }
    private func presentDispatchToastIfNeeded(for status: String) {
        guard let meta = resolveDispatchToast(for:status) else { return }
        toastDismissTask?.cancel()
        let next = DispatchToast(text:status,badge:meta.badge,isError:meta.isError)
        withAnimation(ACPaperMotion.stampPress) {
            dispatchToast = next
        }
        let targetID = next.id
        let delay: TimeInterval = meta.isError ? 3.2 : 2.4
        let task = DispatchWorkItem {
            guard dispatchToast?.id == targetID else { return }
            withAnimation(ACMotion.gentle) {
                dispatchToast = nil
            }
        }
        toastDismissTask = task
        DispatchQueue.main.asyncAfter(deadline:.now() + delay,execute:task)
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
                    SplitTabBar(entry:split,atWindowEdge:atWindowEdge).frame(height:TabStrip.height)
                        .modifier(ChromeFadeModifier(chrome:model.chrome,slide:true))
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

struct TabStrip: View {
    @EnvironmentObject var model: AppModel
    var atWindowEdge = true
    @State private var hoveredID: UUID?
    @State private var brandHovering = false
    static let height: CGFloat = ACLayout.topbarHeight
    static let gap: CGFloat = 12
    var body: some View {
        GeometryReader { geometry in
            let leading: CGFloat = !atWindowEdge || model.fullScreen ? 16 : 82
            let logoReserve: CGFloat = {
                switch model.language {
                case .english: return 174
                case .spanish: return 194
                case .simplifiedChinese: return 152
                }
            }()
            let rightReserve: CGFloat = 124
            let count = CGFloat(model.tabs.count)
            let room = max(ChromeTab.minWidth,geometry.size.width - leading - logoReserve - 20 - rightReserve)
            let width = model.tabs.isEmpty ? 0 : min(ChromeTab.maxWidth,max(ChromeTab.minWidth,room / count))
            let activeID: UUID? = model.selected != nil && !model.showingTrash && !model.showingMarket ? model.activeTabID : nil
            HStack(alignment:.center,spacing:0) {
                Button {
                    model.splitFocused = false
                    if let id = model.activeModuleID { model.showModuleHome(id) } else { model.goHome() }
                } label: {
                    BrandMark(size:26,style:model.iconStyle)
                        .scaleEffect(brandHovering ? 1.06 : 1)
                        .frame(width:32,height:32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { brandHovering = $0 }
                .animation(ACMotion.gentle,value:brandHovering)
                .help("ACdian")
                .padding(.trailing,10)
                BookLibraryNavButton()
                    .frame(maxHeight:.infinity,alignment:.bottom)
                    .padding(.trailing,8)
                Rectangle()
                    .fill(Color.ink.opacity(0.22))
                    .frame(width:1,height:16)
                    .padding(.bottom,11)
                    .frame(maxHeight:.infinity,alignment:.bottom)
                    .padding(.trailing,10)
                HStack(alignment:.bottom,spacing:0) {
                    ForEach(Array(model.tabs.enumerated()),id:\.element.id) { i, tab in
                        let previous: UUID? = i > 0 ? model.tabs[i-1].id : nil
                        let separator = i > 0 && tab.id != activeID && tab.id != hoveredID && previous != activeID && previous != hoveredID
                        TabButton(tab:tab,active:tab.id == activeID,dimmed:model.splitEntry != nil && model.splitFocused,separator:separator,width:width,hovered:$hoveredID)
                            .zIndex(tab.id == activeID ? 2 : tab.id == hoveredID ? 1 : 0)
                    }
                }
                .frame(maxHeight:.infinity,alignment:.bottom)
                Spacer(minLength:12)
                HStack(spacing:5) {
                    BlindBoxButton().frame(width:28,height:28)
                    StickerLibraryButton().frame(width:28,height:28)
                    SettingsButton().frame(width:28,height:28)
                }
                .padding(.trailing,16)
            }
            .padding(.leading,leading)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
        }
        .background {
            ZStack(alignment:.bottom) {
                Color.rail.opacity(0.68)
                Rectangle().fill(Color.ink.opacity(0.32)).frame(height:1)
            }
        }
        .contentShape(Rectangle())
        .clipped()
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
    static let height: CGFloat = 34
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
            if active && !dimmed {
                Rectangle()
                    .fill(accent)
                    .frame(width:5,height:5)
            } else if hovering {
                Rectangle()
                    .fill(accent.opacity(0.75))
                    .frame(width:4.5,height:4.5)
            } else {
                Text("/")
                    .font(ACFont.tech(10,weight:.bold))
                    .foregroundStyle(Color.ink.opacity(0.30))
            }
            Text(title)
                .font(.editorial(13.5,weight:active && !dimmed ? .bold : .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth:.infinity,alignment:.leading)
            if showClose {
                Button(action:close) {
                    Image(systemName:"xmark")
                        .font(.system(size:8.5,weight:.bold))
                        .frame(width:16,height:16)
                        .background(closeHovering ? accent : .clear)
                        .foregroundStyle(closeHovering ? ACPalette.pureCarbon : Color.ink.opacity(0.55))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { closeHovering = $0 }
                .accessibilityLabel(closeLabel)
            }
        }
        .foregroundStyle(active && !dimmed ? Color.ink : (hovering ? Color.ink : Color.ink.opacity(0.58)))
        .padding(.horizontal,12)
        .padding(.bottom,4)
        .frame(width:width,height:Self.height)
        .background {
            if active {
                ZStack(alignment:.top) {
                    Color.canvas
                    if !dimmed {
                        ACCollageCutout(kind:.tape,height:10,shadow:false)
                            .rotationEffect(.degrees(-2))
                            .offset(y:-4)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment:.leading) {
                    Rectangle().fill(Color.ink.opacity(0.24)).frame(width:0.8)
                }
                .overlay(alignment:.trailing) {
                    Rectangle().fill(Color.ink.opacity(0.24)).frame(width:0.8)
                }
            }
        }
        .overlay(alignment:.bottom) {
            if active && !dimmed {
                ACBrushUnderlineView(height:6.5,animatedDraw:true,seed:UInt32(title.utf8.reduce(2166136261) { ($0 ^ UInt32($1)) &* 16777619 }))
                    .padding(.horizontal,8)
                    .padding(.bottom,1)
            } else if hovering && !active {
                ACBrushUnderlineView(height:5.5,animatedDraw:false)
                    .padding(.horizontal,10)
                    .padding(.bottom,2)
                    .opacity(0.55)
            }
        }
        .overlay(alignment:.leading) {
            if !active && separator {
                Rectangle().fill(Color.ink.opacity(0.22)).frame(width:1,height:14)
            }
        }
        .contentShape(Rectangle())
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

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:8) {
                    ACCropMark(size:9,opacity:0.55)
                    Text("ARCHIVE // TRASH")
                        .font(ACFont.tech(10.5,weight:.semibold))
                        .tracking(1.4)
                        .foregroundStyle(Color.ink.opacity(0.62))
                    if !model.trashEntries.isEmpty {
                        Text("·")
                            .font(ACFont.tech(10.5,weight:.bold))
                            .foregroundStyle(Color.ink.opacity(0.32))
                        Text(model.localized("保留 15 天").uppercased())
                            .font(ACFont.tech(10,weight:.medium))
                            .tracking(0.8)
                            .foregroundStyle(Color.ink.opacity(0.48))
                    }
                    Spacer()
                }
                HStack(alignment:.bottom,spacing:16) {
                    Text(model.localized("垃圾桶"))
                        .font(.editorial(40,weight:.bold))
                        .tracking(-1.0)
                        .foregroundStyle(Color.ink)
                    Spacer()
                    if !model.trashEntries.isEmpty {
                        Button(role:.destructive) { model.confirmEmptyTrash() } label: {
                            HStack(spacing:6) {
                                Image(systemName:"trash.slash")
                                    .font(.system(size:11.5,weight:.bold))
                                Text(model.localized("清空垃圾桶…"))
                                    .font(ACFont.tech(11,weight:.bold))
                                    .tracking(0.6)
                            }
                            .foregroundStyle(ACPalette.pureCarbon)
                            .padding(.horizontal,14)
                            .padding(.vertical,9)
                            .background {
                                ZStack {
                                    ACChamferedShape(chamfer:8).fill(Color.acPink)
                                    ACWornInkOverlay(seed:0x51C3A701,opacity:0.11)
                                        .clipShape(ACChamferedShape(chamfer:8))
                                }
                            }
                            .overlay(
                                ACChamferedShape(chamfer:8)
                                    .stroke(Color.ink.opacity(emptyHovered ? 0.95 : 0),lineWidth:1.5)
                            )
                            .shadow(color:Color.black.opacity(emptyHovered ? 0.28 : 0.16),radius:0,x:emptyHovered ? 4 : 3,y:emptyHovered ? 4 : 3)
                            .offset(x:emptyHovered ? -1 : 0,y:emptyHovered ? -1 : 0)
                            .contentShape(ACChamferedShape(chamfer:8))
                        }
                        .buttonStyle(ACStampPressStyle())
                        .onHover { emptyHovered = $0 }
                        .animation(ACPaperMotion.ticketTug,value:emptyHovered)
                        .accessibilityIdentifier("emptyTrash")
                    }
                }
                ACDoubleRule()
            }
            .padding(.bottom,14)

            if model.trashEntries.isEmpty {
                VStack(spacing:18) {
                    ACCollageCutout(kind:.crumpled,height:118,animateEntry:true)
                    HStack(spacing:8) {
                        ACWildCrossMark(color:Color.ink.opacity(0.45),seed:0x22B1E704,lineWidth:1.3)
                            .frame(width:12,height:12)
                        Text("EMPTY ARCHIVE · 15D RETENTION")
                            .font(ACFont.tech(10.5,weight:.medium))
                            .tracking(0.9)
                            .foregroundStyle(Color.ink.opacity(0.48))
                    }
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                BookScrollView(accent:model.accentColor,inset:16,trailing:6) {
                    LazyVStack(spacing:0) {
                        ForEach(model.trashEntries) { entry in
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
        ZStack {
            Rectangle()
                .fill(Color.acPink)
                .frame(width:size * 0.62,height:size * 0.50)
                .opacity(active ? 0.90 : 0.30)
                .offset(x:active ? 3 : 1.5,y:active ? 3 : 1.5)
            TrashFolderShape()
                .stroke(
                    active ? Color.ink : Color.ink.opacity(0.84),
                    style:StrokeStyle(lineWidth:1.6,lineCap:.round,lineJoin:.round)
                )
        }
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
        HStack(spacing:14) {
            Group {
                if entry.isDirectory {
                    TrashFolderGlyph(active:hovered || restoring,size:18)
                } else {
                    ACHandIcon(kind:.pageDoc,size:17,lineWidth:1.55,active:hovered || restoring,hovered:hovered)
                }
            }
            .frame(width:26,height:26)

            VStack(alignment:.leading,spacing:4) {
                Text(entry.name)
                    .font(.editorial(15.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Text("\(entry.originalRelativePath)  ·  \(model.language.remainingTrashDays(model.trashDaysRemaining(entry)))")
                    .font(ACFont.tech(10.5,weight:.regular))
                    .foregroundStyle(Color.ink.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength:12)

            if restoring {
                ACDateStamp(text:"RESTORED",accent:true,compact:true,animatePress:true)
            } else {
                ACDateStamp(text:model.language.modifiedDate(entry.deletedAt),accent:false,compact:true)

                Button { triggerRestore() } label: {
                    Text(model.localized("恢复"))
                        .font(ACFont.tech(11,weight:.bold))
                        .tracking(0.6)
                        .foregroundStyle(restoreHovered ? Color.canvas : Color.ink)
                        .padding(.horizontal,11)
                        .padding(.vertical,5.5)
                        .background(restoreHovered ? Color.ink : Color.clear)
                        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .onHover { restoreHovered = $0 }
                .animation(ACMotion.gentle,value:restoreHovered)
                .accessibilityIdentifier("restore-\(entry.id.uuidString)")
            }
        }
        .padding(.horizontal,12)
        .padding(.vertical,13)
        .background(hovered || restoring ? Color.wash : Color.clear)
        .overlay(alignment:.leading) {
            if hovered || restoring {
                Rectangle().fill(Color.acPink).frame(width:3)
            }
        }
        .overlay(alignment:.bottom) {
            Rectangle().fill(Color.faint).frame(height:0.75)
        }
        .offset(x:exiting ? 44 : 0)
        .opacity(exiting ? 0 : 1)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .contextMenu {
            Button(model.localized("恢复")) { triggerRestore() }
            Divider()
            Button(model.localized("清空垃圾桶…"),role:.destructive) { model.confirmEmptyTrash() }
        }
    }
}

struct SettingsButton: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @State private var hovering = false
    var body: some View {
        Button { openSettings() } label: {
            ACHandIcon(kind:.settings,size:17,hovered:hovering)
                .frame(width:28,height:28)
                .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.2))
        .onHover { hovering = $0 }
        .help(model.localized("设置") + " ⌘,").accessibilityLabel(model.localized("设置")).accessibilityIdentifier("settingsButton")
    }
}
struct SettingsPanel: View {
    enum Section: String, CaseIterable, Identifiable {
        case general, ai, shortcuts
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .ai: return "sparkles"
            case .shortcuts: return "command"
            }
        }
        var label: String {
            switch self {
            case .general: return "通用"
            case .ai: return "AI"
            case .shortcuts: return "快捷键"
            }
        }
        var code: String {
            switch self {
            case .general: return "GENERAL"
            case .ai: return "AI"
            case .shortcuts: return "SHORTCUTS"
            }
        }
    }
    @EnvironmentObject var model: AppModel
    let onClose: () -> Void
    var showCloseButton = true
    @State private var section: Section = .general
    @State private var hoveredSection: Section? = nil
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
    @State private var selectedScenario: AIScenario = .comment
    private let customModelSentinel = "__custom__"
    private static let inkOnPink = Color(red:0.067,green:0.063,blue:0.063)

    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:6) {
                        Text("SETTINGS")
                            .font(ACFont.tech(11,weight:.bold))
                            .tracking(1.5)
                            .foregroundStyle(Color.canvas)
                        Spacer(minLength:4)
                        Rectangle()
                            .fill(Color.acPink)
                            .frame(width:5,height:5)
                    }
                    .padding(.horizontal,11)
                    .padding(.vertical,10)
                    .background {
                        ZStack {
                            Color.ink
                            ACWornInkOverlay(seed:0x33F1A829,opacity:0.13)
                        }
                    }
                    Rectangle().fill(Color.acPink).frame(height:2.5)
                }
                .padding(.horizontal,12)
                .padding(.top,14)
                .padding(.bottom,12)

                VStack(alignment:.leading,spacing:4) {
                    ForEach(Section.allCases) { item in
                        let active = section == item
                        let isHover = hoveredSection == item && !active
                        let seed: UInt32 = {
                            switch item {
                            case .general: return 0x62A1B307
                            case .ai: return 0x79C3D12B
                            case .shortcuts: return 0x45E9A21F
                            }
                        }()
                        Button { withAnimation(ACMotion.gentle) { section = item } } label: {
                            HStack(spacing:8) {
                                Image(systemName:item.icon)
                                    .font(.system(size:12,weight:active ? .bold : .medium))
                                    .frame(width:16)
                                Text(model.localized(item.label))
                                    .font(ACFont.tech(11.5,weight:active ? .bold : .medium))
                                    .tracking(0.4)
                                    .lineLimit(1)
                                Spacer(minLength:4)
                                if active {
                                    Text("■")
                                        .font(ACFont.tech(7))
                                }
                            }
                            .foregroundStyle(active ? ACPalette.pureCarbon : Color.ink.opacity(isHover ? 0.95 : 0.72))
                            .padding(.horizontal,11)
                            .padding(.vertical,9)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background {
                                if active {
                                    ACTornPaperBackground(fill:Color.acPink,stripStyle:.pink,seed:seed,animatedTear:true)
                                        .rotationEffect(.degrees(-0.8))
                                } else if isHover {
                                    Color.wash
                                }
                            }
                            .overlay(alignment:.bottom) {
                                if !active {
                                    Rectangle().fill(Color.faint).frame(height:0.75)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                        .onHover { hoveredSection = $0 ? item : (hoveredSection == item ? nil : hoveredSection) }
                        .zIndex(active ? 2 : 1)
                    }
                }
                .padding(.horizontal,12)

                Spacer(minLength:8)

                VStack(spacing:6) {
                    ACCollageCutout(kind:.pressGears,height:64,animateEntry:true)
                        .rotationEffect(.degrees(-4))
                    HStack(spacing:6) {
                        ACCropMark(size:8,opacity:0.48)
                        Spacer()
                        Text("AC // EDITION 1.10")
                            .font(ACFont.tech(8.5,weight:.semibold))
                            .tracking(0.8)
                            .foregroundStyle(Color.ink.opacity(0.48))
                    }
                    .padding(.horizontal,14)
                    .padding(.vertical,10)
                    .overlay(alignment:.top) {
                        Rectangle().fill(Color.ink.opacity(0.22)).frame(height:1).padding(.horizontal,12)
                    }
                }
            }
            .frame(width:142)
            .frame(maxHeight:.infinity,alignment:.topLeading)
            .background(Color.rail.opacity(0.55))

            Rectangle().fill(Color.ink).frame(width:1.5)

            VStack(spacing:0) {
                HStack(spacing:8) {
                    ACCropMark(size:8,opacity:0.48)
                    Text(section.code)
                        .font(ACFont.tech(10,weight:.bold))
                        .tracking(1.3)
                        .foregroundStyle(Color.ink.opacity(0.62))
                    Spacer()
                    if showCloseButton {
                        Button(action:onClose) {
                            Image(systemName:"xmark")
                                .font(.system(size:10,weight:.bold))
                                .foregroundStyle(Color.ink)
                                .frame(width:22,height:22)
                                .background(Color.canvas)
                                .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.2))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Esc")
                    }
                }
                .padding(.horizontal,18)
                .padding(.top,14)
                .padding(.bottom,9)

                ACDoubleRule()
                    .padding(.horizontal,18)

                BookScrollView(accent:.acPink,inset:12,trailing:4) {
                    VStack(alignment:.leading,spacing:16) {
                        switch section {
                        case .general: generalSection
                        case .ai: aiSection
                        case .shortcuts: shortcutsSection
                        }
                    }
                    .padding(.horizontal,18)
                    .padding(.vertical,14)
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
            Rectangle().fill(Color.acPink).frame(width:5,height:5)
            Text(title.uppercased())
                .font(ACFont.tech(10.5,weight:.bold))
                .tracking(1.2)
                .foregroundStyle(Color.ink.opacity(0.66))
        }
    }
    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment:.leading,spacing:0) {
            content()
        }
        .background(Color.canvas)
        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
    }
    private func settingsRow<Content: View>(_ label: String, @ViewBuilder trailing: () -> Content) -> some View {
        HStack(spacing:10) {
            Text(label)
                .font(.editorial(13,weight:.medium))
                .foregroundStyle(Color.ink)
            Spacer(minLength:10)
            trailing()
        }
        .padding(.horizontal,13)
        .frame(minHeight:40)
    }
    private var cardDivider: some View {
        Rectangle().fill(Color.ink.opacity(0.18)).frame(height:1)
    }
    @ViewBuilder private var generalSection: some View {
        VStack(alignment:.leading,spacing:7) {
            sectionHeader(model.localized("通用"))
            settingsCard {
                settingsRow(model.localized("外观")) {
                    HStack(spacing:0) {
                        ForEach(Array(AppAppearance.allCases.enumerated()),id:\.element.id) { idx, option in
                            let selected = model.appearance == option
                            if idx > 0 {
                                Rectangle().fill(Color.ink.opacity(0.18)).frame(width:1,height:18)
                            }
                            Button {
                                withAnimation(ACMotion.gentle) { model.appearance = option }
                            } label: {
                                Image(systemName:option.icon)
                                    .font(.system(size:12,weight:selected ? .bold : .regular))
                                    .foregroundStyle(selected ? Color.canvas : Color.ink.opacity(0.65))
                                    .frame(width:32,height:26)
                                    .background {
                                        if selected {
                                            ZStack {
                                                Color.ink
                                                ACWornInkOverlay(seed:0x41B2991D,opacity:0.12)
                                            }
                                        }
                                    }
                                    .overlay(alignment:.bottom) {
                                        if selected {
                                            Rectangle().fill(Color.acPink).frame(height:2)
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(model.localized(option.title))
                            .accessibilityLabel(model.localized(option.title))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1.2))
                }
                cardDivider
                settingsRow(model.localized("语言")) {
                    Picker("",selection:Binding(
                        get:{ model.language },
                        set:{ AppDelegate.switchLanguage(to:$0,model:model) }
                    )) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.name).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                cardDivider
                settingsRow(model.localized("图标")) {
                    HStack(spacing:8) {
                        ForEach(AppIconStyle.allCases) { style in
                            let selected = model.iconStyle == style
                            Button { model.iconStyle = style } label: {
                                BrandMark(size:22,style:style)
                                    .padding(3)
                                    .background(Color.canvas)
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(selected ? Color.acPink : Color.ink.opacity(0.25),lineWidth:selected ? 2 : 1)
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
        }
        let root = model.index?.root
        let usingICloud = root.map { VaultIndex.contains($0,in:model.iCloudTarget) || $0.standardizedFileURL.path == model.iCloudTarget.standardizedFileURL.path } ?? false
        VStack(alignment:.leading,spacing:7) {
            sectionHeader(model.localized("数据位置"))
            settingsCard {
                settingsRow(model.localized("数据位置")) {
                    HStack(spacing:7) {
                        HStack(spacing:5) {
                            Image(systemName:usingICloud ? "icloud" : "internaldrive")
                                .font(.system(size:11.5,weight:.semibold))
                                .foregroundStyle(Color.ink.opacity(0.65))
                            Text(model.localized(usingICloud ? "iCloud 云盘" : "本地"))
                                .font(ACFont.tech(11,weight:.medium))
                                .foregroundStyle(Color.ink.opacity(0.75))
                        }
                        if model.movingToICloud {
                            ACPressSpinner(size:13)
                        } else if model.canMoveToICloud {
                            Button { confirmingMove = true } label: {
                                Text(model.localized("移到 iCloud…"))
                                    .font(ACFont.tech(10.5,weight:.bold))
                                    .foregroundStyle(Color.ink)
                                    .padding(.horizontal,8)
                                    .padding(.vertical,4)
                                    .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.2))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        if let root {
                            Button { NSWorkspace.shared.activateFileViewerSelecting([root]) } label: {
                                Image(systemName:"folder")
                                    .font(.system(size:11.5,weight:.semibold))
                                    .foregroundStyle(Color.ink.opacity(0.75))
                                    .frame(width:24,height:24)
                                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1))
                                    .contentShape(Rectangle())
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
                                .foregroundStyle(Color.ink.opacity(0.58))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth:170,alignment:.trailing)
                            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:backup)]) } label: {
                                Image(systemName:"folder")
                                    .font(.system(size:11.5,weight:.semibold))
                                    .foregroundStyle(Color.ink.opacity(0.75))
                                    .frame(width:24,height:24)
                                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(model.localized("在 Finder 中显示"))
                        }
                    }
                }
            }
        }
    }
    @ViewBuilder private var aiSection: some View {
        VStack(alignment:.leading,spacing:7) {
            sectionHeader("AI PROVIDERS")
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
                            Image(systemName:"chevron.right")
                                .font(.system(size:9.5,weight:.bold))
                                .foregroundStyle(Color.ink.opacity(0.55))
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
                    Image(systemName:"chevron.right")
                        .font(.system(size:9.5,weight:.bold))
                        .foregroundStyle(isExpanded ? Color.acPink : Color.ink.opacity(0.55))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal,13)
                .frame(minHeight:40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Rectangle().fill(Color.acPink).frame(height:1.5)
                VStack(alignment:.leading,spacing:10) {
                    content()
                }
                .padding(.horizontal,13)
                .padding(.vertical,12)
                .background(Color.rail.opacity(0.28))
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
                Text("API KEY")
                    .font(ACFont.tech(10,weight:.bold))
                    .tracking(0.5)
                    .foregroundStyle(Color.ink.opacity(0.60))
                    .frame(width:54,alignment:.leading)
                SecureField(placeholder,text:key)
                    .textFieldStyle(.plain)
                    .font(ACFont.tech(11.5))
                    .padding(.horizontal,8)
                    .padding(.vertical,5)
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1))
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
                                    Image(systemName:"exclamationmark.triangle.fill")
                                        .font(.system(size:11.5,weight:.bold))
                                        .foregroundStyle(Color.acPink)
                                }
                            } else {
                                Image(systemName:"bolt.fill")
                                    .font(.system(size:11.5,weight:.bold))
                                    .foregroundStyle(Color.ink)
                            }
                        }
                        .frame(width:26,height:26)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2))
                    .disabled(testing)
                    .help(model.localized("测试连接"))
                }
            }
            if testNote != nil && testOK {
                HStack(spacing:6) {
                    ACKnockoutStamp(text:"OK // LINKED",accent:true,size:9)
                    ACBrushCheckView(size:14,animated:true)
                }
                .padding(.leading,62)
                .padding(.top,2)
            } else if let note = testNote, !testOK {
                Text(note)
                    .font(ACFont.tech(10.5))
                    .foregroundStyle(Color.acPink)
                    .padding(.leading,62)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
    }

    @ViewBuilder private func macModelRow(provider: AIProviderKind, selection: Binding<String>, placeholder: String) -> some View {
        let current = selection.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let isCustom = customModelProviders.contains(provider) || (!current.isEmpty && !provider.presets.contains(current))
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                Text(model.localized("模型"))
                    .font(ACFont.tech(10.5,weight:.semibold))
                    .foregroundStyle(Color.ink.opacity(0.60))
                    .frame(width:54,alignment:.leading)
                Picker("",selection:Binding(
                    get:{ isCustom ? customModelSentinel : (current.isEmpty ? (provider.presets.first ?? "") : current) },
                    set:{ chosen in
                        if chosen == customModelSentinel {
                            customModelProviders.insert(provider)
                        } else {
                            customModelProviders.remove(provider)
                            selection.wrappedValue = chosen
                        }
                    }
                )) {
                    ForEach(provider.presets,id:\.self) { item in
                        Text(item).tag(item)
                    }
                    Divider()
                    Text(model.localized("自定义…")).tag(customModelSentinel)
                }
                .labelsHidden()
                .frame(maxWidth:.infinity,alignment:.leading)
            }
            if isCustom {
                HStack(spacing:8) {
                    Text("MODEL ID")
                        .font(ACFont.tech(9.5,weight:.bold))
                        .foregroundStyle(Color.ink.opacity(0.60))
                        .frame(width:54,alignment:.leading)
                    TextField(placeholder,text:selection)
                        .textFieldStyle(.plain)
                        .font(ACFont.tech(11.5))
                        .padding(.horizontal,8)
                        .padding(.vertical,5)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1))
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
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:14) {
                Button {
                    withAnimation(.easeInOut(duration:0.16)) {
                        if showBaseURL { baseURLProviders.remove(provider) }
                        else { baseURLProviders.insert(provider) }
                    }
                } label: {
                    Text(model.localized("接口地址"))
                        .font(ACFont.tech(10.5,weight:.semibold))
                        .foregroundStyle(showBaseURL ? Color.acPink : Color.ink.opacity(0.58))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.leading,62)
            .padding(.top,2)

            if showBaseURL {
                HStack(spacing:8) {
                    Text(model.localized("接口地址"))
                        .font(ACFont.tech(10,weight:.semibold))
                        .foregroundStyle(Color.ink.opacity(0.60))
                        .frame(width:54,alignment:.leading)
                    TextField(urlPlaceholder,text:baseURL)
                        .textFieldStyle(.plain)
                        .font(ACFont.tech(11.5))
                        .padding(.horizontal,8)
                        .padding(.vertical,5)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1))
                }
            }
        }
    }

    @ViewBuilder private func promptsSheet(for scenario: AIScenario) -> some View {
        VStack(alignment:.leading,spacing:0) {
            ACPrintSheetHeader(
                code:"AI // PROMPT",
                title:model.localized(scenario.title),
                collage:.pressGears,
                onClose:{ promptSheetScenario = nil }
            )
            VStack(alignment:.leading,spacing:12) {
                TextEditor(text:model.promptBinding(for:scenario))
                    .font(ACFont.tech(12))
                    .padding(8)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1.2))
                HStack(spacing:10) {
                    ACCropMark(size:8,opacity:0.45)
                    if model.isCustomPrompt(for:scenario) {
                        Button { model.resetPrompt(for:scenario) } label: {
                            Text(model.localized("恢复默认"))
                                .font(ACFont.tech(10.5,weight:.bold))
                                .foregroundStyle(Color.acPink)
                                .padding(.horizontal,9)
                                .padding(.vertical,5)
                                .overlay(Rectangle().strokeBorder(Color.acPink,lineWidth:1.2))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                    }
                    Spacer()
                    Button { promptSheetScenario = nil } label: {
                        Text(model.localized("完成"))
                            .font(ACFont.tech(11,weight:.bold))
                            .tracking(0.6)
                            .foregroundStyle(ACPalette.pureCarbon)
                            .padding(.horizontal,15)
                            .padding(.vertical,7)
                            .background {
                                ZStack {
                                    ACChamferedShape(chamfer:7).fill(Color.acPink)
                                    ACWornInkOverlay(seed:0x14B8E073,opacity:0.12)
                                        .clipShape(ACChamferedShape(chamfer:7))
                                }
                            }
                            .background {
                                ACChamferedShape(chamfer:7)
                                    .fill(Color.ink)
                                    .offset(x:2,y:2)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .keyboardShortcut(.defaultAction)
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
        VStack(alignment:.leading,spacing:7) {
            sectionHeader(model.localized("快捷键"))
            settingsCard {
                ForEach(Array(items.enumerated()),id:\.offset) { idx, item in
                    if idx > 0 { cardDivider }
                    settingsRow(item.0) {
                        Text(item.1)
                            .font(ACFont.tech(10.5,weight:.bold))
                            .tracking(0.6)
                            .foregroundStyle(Color.ink)
                            .padding(.horizontal,7)
                            .padding(.vertical,3)
                            .background(Color.rail.opacity(0.55))
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.45),lineWidth:1.1))
                            .overlay(alignment:.bottom) {
                                Rectangle().fill(Color.ink.opacity(0.65)).frame(height:1.5)
                            }
                    }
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
        HStack(spacing:0) {
            ForEach(Array(options.enumerated()),id:\.element.id) { idx, option in
                let selected = option == selection
                let prevSelected = idx > 0 && options[idx - 1] == selection
                if idx > 0 && !selected && !prevSelected {
                    Rectangle().fill(Color.ink.opacity(0.20)).frame(width:1,height:16)
                }
                Button { if !selected { choose(option) } } label: {
                    Text(title(option))
                        .font(ACFont.tech(11.5,weight:selected ? .bold : .medium))
                        .tracking(0.4)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal,6)
                        .frame(maxWidth:.infinity)
                        .padding(.vertical,7)
                        .foregroundStyle(selected ? Color.canvas : Color.ink.opacity(0.70))
                        .background {
                            if selected {
                                ZStack {
                                    Color.ink
                                    ACWornInkOverlay(seed:0x22C4D819,opacity:0.12)
                                }
                            }
                        }
                        .overlay(alignment:.bottom) {
                            if selected {
                                Rectangle().fill(accent).frame(height:2.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background(Color.canvas)
        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1.2))
    }
}

struct OutlineSidebarOverlay: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let height: CGFloat
    @State private var open = false
    @State private var backFlapOpen = false
    @State private var hoverEdge = false
    @State private var hoverPanel = false
    @State private var hovered: Int?
    @State private var closeTask: DispatchWorkItem?
    @State private var flapOpenWork: DispatchWorkItem?

    var body: some View {
        ZStack(alignment:.trailing) {
            Color.clear
                .frame(width:ACLayout.edgeTriggerWidth,height:min(max(120,height - 80),720))
                .contentShape(Rectangle())
                .overlay(alignment:.trailing) {
                    HStack(spacing:1.5) {
                        Rectangle()
                            .fill(Color.ink.opacity(open ? 0 : 0.32))
                            .frame(width:1,height:32)
                        Rectangle()
                            .fill(Color.acPink.opacity(open ? 0 : 0.85))
                            .frame(width:3,height:48)
                    }
                    .padding(.trailing,2)
                    .animation(ACMotion.gentle,value:open)
                }
                .onHover { inside in
                    hoverEdge = inside
                    syncHover()
                }
            if open {
                let dark = colorScheme == .dark
                LinearGradient(
                    stops:[
                        .init(color:Color.black.opacity(dark ? 0.56 : 0.18),location:0),
                        .init(color:Color.black.opacity(dark ? 0.24 : 0.06),location:0.65),
                        .init(color:.clear,location:1)
                    ],
                    startPoint:.trailing,
                    endPoint:.leading
                )
                .frame(width:390)
                .frame(maxHeight:.infinity)
                .allowsHitTesting(false)
                .transition(.opacity)
                let outlineW: CGFloat = ACLayout.drawerWidth + 24
                ZStack(alignment:.leading) {
                    ACTornVerticalEdgeView(flippedHorizontal:true,invertedY:true,castShadow:true)
                        .frame(width:56)
                        .opacity(0.60)
                        .offset(x:backFlapOpen ? -7 : 0)
                        .rotationEffect(.degrees(backFlapOpen ? -0.6 : 0),anchor:.trailing)
                        .animation(.spring(response:0.48,dampingFraction:0.76),value:backFlapOpen)
                        .ignoresSafeArea()

                    ZStack(alignment:.leading) {
                        HStack(spacing:0) {
                            Color.clear
                                .frame(width:44)
                            PaperSurface()
                                .frame(width:outlineW - 14)
                        }
                        ACTornVerticalEdgeView(flippedHorizontal:true,invertedY:false,castShadow:false)
                            .frame(width:56)
                    }
                    .compositingGroup()
                    .shadow(color:.black.opacity(dark ? 0.65 : 0.24),radius:14,x:-6,y:0)
                    .ignoresSafeArea()

                    OutlineSidebarPanel(model:model,chrome:model.chrome,title:title,hovered:$hovered)
                        .frame(width:outlineW)
                        .frame(maxHeight:.infinity)
                        .padding(.leading,30)
                }
                .frame(width:outlineW + 30)
                .frame(maxHeight:.infinity)
                .contentShape(Rectangle())
                .onHover { inside in
                    hoverPanel = inside
                    syncHover()
                }
                .transition(.asymmetric(
                    insertion:.modifier(
                        active:ACPaperGatefoldModifier(progress:0,edge:.trailing,tornMargin:44),
                        identity:ACPaperGatefoldModifier(progress:1,edge:.trailing,tornMargin:44)
                    ),
                    removal:.modifier(
                        active:ACPaperGatefoldModifier(progress:0,edge:.trailing,tornMargin:44),
                        identity:ACPaperGatefoldModifier(progress:1,edge:.trailing,tornMargin:44)
                    )
                ))
            }
        }
        .frame(maxHeight:.infinity,alignment:.trailing)
        .animation(ACPaperMotion.flapUnfold,value:open)
        .onChange(of:open) { _, isOpen in
            flapOpenWork?.cancel()
            flapOpenWork = nil
            if isOpen {
                backFlapOpen = false
                let work = DispatchWorkItem {
                    guard open else { return }
                    backFlapOpen = true
                }
                flapOpenWork = work
                DispatchQueue.main.async(execute:work)
            } else {
                backFlapOpen = false
            }
        }
        .onChange(of:model.activeOverlay != nil || model.editingStickers) { _, blocked in
            if blocked && open {
                closeImmediately()
            }
        }
        .onDisappear {
            cancelClose()
            flapOpenWork?.cancel()
            flapOpenWork = nil
            backFlapOpen = false
            open = false
            hoverEdge = false
            hoverPanel = false
            hovered = nil
        }
    }

    private func syncHover() {
        if hoverEdge || hoverPanel {
            guard model.activeOverlay == nil && !model.editingStickers else { return }
            cancelClose()
            if !open { withAnimation(ACPaperMotion.flapUnfold) { open = true } }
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
            flapOpenWork?.cancel()
            flapOpenWork = nil
            withAnimation(ACPaperMotion.flapUnfold) {
                backFlapOpen = false
                open = false
                hovered = nil
            }
        }
        closeTask = task
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.24,execute:task)
    }

    private func closeImmediately() {
        cancelClose()
        flapOpenWork?.cancel()
        flapOpenWork = nil
        hoverEdge = false
        hoverPanel = false
        withAnimation(ACPaperMotion.flapUnfold) {
            backFlapOpen = false
            open = false
            hovered = nil
        }
    }
}

private struct OutlineSidebarPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var chrome: EditorChromeState
    let title: String
    @Binding var hovered: Int?
    @Environment(\.colorScheme) private var colorScheme
    private struct Row { let index: Int; let title: String; let level: Int }
    private var rows: [Row] {
        [Row(index:-1,title:title.isEmpty ? model.localized("新建页面") : title,level:1)]
        + model.headings.enumerated().map { Row(index:$0.offset,title:$0.element.title,level:$0.element.level + 1) }
    }

    var body: some View {
        let dark = colorScheme == .dark
        let hoverFG = dark ? ACPalette.pureCarbon : ACPalette.rawCotton
        let hoverAccent = dark
            ? Color(red:ACPalette.magentaLight.0,green:ACPalette.magentaLight.1,blue:ACPalette.magentaLight.2)
            : Color(red:ACPalette.magentaDark.0,green:ACPalette.magentaDark.1,blue:ACPalette.magentaDark.2)
        VStack(alignment:.leading,spacing:0) {
            ZStack(alignment:.topLeading) {
                VStack(alignment:.leading,spacing:0) {
                    HStack(alignment:.center,spacing:8) {
                        VStack(alignment:.leading,spacing:2) {
                            Text("CONTENTS")
                                .font(ACFont.tech(12,weight:.bold))
                                .tracking(1.6)
                                .foregroundStyle(Color.canvas)
                            Text(model.localized("文章目录"))
                                .font(.editorial(12,weight:.medium))
                                .foregroundStyle(Color.canvas.opacity(0.72))
                        }
                        Spacer()
                    }
                    .padding(.horizontal,16)
                    .padding(.vertical,13)
                    .background {
                        ZStack {
                            Color.ink
                            ACWornInkOverlay(seed:0x42F911C7,opacity:0.12)
                        }
                    }
                    ACBrushUnderlineView(height:8,animatedDraw:true,seed:0x42F911C7)
                        .padding(.top,3)
                }
                ACCollageCutout(kind:.tape,height:16,shadow:false)
                    .rotationEffect(.degrees(-8))
                    .offset(x:-10,y:-7)
                    .allowsHitTesting(false)
            }
            .padding(.leading,18)
            .padding(.trailing,16)
            .padding(.top,20)
            .padding(.bottom,10)
            BookScrollView(accent:Color.acPink,inset:10,trailing:4) {
                VStack(alignment:.leading,spacing:4) {
                    ForEach(rows,id:\.index) { row in
                        let active = row.index == chrome.activeHeading
                        let isHover = hovered == row.index && !active
                        Button {
                            model.anchor = row.index < 0 ? "#" : "#heading-index:\(row.index)"
                            model.activeHeading = row.index
                        } label: {
                            HStack(spacing:8) {
                                if active {
                                    Text("■")
                                        .font(ACFont.tech(8))
                                        .foregroundStyle(ACPalette.pureCarbon)
                                } else {
                                    Rectangle()
                                        .fill(isHover ? hoverAccent : Color.ink.opacity(0.32))
                                        .frame(width:row.level <= 2 ? 8 : 5,height:1.2)
                                }
                                Text(row.title)
                                    .font(.editorial(13.5,weight:active ? .bold : .regular))
                                    .foregroundStyle(active ? ACPalette.pureCarbon : (isHover ? hoverFG : Color.ink.opacity(0.84)))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength:4)
                            }
                            .padding(.leading,12 + CGFloat(max(0,row.level - 2)) * 11)
                            .padding(.trailing,active ? 16 : 12)
                            .padding(.vertical,8)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background {
                                if active {
                                    ACTornPaperBackground(
                                        fill:Color.acPink,
                                        stripStyle:.pink,
                                        seed:UInt32(0x8831A9E1 &+ max(0,row.index + 2) * 3571),
                                        tearRight:false,
                                        tearLeft:true
                                    )
                                    .rotationEffect(.degrees(-0.8))
                                } else if isHover {
                                    ACTornPaperBackground(
                                        fill:Color.ink,
                                        stripStyle:dark ? .light : .dark,
                                        seed:UInt32(0x5519E3B7 &+ max(0,row.index + 2) * 2971),
                                        tearRight:false,
                                        tearLeft:true
                                    )
                                }
                            }
                            .overlay(alignment:.bottom) {
                                if !active && !isHover {
                                    Rectangle().fill(Color.faint).frame(height:0.75)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovered = $0 ? row.index : (hovered == row.index ? nil : hovered) }
                        .zIndex(active ? 3 : (isHover ? 2 : 1))
                    }
                }
                .padding(.leading,18)
                .padding(.trailing,16)
                .padding(.top,10)
                .padding(.bottom,18)
            }
            HStack {
                ACCropMark(size:8,opacity:0.50)
                Spacer()
                Text("FOLIO // ⌘⇧L")
                    .font(ACFont.tech(9.5,weight:.medium))
                    .tracking(0.8)
                    .foregroundStyle(Color.ink.opacity(0.42))
            }
            .padding(.leading,18)
            .padding(.trailing,16)
            .padding(.vertical,10)
            .overlay(alignment:.top) {
                Rectangle().fill(Color.ink.opacity(0.22)).frame(height:1).padding(.leading,18).padding(.trailing,16)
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
        HStack(spacing:10) {
            ACCropMark(size:8,color:Color.canvas,opacity:0.45)
            Button { model.pdfPage = max(1,chrome.pdfPage-1) } label: {
                Image(systemName:"chevron.left")
                    .font(.system(size:11,weight:.bold))
                    .frame(width:22,height:22)
                    .contentShape(Rectangle())
            }
            .disabled(chrome.pdfPage <= 1)
            .opacity(chrome.pdfPage <= 1 ? 0.35 : 1)
            .help(model.localized("上一页"))

            Text("\(model.language.number(chrome.pdfPage)) / \(model.language.number(chrome.pdfPageCount))")
                .font(ACFont.tech(11.5,weight:.semibold))
                .tracking(0.6)
                .monospacedDigit()
                .frame(minWidth:52)

            Button { model.pdfPage = min(chrome.pdfPageCount,chrome.pdfPage+1) } label: {
                Image(systemName:"chevron.right")
                    .font(.system(size:11,weight:.bold))
                    .frame(width:22,height:22)
                    .contentShape(Rectangle())
            }
            .disabled(chrome.pdfPage >= chrome.pdfPageCount)
            .opacity(chrome.pdfPage >= chrome.pdfPageCount ? 0.35 : 1)
            .help(model.localized("下一页"))

            Rectangle()
                .fill(Color.canvas.opacity(0.28))
                .frame(width:1,height:14)

            Button { model.pdfZoomAction -= 1 } label: {
                Image(systemName:"minus.magnifyingglass")
                    .font(.system(size:11.5,weight:.semibold))
                    .frame(width:22,height:22)
                    .contentShape(Rectangle())
            }
            .help(model.localized("缩小"))

            Button { model.pdfZoomAction += 1 } label: {
                Image(systemName:"plus.magnifyingglass")
                    .font(.system(size:11.5,weight:.semibold))
                    .frame(width:22,height:22)
                    .contentShape(Rectangle())
            }
            .help(model.localized("放大"))
        }
        .foregroundStyle(Color.canvas)
        .buttonStyle(ACStampPressStyle(depth: 1.5))
        .padding(.horizontal,12)
        .padding(.vertical,6)
        .background {
            ZStack {
                Rectangle().fill(Color.ink)
                ACWornInkOverlay(seed:0x55B8E109,opacity:0.13)
            }
        }
        .overlay {
            Rectangle().strokeBorder(Color.ink,lineWidth:1)
        }
        .overlay(alignment:.top) {
            Rectangle().fill(Color.acPink).frame(height:2)
        }
        .shadow(color:Color.black.opacity(0.32),radius:0,x:4,y:4)
        .padding(16)
        .opacity(chrome.chromeOpacity)
    }
}
