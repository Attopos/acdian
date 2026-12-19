import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Color {
    static let acPink = adaptive(dark:NSColor(red:0.875,green:0.435,blue:0.620,alpha:1),light:NSColor(red:217.0/255,green:59.0/255,blue:134.0/255,alpha:1))
    static func adaptive(dark: NSColor, light: NSColor) -> Color { Color(nsColor:NSColor(name:nil) { $0.bestMatch(from:[.darkAqua,.aqua]) == .aqua ? light : dark }) }
    static let canvas = adaptive(dark:NSColor(red:0.090,green:0.082,blue:0.075,alpha:1),light:NSColor(red:0.973,green:0.961,blue:0.933,alpha:1))
    static let rail = adaptive(dark:NSColor(red:0.125,green:0.114,blue:0.102,alpha:1),light:NSColor(red:0.945,green:0.933,blue:0.906,alpha:1))
    static let faint = adaptive(dark:NSColor(red:0.96,green:0.92,blue:0.86,alpha:0.085),light:NSColor.black.withAlphaComponent(0.08))
    static let ink = adaptive(dark:NSColor(red:0.902,green:0.875,blue:0.827,alpha:1),light:NSColor(red:0.09,green:0.086,blue:0.106,alpha:1))
    static let wash = adaptive(dark:NSColor(red:0.96,green:0.92,blue:0.86,alpha:0.05),light:NSColor.black.withAlphaComponent(0.04))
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
    private static func makeTile(r: Int, g: Int, b: Int, scale: Int) -> NSImage {
        let size = 160
        var bytes = [UInt8](repeating:0,count:size * size * 4)
        var seed: UInt32 = 0x51A7F3C9
        for i in 0..<(size * size) {
            seed = seed &* 1664525 &+ 1013904223
            let a1 = Int((seed >> 24) & 0xFF)
            seed = seed &* 1664525 &+ 1013904223
            let a2 = Int((seed >> 24) & 0xFF)
            let alpha = ((a1 + a2) / 2) * scale / 255
            let o = i * 4
            bytes[o] = UInt8(r * alpha / 255)
            bytes[o + 1] = UInt8(g * alpha / 255)
            bytes[o + 2] = UInt8(b * alpha / 255)
            bytes[o + 3] = UInt8(alpha)
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data:&bytes,width:size,height:size,bitsPerComponent:8,bytesPerRow:size * 4,space:colorSpace,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage() else { return NSImage(size:NSSize(width:size,height:size)) }
        return NSImage(cgImage:cg,size:NSSize(width:size,height:size))
    }
    private static let lightTile = makeTile(r:94,g:82,b:66,scale:165)
    private static let darkTile = makeTile(r:238,g:226,b:208,scale:130)
    var body: some View {
        ZStack {
            Color.canvas
            if colorScheme == .dark {
                RadialGradient(
                    colors:[Color(.sRGB,red:1.0,green:0.89,blue:0.74,opacity:0.042),.clear],
                    center:UnitPoint(x:0.5,y:0.08),
                    startRadius:20,
                    endRadius:680
                )
            }
            Image(nsImage:colorScheme == .dark ? Self.darkTile : Self.lightTile)
                .resizable(resizingMode:.tile)
                .opacity(colorScheme == .dark ? 0.032 : 0.09)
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
            beadLayer.transform = rot45
            haloLayer.cornerRadius = 7
            haloLayer.bounds = CGRect(x:0,y:0,width:14,height:14)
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
            haloLayer.backgroundColor = accentColor.withAlphaComponent(lit ? 0.16 : 0).cgColor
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
struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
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
    var body: some View {
        VStack(spacing:0) {
            ZStack {
                if model.selected != nil, !model.showingTrash, !model.showingMarket {
                    pageColumns
                        .transition(.opacity)
                } else {
                    VStack(spacing:0) {
                        if !model.focusMode {
                            TabStrip().frame(height:TabStrip.height)
                                .opacity(model.chromeOpacity)
                                .offset(y:(1 - model.chromeOpacity) * -6)
                            Rectangle().fill(Color.faint).frame(height:1).opacity(model.chromeOpacity)
                        }
                        if model.showingTrash { TrashView(model:model).transition(.opacity) }
                        else if model.showingMarket { ComponentMarketView().transition(.opacity) }
                        else { HomeArea().transition(.opacity) }
                    }
                    .transition(.opacity)
                }
            }
            .animation(ACMotion.silk,value:stageKey)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .ignoresSafeArea(.container,edges:.top)
        .overlay(alignment:.leading) {
            if !model.focusMode && !model.imageViewerOpen {
                ModuleWheelOverlay()
            }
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
        .onChange(of:model.selected?.id) { _, newID in
            if newID != nil, model.editingStickers { model.editingStickers = false }
            if showRefDrawer {
                let hasRefs = model.selected.map { $0.ext == "md" && !refEntries(for:$0).isEmpty } ?? false
                if !hasRefs { showRefDrawer = false }
            }
        }
        .onChange(of:model.activeOverlay) { oldValue, newValue in
            if newValue == .settings {
                model.activeOverlay = nil
                openSettings()
                return
            }
            if oldValue != nil, newValue == nil, stageKey == "page" {
                DispatchQueue.main.async {
                    if model.splitFocused, model.splitEntry?.ext == "md" {
                        SplitEditorHost.shared.focusEditor()
                    } else if !model.splitFocused, model.selected?.ext == "md", !model.isDraft {
                        model.editorFocus?()
                    }
                }
            }
        }
        .background(PaperSurface()).tint(model.accentColor)
        .environment(\.locale,model.language.locale)
        .frame(minWidth:max(560,floor((NSScreen.main?.visibleFrame.width ?? 1440) / 2)),minHeight:540)
        .alert("ACdian",isPresented:Binding(get:{model.error != nil},set:{if !$0 { model.error = nil }})) { Button(model.localized("好"),role:.cancel) { model.error = nil } } message: { Text(model.error ?? "") }
    }
    private var pdfControls: some View {
        HStack(spacing:12) {
            Button { model.pdfPage = max(1,model.pdfPage-1) } label: { Image(systemName:"chevron.left") }.disabled(model.pdfPage <= 1).help(model.localized("上一页"))
            Text("\(model.language.number(model.pdfPage)) / \(model.language.number(model.pdfPageCount))").font(.system(size:12).monospacedDigit()).frame(minWidth:48)
            Button { model.pdfPage = min(model.pdfPageCount,model.pdfPage+1) } label: { Image(systemName:"chevron.right") }.disabled(model.pdfPage >= model.pdfPageCount).help(model.localized("下一页"))
            Divider().frame(height:16)
            Button { model.pdfZoomAction -= 1 } label:{ Image(systemName:"minus.magnifyingglass") }.help(model.localized("缩小"))
            Button { model.pdfZoomAction += 1 } label:{ Image(systemName:"plus.magnifyingglass") }.help(model.localized("放大"))
        }
    }
    private var pageColumns: some View {
        GeometryReader { geometry in
            let available = geometry.size.width
            let split = model.splitEntry
            let least = min(320,available / 2)
            let leftWidth = split == nil ? available : min(max(available * model.splitFraction,least),available - least)
            let order = split == nil ? ["main"] : model.splitOnLeft ? ["split","main"] : ["main","split"]
            HStack(spacing:0) {
                ForEach(order,id:\.self) { side in
                    let left = side == order[0]
                    pageColumn(split,main:side == "main",atWindowEdge:left).frame(width:left ? leftWidth : max(0,available - leftWidth))
                }
            }
            .overlay(alignment:.topLeading) { if split != nil { SplitDivider(width:available,leftWidth:leftWidth).offset(x:leftWidth - 5) } }
        }
    }
    @ViewBuilder private func pageColumn(_ split: VaultEntry?, main: Bool, atWindowEdge: Bool) -> some View {
        VStack(spacing:0) {
            if main {
                if !model.focusMode && model.selected?.ext != "epub" {
                    TabStrip(atWindowEdge:atWindowEdge).frame(height:TabStrip.height)
                        .opacity(model.chromeOpacity)
                        .offset(y:(1 - model.chromeOpacity) * -6)
                    Rectangle().fill(Color.faint).frame(height:1).opacity(model.chromeOpacity)
                }
                documentBody
            }
            else if let split {
                if !model.focusMode {
                    SplitTabBar(entry:split,atWindowEdge:atWindowEdge).frame(height:TabStrip.height)
                        .opacity(model.chromeOpacity)
                        .offset(y:(1 - model.chromeOpacity) * -6)
                    Rectangle().fill(Color.faint).frame(height:1).opacity(model.chromeOpacity)
                }
                SplitPane(entry:split)
            }
        }
        .frame(maxHeight:.infinity)
        .background(PaneClickWatcher { if model.splitFocused == main { model.splitFocused = !main } })
    }
    @State private var showRefDrawer = false
    @State private var refDrawerKey = "JD"
    @ViewBuilder private var documentBody: some View {
        if let file = model.selected {
            let refs = file.ext == "md" ? refEntries(for:file) : []
            HStack(spacing:0) {
                VStack(spacing:0) {
                    if file.ext == "md" {
                        GeometryReader { geometry in
                            let width = geometry.size.width
                            let shift: CGFloat = (!model.widePage && width >= 1120) ? -56 : 0
                            let layout = Self.outlineLayout(width,shift:shift,showOutline:model.showOutline)
                            let title = model.isDraft ? model.draftTitle : file.url.deletingPathExtension().lastPathComponent
                            ZStack(alignment:.topLeading) {
                                VStack(spacing:0) {
                                    if model.isDraft { DraftTitleView(model:model,side:Self.pageSide(width),left:Self.pageLeft(width,shift:layout.shift,wide:model.widePage)).id(model.editorDocumentID) }
                                    LiveMarkdownEditor(model:model,centerShift:layout.shift,leftEdge:layout.edge,topRightInset:(!showRefDrawer && !refs.isEmpty) ? CGFloat(refs.reduce(0) { $0 + $1.key.count * 8 + 40 } + 12) : 0).frame(maxWidth:.infinity,maxHeight:.infinity)
                                }
                                let textLeft = Self.pageLeft(width,shift:layout.shift,wide:model.widePage) + Self.pageSide(width)
                                if model.showOutline && !model.imageViewerOpen && textLeft > 84 {
                                    let lead = textLeft >= 312 ? textLeft - 296 : max(48,textLeft - 252)
                                    FloatingOutline(model:model,title:title,onLeft:true,leading:lead,height:geometry.size.height)
                                }
                                if !showRefDrawer, !refs.isEmpty, !model.imageViewerOpen {
                                    HStack(spacing:6) {
                                        Spacer()
                                        ForEach(refs) { item in
                                            Button {
                                                withAnimation(.easeOut(duration:0.18)) {
                                                    refDrawerKey = item.key
                                                    showRefDrawer = true
                                                }
                                            } label: {
                                                HStack(spacing:4) {
                                                    Image(systemName:item.icon).font(.system(size:10.5,weight:.semibold))
                                                    Text(item.key).font(.system(size:11.5,weight:.semibold))
                                                }
                                                .foregroundStyle(Color.primary)
                                                .padding(.horizontal,9).padding(.vertical,5)
                                                .background(Color.wash,in:Capsule())
                                                .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))
                                            }
                                            .buttonStyle(.plain)
                                            .help(item.title)
                                        }
                                    }
                                    .padding(.top,12).padding(.trailing,model.commentTextLeft != nil ? 46 : 18)
                                }
                            }
                        }
                    } else if file.ext == ComponentStore.fileExtension { ComponentPage(file:file).id(file.id) }
                    else if file.ext == "epub" { EPUBPane(url:file.url,relativePath:file.relativePath,model:model).id(file.id) }
                    else if file.ext == "pdf" {
                        PDFPane(url:file.url,model:model).id(file.id)
                            .overlay(alignment:.bottomTrailing) {
                                if !model.focusMode {
                                    pdfControls
                                        .font(.system(size:11.5)).foregroundStyle(.secondary).buttonStyle(.plain)
                                        .padding(.horizontal,12).padding(.vertical,7)
                                        .background(.ultraThinMaterial,in:Capsule())
                                        .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))
                                        .shadow(color:.black.opacity(0.08),radius:8,y:2)
                                        .padding(16)
                                        .opacity(model.chromeOpacity)
                                }
                            }
                    }
                    else if AppModel.images.contains(file.ext) { ImagePane(url:file.url).id(file.id) }
                    else if AppModel.videos.contains(file.ext) { VideoPane(url:file.url).id(file.id) }
                    else if !model.text.isEmpty { BookScrollView(accent:model.accentColor,inset:18,trailing:6) { Text(model.text).font(.system(size:13,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(28) } }
                    else { unsupported(file) }
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .id(file.ext == "md" ? "markdown" : file.id)

                if showRefDrawer, !refs.isEmpty {
                    Rectangle().fill(Color.faint).frame(width:1)
                    JDReferenceDrawer(items:refs,selectedKey:$refDrawerKey,close:{ withAnimation(.easeOut(duration:0.18)) { showRefDrawer = false } }) { target in
                        model.open(target)
                    }
                    .frame(width:350)
                }
                if model.showBacklinks, file.ext == "md", let pagePath = model.currentPagePath {
                    Rectangle().fill(Color.faint).frame(width:1)
                    BacklinksDrawer(path:pagePath) {
                        withAnimation(.easeOut(duration:0.18)) { model.showBacklinks = false }
                    }
                    .frame(width:310)
                }
            }
        }
    }
    private func refEntries(for file: VaultEntry) -> [RefDocItem] {
        model.memo("refs:" + file.relativePath) {
            RefDocItem.discover(for:file,in:model.index?.files ?? [])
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
    private func unsupported(_ file: VaultEntry) -> some View { VStack(spacing:18) { Image(systemName:"doc").font(.system(size:48,weight:.ultraLight)).foregroundStyle(Color.acPink); Text(file.name).font(.title2); Text(model.localized("此类文件可在系统默认应用中打开。")).foregroundStyle(.secondary); Button(model.localized("打开文件")) { NSWorkspace.shared.open(file.url) }.buttonStyle(.bordered) }.frame(maxWidth:.infinity,maxHeight:.infinity) }
}

struct TabStrip: View {
    @EnvironmentObject var model: AppModel
    var atWindowEdge = true
    @State private var hoveredID: UUID?
    static let height: CGFloat = 50
    static let gap: CGFloat = 12
    var body: some View {
        GeometryReader { geometry in
            let leading: CGFloat = !atWindowEdge || model.fullScreen ? 16 : 88
            let logoReserve: CGFloat = 46
            let rightReserve: CGFloat = 132
            let count = CGFloat(model.tabs.count)
            let room = max(ChromeTab.minWidth,geometry.size.width - leading - logoReserve - 24 - rightReserve)
            let width = model.tabs.isEmpty ? 0 : min(ChromeTab.maxWidth,max(ChromeTab.minWidth,(room + (count - 1) * ChromeTab.overlap) / count))
            let activeID: UUID? = model.selected != nil && !model.showingTrash && !model.showingMarket ? model.activeTabID : nil
            HStack(alignment:.bottom,spacing:0) {
                Button {
                    model.splitFocused = false
                    if let id = model.activeModuleID { model.showModuleHome(id) } else { model.goHome() }
                } label: {
                    BrandMark(size:26,style:model.iconStyle)
                        .frame(width:34,height:34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("ACdian")
                .padding(.trailing,12)
                .frame(maxHeight:.infinity,alignment:.center)
                HStack(alignment:.bottom,spacing:-ChromeTab.overlap) {
                    ForEach(Array(model.tabs.enumerated()),id:\.element.id) { i, tab in
                        let previous: UUID? = i > 0 ? model.tabs[i-1].id : nil
                        let separator = i > 0 && tab.id != activeID && tab.id != hoveredID && previous != activeID && previous != hoveredID
                        TabButton(tab:tab,active:tab.id == activeID,dimmed:model.splitEntry != nil && model.splitFocused,separator:separator,width:width,hovered:$hoveredID)
                            .zIndex(tab.id == activeID ? 2 : tab.id == hoveredID ? 1 : 0)
                    }
                }
                Spacer(minLength:16)
                HStack(spacing:4) {
                    BookLibraryButton().frame(width:32,height:32)
                    StickerLibraryButton().frame(width:32,height:32)
                    SettingsButton().frame(width:32,height:32)
                }
                .padding(.trailing,20)
                .frame(maxHeight:.infinity,alignment:.center)
            }.padding(.leading,leading).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
        }.background(Color.adaptive(dark:NSColor.white.withAlphaComponent(0.025),light:NSColor.black.withAlphaComponent(0.028))).contentShape(Rectangle()).clipped()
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
    static let height: CGFloat = 38
    static let flare: CGFloat = 8
    static let overlap: CGFloat = flare * 2
    static let maxWidth: CGFloat = 256
    static let minWidth: CGFloat = 64
    static let newTabWidth: CGFloat = 30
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
        let showClose = active || hovering || width >= 120
        HStack(spacing:8) {
            Image(systemName:symbol).font(.system(size:12)).frame(width:16,height:16)
                .foregroundStyle(active && !dimmed ? accent : Color.secondary.opacity(0.8))
            TaggedTitle(name:title,size:12.5).truncationMode(.tail).frame(maxWidth:.infinity,alignment:.leading)
            if showClose {
                Button(action:close) { Image(systemName:"xmark").font(.system(size:9,weight:.bold)).frame(width:18,height:18).background(closeHovering ? Color.primary.opacity(0.12) : .clear,in:Circle()).contentShape(Circle()) }
                    .buttonStyle(.plain).onHover { closeHovering = $0 }.accessibilityLabel(closeLabel)
            }
        }
        .foregroundStyle(active && !dimmed ? Color.primary : Color.secondary)
        .padding(.leading,Self.flare + 10).padding(.trailing,Self.flare + 6)
        .frame(width:width,height:Self.height)
        .background {
            if hovering && !active { RoundedRectangle(cornerRadius:6,style:.continuous).fill(Color.wash).padding(.horizontal,Self.flare).padding(.vertical,4) }
        }
        .overlay(alignment:.bottom) {
            if active { Rectangle().fill(dimmed ? Color.secondary.opacity(0.25) : accent.opacity(0.42)).frame(height:1).padding(.horizontal,Self.flare + 12) }
        }
        .overlay(alignment:.leading) { if separator { Rectangle().fill(Color.primary.opacity(0.12)).frame(width:1,height:14).offset(x:Self.flare - 0.5) } }
        .contentShape(Rectangle())
    }
}
struct TaggedTitle: View {
    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    var body: some View {
        let parts = AppModel.titleTags(name)
        HStack(spacing:5) {
            ForEach(parts.tags,id:\.self) { tag in
                Text(tag).font(.system(size:size*0.78,weight:.medium)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    .padding(.horizontal,5).frame(height:size+3)
                    .background(Color.wash,in:Capsule())
                    .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.18),lineWidth:0.5))
            }
            if !parts.title.isEmpty || parts.tags.isEmpty { Text(parts.tags.isEmpty ? name : parts.title).font(.system(size:size,weight:weight)).lineLimit(1) }
        }
    }
}
struct DraftTitleView: View {
    @ObservedObject var model: AppModel
    var side: CGFloat = 58
    var left: CGFloat = 0
    @FocusState private var titleFocused: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            TextField("",text:$model.draftTitle,prompt:Text("New Page").foregroundColor(Color.primary.opacity(0.25)))
                .textFieldStyle(.plain)
                .font(.system(size:model.fontSize * 2.125,weight:.bold,design:.serif))
                .foregroundStyle(Color.ink)
                .focused($titleFocused)
                .accessibilityLabel("New Page")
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
    var body: some View {
        let key = model.activeModule?.id ?? "launcher"
        ZStack {
            if let module = model.activeModule {
                if module.kind == .attachments { AttachmentsView(module:module).id(key).transition(.opacity) }
                else if module.kind == .books { BookLibraryPage().id(key).transition(.opacity) }
                else if let home = module.home, home.hasSuffix("." + ComponentStore.fileExtension), let file = model.index?.files.first(where: { $0.relativePath == home }) { ComponentPage(file:file).id(file.id).transition(.opacity) }
                else { ModuleHomeView(module:module).id(key).transition(.opacity) }
            } else { LauncherView().id(key).transition(.opacity) }
        }
        .animation(ACMotion.silk,value:key)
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
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.firstTextBaseline) {
                Text(model.localized("垃圾桶")).font(.system(size:28,weight:.bold))
                Spacer()
                if !model.trashEntries.isEmpty {
                    Button(role:.destructive) { model.confirmEmptyTrash() } label: { Label(model.localized("清空垃圾桶…"),systemImage:"trash.slash") }
                        .buttonStyle(.bordered).accessibilityIdentifier("emptyTrash")
                }
            }
            Text(model.localized("删除的文件会保留 15 天，之后自动彻底删除。"))
                .font(.system(size:12)).foregroundStyle(.secondary)
            if model.trashEntries.isEmpty {
                VStack(spacing:14) {
                    Image(systemName:"trash").font(.system(size:38,weight:.ultraLight)).foregroundStyle(.tertiary)
                    Text(model.localized("垃圾桶是空的")).font(.system(size:13)).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                BookScrollView(accent:model.accentColor,inset:16,trailing:6) {
                    LazyVStack(spacing:8) {
                        ForEach(model.trashEntries) { entry in
                            HStack(spacing:13) {
                                Image(systemName:entry.isDirectory ? "folder" : "doc.text").font(.system(size:21)).foregroundStyle(Color.acPink).frame(width:28)
                                VStack(alignment:.leading,spacing:5) {
                                    Text(entry.name).font(.system(size:13,weight:.medium)).lineLimit(1)
                                    Text(entry.originalRelativePath).font(.system(size:11)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                                    HStack(spacing:12) {
                                        Text(model.localized("删除于 %@",model.language.modifiedDate(entry.deletedAt)))
                                        Text(model.language.remainingTrashDays(model.trashDaysRemaining(entry)))
                                    }.font(.system(size:11)).foregroundStyle(.secondary)
                                }
                                Spacer(minLength:12)
                                Button(model.localized("恢复")) { model.restoreFromTrash(entry) }.buttonStyle(.bordered)
                                    .accessibilityIdentifier("restore-\(entry.id.uuidString)")
                            }.padding(15).background(Color.wash,in:RoundedRectangle(cornerRadius:9))
                            .contextMenu {
                                Button(model.localized("恢复")) { model.restoreFromTrash(entry) }
                                Divider()
                                Button(model.localized("清空垃圾桶…"),role:.destructive) { model.confirmEmptyTrash() }
                            }
                        }
                    }.padding(.top,7)
                }
            }
        }.padding(32).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Color.canvas)
    }
}

struct SettingsButton: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @State private var hovering = false
    var body: some View {
        Button { openSettings() } label: {
            Image(systemName:"gearshape")
                .font(.system(size:15.5,weight:.medium))
                .frame(width:32,height:32)
                .background(hovering ? Color.wash : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(hovering ? Color.primary : Color.secondary)
        .onHover { hovering = $0 }
        .help(model.localized("设置") + " ⌘,").accessibilityLabel(model.localized("设置")).accessibilityIdentifier("settingsButton")
    }
}
struct SettingsPanel: View {
    enum Section: String, CaseIterable, Identifiable {
        case general, ai, storage, shortcuts
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .ai: return "sparkles"
            case .storage: return "icloud"
            case .shortcuts: return "command"
            }
        }
        var label: String {
            switch self {
            case .general: return "通用"
            case .ai: return "AI"
            case .storage: return "存储与同步"
            case .shortcuts: return "快捷键"
            }
        }
    }
    @EnvironmentObject var model: AppModel
    let onClose: () -> Void
    var showCloseButton = true
    @State private var section: Section = .general
    @State private var confirmingMove = false
    @State private var apiKey = ""
    @State private var testingAI = false
    @State private var aiTestNote: String?
    @State private var aiTestOK = false
    @State private var promptsExpanded = false
    @State private var selectedScenario: AIScenario = .comment
    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                VStack(alignment:.leading,spacing:4) {
                    Text("ACDIAN")
                        .font(.system(size:9,weight:.medium))
                        .tracking(2.2)
                        .foregroundStyle(Color.secondary.opacity(0.5))
                    Text(model.localized("设置"))
                        .font(.editorial(19,weight:.semibold))
                        .foregroundStyle(Color.ink)
                }
                .padding(.horizontal,18)
                .padding(.top,22)
                .padding(.bottom,18)
                VStack(alignment:.leading,spacing:3) {
                    ForEach(Section.allCases) { item in
                        let active = section == item
                        Button { withAnimation(ACMotion.gentle) { section = item } } label: {
                            HStack(spacing:9) {
                                Image(systemName:item.icon)
                                    .font(.system(size:12,weight:.medium))
                                    .foregroundStyle(active ? Color.acPink : Color.secondary.opacity(0.75))
                                    .frame(width:16)
                                Text(model.localized(item.label))
                                    .font(.system(size:13,weight:active ? .medium : .regular))
                                    .foregroundStyle(active ? Color.ink : Color.secondary)
                                Spacer(minLength:0)
                            }
                            .padding(.horizontal,10)
                            .padding(.vertical,7.5)
                            .background(active ? Color.acPink.opacity(0.10) : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal,10)
                Spacer()
                Text("ACdian")
                    .font(.editorial(11.5))
                    .foregroundStyle(Color.secondary.opacity(0.45))
                    .padding(.horizontal,20)
                    .padding(.bottom,16)
            }
            .frame(width:176)
            .background(Color.primary.opacity(0.02))
            Rectangle().fill(Color.faint).frame(width:1)
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    Text(model.localized(section.label))
                        .font(.editorial(20,weight:.semibold))
                        .foregroundStyle(Color.ink)
                    Spacer()
                    if showCloseButton {
                        Button(action:onClose) {
                            Image(systemName:"xmark")
                                .font(.system(size:11,weight:.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width:26,height:26)
                                .background(Color.wash,in:Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Esc")
                    }
                }
                .padding(.horizontal,26)
                .padding(.top,20)
                .padding(.bottom,14)
                Rectangle().fill(Color.faint).frame(height:1)
                BookScrollView(accent:.acPink,inset:14,trailing:4) {
                    VStack(alignment:.leading,spacing:22) {
                        switch section {
                        case .general: generalSection
                        case .ai: aiSection
                        case .storage: storageSection
                        case .shortcuts: shortcutsSection
                        }
                    }
                    .padding(26)
                    .id(section.id)
                    .transition(.opacity)
                    .animation(ACMotion.gentle,value:section)
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }
        .tint(.acPink)
        .onAppear { apiKey = AIKeychain.load() }
        .alert(model.localized("移动页面到 iCloud？"),isPresented:$confirmingMove) {
            Button(model.localized("移动")) { model.movePagesToICloud() }
            Button(model.localized("取消"),role:.cancel) {}
        } message: { Text(model.localized("把所有页面复制到 iCloud 云盘，校验每个文件后改用 iCloud 里的这份。原文件夹保持不动，作为备份。")) }
    }
    @ViewBuilder private var generalSection: some View {
        settingBlock(title:"外观") {
            SettingsSegments(options:AppAppearance.allCases,selection:model.appearance,title:{ model.localized($0.title) }) { model.appearance = $0 }
        }
        settingBlock(title:"语言") {
            SettingsSegments(options:AppLanguage.allCases,selection:model.language,title:\.name) { AppDelegate.switchLanguage(to:$0,model:model) }
        }
        settingBlock(title:"图标") {
            HStack(spacing:14) {
                ForEach(AppIconStyle.allCases) { style in
                    let selected = model.iconStyle == style
                    Button { model.iconStyle = style } label: {
                        VStack(spacing:6) {
                            BrandMark(size:42,style:style).padding(3)
                                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(selected ? Color.acPink : Color.faint,lineWidth:selected ? 2 : 1))
                            Text(model.localized(style.title)).font(.system(size:11)).foregroundStyle(selected ? Color.acPink : .secondary)
                        }
                    }.buttonStyle(.plain)
                    .accessibilityLabel(model.localized(style.title)).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
    @ViewBuilder private var aiSection: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:6) {
                Circle().fill(model.aiKeyConfigured ? Color.green : Color.secondary.opacity(0.35)).frame(width:6.5,height:6.5)
                Text(model.localized(model.aiKeyConfigured ? "已安全存入本机" : "未配置 API Key")).font(.system(size:12)).foregroundStyle(.secondary)
                Spacer()
                if model.aiKeyConfigured {
                    Button(model.localized(testingAI ? "测试中…" : "测试连接")) { runAITest() }
                        .buttonStyle(.plain).font(.system(size:12,weight:.medium)).foregroundStyle(Color.acPink).disabled(testingAI)
                    Button(model.localized("清除")) { apiKey = ""; aiTestNote = nil; model.saveAIKey("") }
                        .buttonStyle(.plain).font(.system(size:12)).foregroundStyle(.secondary)
                }
            }
            settingBlock(title:"API Key") {
                SecureField("sk-...",text:$apiKey)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size:12.5))
                    .onChange(of:apiKey) { _, value in aiTestNote = nil; model.saveAIKey(value) }
            }
            HStack(spacing:12) {
                settingBlock(title:"模型") {
                    TextField("deepseek-flash",text:$model.aiModel)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size:12.5))
                }
                settingBlock(title:"接口地址") {
                    TextField("https://api.deepseek.com",text:$model.aiBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size:12.5))
                }
            }
            DisclosureGroup(isExpanded:$promptsExpanded) {
                VStack(alignment:.leading,spacing:10) {
                    Picker("",selection:$selectedScenario) {
                        ForEach(AIScenario.allCases) { item in
                            Text(model.localized(item.title)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    HStack(spacing:8) {
                        Text(model.localized(selectedScenario.subtitle))
                            .font(.system(size:11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if model.isCustomPrompt(for:selectedScenario) {
                            Button(model.localized("恢复默认")) { model.resetPrompt(for:selectedScenario) }
                                .buttonStyle(.plain)
                                .font(.system(size:11.5,weight:.medium))
                                .foregroundStyle(Color.acPink)
                        }
                    }
                    TextEditor(text:model.promptBinding(for:selectedScenario))
                        .font(.system(size:12))
                        .frame(height:96)
                        .padding(4)
                        .background(Color.wash,in:RoundedRectangle(cornerRadius:6,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:6,style:.continuous).strokeBorder(Color.faint,lineWidth:1))
                }
                .padding(.top,8)
            } label: {
                HStack(spacing:8) {
                    Text(model.localized("场景 Prompt"))
                        .font(.system(size:12.5,weight:.medium))
                        .foregroundStyle(Color.ink)
                    Spacer()
                    let customCount = model.customPromptCount
                    Text(customCount > 0 ? model.localized("已自定义 %@ 项",model.language.number(customCount)) : model.localized("%@ 个场景",model.language.number(AIScenario.allCases.count)))
                        .font(.system(size:11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .background(Color.wash,in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.faint,lineWidth:1))
            if let note = aiTestNote {
                Text(note).font(.system(size:12)).foregroundStyle(aiTestOK ? Color.green : Color.acPink).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    @ViewBuilder private var storageSection: some View {
        if model.canMoveToICloud || model.movingToICloud {
            settingBlock(title:"iCloud") {
                VStack(alignment:.leading,spacing:10) {
                    Text(model.localized("把所有页面复制到 iCloud 云盘，校验每个文件后改用 iCloud 里的这份。原文件夹保持不动，作为备份。")).font(.system(size:12.5)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    if model.movingToICloud { HStack(spacing:6) { ProgressView().controlSize(.small); Text(model.localized("正在复制到 iCloud…")).font(.system(size:12)) } }
                    else { Button(model.localized("移到 iCloud")) { confirmingMove = true }.buttonStyle(.bordered) }
                }
            }
        }
        if let backup = model.pagesBackupPath {
            settingBlock(title:"iCloud") {
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:6) {
                        Circle().fill(Color.green).frame(width:6.5,height:6.5)
                        Text(model.localized("已启用")).font(.system(size:12.5,weight:.medium))
                    }
                    Text(model.localized("原文件夹保留在：")).font(.system(size:12)).foregroundStyle(.secondary)
                    Text(backup).font(.system(size:12,design:.monospaced)).textSelection(.enabled).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
    @ViewBuilder private var shortcutsSection: some View {
        VStack(alignment:.leading,spacing:0) {
            shortcutRow(model.localized("命令面板与全局搜索"),"⌘ P")
            shortcutRow(model.localized("新建页面"),"⌘ N")
            shortcutRow(model.localized("打开设置"),"⌘ ,")
            shortcutRow(model.localized("添加批注"),"⌘ L")
            shortcutRow(model.localized("问 DeepSeek"),"⌘ E")
            shortcutRow(model.localized("沉浸阅读模式"),"⇧ ⌘ \\")
            shortcutRow(model.localized("反向链接"),"⇧ ⌘ B")
            shortcutRow(model.localized("行内代码"),"⇧ ⌘ E")
        }
    }
    private func shortcutRow(_ label: String, _ keys: String) -> some View {
        VStack(spacing:0) {
            HStack {
                Text(label).font(.system(size:13)).foregroundStyle(Color.ink.opacity(0.88))
                Spacer()
                Text(keys)
                    .font(.system(size:11.5,weight:.medium,design:.monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal,8)
                    .padding(.vertical,3)
                    .background(Color.wash,in:RoundedRectangle(cornerRadius:5,style:.continuous))
            }
            .padding(.vertical,8)
            Rectangle().fill(Color.faint).frame(height:1)
        }
    }
    private func settingBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text(model.localized(title))
                .font(.system(size:12,weight:.medium))
                .foregroundStyle(.secondary)
            content()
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
        HStack(spacing:3) {
            ForEach(options) { option in
                let selected = option == selection
                Button { if !selected { choose(option) } } label: {
                    Text(title(option)).font(.system(size:12,weight:selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal,4)
                        .frame(maxWidth:.infinity).padding(.vertical,6)
                        .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.75))
                        .background(selected ? accent : .clear,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(3).background(Color.wash,in:RoundedRectangle(cornerRadius:9,style:.continuous)).overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(Color.faint))
    }
}

struct FloatingOutline: View {
    @ObservedObject var model: AppModel
    let title: String
    let onLeft: Bool
    var leading: CGFloat = 12
    let height: CGFloat
    @State private var open = false
    private var rows: Int { model.headings.count + 1 }
    var body: some View {
        let railHeight = CGFloat(min(rows,48)) * 10.5 + 18
        let panelHeight = min(max(120,height - 96),CGFloat(rows) * 32 + 14)
        OutlineFloat(model:model,title:title,onLeft:onLeft,maxHeight:panelHeight,open:$open)
            .frame(width:open ? 256 : 36,height:open ? panelHeight : railHeight)
            .padding(onLeft ? .leading : .trailing,onLeft ? leading : 12).padding(.top,58)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:onLeft ? .topLeading : .topTrailing)
            .allowsHitTesting(true)
    }
}
struct OutlineFloat: View {
    @ObservedObject var model: AppModel
    let title: String
    let onLeft: Bool
    let maxHeight: CGFloat
    @Binding var open: Bool
    @State private var hovered: Int?
    @State private var closing: Task<Void,Never>?
    private struct Row { let index: Int; let title: String; let level: Int }
    private var rows: [Row] { [Row(index:-1,title:title.isEmpty ? "New Page" : title,level:1)] + model.headings.enumerated().map { Row(index:$0.offset,title:$0.element.title,level:$0.element.level + 1) } }
    var body: some View {
        Group { if open { panel } else { rail } }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:onLeft ? .topLeading : .topTrailing)
            .onHover(perform:hover)
    }
    private var rail: some View {
        VStack(alignment:onLeft ? .leading : .trailing,spacing:8) {
            ForEach(Array(rows.prefix(48).enumerated()),id:\.offset) { _,row in
                Capsule().fill(row.index == model.activeHeading ? model.accentColor : Color.secondary.opacity(0.45))
                    .frame(width:row.level <= 1 ? 20 : row.level == 2 ? 15 : row.level == 3 ? 11 : 8,height:2.5)
            }
        }
        .padding(8).contentShape(Rectangle())
        .accessibilityElement(children:.ignore).accessibilityLabel(model.localized("文章目录"))
    }
    private var panel: some View {
        BookScrollView(accent:model.accentColor,inset:10,trailing:2) {
            VStack(alignment:.leading,spacing:2) {
                ForEach(rows,id:\.index) { row in
                    let active = row.index == model.activeHeading
                    Button { model.anchor = row.index < 0 ? "#" : "#heading-index:\(row.index)"; model.activeHeading = row.index } label: {
                        HStack(spacing:10) {
                            Capsule().fill(active ? model.accentColor : Color.secondary.opacity(0.45)).frame(width:active ? 12 : 8,height:1.8)
                            Text(row.title).font(.editorial(13,weight:active ? .semibold : .regular)).foregroundStyle(active ? model.accentColor : Color.ink.opacity(0.78)).lineLimit(1).truncationMode(.tail)
                        }
                        .padding(.leading,8 + CGFloat(max(0,row.level - 2)) * 12).padding(.trailing,12).padding(.vertical,5.5)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .background(RoundedRectangle(cornerRadius:6,style:.continuous).fill(hovered == row.index ? Color.wash : .clear))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).onHover { hovered = $0 ? row.index : (hovered == row.index ? nil : hovered) }
                }
            }.padding(6)
        }
        .frame(width:240).frame(maxHeight:maxHeight)
        .background(PaperSurface().clipShape(RoundedRectangle(cornerRadius:12,style:.continuous)))
        .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(Color.faint,lineWidth:1))
        .shadow(color:.black.opacity(0.18),radius:14,y:6)
        .padding(.horizontal,8)
    }
    private func hover(_ inside: Bool) {
        closing?.cancel()
        if inside { if !open { withAnimation(.easeOut(duration:0.12)) { open = true } } }
        else { closing = Task { @MainActor in try? await Task.sleep(nanoseconds:220_000_000); guard !Task.isCancelled else { return }; withAnimation(.easeIn(duration:0.12)) { open = false; hovered = nil } } }
    }
}
struct OutlineRail: View {
    @ObservedObject var model: AppModel
    let title: String
    let textLeft: CGFloat
    let top: CGFloat
    let height: CGFloat
    var startsOpen = false
    @State private var open = false
    @State private var hovered: Int?
    @State private var closing: Task<Void,Never>?
    static let railWidth: CGFloat = 20
    static func railLeft(_ textLeft: CGFloat) -> CGFloat { max(4,textLeft - railWidth - 60) }
    static let railDrop: CGFloat = 24
    private struct Row { let index: Int; let title: String; let level: Int }
    private var rows: [Row] { [Row(index:-1,title:title.isEmpty ? "New Page" : title,level:1)] + model.headings.enumerated().map { Row(index:$0.offset,title:$0.element.title,level:$0.element.level + 1) } }
    var body: some View {
        let left = Self.railLeft(textLeft)
        ZStack(alignment:.topLeading) {
            rail.padding(.leading,left - 6).padding(.top,top + Self.railDrop - 6)
            if open {
                panel.padding(.leading,max(4,left - 14)).padding(.top,max(4,top + Self.railDrop - 14))
                    .transition(.opacity)
            }
        }.onAppear { if startsOpen { open = true } }
    }
    private var rail: some View {
        VStack(alignment:.leading,spacing:8) {
            ForEach(Array(rows.prefix(48).enumerated()),id:\.offset) { _,row in
                Capsule().fill(row.index == model.activeHeading ? model.accentColor : Color.secondary.opacity(0.45))
                    .frame(width:row.level <= 1 ? Self.railWidth : row.level == 2 ? 15 : row.level == 3 ? 11 : 8,height:2.5)
            }
        }
        .padding(6).contentShape(Rectangle())
        .onHover(perform:hover)
        .accessibilityElement(children:.ignore).accessibilityLabel(model.localized("文章目录"))
    }
    private var panel: some View {
        BookScrollView(accent:model.accentColor,inset:10,trailing:2) {
            VStack(alignment:.leading,spacing:2) {
                ForEach(rows,id:\.index) { row in
                    let active = row.index == model.activeHeading
                    Button { model.anchor = row.index < 0 ? "#" : "#heading-index:\(row.index)"; model.activeHeading = row.index } label: {
                        HStack(spacing:12) {
                            Capsule().fill(active ? model.accentColor : Color.secondary.opacity(0.6)).frame(width:14,height:2.5)
                            Text(row.title).font(.system(size:14,weight:active ? .semibold : .regular)).foregroundStyle(active ? Color.primary : Color.primary.opacity(0.85)).lineLimit(1).truncationMode(.tail)
                        }
                        .padding(.leading,8 + CGFloat(max(0,row.level - 2)) * 14).padding(.trailing,12).padding(.vertical,6)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .background(RoundedRectangle(cornerRadius:7).fill(hovered == row.index ? Color.primary.opacity(0.08) : .clear))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).onHover { hovered = $0 ? row.index : (hovered == row.index ? nil : hovered) }
                }
            }.padding(6)
        }
        .frame(width:260).frame(maxHeight:max(120,min(height - max(4,top + Self.railDrop - 14) - 12,CGFloat(rows.count) * 32 + 14)))
        .fixedSize(horizontal:false,vertical:true)
        .background(RoundedRectangle(cornerRadius:12).fill(Color.rail).overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.faint,lineWidth:1)).shadow(color:.black.opacity(0.28),radius:16,y:6))
        .onHover(perform:hover)
    }
    private func hover(_ inside: Bool) {
        closing?.cancel()
        if inside { if !open { withAnimation(.easeOut(duration:0.12)) { open = true } } }
        else { closing = Task { @MainActor in try? await Task.sleep(nanoseconds:220_000_000); guard !Task.isCancelled else { return }; withAnimation(.easeIn(duration:0.12)) { open = false; hovered = nil } } }
    }
}
