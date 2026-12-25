import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct BlindBoxCard: Equatable {
    let entry: VaultEntry
    let title: String
    let moduleName: String
    let tags: [String]
    let ageLabel: String
    let rawText: String
    let totalCandidates: Int

    static func == (lhs: BlindBoxCard, rhs: BlindBoxCard) -> Bool {
        lhs.entry.relativePath == rhs.entry.relativePath && lhs.rawText == rhs.rawText
    }
}

enum BlindBoxPicker {
    private static let seenKey = "blindBoxSeenTimestamps"
    private static let cooldownSeconds: TimeInterval = 14 * 86400

    static func markSeen(_ relativePath: String) {
        let now = Date().timeIntervalSince1970
        let cutoff = now - cooldownSeconds
        var map = ((UserDefaults.standard.dictionary(forKey:seenKey) as? [String:Double]) ?? [:]).filter { $0.value >= cutoff }
        map[relativePath] = now
        UserDefaults.standard.set(map,forKey:seenKey)
    }

    static func candidatePool(from prefiltered: [VaultEntry]) -> (pool: [VaultEntry], totalCount: Int) {
        let eligible = prefiltered.filter { !CloudFiles.isNotDownloaded($0.url) }
        guard !eligible.isEmpty else { return ([], 0) }
        let now = Date()
        let old90 = eligible.filter { ($0.modified ?? now) <= now.addingTimeInterval(-90 * 86400) }
        let basePool: [VaultEntry]
        if !old90.isEmpty { basePool = old90 }
        else {
            let old30 = eligible.filter { ($0.modified ?? now) <= now.addingTimeInterval(-30 * 86400) }
            basePool = old30.isEmpty ? eligible : old30
        }
        let cutoff = now.timeIntervalSince1970 - cooldownSeconds
        let validPaths = Set(eligible.map(\.relativePath))
        let rawSeen = (UserDefaults.standard.dictionary(forKey:seenKey) as? [String:Double]) ?? [:]
        let seen = rawSeen.filter { $0.value >= cutoff && validPaths.contains($0.key) }
        if seen.count != rawSeen.count {
            UserDefaults.standard.set(seen,forKey:seenKey)
        }
        let fresh = basePool.filter { (seen[$0.relativePath] ?? 0) < cutoff }
        if !fresh.isEmpty { return (fresh, basePool.count) }
        UserDefaults.standard.removeObject(forKey:seenKey)
        return (basePool, basePool.count)
    }

    static func candidates(from index: VaultIndex?, isReadOnly: (String) -> Bool) -> [VaultEntry] {
        guard let files = index?.files else { return [] }
        let prefiltered = files.filter { file in
            file.ext == "md"
                && !file.isDirectory
                && !file.name.hasPrefix(".")
                && !file.relativePath.hasPrefix("Attachments/")
                && !isReadOnly(file.relativePath)
        }
        return candidatePool(from:prefiltered).pool
    }

    static func pick(from pool: [VaultEntry], offset: Int, excluding previousPath: String? = nil) -> VaultEntry? {
        guard !pool.isEmpty else { return nil }
        let sorted = pool.sorted { $0.relativePath < $1.relativePath }
        let dayKey = dailySeed()
        var step = offset
        for _ in 0..<min(sorted.count, 8) {
            let idx = Int(mix(dayKey ^ UInt64(bitPattern:Int64(step))) % UInt64(sorted.count))
            let candidate = sorted[idx]
            if sorted.count == 1 || candidate.relativePath != previousPath {
                return candidate
            }
            step += 1
        }
        return sorted.first { $0.relativePath != previousPath } ?? sorted.first
    }

    static func readBody(from url: URL, root: URL?) -> String {
        (try? VaultFileIO.readMarkdown(at:url,allowedRoot:root)) ?? ""
    }

    static func ageText(for date: Date?) -> String {
        guard let date else { return "旧笔记" }
        let days = max(0, Int(Date().timeIntervalSince(date) / 86400))
        if days == 0 { return "今天" }
        if days < 30 { return "\(days) 天前" }
        if days < 365 { return "\(days / 30) 个月前" }
        return "\(days / 365) 年前"
    }

