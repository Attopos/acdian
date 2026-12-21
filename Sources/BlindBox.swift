import SwiftUI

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
        var map = (UserDefaults.standard.dictionary(forKey:seenKey) as? [String:Double]) ?? [:]
        map[relativePath] = Date().timeIntervalSince1970
        UserDefaults.standard.set(map,forKey:seenKey)
    }

    static func candidates(from index: VaultIndex?, isReadOnly: (String) -> Bool) -> [VaultEntry] {
        guard let files = index?.files else { return [] }
        let eligible = files.filter { file in
            file.ext == "md"
                && !file.isDirectory
                && !file.name.hasPrefix(".")
                && !file.relativePath.hasPrefix("Attachments/")
                && !isReadOnly(file.relativePath)
                && !CloudFiles.isNotDownloaded(file.url)
        }
        guard !eligible.isEmpty else { return [] }
        let now = Date()
        let old90 = eligible.filter { ($0.modified ?? now) <= now.addingTimeInterval(-90 * 86400) }
        let basePool: [VaultEntry]
        if !old90.isEmpty { basePool = old90 }
        else {
            let old30 = eligible.filter { ($0.modified ?? now) <= now.addingTimeInterval(-30 * 86400) }
            basePool = old30.isEmpty ? eligible : old30
        }
        let cutoff = now.timeIntervalSince1970 - cooldownSeconds
        let seen = (UserDefaults.standard.dictionary(forKey:seenKey) as? [String:Double]) ?? [:]
        let fresh = basePool.filter { (seen[$0.relativePath] ?? 0) < cutoff }
        if !fresh.isEmpty { return fresh }
        UserDefaults.standard.removeObject(forKey:seenKey)
        return basePool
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

struct BlindBoxCardView: View {
    @ObservedObject var model: AppModel
    let onOpen: (VaultEntry) -> Void
    let onClose: () -> Void

    @State private var card: BlindBoxCard?
    @State private var drawOffset = 0
    @State private var loading = true
    @State private var flipID = UUID()
    @State private var flipAngle: Double = 0
    @State private var emptyRock = false

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                Image(systemName:"shippingbox")
                    .font(.system(size:13,weight:.medium))
                    .foregroundStyle(accent)
                if let card {
                    Text(card.ageLabel)
                        .font(.system(size:12,weight:.medium))
                        .foregroundStyle(.secondary)
                    ForEach(card.tags,id:\.self) { tag in
                        Text(tag)
                            .font(.system(size:11,weight:.medium))
                            .foregroundStyle(accent)
                            .padding(.horizontal,8)
                            .padding(.vertical,3)
                            .background(accent.opacity(0.11),in:Capsule())
                            .lineLimit(1)
                    }
                }
                Spacer(minLength:4)
                Button { onClose() } label: {
                    Image(systemName:"xmark")
                        .font(.system(size:11.5,weight:.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width:26,height:26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal,20)
            .padding(.top,18)
            .padding(.bottom,10)

            if loading && card == nil {
                HStack {
                    Spacer()
                    ProgressView().padding(.vertical,36)
                    Spacer()
                }
                #if os(iOS)
                .frame(maxHeight:.infinity)
                #else
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                #endif
            } else if let card {
                #if os(iOS)
                BlindBoxBodyWebView(model:model,entry:card.entry,text:card.rawText)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .rotation3DEffect(.degrees(flipAngle),axis:(x:0,y:1,z:0),perspective:0.55)
                #else
                ScrollView(.vertical,showsIndicators:false) {
                    VStack(alignment:.leading,spacing:12) {
                        Text(card.title)
                            .font(.editorial(21,weight:.semibold))
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal:false,vertical:true)
                        if !card.rawText.isEmpty {
                            if let attr = try? AttributedString(markdown:card.rawText,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) {
                                Text(attr)
                                    .font(.editorial(14.5))
                                    .foregroundStyle(Color.ink.opacity(0.86))
                                    .lineSpacing(6)
                                    .fixedSize(horizontal:false,vertical:true)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                            } else {
                                Text(card.rawText)
                                    .font(.editorial(14.5))
                                    .foregroundStyle(Color.ink.opacity(0.86))
                                    .lineSpacing(6)
                                    .fixedSize(horizontal:false,vertical:true)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                    }
                    .padding(.horizontal,20)
                    .padding(.vertical,6)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                .id(flipID)
                .rotation3DEffect(.degrees(flipAngle),axis:(x:0,y:1,z:0),perspective:0.55)
                .transition(.opacity.combined(with:.scale(scale:0.97)))
                #endif

                Divider().overlay(Color.faint)
                HStack(spacing:10) {
                    Button {
                        #if os(iOS)
                        UIImpactFeedbackGenerator(style:.light).impactOccurred()
                        #endif
                        withAnimation(.easeIn(duration:0.12)) { flipAngle = 14 }
                        drawOffset += 1
                        draw(excluding:card.entry.relativePath)
                    } label: {
                        Label(model.localized("换一张"),systemImage:"shuffle")
                            .font(.system(size:13.5,weight:.medium))
                            .foregroundStyle(Color.ink)
                            .padding(.horizontal,14)
                            .padding(.vertical,9)
                            .background(Color.wash,in:Capsule())
                            .overlay(Capsule().strokeBorder(Color.faint,lineWidth:1))
                    }
                    .buttonStyle(.plain)
                    .disabled(card.totalCandidates <= 1)

                    Spacer()

                    Button {
                        let target = card.entry
                        onClose()
                        onOpen(target)
                    } label: {
                        Text(model.localized("打开这篇"))
                            .font(.system(size:13.5,weight:.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal,18)
                            .padding(.vertical,9)
                            .background(accent,in:Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal,20)
                .padding(.vertical,14)
            } else {
                Image(systemName:"shippingbox")
                    .font(.system(size:34,weight:.ultraLight))
                    .foregroundStyle(.secondary.opacity(0.75))
                    .rotationEffect(.degrees(emptyRock ? 6 : -6))
                    .animation(.easeInOut(duration:1.4).repeatForever(autoreverses:true),value:emptyRock)
                    .onAppear { emptyRock = true }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .padding(.vertical,38)
            }
        }
        .background(Color.canvas)
        .onAppear {
            if card == nil { draw(excluding:nil) }
        }
    }

    private var accent: Color {
        #if os(macOS)
        model.accentColor
        #else
        Color.acPink
        #endif
    }

    private func draw(excluding previousPath: String?) {
        let pool = BlindBoxPicker.candidates(from:model.index,isReadOnly:{ model.isReadOnly($0) })
        guard let entry = BlindBoxPicker.pick(from:pool,offset:drawOffset,excluding:previousPath) else {
            loading = false
            card = nil
            return
        }
        let title = AppModel.editableName(entry)
        let pathParts = entry.relativePath.split(separator:"/").map(String.init)
        let dirParts = pathParts.count > 1 ? Array(pathParts.dropLast()) : []
        let moduleName = dirParts.first ?? ""
        let ageLabel = BlindBoxPicker.ageText(for:entry.modified)
        let root = model.index?.root
        let count = pool.count
        BlindBoxPicker.markSeen(entry.relativePath)
        loading = true
        Task.detached(priority:.userInitiated) {
            let rawText = BlindBoxPicker.readBody(from:entry.url,root:root)
            let next = BlindBoxCard(entry:entry,title:title,moduleName:moduleName,tags:dirParts,ageLabel:ageLabel,rawText:rawText,totalCandidates:count)
            await MainActor.run {
                flipAngle = -14
                withAnimation(.spring(response:0.32,dampingFraction:0.74)) {
                    card = next
                    flipID = UUID()
                    flipAngle = 0
                    loading = false
                }
            }
        }
    }
}

#if os(macOS)
struct BlindBoxButton: View {
    @EnvironmentObject var model: AppModel
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName:"shippingbox")
                .font(.system(size:14.5,weight:.medium))
                .frame(width:32,height:32)
                .background(hovering || open ? Color.wash : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(hovering || open ? model.accentColor : Color.secondary)
        .onHover { hovering = $0 }
        .help(model.localized("旧笔记盲盒"))
        .popover(isPresented:$open,arrowEdge:.bottom) {
            BlindBoxCardView(model:model,onOpen:{ model.open($0) },onClose:{ open = false })
                .frame(width:400,height:420)
        }
    }
}
#endif
