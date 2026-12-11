import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Color {
    static let acPink = Color(.sRGB,red:217.0/255,green:59.0/255,blue:134.0/255,opacity:1)
    static func adaptive(dark: NSColor, light: NSColor) -> Color { Color(nsColor:NSColor(name:nil) { $0.bestMatch(from:[.darkAqua,.aqua]) == .aqua ? light : dark }) }
    static let canvas = adaptive(dark:NSColor(red:0.065,green:0.065,blue:0.078,alpha:1),light:NSColor(red:0.973,green:0.961,blue:0.933,alpha:1))
    static let rail = adaptive(dark:NSColor(red:0.088,green:0.088,blue:0.104,alpha:1),light:NSColor(red:0.945,green:0.933,blue:0.906,alpha:1))
    static let faint = adaptive(dark:NSColor.white.withAlphaComponent(0.07),light:NSColor.black.withAlphaComponent(0.08))
    static let ink = adaptive(dark:NSColor(red:0.96,green:0.95,blue:0.97,alpha:1),light:NSColor(red:0.09,green:0.086,blue:0.106,alpha:1))
    static let wash = adaptive(dark:NSColor.white.withAlphaComponent(0.045),light:NSColor.black.withAlphaComponent(0.04))
}
extension Font {
    static func editorial(_ size: CGFloat, weight: NSFont.Weight = .regular) -> Font {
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
        return Font(NSFont(descriptor:desc,size:size) ?? base)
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
    private static let tile: NSImage = {
        let size = 160
        var bytes = [UInt8](repeating:0,count:size * size * 4)
        var seed: UInt32 = 0x51A7F3C9
        for i in 0..<(size * size) {
            seed = seed &* 1664525 &+ 1013904223
            let a1 = Int((seed >> 24) & 0xFF)
            seed = seed &* 1664525 &+ 1013904223
            let a2 = Int((seed >> 24) & 0xFF)
            let alpha = ((a1 + a2) / 2) * 165 / 255
            let o = i * 4
            bytes[o] = UInt8(94 * alpha / 255)
            bytes[o + 1] = UInt8(82 * alpha / 255)
            bytes[o + 2] = UInt8(66 * alpha / 255)
            bytes[o + 3] = UInt8(alpha)
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data:&bytes,width:size,height:size,bitsPerComponent:8,bytesPerRow:size * 4,space:colorSpace,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage() else { return NSImage(size:NSSize(width:size,height:size)) }
        return NSImage(cgImage:cg,size:NSSize(width:size,height:size))
    }()
    var body: some View {
        ZStack {
            Color.canvas
            Image(nsImage:Self.tile)
                .resizable(resizingMode:.tile)
                .opacity(colorScheme == .dark ? 0.06 : 0.09)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
final class BookScrollState: ObservableObject {
    @Published var fraction: CGFloat = 0
    @Published var visibleRatio: CGFloat = 1
    weak var scrollView: NSScrollView?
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
    final class ObserverView: NSView {
        weak var state: BookScrollState?
        private weak var observedScroll: NSScrollView?
        private var boundsToken: NSObjectProtocol?
        private var frameToken: NSObjectProtocol?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attachIfNeeded()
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
                sv.hasVerticalScroller = false
                sv.hasHorizontalScroller = false
                updateMetrics(sv)
                return
            }
            detach()
            observedScroll = sv
            state?.scrollView = sv
            sv.hasVerticalScroller = false
            sv.hasHorizontalScroller = false
            sv.verticalScroller?.isHidden = true
            sv.horizontalScroller?.isHidden = true
            sv.contentView.postsBoundsChangedNotifications = true
            boundsToken = NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:sv.contentView,queue:.main) { [weak self, weak sv] _ in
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
        private func updateMetrics(_ sv: NSScrollView) {
            guard let doc = sv.documentView else { return }
            let docH = doc.bounds.height
            let visH = sv.contentView.bounds.height
            guard docH > 1, visH > 1 else { return }
            let ratio = min(1,visH / docH)
            let maxOff = max(0,docH - visH)
            let off = sv.contentView.bounds.origin.y
            let frac = maxOff > 1 ? min(1,max(0,off / maxOff)) : 0
            DispatchQueue.main.async { [weak self] in
                guard let s = self?.state else { return }
                if abs(s.visibleRatio - ratio) > 0.002 { s.visibleRatio = ratio }
                if abs(s.fraction - frac) > 0.001 { s.fraction = frac }
            }
        }
        private func detach() {
            if let t = boundsToken { NotificationCenter.default.removeObserver(t) }
            if let t = frameToken { NotificationCenter.default.removeObserver(t) }
            boundsToken = nil; frameToken = nil; observedScroll = nil
        }
        deinit { detach() }
    }
}
struct BookOrnamentScrollbar: View {
    @ObservedObject var state: BookScrollState
    let accent: Color
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        if state.visibleRatio < 0.995 {
            GeometryReader { geo in
                let pad: CGFloat = 18
                let trackH = max(40,geo.size.height - pad * 2)
                let thumbH = min(trackH * 0.75,max(42,trackH * state.visibleRatio))
                let travel = max(0,trackH - thumbH)
                let topY = pad + state.fraction * travel
                let lit = hovering || dragging
                ZStack(alignment:.top) {
                    VStack(spacing:0) {
                        ornamentDiamond(size:3.5,color:Color.ink.opacity(lit ? 0.24 : 0.13))
                        Rectangle()
                            .fill(Color.ink.opacity(lit ? 0.14 : 0.08))
                            .frame(width:0.8)
                            .frame(maxHeight:.infinity)
                        ornamentDiamond(size:3.5,color:Color.ink.opacity(lit ? 0.24 : 0.13))
                    }
                    .frame(height:trackH)
                    .offset(y:pad)
                    VStack(spacing:3) {
                        Circle()
                            .fill(accent.opacity(lit ? 0.72 : 0.36))
                            .frame(width:2.5,height:2.5)
                        Rectangle()
                            .fill(accent.opacity(lit ? 0.78 : 0.42))
                            .frame(width:1.4)
                            .frame(maxHeight:.infinity)
                        ornamentDiamond(size:lit ? 5.5 : 4.5,color:accent.opacity(lit ? 0.92 : 0.52))
                        Rectangle()
                            .fill(accent.opacity(lit ? 0.78 : 0.42))
                            .frame(width:1.4)
                            .frame(maxHeight:.infinity)
                        Circle()
                            .fill(accent.opacity(lit ? 0.72 : 0.36))
                            .frame(width:2.5,height:2.5)
                    }
                    .frame(width:12,height:thumbH)
                    .offset(y:topY)
                }
                .frame(width:14,height:geo.size.height)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .gesture(DragGesture(minimumDistance:0).onChanged { value in
                    dragging = true
                    let target = travel > 0 ? (value.location.y - pad - thumbH / 2) / travel : 0
                    state.scrollTo(fraction:min(1,max(0,target)))
                }.onEnded { _ in dragging = false })
                .animation(ACMotion.gentle,value:lit)
            }
            .frame(width:14)
            .padding(.trailing,6)
        }
    }

    private func ornamentDiamond(size: CGFloat, color: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(width:size,height:size)
            .rotationEffect(.degrees(45))
    }
}
extension View {
    func trackBookScroll(_ state: BookScrollState) -> some View {
        background(BookScrollAttach(state:state).allowsHitTesting(false))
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
    private var stageKey: String {
        if model.selected != nil, !model.showingTrash, !model.showingMarket { return "page" }
        if model.showingTrash { return "trash" }
        if model.showingMarket { return "market" }
        return "home"
    }
    private var overlayKey: String {
        if model.showingCommands { return "commands" }
        if model.showingJump { return "jump" }
        if model.showingSearch { return "search" }
        if model.aiSummaryTitle != nil { return "ai" }
        if model.showingSettings { return "settings" }
        return "none"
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
            if !model.focusMode {
                Rectangle().fill(Color.faint).frame(height:1).opacity(model.chromeOpacity)
                statusBar
                    .opacity(model.chromeOpacity)
                    .offset(y:(1 - model.chromeOpacity) * 6)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .ignoresSafeArea(.container,edges:.top)
        .overlay(alignment:.leading) {
            if !model.focusMode {
                ModuleWheelOverlay()
            }
        }
        .overlay {
            ZStack {
                if model.showingCommands { CommandPaletteView().transition(.opacity) }
                else if model.showingJump { QuickJumpView().transition(.opacity) }
                else if model.showingSearch { VaultSearchView().transition(.opacity) }
                else if model.aiSummaryTitle != nil { AISummaryOverlay().transition(.opacity) }
                else if model.showingSettings { SettingsOverlay().transition(.opacity) }
            }
            .animation(ACMotion.overlay,value:overlayKey)
        }
        .background(PaperSurface()).tint(model.accentColor)
        .task(id:model.indexGeneration) {
            try? await Task.sleep(nanoseconds:800_000_000)
            let homes = model.moduleHomes
            let files = model.componentInstances.filter { $0.instance.component == .roadmap && homes.contains($0.file.relativePath) }.map(\.file)
            RoadmapHost.prewarm(model,files,appearance:NSApp.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua ? "light" : "dark")
        }
        .environment(\.locale,model.language.locale)
        .frame(minWidth:920,minHeight:620)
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
                if !model.focusMode {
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
                            let layout = Self.outlineLayout(geometry.size.width,shift:centerShift,showOutline:model.showOutline)
                            let width = geometry.size.width
                            let title = model.isDraft ? model.draftTitle : file.url.deletingPathExtension().lastPathComponent
                            ZStack(alignment:.topLeading) {
                                VStack(spacing:0) {
                                    if model.isDraft { DraftTitleView(model:model,side:Self.pageSide(width),left:Self.pageLeft(width,shift:layout.shift,wide:model.widePage)).id(model.editorDocumentID) }
                                    LiveMarkdownEditor(model:model,centerShift:layout.shift,leftEdge:layout.edge,topRightInset:(!showRefDrawer && !refs.isEmpty) ? CGFloat(refs.reduce(0) { $0 + $1.key.count * 8 + 40 } + 12) : 0).frame(maxWidth:.infinity,maxHeight:.infinity)
                                }
                                if model.showOutline && !model.imageViewerOpen && Self.pageLeft(width,shift:layout.shift,wide:model.widePage) + Self.pageSide(width) > 64 {
                                    FloatingOutline(model:model,title:title,onLeft:model.commentTextLeft != nil,height:geometry.size.height)
                                }
                                if !showRefDrawer, !refs.isEmpty {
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
                    else if file.ext == "pdf" { PDFPane(url:file.url,model:model).id(file.id) }
                    else if AppModel.images.contains(file.ext) { ImagePane(url:file.url).id(file.id) }
                    else if AppModel.videos.contains(file.ext) { VideoPane(url:file.url).id(file.id) }
                    else if !model.text.isEmpty { ScrollView { Text(model.text).font(.system(size:13,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(28) } }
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
        RefDocItem.discover(for:file,in:model.index?.files ?? [])
    }
    struct OutlineLayout { var reserve: CGFloat = 0; var shift: CGFloat; var outline: CGFloat?; var edge: CGFloat = 0 }
    static func outlineLayout(_ width: CGFloat, shift: CGFloat, showOutline: Bool, push: Bool = true) -> OutlineLayout {
        OutlineLayout(shift:shift,outline:nil,edge:pageSide(width))
    }
    private var centerShift: CGFloat { 0 }
    static func pageLeft(_ width: CGFloat, shift: CGFloat, wide: Bool = false) -> CGFloat {
        let col: CGFloat = wide ? min(1260,max(0,width - 32)) : 900
        return max(0,((width - col) / 2 - shift).rounded(.down))
    }
    static func pageSide(_ width: CGFloat) -> CGFloat { width > 700 ? 58 : width > 450 ? 28 : 19 }
    private func unsupported(_ file: VaultEntry) -> some View { VStack(spacing:18) { Image(systemName:"doc").font(.system(size:48,weight:.ultraLight)).foregroundStyle(Color.acPink); Text(file.name).font(.title2); Text(model.localized("此类文件可在系统默认应用中打开。")).foregroundStyle(.secondary); Button(model.localized("打开文件")) { NSWorkspace.shared.open(file.url) }.buttonStyle(.bordered) }.frame(maxWidth:.infinity,maxHeight:.infinity) }
    private var statusBar: some View {
        HStack(spacing:7) {
            if model.loading { ProgressView().controlSize(.mini).scaleEffect(0.7) } else { Circle().fill(model.accentColor).frame(width:5,height:5) }
            Text(model.status).lineLimit(1).truncationMode(.middle)
            Spacer()
            if model.selected?.ext == "md" {
                if let pagePath = model.currentPagePath {
                    let count = model.linkedBacklinkCount(for:pagePath)
                    Button {
                        withAnimation(.easeOut(duration:0.18)) { model.showBacklinks.toggle() }
                    } label: {
                        HStack(spacing:3.5) {
                            Image(systemName:"arrow.turn.up.left").font(.system(size:9.5,weight:.semibold))
                            Text("\(count)").monospacedDigit()
                        }
                        .foregroundStyle(model.showBacklinks ? model.accentColor : Color.secondary)
                        .padding(.horizontal,6).padding(.vertical,2)
                        .background(model.showBacklinks ? model.accentColor.opacity(0.14) : Color.clear,in:Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(model.localized("反向链接") + " ⇧⌘B")
                    Text("·").foregroundStyle(.quaternary)
                }
                Text(model.language.characterCount(model.wordCount))
            }
            else if model.selected?.ext == "pdf" { pdfControls.font(.system(size:11)).foregroundStyle(.secondary).buttonStyle(.borderless) }
            else if let file = model.selected, !model.showingTrash { Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName:"folder") }.buttonStyle(.borderless).help(model.localized("在 Finder 中显示")) }
        }.font(.system(size:11)).foregroundStyle(.secondary).padding(.horizontal,20).frame(height:29)
    }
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
            let rightReserve: CGFloat = 60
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
                SettingsButton().frame(width:32,height:32)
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
            .onTapGesture { model.splitFocused = false; model.selectTab(tab.id) }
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
            if active { Rectangle().fill(dimmed ? Color.secondary.opacity(0.35) : accent).frame(height:1.5).padding(.horizontal,Self.flare + 8) }
        }
        .overlay(alignment:.leading) { if separator { Rectangle().fill(Color.primary.opacity(0.12)).frame(width:1,height:14).offset(x:Self.flare - 0.5) } }
        .contentShape(Rectangle())
    }
}
struct ChromeTabShape: Shape {
    var flare: CGFloat = 8
    var radius: CGFloat = 8
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, f = flare, r = radius
        var p = Path()
        p.move(to:CGPoint(x:rect.minX,y:rect.minY + h))
        p.addQuadCurve(to:CGPoint(x:rect.minX + f,y:rect.minY + h - f),control:CGPoint(x:rect.minX + f,y:rect.minY + h))
        p.addLine(to:CGPoint(x:rect.minX + f,y:rect.minY + r))
        p.addQuadCurve(to:CGPoint(x:rect.minX + f + r,y:rect.minY),control:CGPoint(x:rect.minX + f,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.minX + w - f - r,y:rect.minY))
        p.addQuadCurve(to:CGPoint(x:rect.minX + w - f,y:rect.minY + r),control:CGPoint(x:rect.minX + w - f,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.minX + w - f,y:rect.minY + h - f))
        p.addQuadCurve(to:CGPoint(x:rect.minX + w,y:rect.minY + h),control:CGPoint(x:rect.minX + w - f,y:rect.minY + h))
        p.closeSubpath()
        return p
    }
}
struct NewTabButton: View {
    @EnvironmentObject var model: AppModel
    @State private var hovering = false
    var body: some View {
        Button { model.splitFocused = false; model.newPageFromEditor() } label: {
            Image(systemName:"plus").font(.system(size:13,weight:.medium)).frame(width:28,height:28)
                .background(hovering ? Color.primary.opacity(0.08) : .clear,in:Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).onHover { hovering = $0 }
        .help(model.localized("新建页面 ⌘N")).accessibilityLabel(model.localized("新建页面 ⌘N"))
    }
}

struct SidebarResizer: NSViewRepresentable {
    @EnvironmentObject var model: AppModel
    func makeNSView(context: Context) -> SidebarResizeHandle {
        let view = SidebarResizeHandle(); view.model = model
        view.setAccessibilityLabel(model.localized("调整侧栏宽度")); view.setAccessibilityRole(.splitter)
        return view
    }
    func updateNSView(_ view: SidebarResizeHandle, context: Context) { view.model = model }
}
final class SidebarResizeHandle: NSView {
    weak var model: AppModel?
    private var startX: CGFloat = 0
    private var startWidth: Double = 0
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.resizeLeftRight) }
    override func mouseDown(with event: NSEvent) {
        guard let model else { return }
        if event.clickCount == 2 { model.sidebarWidth = AppModel.defaultSidebarWidth; model.storeSidebarWidth(); return }
        startX = event.locationInWindow.x; startWidth = model.sidebarWidth
    }
    override func mouseDragged(with event: NSEvent) {
        guard let model else { return }
        let width = (startWidth + Double(event.locationInWindow.x - startX)).rounded()
        model.sidebarWidth = min(max(width,AppModel.sidebarWidths.lowerBound),AppModel.sidebarWidths.upperBound)
    }
    override func mouseUp(with event: NSEvent) { model?.storeSidebarWidth() }
}
struct SidebarToggle: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Button { withAnimation(.easeInOut(duration:0.18)) { model.showSidebar.toggle() } } label: { Image(systemName:"sidebar.left").font(.system(size:14)).frame(width:24,height:22).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(model.localized("显示或隐藏侧栏") + " ⌃⌘S")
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
        .padding(.horizontal,side).padding(.top,43).padding(.bottom,8)
        .frame(maxWidth:model.widePage ? 1260 : 900,alignment:.leading)
        .padding(.leading,left)
        .frame(maxWidth:.infinity,alignment:.leading)
        .onAppear { titleFocused = true }
    }
}


struct SidebarView: View {
    @EnvironmentObject var model: AppModel
    @State private var rootDropTargeted = false
    @State private var editingModule: ModuleEditorTarget?
    @AppStorage("sidebarListMode") private var listMode = false
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:9) { BrandMark(size:26,style:model.iconStyle); Text("ACdian").font(.system(size:18,weight:.semibold,design:.rounded)).tracking(-0.4); Spacer(); SidebarToggle() }.padding(.leading,18).padding(.trailing,14).frame(height:52)
            ModuleSwitcher(highlighted:rootDropTargeted,edit:{ editingModule = $0 }) {
                if let active = model.activeModule {
                    if active.home != nil {
                        let atHome = model.selected == nil && !model.showingTrash && !model.showingMarket
                        Button { model.showModuleHome(active.id) } label: {
                            Image(systemName:atHome ? "house.fill" : "house")
                                .foregroundStyle(atHome ? Color.acPink : Color.secondary)
                        }
                        .help(model.localized("回到模块首页"))
                    }
                    Button { listMode.toggle() } label: { Image(systemName:listMode ? "list.bullet" : "folder") }.help(model.localized(listMode ? "按文件夹显示" : "按修改时间列出"))
                    Menu {
                        Button { model.newPageFromEditor() } label: { Label(model.localized("新建页面"),systemImage:"doc.badge.plus") }
                        Button { model.newFolder(in:active.folder) } label: { Label(model.localized("新建文件夹"),systemImage:"folder.badge.plus") }
                    } label: {
                        Image(systemName:"plus")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(model.localized("新建"))
                }
            }
            .padding(.horizontal,4).padding(.bottom,4)
            .onDrop(of:SidebarDrops.types,isTargeted:$rootDropTargeted) { providers in
                let target = PageDropTarget(folder:model.activeModule?.folder ?? "")
                model.endSidebarDrop()
                return SidebarDrops.perform(providers,target:target,model:model) { model.movePage($0,to:target) }
            }
            Rectangle().fill(Color.faint).frame(height:1).padding(.horizontal,10).padding(.bottom,4)
            ScrollView {
                ThinScrollBar().frame(width:0,height:0)
                VStack(alignment:.leading,spacing:6) {
                    if model.activeModule != nil { modulePages }
                    else { ModuleDock { editingModule = $0 } }
                }.padding(.horizontal,10).padding(.bottom,20)
            }.scrollIndicators(.never)
            Spacer(minLength:0)
            Rectangle().fill(Color.faint).frame(height:1)
            HStack(spacing:2) {
                SettingsButton().frame(width:30,height:28)
                Spacer()
                SidebarFooterButton(symbol:"trash",title:model.localized("垃圾桶"),active:model.showingTrash) { model.showTrash() }
                    .accessibilityIdentifier("trashButton")
                    .contextMenu { Button(role:.destructive) { model.confirmEmptyTrash() } label: { Label(model.localized("清空垃圾桶…"),systemImage:"trash.slash") }.disabled(model.trashEntries.isEmpty) }
            }.padding(.horizontal,12).padding(.vertical,9)
        }.background(Color.rail)
        .sheet(item:$editingModule) { target in ModuleEditor(target:target).environmentObject(model) }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianSearch"))) { _ in
            model.showingJump = false
            model.showingSearch = false
            model.openCommandPalette()
        }
    }
    private var modulePages: some View {
        VStack(alignment:.leading,spacing:1) {
            if listMode {
                LazyVStack(spacing:1) { ForEach(model.filteredFiles.prefix(500)) { entry in FileRow(entry:entry,indent:0) } }
            } else {
                SidebarTree(entries:model.sidebarEntries)
            }
        }
    }
}
struct SidebarTree: View {
    @EnvironmentObject var model: AppModel
    let entries: [VaultEntry]
    private struct Row: Identifiable { let entry: VaultEntry; let depth: Int; var id: String { entry.relativePath } }
    private func rows() -> [Row] {
        var list: [Row] = []
        let hidden = model.componentHiddenFolders.union(model.moduleHomes)
        func add(_ entries: [VaultEntry], _ depth: Int) {
            for entry in entries where !hidden.contains(entry.relativePath) {
                list.append(Row(entry:entry,depth:depth))
                if entry.isDirectory, model.isExpanded(entry,depth:depth) { add(entry.children ?? [],depth + 1) }
            }
        }
        add(entries,0)
        return list
    }
    var body: some View {
        let _ = model.folderStateRevision
        LazyVStack(spacing:1) { ForEach(rows()) { row in TreeRow(entry:row.entry,depth:row.depth) } }
    }
}
private enum TreeLayout {
    static let step: CGFloat = 16
    static let folderBase: CGFloat = 8
    static func folderLeading(_ depth: Int) -> CGFloat { folderBase + CGFloat(depth) * step }
    static func fileLeading(_ depth: Int) -> CGFloat { depth == 0 ? 10 : CGFloat(depth) * step + 26 }
    static func guideOffset(_ level: Int) -> CGFloat { folderBase + CGFloat(level) * step + 3.5 }
}
private struct IndentGuides: View {
    let depth: Int
    var body: some View {
        if depth > 0 {
            ZStack(alignment:.leading) {
                ForEach(0..<depth,id:\.self) { level in
                    Rectangle().fill(Color.primary.opacity(0.11)).frame(width:1)
                        .offset(x:TreeLayout.guideOffset(level))
                }
            }.allowsHitTesting(false)
        }
    }
}
struct TreeRow: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    let depth: Int
    @State private var hovering = false
    var body: some View {
        let expanded = entry.isDirectory && model.isExpanded(entry,depth:depth)
        if entry.isDirectory, model.renamingPath == entry.relativePath {
            RenameRow(entry:entry,leading:TreeLayout.folderLeading(depth),folder:true,symbol:expanded ? "folder" : "folder.fill",tint:Color.secondary.opacity(0.65)).id(model.renamingSession)
        } else if entry.isDirectory {
            Button { model.setFolderExpanded(entry.relativePath,!expanded) } label: {
                HStack(spacing:4) {
                    Image(systemName:expanded ? "chevron.down" : "chevron.right").font(.system(size:8,weight:.semibold)).foregroundStyle(Color.secondary.opacity(expanded ? 0.72 : 0.45)).frame(width:8)
                    Image(systemName:expanded ? "folder" : "folder.fill").font(.system(size:11.5)).foregroundStyle(Color.secondary.opacity(expanded ? 0.78 : 0.6)).frame(width:13)
                    Text(entry.name).font(.system(size:12.5,weight:.medium)).lineLimit(1)
                    Spacer(minLength:0)
                }
                .foregroundStyle(expanded ? Color.primary.opacity(0.84) : Color.secondary)
                .padding(.leading,TreeLayout.folderLeading(depth)).padding(.trailing,8).frame(height:27)
                .background(hovering ? Color.wash : .clear,in:RoundedRectangle(cornerRadius:5))
                .overlay(alignment:.leading) { IndentGuides(depth:depth) }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            .onHover { hovering = $0 }
            .simultaneousGesture(TapGesture(count:2).onEnded { model.startRenaming(entry) })
            .contextMenu {
                Button { if model.newFolder(near:entry) != nil { model.setFolderExpanded(entry.relativePath,true) } } label: { Label(model.localized("新建文件夹"),systemImage:"folder.badge.plus") }
                Button { model.startRenaming(entry) } label: { Label(model.localized("重命名"),systemImage:"pencil") }
                MoveToMenu(entry:entry)
                Divider()
                Button(role:.destructive) { model.delete(entry) } label: { Label(model.localized("删除"),systemImage:"trash") }
            }
            .sidebarDropIndicator(entry.relativePath,drag:model.drag)
            .onDrag { model.draggingPath = entry.relativePath; return NSItemProvider(object:entry.relativePath as NSString) }
            .onDrop(of:SidebarDrops.types,delegate:SidebarDropDelegate(model:model,entry:entry,height:27) { model.setFolderExpanded(entry.relativePath,true) })
        } else { FileRow(entry:entry,indent:depth) }
    }
}
struct HomeArea: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let key = model.activeModule?.id ?? "launcher"
        ZStack {
            if let module = model.activeModule {
                if module.kind == .attachments { AttachmentsView(module:module).id(key).transition(.opacity) }
                else if let home = module.home, home.hasSuffix("." + ComponentStore.fileExtension), let file = model.index?.files.first(where: { $0.relativePath == home }) { ComponentPage(file:file).id(file.id).transition(.opacity) }
                else { ModuleHomeView(module:module).id(key).transition(.opacity) }
            } else { LauncherView().id(key).transition(.opacity) }
        }
        .animation(ACMotion.silk,value:key)
    }
}
struct RenameRow: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    let leading: CGFloat
    var folder = false
    let symbol: String
    let tint: Color
    var body: some View {
        let name = AppModel.editableName(entry)
        let stem = folder || name != entry.name ? name : (name as NSString).deletingPathExtension
        HStack(spacing:folder ? 6 : 8) {
            if folder { Image(systemName:"chevron.right").font(.system(size:8,weight:.semibold)).frame(width:8).foregroundStyle(.secondary) }
            Image(systemName:symbol).font(.system(size:12)).frame(width:folder ? nil : 14).foregroundStyle(tint)
            NameEditor(initial:name,selected:(stem as NSString).length) { typed in model.finishRenaming(entry.relativePath,to:typed) }
                .frame(maxWidth:.infinity).padding(.horizontal,4).padding(.vertical,2)
                .background(Color.wash,in:RoundedRectangle(cornerRadius:4))
                .overlay(RoundedRectangle(cornerRadius:4).strokeBorder(Color.acPink.opacity(0.6)))
        }.padding(.leading,leading).padding(.trailing,8).frame(height:29)
    }
}
private struct NameEditor: NSViewRepresentable {
    let initial: String
    let selected: Int
    let finish: (String?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingField(string:initial)
        field.selected = NSRange(location:0,length:selected)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = .systemFont(ofSize:13); field.lineBreakMode = .byClipping; field.cell?.isScrollable = true
        field.setAccessibilityIdentifier("sidebarNameField")
        field.delegate = context.coordinator
        context.coordinator.watch(field)
        return field
    }
    final class FocusingField: NSTextField {
        var selected = NSRange(location:0,length:0)
        private var focused = false
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !focused, window != nil else { return }
            focused = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self); self.currentEditor()?.selectedRange = self.selected
            }
        }
    }
    func updateNSView(_ field: NSTextField, context: Context) {}
    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) { coordinator.stopWatching() }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        private let finish: (String?) -> Void
        private weak var field: NSTextField?
        private var monitor: Any?
        private var cancelled = false, done = false
        init(_ finish: @escaping (String?) -> Void) { self.finish = finish }
        func watch(_ field: NSTextField) {
            self.field = field
            monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] event in
                if let field = self?.field, event.window === field.window,
                   !field.bounds.contains(field.convert(event.locationInWindow,from:nil)) { field.window?.makeFirstResponder(nil) }
                return event
            }
        }
        func stopWatching() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) || selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            cancelled = selector == #selector(NSResponder.cancelOperation(_:))
            control.window?.makeFirstResponder(nil)
            return true
        }
        func controlTextDidEndEditing(_ notification: Notification) {
            guard !done, let field else { return }
            done = true; stopWatching()
            finish(cancelled ? nil : field.stringValue)
        }
    }
}
struct FileRow: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    var indent: Int
    var showPath = false
    @State private var hovering = false
    var symbol: String { Self.symbol(ext:entry.ext) }
    static func symbol(ext: String) -> String { if ext == "md" { return "doc.text" }; if ext == "pdf" { return "doc.richtext" }; if AppModel.images.contains(ext) { return "photo" }; if AppModel.videos.contains(ext) { return "film" }; if ext == ComponentStore.fileExtension { return "rectangle.grid.2x2" }; return "doc" }
    static func badge(ext: String) -> String? {
        if ext == "md" { return nil }
        if ext == "pdf" { return "PDF" }
        if AppModel.images.contains(ext) { return "IMG" }
        if AppModel.videos.contains(ext) { return "VID" }
        if ext == ComponentStore.fileExtension { return "UI" }
        return ext.isEmpty ? nil : ext.uppercased()
    }
    private var isCurrentPage: Bool { model.currentPagePath == entry.relativePath || model.splitPath == entry.relativePath }
    private var leadingPad: CGFloat { TreeLayout.fileLeading(indent) }
    var body: some View {
        if model.renamingPath == entry.relativePath {
            RenameRow(entry:entry,leading:leadingPad,symbol:symbol,tint:Color.acPink).id(model.renamingSession)
        } else { row }
    }
    private var row: some View {
        Button { model.openInFocusedColumn(entry) } label: {
            HStack(spacing:6) {
                VStack(alignment:.leading,spacing:2) {
                    TaggedTitle(name:AppModel.editableName(entry),size:12.5,weight:isCurrentPage ? .medium : .regular)
                    if showPath { Text(entry.relativePath).font(.system(size:10.5)).foregroundStyle(.tertiary).lineLimit(1) }
                }
                Spacer(minLength:0)
                if let badge = Self.badge(ext:entry.ext) {
                    Text(badge).font(.system(size:9,weight:.semibold)).foregroundStyle(isCurrentPage ? Color.acPink : Color.secondary.opacity(0.65))
                        .padding(.horizontal,4).frame(height:15)
                        .background(isCurrentPage ? Color.acPink.opacity(0.1) : Color.wash,in:RoundedRectangle(cornerRadius:3))
                }
            }
            .foregroundStyle(isCurrentPage ? Color.primary : Color.secondary)
            .padding(.leading,leadingPad).padding(.trailing,8).padding(.vertical,5)
            .contentShape(Rectangle())
            .background(isCurrentPage ? Color.acPink.opacity(0.11) : (hovering ? Color.wash : .clear),in:RoundedRectangle(cornerRadius:5))
            .overlay(alignment:.leading) { if !showPath { IndentGuides(depth:indent) } }
        }.buttonStyle(.plain).help(entry.relativePath)
        .onHover { hovering = $0 }
        .simultaneousGesture(TapGesture(count:2).onEnded { model.startRenaming(entry) })
        .contextMenu {
            Button { model.openInSplit(entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                .disabled(entry.relativePath == model.currentPagePath || entry.relativePath == model.splitPath)
            Divider()
            Button { model.newFolder(near:entry) } label: { Label(model.localized("新建文件夹"),systemImage:"folder.badge.plus") }
            Button { model.startRenaming(entry) } label: { Label(model.localized("重命名"),systemImage:"pencil") }
            MoveToMenu(entry:entry)
            Divider()
            Button(role:.destructive) { model.delete(entry) } label: { Label(model.localized("删除"),systemImage:"trash") }
        }
        .sidebarDropIndicator(entry.relativePath,drag:model.drag)
        .onDrag { model.draggingPath = entry.relativePath; return NSItemProvider(object:entry.relativePath as NSString) }
        .onDrop(of:SidebarDrops.types,delegate:SidebarDropDelegate(model:model,entry:entry,height:nil))
    }
}
struct SidebarTitleHitRow: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    let query: String
    @State private var hovering = false
    private var isCurrentPage: Bool { model.currentPagePath == entry.relativePath || model.splitPath == entry.relativePath }
    var body: some View {
        let folder = (entry.relativePath as NSString).deletingLastPathComponent
        Button { model.openInFocusedColumn(entry) } label: {
            HStack(alignment:.center,spacing:8) {
                Image(systemName:FileRow.symbol(ext:entry.ext)).font(.system(size:12,weight:.medium)).frame(width:14)
                    .foregroundStyle(Color.acPink)
                VStack(alignment:.leading,spacing:2) {
                    Text.highlighted(AppModel.editableName(entry),needle:query)
                        .font(.system(size:13,weight:.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !folder.isEmpty {
                        Text(folder).font(.system(size:10.5)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength:4)
                if let badge = FileRow.badge(ext:entry.ext) {
                    Text(badge).font(.system(size:9,weight:.semibold)).foregroundStyle(isCurrentPage ? Color.acPink : Color.secondary.opacity(0.75))
                        .padding(.horizontal,4).frame(height:15)
                        .background(isCurrentPage ? Color.acPink.opacity(0.12) : Color.wash,in:RoundedRectangle(cornerRadius:3))
                }
            }
            .padding(.leading,10).padding(.trailing,8).padding(.vertical,6)
            .contentShape(Rectangle())
            .background(isCurrentPage ? Color.acPink.opacity(0.13) : (hovering ? Color.wash : .clear),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).help(entry.relativePath)
        .onHover { hovering = $0 }
        .contextMenu {
            Button { model.openInSplit(entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                .disabled(entry.relativePath == model.currentPagePath || entry.relativePath == model.splitPath)
            Divider()
            Button { model.startRenaming(entry) } label: { Label(model.localized("重命名"),systemImage:"pencil") }
            MoveToMenu(entry:entry)
            Divider()
            Button(role:.destructive) { model.delete(entry) } label: { Label(model.localized("删除"),systemImage:"trash") }
        }
    }
}
struct SidebarSearchHitRow: View {
    @EnvironmentObject var model: AppModel
    let hit: AppModel.SearchHit
    let query: String
    @State private var hovering = false
    private var isCurrentPage: Bool { model.currentPagePath == hit.entry.relativePath || model.splitPath == hit.entry.relativePath }
    private static func cleanSnippet(_ raw: String) -> String {
        let stripped = raw
            .replacingOccurrences(of:"**",with:"")
            .replacingOccurrences(of:"`",with:"")
            .replacingOccurrences(of:"|",with:" · ")
            .replacingOccurrences(of:"#",with:"")
            .replacingOccurrences(of:"\\s+",with:" ",options:.regularExpression)
        return stripped.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    var body: some View {
        let folder = (hit.entry.relativePath as NSString).deletingLastPathComponent
        let snippet = Self.cleanSnippet(hit.snippet)
        Button { model.openHit(hit.entry,text:query) } label: {
            VStack(alignment:.leading,spacing:3) {
                HStack(spacing:6) {
                    Text(AppModel.editableName(hit.entry))
                        .font(.system(size:12,weight:isCurrentPage ? .medium : .regular))
                        .foregroundStyle(isCurrentPage ? .primary : .secondary)
                        .lineLimit(1)
                    Spacer(minLength:4)
                    if !folder.isEmpty {
                        Text(folder.split(separator:"/").first.map(String.init) ?? folder)
                            .font(.system(size:9.5,weight:.medium))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                if !snippet.isEmpty {
                    Text.highlighted(snippet,needle:query)
                        .font(.system(size:11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.leading,12).padding(.trailing,10).padding(.vertical,5)
            .contentShape(Rectangle())
            .background(isCurrentPage ? Color.acPink.opacity(0.12) : (hovering ? Color.wash : .clear),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).help(hit.entry.relativePath)
        .onHover { hovering = $0 }
        .contextMenu {
            Button { model.openInSplit(hit.entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                .disabled(hit.entry.relativePath == model.currentPagePath || hit.entry.relativePath == model.splitPath)
            Divider()
            MoveToMenu(entry:hit.entry)
            Button(role:.destructive) { model.delete(hit.entry) } label: { Label(model.localized("删除"),systemImage:"trash") }
        }
    }
}
struct MoveToMenu: View {
    @EnvironmentObject var model: AppModel
    let entry: VaultEntry
    var body: some View {
        let parent = (entry.relativePath as NSString).deletingLastPathComponent
        Menu {
            ForEach(model.presentModules) { module in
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
struct SidebarDropDelegate: DropDelegate {
    let model: AppModel
    let entry: VaultEntry
    let height: CGFloat?
    var onInto: () -> Void = {}
    private func placement(_ info: DropInfo) -> SidebarDrop {
        let y = info.location.y, rowHeight = height ?? 34
        if entry.isDirectory { return y < rowHeight * 0.25 ? .before : y > rowHeight * 0.75 ? .after : .into }
        return y < rowHeight / 2 ? .before : .after
    }
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to:SidebarDrops.types) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        model.setSidebarDrop(SidebarDropHighlight(path:entry.relativePath,place:placement(info)))
        return DropProposal(operation:model.draggingPath == nil && info.hasItemsConforming(to:[.fileURL]) ? .copy : .move)
    }
    func dropExited(info: DropInfo) { if model.sidebarDrop?.path == entry.relativePath { model.setSidebarDrop(nil) } }
    func performDrop(info: DropInfo) -> Bool {
        let place = placement(info); model.endSidebarDrop()
        let parent = entry.relativePath.split(separator:"/").dropLast().joined(separator:"/")
        let target = place == .into ? PageDropTarget(folder:entry.relativePath) : PageDropTarget(folder:parent,anchor:entry.name,after:place == .after)
        if place == .into, model.draggingPath == nil { onInto() }
        return SidebarDrops.perform(info.itemProviders(for:SidebarDrops.types),target:target,model:model) { path in
            guard path != entry.relativePath else { return }
            model.movePage(path,to:target); if place == .into { onInto() }
        }
    }
}
enum SidebarDrops {
    static let types: [UTType] = [.fileURL,.text]
    static let modulePrefix = "acdian-module:"
    @MainActor static func perform(_ providers: [NSItemProvider], target: PageDropTarget, model: AppModel, move: @escaping (String) -> Void) -> Bool {
        if let path = model.draggingPath { move(path); return true }
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !files.isEmpty {
            let group = DispatchGroup(), lock = NSLock()
            var urls: [URL] = []
            for provider in files {
                group.enter()
                _ = provider.loadObject(ofClass:URL.self) { url,_ in
                    if let url, url.isFileURL { lock.lock(); urls.append(url); lock.unlock() }
                    group.leave()
                }
            }
            group.notify(queue:.main) { model.importFiles(urls,to:target) }
            return true
        }
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass:NSString.self) }) else { return false }
        _ = provider.loadObject(ofClass:NSString.self) { object,_ in
            if let path = object as? String, !path.hasPrefix(SidebarDrops.modulePrefix) { DispatchQueue.main.async { move(path) } }
        }
        return true
    }
}
extension View {
    func sidebarDropIndicator(_ path: String, drag: SidebarDragState) -> some View { modifier(SidebarDropIndicator(row:drag.row(path))) }
}
struct SidebarDropIndicator: ViewModifier {
    @ObservedObject var row: SidebarRowDrop
    func body(content: Content) -> some View {
        let drop = row.place
        content.overlay(alignment:drop == .after ? .bottom : .top) {
            if drop == .before || drop == .after { Rectangle().fill(Color.acPink).frame(height:2).padding(.horizontal,8) }
        }
        .background(drop == .into ? Color.acPink.opacity(0.15) : .clear,in:RoundedRectangle(cornerRadius:6))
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
                ScrollView {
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

struct SidebarFooterButton: View {
    let symbol: String
    let title: String
    let active: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:14,weight:.medium))
                .frame(width:30,height:28)
                .foregroundStyle(active ? Color.acPink : hovering ? Color.primary : Color.secondary)
                .background(active ? Color.acPink.opacity(0.11) : hovering ? Color.wash : .clear,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
        .onHover { hovering = $0 }
    }
}
struct SettingsButton: View {
    @EnvironmentObject var model: AppModel
    @State private var hovering = false
    var body: some View {
        Button { model.showingSettings.toggle() } label: {
            Image(systemName:"gearshape")
                .font(.system(size:15.5,weight:.medium))
                .frame(width:32,height:32)
                .background(model.showingSettings ? Color.acPink.opacity(0.12) : (hovering ? Color.wash : .clear),in:RoundedRectangle(cornerRadius:8,style:.continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(model.showingSettings ? Color.acPink : (hovering ? Color.primary : Color.secondary))
        .onHover { hovering = $0 }
        .help(model.localized("设置") + " ⌘,").accessibilityLabel(model.localized("设置")).accessibilityIdentifier("settingsButton")
    }
}
struct SettingsOverlay: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false
    var body: some View {
        ZStack {
            Color.black.opacity(appeared ? (scheme == .dark ? 0.45 : 0.16) : 0)
                .ignoresSafeArea()
                .onTapGesture { model.showingSettings = false }
            SettingsPanel(onClose:{ model.showingSettings = false })
                .environmentObject(model)
                .frame(width:680,height:450)
                .background(PaperSurface())
                .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.faint,lineWidth:1))
                .shadow(color:.black.opacity(scheme == .dark ? 0.45 : 0.16),radius:30,y:12)
                .scaleEffect(appeared ? 1 : 0.96)
                .opacity(appeared ? 1 : 0)
                .offset(y:appeared ? 0 : -8)
        }
        .onAppear { withAnimation(ACMotion.overlay) { appeared = true } }
        .onExitCommand { model.showingSettings = false }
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
    @State private var section: Section = .general
    @State private var confirmingMove = false
    @State private var apiKey = AIKeychain.load()
    @State private var testingAI = false
    @State private var aiTestNote: String?
    @State private var aiTestOK = false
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
                .padding(.horizontal,26)
                .padding(.top,20)
                .padding(.bottom,14)
                Rectangle().fill(Color.faint).frame(height:1)
                ScrollView {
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
struct LanguageMenu: View {
    @EnvironmentObject var model: AppModel
    private var languageSymbol: String {
        ["translate","character.bubble","globe"].first {
            NSImage(systemSymbolName:$0,accessibilityDescription:nil) != nil
        } ?? "globe"
    }
    var body: some View {
        Menu {
            ForEach(AppLanguage.allCases) { language in
                Button { AppDelegate.switchLanguage(to:language,model:model) } label: {
                    if model.language == language { Label(language.name,systemImage:"checkmark") }
                    else { Text(language.name) }
                }
            }
        } label: { Image(systemName:languageSymbol).font(.system(size:15,weight:.medium)).frame(width:22,height:20) }
        .menuStyle(.borderlessButton).fixedSize()
        .help(model.localized("语言：%@",model.language.name))
        .accessibilityLabel(model.localized("语言"))
        .accessibilityValue(model.language.name)
        .accessibilityIdentifier("languageMenu")
    }
}

struct FloatingOutline: View {
    @ObservedObject var model: AppModel
    let title: String
    let onLeft: Bool
    let height: CGFloat
    @State private var open = false
    private var rows: Int { model.headings.count + 1 }
    var body: some View {
        let railHeight = CGFloat(min(rows,48)) * 10.5 + 18
        let panelHeight = min(max(120,height - 96),CGFloat(rows) * 32 + 14)
        OutlineHost(model:model,title:title,onLeft:onLeft,maxHeight:panelHeight,open:$open)
            .frame(width:open ? 276 : 36,height:open ? panelHeight : railHeight)
            .padding(onLeft ? .leading : .trailing,12).padding(.top,72)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:onLeft ? .topLeading : .topTrailing)
            .allowsHitTesting(true)
    }
}
struct OutlineHost: NSViewRepresentable {
    @ObservedObject var model: AppModel
    let title: String
    let onLeft: Bool
    let maxHeight: CGFloat
    @Binding var open: Bool
    private var content: OutlineFloat { OutlineFloat(model:model,title:title,onLeft:onLeft,maxHeight:maxHeight,open:$open) }
    func makeNSView(context: Context) -> NSHostingView<OutlineFloat> { NSHostingView(rootView:content) }
    func updateNSView(_ view: NSHostingView<OutlineFloat>, context: Context) { view.rootView = content }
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
                Capsule().fill(row.index == model.activeHeading ? Color.acPink : Color.secondary.opacity(0.45))
                    .frame(width:row.level <= 1 ? 20 : row.level == 2 ? 15 : row.level == 3 ? 11 : 8,height:2.5)
            }
        }
        .padding(8).contentShape(Rectangle())
        .accessibilityElement(children:.ignore).accessibilityLabel(model.localized("文章目录"))
    }
    private var panel: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:2) {
                ForEach(rows,id:\.index) { row in
                    let active = row.index == model.activeHeading
                    Button { model.anchor = row.index < 0 ? "#" : row.title; model.activeHeading = row.index } label: {
                        HStack(spacing:12) {
                            Capsule().fill(active ? Color.acPink : Color.secondary.opacity(0.6)).frame(width:14,height:2.5)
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
        .scrollIndicators(.never)
        .frame(width:260).frame(maxHeight:maxHeight)
        .background(RoundedRectangle(cornerRadius:12).fill(Color.rail).overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.faint,lineWidth:1)))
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
                Capsule().fill(row.index == model.activeHeading ? Color.acPink : Color.secondary.opacity(0.45))
                    .frame(width:row.level <= 1 ? Self.railWidth : row.level == 2 ? 15 : row.level == 3 ? 11 : 8,height:2.5)
            }
        }
        .padding(6).contentShape(Rectangle())
        .onHover(perform:hover)
        .accessibilityElement(children:.ignore).accessibilityLabel(model.localized("文章目录"))
    }
    private var panel: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:2) {
                ForEach(rows,id:\.index) { row in
                    let active = row.index == model.activeHeading
                    Button { model.anchor = row.index < 0 ? "#" : row.title; model.activeHeading = row.index } label: {
                        HStack(spacing:12) {
                            Capsule().fill(active ? Color.acPink : Color.secondary.opacity(0.6)).frame(width:14,height:2.5)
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
        .scrollIndicators(.never)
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

struct ThinScrollBar: NSViewRepresentable {
    final class Probe: NSView {
        private weak var bar: Bar?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard bar == nil, let scroll = enclosingScrollView else { return }
            let bar = Bar(scroll:scroll); self.bar = bar
            scroll.addSubview(bar); bar.place()
        }
        override func removeFromSuperview() { bar?.removeFromSuperview(); super.removeFromSuperview() }
    }
    final class Bar: NSView {
        private weak var scroll: NSScrollView?
        private var observers: [NSObjectProtocol] = []
        private var hideWork: DispatchWorkItem?
        private var dragStart: (y: CGFloat, origin: CGFloat)?
        private var hovering = false
        static let width: CGFloat = 12
        init(scroll: NSScrollView) {
            self.scroll = scroll
            super.init(frame:.zero)
            wantsLayer = true; alphaValue = 0
            let clip = scroll.contentView; clip.postsBoundsChangedNotifications = true
            observers.append(NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:clip,queue:.main) { [weak self] _ in self?.reveal() })
            scroll.postsFrameChangedNotifications = true
            observers.append(NotificationCenter.default.addObserver(forName:NSView.frameDidChangeNotification,object:scroll,queue:.main) { [weak self] _ in self?.place() })
            scroll.addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInActiveApp,.inVisibleRect],owner:self,userInfo:nil))
        }
        required init?(coder: NSCoder) { nil }
        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
        override var isFlipped: Bool { true }
        override func mouseEntered(with event: NSEvent) { hovering = true; reveal() }
        override func mouseExited(with event: NSEvent) { hovering = false; scheduleHide() }
        override func layout() { super.layout(); place() }
        func place() {
            guard let scroll else { return }
            let box = scroll.bounds
            frame = NSRect(x:box.maxX - Self.width,y:box.minY,width:Self.width,height:box.height)
            autoresizingMask = [.minXMargin,.height]
            needsDisplay = true
        }
        private var knob: NSRect? {
            guard let scroll, let document = scroll.documentView else { return nil }
            let visible = scroll.contentView.bounds.height, total = document.frame.height
            guard total > visible + 1 else { return nil }
            let track = bounds.height - 8
            let height = max(28,track * visible / total)
            let progress = min(1,max(0,scroll.contentView.bounds.minY / (total - visible)))
            return NSRect(x:bounds.width - 7,y:4 + (track - height) * progress,width:4,height:height)
        }
        override func draw(_ dirtyRect: NSRect) {
            guard let knob else { return }
            NSColor.secondaryLabelColor.withAlphaComponent(dragStart != nil ? 0.7 : 0.45).setFill()
            NSBezierPath(roundedRect:knob,xRadius:2,yRadius:2).fill()
        }
        func reveal() {
            if superview != nil, frame.width == 0 { place() }
            needsDisplay = true
            guard knob != nil else { alphaValue = 0; return }
            hideWork?.cancel()
            if alphaValue < 1 { NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 } }
            scheduleHide()
        }
        private func scheduleHide() {
            hideWork?.cancel()
            guard !hovering, dragStart == nil else { return }
            let work = DispatchWorkItem { [weak self] in NSAnimationContext.runAnimationGroup { $0.duration = 0.3; self?.animator().alphaValue = 0 } }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.9,execute:work)
        }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard alphaValue > 0.5, knob != nil, let local = superview.map({ convert(point,from:$0) }), bounds.contains(local) else { return nil }
            return self
        }
        override func mouseDown(with event: NSEvent) {
            guard let scroll, let knob else { return }
            let y = convert(event.locationInWindow,from:nil).y
            if !knob.contains(NSPoint(x:knob.midX,y:y)) { scrollTo(knobTop:y - knob.height / 2) }
            dragStart = (y,self.knob?.minY ?? knob.minY); hideWork?.cancel(); needsDisplay = true
            _ = scroll
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start = dragStart else { return }
            scrollTo(knobTop:start.origin + convert(event.locationInWindow,from:nil).y - start.y)
        }
        override func mouseUp(with event: NSEvent) { dragStart = nil; needsDisplay = true; scheduleHide() }
        private func scrollTo(knobTop: CGFloat) {
            guard let scroll, let document = scroll.documentView, let knob else { return }
            let track = bounds.height - 8, visible = scroll.contentView.bounds.height, total = document.frame.height
            let progress = min(1,max(0,(knobTop - 4) / max(1,track - knob.height)))
            scroll.contentView.scroll(to:NSPoint(x:scroll.contentView.bounds.minX,y:progress * (total - visible)))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}