    private static func dailySeed() -> UInt64 {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier:"en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        let str = fmt.string(from:Date())
        var h: UInt64 = 14695981039346656037
        for b in str.utf8 {
            h ^= UInt64(b)
            h &*= 1099511628211
        }
        return h
    }

    private static func mix(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9e3779b97f4a7c15
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}

private struct ACFlipFaceModifier: ViewModifier, Animatable {
    var angle: Double
    let isBack: Bool

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let normalized = ((angle.truncatingRemainder(dividingBy:360)) + 360).truncatingRemainder(dividingBy:360)
        let showingBack = normalized >= 90 && normalized < 270
        let visible = isBack ? showingBack : !showingBack
        content.opacity(visible ? 1 : 0)
    }
}

struct BlindBoxCardView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let onOpen: (VaultEntry) -> Void
    let onClose: () -> Void

    @State private var card: BlindBoxCard?
    @State private var drawOffset = 0
    @State private var loading = true
    @State private var flipID = UUID()
    @State private var stampID = UUID()
    @State private var flipAngle: Double = 0
    @State private var flipScale: CGFloat = 1
    @State private var flipShift: CGFloat = 0
    @State private var flipTilt: Double = 0
    @State private var isFlipping = false
    @State private var drawToken = UUID()
    @State private var drawTask: Task<Void, Never>?
    #if os(macOS)
    @State private var closeHovering = false
    @State private var shuffleHovering = false
    @State private var openHovering = false
    #else
    @State private var swipeOffset: CGFloat = 0
    #endif

    var body: some View {
        Group {
            #if os(macOS)
            macBody
            #else
            iosBody
            #endif
        }
        .onAppear {
            if card == nil { draw(excluding:nil,direction:1) }
        }
        .onDisappear {
            drawTask?.cancel()
            drawTask = nil
        }
    }

    private var cardBackFace: some View {
        GeometryReader { geo in
            ZStack {
                PaperSurface()
                Rectangle()
                    .strokeBorder(Color.ink.opacity(0.24),lineWidth:1)
                    .padding(10)
                VStack(spacing:10) {
                    HStack {
                        ACCropMark(size:9,opacity:0.55)
                        Spacer()
                        Text("ARCHIVAL // SPECIMEN")
                            .font(ACFont.tech(8.5,weight:.bold))
                            .tracking(1.4)
                            .foregroundStyle(Color.ink.opacity(0.50))
                        Spacer()
                        ACCropMark(size:9,opacity:0.55)
                    }
                    Spacer(minLength:4)
                    ACCollageCutout(kind:.cardBack,height:max(170,min(310,geo.size.height - 86)),shadow:false)
                    Spacer(minLength:4)
                    HStack {
                        ACCropMark(size:9,opacity:0.55)
                        Spacer()
                        Text("ACDIAN // BLIND BOX")
                            .font(ACFont.tech(8.5,weight:.bold))
                            .tracking(1.4)
                            .foregroundStyle(Color.acPink)
                        Spacer()
                        ACCropMark(size:9,opacity:0.55)
                    }
                }
                .padding(16)
            }
            .clipShape(Rectangle())
            .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
        }
        .rotation3DEffect(.degrees(180),axis:(x:0,y:1,z:0))
        .allowsHitTesting(false)
    }

    #if os(macOS)
    @ViewBuilder
    private var macBody: some View {
        let totalAngle = flipAngle
        ZStack {
            ZStack {
                macFrontFace
                    .modifier(ACFlipFaceModifier(angle:totalAngle,isBack:false))
                cardBackFace
                    .modifier(ACFlipFaceModifier(angle:totalAngle,isBack:true))
            }
            .scaleEffect(flipScale)
            .rotation3DEffect(.degrees(totalAngle),axis:(x:0,y:1,z:0),perspective:0.42)
            .offset(x:flipShift)
        }
        .acStackedSheet(layers:2,step:3.5)
        .shadow(color:.black.opacity(colorScheme == .dark ? 0.56 : 0.22),radius:18,x:4,y:8)
        .padding(.top,14)
        .padding(.leading,10)
        .padding(.trailing,18)
        .padding(.bottom,18)
    }

    private var macFrontFace: some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    ACCropMark(size:8,color:Color.canvas,opacity:0.55)
                    Text("BLIND BOX")
                        .font(ACFont.tech(11,weight:.bold))
                        .tracking(1.5)
                        .foregroundStyle(Color.canvas)
                        .fixedSize()
                    if let card {
                        let badge = card.tags.first ?? (card.moduleName.isEmpty ? "NOTE" : card.moduleName)
                        ACKnockoutStamp(text:badge.uppercased(),accent:true,size:9.5)
                            .lineLimit(1)
                    }
                    Spacer(minLength:4)
                    if let card {
                        ACDateStamp(text:card.ageLabel,accent:true,compact:true,animatePress:true,onDarkSurface:colorScheme != .dark)
                            .id(stampID)
                    }
                    Button { onClose() } label: {
                        Image(systemName:"xmark")
                            .font(.system(size:10.5,weight:.bold))
                            .foregroundStyle(closeHovering ? ACPalette.pureCarbon : Color.canvas.opacity(0.78))
                            .frame(width:24,height:24)
                            .background(closeHovering ? Color.acPink : .clear)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .onHover { closeHovering = $0 }
                }
                .padding(.horizontal,16)
                .padding(.vertical,11)
                .background {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x5A83C19E,opacity:0.14)
                    }
                }
                Rectangle()
                    .fill(Color.acPink)
                    .frame(height:2.5)
            }

            if loading && card == nil {
                VStack(spacing:12) {
                    ACPressSpinner(label:"DRAWING SPECIMEN")
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if let card {
                ScrollView(.vertical,showsIndicators:false) {
                    VStack(alignment:.leading,spacing:12) {
                        if card.tags.count > 1 {
                            Text("// \(card.tags.dropFirst().joined(separator:" / "))")
                                .font(ACFont.tech(10,weight:.semibold))
                                .tracking(0.8)
                                .foregroundStyle(Color.ink.opacity(0.50))
                                .lineLimit(1)
                        }
                        Text(card.title)
                            .font(.editorial(20,weight:.bold))
                            .tracking(-0.4)
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal:false,vertical:true)
                        Rectangle()
                            .fill(Color.ink.opacity(0.20))
                            .frame(height:1)
                        if !card.rawText.isEmpty {
                            if let attr = try? AttributedString(markdown:card.rawText,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) {
                                Text(attr)
                                    .font(.editorial(13.5))
                                    .foregroundStyle(Color.ink.opacity(0.86))
                                    .lineSpacing(6)
                                    .fixedSize(horizontal:false,vertical:true)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                            } else {
                                Text(card.rawText)
                                    .font(.editorial(13.5))
                                    .foregroundStyle(Color.ink.opacity(0.86))
                                    .lineSpacing(6)
                                    .fixedSize(horizontal:false,vertical:true)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                    }
                    .padding(.horizontal,18)
                    .padding(.vertical,15)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                .id(flipID)

                ACPerforation(axis:.horizontal,color:Color.ink,opacity:0.36)

                HStack(spacing:10) {
                    let canShuffle = card.totalCandidates > 1 && !isFlipping
                    let shuffleActive = canShuffle && shuffleHovering
                    Button {
                        shuffle(card:card,direction:1)
                    } label: {
                        HStack(spacing:6) {
                            ACHandIcon(kind:.swap,size:13.5,lineWidth:1.6,active:false,hovered:false,inverted:shuffleActive)
                            Text(model.localized("换一张"))
                                .font(ACFont.tech(11.5,weight:.bold))
                                .tracking(0.5)
                        }
                        .foregroundStyle(shuffleActive ? Color.canvas : Color.ink)
                        .padding(.horizontal,13)
                        .padding(.vertical,8)
                        .background(shuffleActive ? Color.ink : Color.canvas)
                        .overlay(
                            Rectangle()
                                .strokeBorder(Color.ink,lineWidth:1.5)
                        )
                        .animation(ACMotion.gentle,value:shuffleActive)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.8))
                    .disabled(!canShuffle)
                    .opacity(card.totalCandidates > 1 ? 1 : 0.38)
                    .onHover { shuffleHovering = $0 }

                    Spacer()

                    Button {
                        let target = card.entry
                        onClose()
                        onOpen(target)
                    } label: {
                        HStack(spacing:6) {
                            Text(model.localized("打开这篇"))
                                .font(ACFont.tech(11.5,weight:.bold))
                                .tracking(0.6)
                            Text("↗")
                                .font(ACFont.tech(11.5,weight:.bold))
                        }
                        .foregroundStyle(ACPalette.pureCarbon)
                        .padding(.horizontal,16)
                        .padding(.vertical,8.5)
                        .background {
                            ZStack {
                                ACChamferedShape(chamfer:8).fill(Color.acPink)
                                ACWornInkOverlay(seed:0x71E4B029,opacity:0.12)
                                    .clipShape(ACChamferedShape(chamfer:8))
                            }
                        }
                        .background {
                            ACChamferedShape(chamfer:8)
                                .fill(Color.ink)
                                .offset(x:openHovering ? 3.5 : 2,y:openHovering ? 3.5 : 2)
                        }
                        .offset(x:openHovering ? -1.5 : 0,y:openHovering ? -1.5 : 0)
                        .animation(ACMotion.gentle,value:openHovering)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.8))
                    .onHover { openHovering = $0 }
                }
                .padding(.horizontal,16)
                .padding(.vertical,12)
            } else {
                VStack(spacing:14) {
                    ACSpotIllustration(kind:.blindBox,height:112)
                    ACKnockoutStamp(text:"EMPTY STACK",accent:false,size:9.5)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .padding(.vertical,32)
            }
        }
        .background(PaperSurface())
        .clipShape(Rectangle())
        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
        .overlay(alignment:.top) {
            ACCollageCutout(kind:.tape,height:20,shadow:false)
                .rotationEffect(.degrees(-2.5))
                .offset(y:-10)
                .allowsHitTesting(false)
        }
        .overlay(alignment:.topTrailing) {
            ACCollageCutout(kind:.paperclip,height:30,shadow:true)
                .rotationEffect(.degrees(82))
                .offset(x:9,y:54)
                .allowsHitTesting(false)
        }
    }
    #else
    @ViewBuilder
    private var iosBody: some View {
        let dragTiltY = Double(swipeOffset) * 0.16
        let totalAngle = flipAngle + dragTiltY
        let dragReady = swipeOffset <= -75 && (card?.totalCandidates ?? 0) > 1
        ZStack {
            PaperSurface()
            ZStack {
                ZStack {
                    iosFrontFace
                        .modifier(ACFlipFaceModifier(angle:totalAngle,isBack:false))
                    cardBackFace
                        .modifier(ACFlipFaceModifier(angle:totalAngle,isBack:true))
                }
                .overlay(alignment:.topTrailing) {
                    if dragReady && !isFlipping {
                        ACKnockoutStamp(text:"DEAL NEXT ⇄",accent:true,size:9.5)
                            .padding(.top,56)
                            .padding(.trailing,14)
                            .transition(.scale(scale:0.9).combined(with:.opacity))
                    }
                }
                .scaleEffect(flipScale)
                .rotationEffect(.degrees(flipTilt + Double(swipeOffset) * 0.035))
                .rotation3DEffect(.degrees(totalAngle),axis:(x:0,y:1,z:0),perspective:0.44)
                .offset(x:flipShift + swipeOffset * 0.42)
            }
            .acStackedSheet(layers:2,step:3.5)
            .padding(.top,26)
            .padding(.leading,14)
            .padding(.trailing,18)
            .padding(.bottom,18)
            .simultaneousGesture(
                DragGesture(minimumDistance:22)
                    .onChanged { value in
                        guard !isFlipping, let card, card.totalCandidates > 1 else { return }
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard dx < 0, abs(dx) > abs(dy) * 1.15 else { return }
                        swipeOffset = max(-160,dx)
                    }
                    .onEnded { value in
                        guard !isFlipping else {
                            swipeOffset = 0
                            return
                        }
                        let dx = value.translation.width
                        let dy = value.translation.height
                        if dx <= -75, abs(dx) > abs(dy) * 1.15, let card, card.totalCandidates > 1 {
                            let carryAngle = Double(swipeOffset) * 0.16
                            let carryShift = swipeOffset * 0.42
                            let carryTilt = Double(swipeOffset) * 0.035
                            UIImpactFeedbackGenerator(style:.medium).impactOccurred()
                            var resetTx = Transaction()
                            resetTx.disablesAnimations = true
                            withTransaction(resetTx) {
                                swipeOffset = 0
                            }
                            shuffle(card:card,direction:-1,initialAngle:carryAngle,initialShift:carryShift,initialTilt:carryTilt)
                        } else {
                            withAnimation(ACPaperMotion.ticketTug) {
                                swipeOffset = 0
                            }
                        }
                    }
            )
        }
    }

    private var iosFrontFace: some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    ACCropMark(size:8,color:Color.canvas,opacity:0.55)
                    Text("BLIND BOX")
                        .font(ACFont.tech(11,weight:.bold))
                        .tracking(1.5)
                        .foregroundStyle(Color.canvas)
                        .fixedSize()
                    if let card {
                        let badge = card.tags.first ?? (card.moduleName.isEmpty ? "NOTE" : card.moduleName)
                        ACKnockoutStamp(text:badge.uppercased(),accent:true,size:9.5)
                            .lineLimit(1)
                    }
                    Spacer(minLength:4)
                    if let card {
                        ACDateStamp(text:card.ageLabel,accent:true,compact:true,animatePress:true,onDarkSurface:colorScheme != .dark)
                            .id(stampID)
                    }
                    Button { onClose() } label: {
                        Image(systemName:"xmark")
                            .font(.system(size:10.5,weight:.bold))
                            .foregroundStyle(Color.canvas.opacity(0.84))
                            .frame(width:28,height:28)
                            .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.32),lineWidth:1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                }
                .padding(.horizontal,16)
                .padding(.vertical,11)
                .background {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x5A83C19E,opacity:0.14)
                    }
                }
                Rectangle()
                    .fill(Color.acPink)
                    .frame(height:2.5)
            }

            if loading && card == nil {
                VStack(spacing:12) {
                    ACPressSpinner(label:"DRAWING SPECIMEN")
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if let card {
                if card.tags.count > 1 {
                    Text("// \(card.tags.dropFirst().joined(separator:" / "))")
                        .font(ACFont.tech(10,weight:.semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color.ink.opacity(0.50))
                        .lineLimit(1)
                        .padding(.horizontal,16)
                        .padding(.top,10)
                }
                BlindBoxBodyWebView(model:model,entry:card.entry,text:card.rawText)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)

                ACPerforation(axis:.horizontal,color:Color.ink,opacity:0.36)

                HStack(spacing:10) {
                    let canShuffle = card.totalCandidates > 1 && !isFlipping
                    Button {
                        shuffle(card:card,direction:1)
                    } label: {
                        HStack(spacing:6) {
                            ACHandIcon(kind:.swap,size:13.5,lineWidth:1.6)
                            Text(model.localized("换一张"))
                                .font(ACFont.tech(11.5,weight:.bold))
                                .tracking(0.5)
                        }
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal,14)
                        .padding(.vertical,9)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.8))
                    .disabled(!canShuffle)
                    .opacity(card.totalCandidates > 1 ? 1 : 0.38)

                    Spacer()

                    Button {
                        let target = card.entry
                        onClose()
                        onOpen(target)
                    } label: {
                        HStack(spacing:6) {
                            Text(model.localized("打开这篇"))
                                .font(ACFont.tech(11.5,weight:.bold))
                                .tracking(0.6)
                            Text("↗")
                                .font(ACFont.tech(11.5,weight:.bold))
                        }
                        .foregroundStyle(ACPalette.pureCarbon)
                        .padding(.horizontal,16)
                        .padding(.vertical,9.5)
                        .background {
                            ZStack {
                                ACChamferedShape(chamfer:8).fill(Color.acPink)
                                ACWornInkOverlay(seed:0x71E4B029,opacity:0.12)
                                    .clipShape(ACChamferedShape(chamfer:8))
                            }
                        }
                        .background {
                            ACChamferedShape(chamfer:8)
                                .fill(Color.ink)
                                .offset(x:2.5,y:2.5)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.8))
                }
                .padding(.horizontal,16)
                .padding(.vertical,13)
            } else {
                VStack(spacing:14) {
                    ACSpotIllustration(kind:.blindBox,height:112)
                    ACKnockoutStamp(text:"EMPTY STACK",accent:false,size:9.5)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .padding(.vertical,36)
            }
        }
        .background(PaperSurface())
        .clipShape(Rectangle())
        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
        .overlay(alignment:.top) {
            ACCollageCutout(kind:.tape,height:20,shadow:false)
                .rotationEffect(.degrees(-2.5))
                .offset(y:-10)
                .allowsHitTesting(false)
        }
        .overlay(alignment:.topTrailing) {
            ACCollageCutout(kind:.paperclip,height:30,shadow:true)
                .rotationEffect(.degrees(82))
                .offset(x:9,y:54)
                .allowsHitTesting(false)
        }
    }
    #endif

    private func shuffle(card: BlindBoxCard, direction: Double, initialAngle: Double = 0, initialShift: CGFloat = 0, initialTilt: Double = 0) {
        guard !isFlipping, card.totalCandidates > 1 else { return }
        isFlipping = true
        var resetTx = Transaction()
        resetTx.disablesAnimations = true
        withTransaction(resetTx) {
            flipAngle = initialAngle
            flipScale = 1
            flipShift = initialShift
            flipTilt = initialTilt
        }
        withAnimation(.easeInOut(duration:0.22)) {
            flipAngle = direction * 180
            flipScale = 0.94
            flipShift = direction * 10
            flipTilt = 0
        }
        drawOffset += 1
        draw(excluding:card.entry.relativePath,direction:direction)
    }

    private func draw(excluding previousPath: String?, direction: Double) {
        drawTask?.cancel()
        let token = UUID()
        drawToken = token
        let startedAt = Date()
        let files = model.index?.files ?? []
        let prefiltered = files.filter { file in
            file.ext == "md"
                && !file.isDirectory
                && !file.name.hasPrefix(".")
                && !file.relativePath.hasPrefix("Attachments/")
                && !model.isReadOnly(file.relativePath)
        }
        let root = model.index?.root
        let offset = drawOffset
        loading = true
        drawTask = Task.detached(priority:.userInitiated) {
            let (pool, totalCount) = BlindBoxPicker.candidatePool(from:prefiltered)
            guard !Task.isCancelled else { return }
            guard let entry = BlindBoxPicker.pick(from:pool,offset:offset,excluding:previousPath) else {
                await MainActor.run {
                    guard drawToken == token else { return }
                    loading = false
                    card = nil
                    isFlipping = false
                    flipAngle = 0
                    flipScale = 1
                    flipShift = 0
                    flipTilt = 0
                }
                return
            }
            let rawText = BlindBoxPicker.readBody(from:entry.url,root:root)
            guard !Task.isCancelled else { return }
            if previousPath != nil {
                let elapsed = Date().timeIntervalSince(startedAt)
                let minStage1: TimeInterval = 0.24
                if elapsed < minStage1 {
                    try? await Task.sleep(nanoseconds:UInt64((minStage1 - elapsed) * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                }
            }
            let pathParts = entry.relativePath.split(separator:"/").map(String.init)
            let dirParts = pathParts.count > 1 ? Array(pathParts.dropLast()) : []
            let moduleName = dirParts.first ?? ""
            let ageLabel = BlindBoxPicker.ageText(for:entry.modified)
            await MainActor.run {
                guard drawToken == token else { return }
                let title = AppModel.editableName(entry)
                BlindBoxPicker.markSeen(entry.relativePath)
                let next = BlindBoxCard(entry:entry,title:title,moduleName:moduleName,tags:dirParts,ageLabel:ageLabel,rawText:rawText,totalCandidates:totalCount)
                if previousPath != nil {
                    var swapTx = Transaction()
                    swapTx.disablesAnimations = true
                    withTransaction(swapTx) {
                        card = next
                        flipID = UUID()
                        loading = false
                    }
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.03) {
                        guard drawToken == token else { return }
                        withAnimation(ACPaperMotion.sheetTurn) {
                            flipAngle = direction * 360
                            flipScale = 1
                            flipShift = 0
                            flipTilt = 0
                        } completion: {
                            guard drawToken == token else { return }
                            var settleTx = Transaction()
                            settleTx.disablesAnimations = true
                            withTransaction(settleTx) {
                                flipAngle = 0
                                flipScale = 1
                                flipShift = 0
                                flipTilt = 0
                            }
                            isFlipping = false
                        }
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.13) {
                            guard drawToken == token else { return }
                            stampID = UUID()
                        }
                    }
                } else {
                    withAnimation(ACPaperMotion.sheetTurn) {
                        card = next
                        flipID = UUID()
                        stampID = UUID()
                        flipAngle = 0
                        flipScale = 1
                        flipShift = 0
                        flipTilt = 0
                        loading = false
                    }
                    isFlipping = false
                }
            }
        }
    }
}

#if os(macOS)
@MainActor final class BlindBoxOverlayState: ObservableObject {
    static let shared = BlindBoxOverlayState()
    @Published var isOpen = false
    func toggle() { isOpen.toggle() }
    func close() { isOpen = false }
}

private struct BlindBoxEscapeCatcher: NSViewRepresentable {
    var active: Bool
    let onEscape: () -> Void

    func makeNSView(context: Context) -> EscapeView {
        let view = EscapeView()
        view.onEscape = onEscape
        view.setActive(active)
        return view
    }

    func updateNSView(_ nsView: EscapeView, context: Context) {
        nsView.onEscape = onEscape
        nsView.setActive(active)
    }

    static func dismantleNSView(_ nsView: EscapeView, coordinator: ()) {
        nsView.remove()
    }

    final class EscapeView: NSView {
        var onEscape: (() -> Void)?
        private var active = false
        private var monitor: Any?

        func setActive(_ value: Bool) {
            active = value
            if active && window != nil { install() }
            else if !active { remove() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil && active { install() } else { remove() }
        }

        private func install() {
            guard monitor == nil, active else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self, self.active, self.window?.isKeyWindow == true else { return event }
                if event.keyCode == 53 {
                    self.onEscape?()
                    return nil
                }
                return event
            }
        }

        func remove() {
            if let m = monitor { NSEvent.removeMonitor(m) }
            monitor = nil
        }

        deinit { remove() }
    }
}

struct BlindBoxOverlayHost: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var state = BlindBoxOverlayState.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment:.topTrailing) {
                if state.isOpen {
                    Color.black.opacity(colorScheme == .dark ? 0.34 : 0.12)
                        .ignoresSafeArea()
                        .onTapGesture { state.close() }
                        .transition(.opacity)

                    let cardW: CGFloat = min(420,max(340,geo.size.width - 32))
                    let cardH: CGFloat = min(454,max(340,geo.size.height - TabStrip.height - 32))
                    BlindBoxCardView(
                        model:model,
                        onOpen:{ entry in
                            state.close()
                            model.open(entry)
                        },
                        onClose:{ state.close() }
                    )
                    .frame(width:cardW,height:cardH)
                    .padding(.top,TabStrip.height + 6)
                    .padding(.trailing,14)
                    .transition(.asymmetric(
                        insertion:.opacity.combined(with:.scale(scale:0.94,anchor:.topTrailing)).combined(with:.offset(y:-10)),
                        removal:.opacity.combined(with:.scale(scale:0.97,anchor:.topTrailing)).combined(with:.offset(y:-6))
                    ))
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topTrailing)
            .animation(ACPaperMotion.sheetTurn,value:state.isOpen)
            .background(BlindBoxEscapeCatcher(active:state.isOpen) { state.close() }.allowsHitTesting(false))
        }
    }
}

struct BlindBoxButton: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var state = BlindBoxOverlayState.shared
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(ACPaperMotion.sheetTurn) { state.toggle() }
        } label: {
            ACHandIcon(kind:.blindBox,size:17,active:state.isOpen,hovered:hovering,inverted:state.isOpen)
                .frame(width:28,height:28)
                .background(state.isOpen ? Color.ink : .clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.2))
        .onHover { hovering = $0 }
        .help(model.localized("旧笔记盲盒"))
    }
}
#endif
