import SwiftUI
import UIKit

struct EditableWorkspace: View {
    @ObservedObject var model: AppModel
    let file: VaultEntry

    private var document: WorkspaceDocument? {
        model.memo("ws:" + file.relativePath) {
            WorkspaceDocument.read(file.url)?.mergingUnlisted(from: model.index?.files ?? [])
        }
    }

    var body: some View {
        let doc = document
        ZStack {
            PaperSurface()
            IOSWorkspaceContent(
                document: doc,
                file: file,
                model: model,
                openPath: { raw in
                    if let match = WorkspaceDocument.resolveEntry(raw, in: model.index?.files, source: doc?.source) {
                        model.open(match)
                    }
                }
            )
        }
    }
}

private struct IOSWorkspaceContent: View {
    let document: WorkspaceDocument?
    let file: VaultEntry
    @ObservedObject var model: AppModel
    let openPath: (String) -> Void
    private var fileID: String { file.id }
    private func localized(_ key: String) -> String { model.localized(key) }

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var showFindBar = false
    @State private var selectedDomain: String?
    @FocusState private var findFocused: Bool

    private var isCompact: Bool { sizeClass == .compact }

    private typealias EntryItem = WorkspaceEntryItem

    var body: some View {
        if let doc = document {
            let needle = showFindBar ? AppModel.searchFold(query.trimmingCharacters(in: .whitespaces)) : ""
            let allItems = doc.unifiedItems(for: file, model: model, needle: needle)
            let domains = uniqueDomains(allItems)
            let hasRoot = allItems.contains { $0.domain.isEmpty }
            let showFilterBar = domains.count > 1 || (domains.count == 1 && hasRoot)
            let activeDomain = selectedDomain.flatMap { domains.contains($0) ? $0 : nil }
            let items = activeDomain == nil ? allItems : allItems.filter { $0.domain == activeDomain }
            let folder = file.relativePath.components(separatedBy: "/").first ?? model.activeModule?.folder ?? ""

            GeometryReader { viewport in
                let vw = viewport.size.width
                let vh = viewport.size.height
                let compact = isCompact || vw < 680
                let colWidth: CGFloat = compact ? max(240, vw - 40) : min(max(340, vw - 88), 760)
                let textLeft: CGFloat = compact ? 20 : max(36, ((vw - colWidth) / 2).rounded(.down))

                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 18 : 24) {
                        VStack(alignment: .leading, spacing: 11) {
                            header(doc, activeDomain: activeDomain, compact: compact)
                            if showFilterBar {
                                filterBar(domains: domains, activeDomain: activeDomain)
                            }
                        }
                        if items.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(items) { item in
                                    IOSWorkspaceIndexRow(title: item.title, isCompact: compact, enabled: !(item.page ?? "").isEmpty) {
                                        if let page = item.page, !page.isEmpty { openPath(page) }
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: colWidth, alignment: .leading)
                    .padding(.leading, textLeft)
                    .padding(.top, (compact ? 18 : 34) + (showFindBar ? 54 : 0))
                    .padding(.bottom, 96)
                    .frame(width: vw, alignment: .topLeading)
                    .frame(minHeight: vh, alignment: .topLeading)
                    .overlay {
                        if !compact, !folder.isEmpty, let root = model.index?.root {
                            IOSHomepageStickerOverlay(
                                stickers: model.stickerState.stickers.filter { $0.module == folder && $0.page == nil },
                                root: root,
                                contentLeft: textLeft,
                                contentWidth: colWidth,
                                leftReserve: 0,
                                viewportWidth: vw,
                                viewportHeight: vh
                            )
                        }
                    }
                }
                .overlay(alignment: compact ? .top : .topTrailing) {
                    if showFindBar {
                        findBar(matchCount: items.count, hasQuery: !needle.isEmpty, compact: compact)
                            .padding(.top, compact ? 10 : 14)
                            .padding(.horizontal, compact ? 20 : 20)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if showFindBar { closeFindBar() } else { openFindBar() }
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel(localized("在页面中查找"))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("acdianFindInPage"))) { note in
                if (note.userInfo?["split"] as? Bool) == true { return }
                openFindBar()
            }
            .onChange(of: fileID) { _, _ in
                showFindBar = false
                query = ""
                selectedDomain = nil
            }
        } else {
            ZStack {
                PaperSurface()
                VStack(spacing: 14) {
                    ACSignalArtwork(kind: .portal, height: 88)
                    HStack(spacing: 6) {
                        ACCropMark(size: 8, opacity: 0.52)
                        Text("ERROR")
                            .font(ACFont.tech(10, weight: .bold))
                            .tracking(1.3)
                            .foregroundStyle(Color.ink.opacity(0.54))
                        ACCropMark(size: 8, opacity: 0.52)
                    }
                    Text(localized("无法读取这个组件。"))
                        .font(.poster(16, weight: .heavy))
                        .tracking(-0.4)
                        .foregroundStyle(Color.ink.opacity(0.78))
                        .multilineTextAlignment(.center)
                }
                .padding(32)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func openFindBar() {
        withAnimation(.easeOut(duration: 0.14)) { showFindBar = true }
        DispatchQueue.main.async { findFocused = true }
    }

    private func closeFindBar() {
        withAnimation(.easeOut(duration: 0.14)) {
            showFindBar = false
            query = ""
        }
        findFocused = false
    }

    private func header(_ doc: WorkspaceDocument, activeDomain: String?, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            ACPosterTitle(text: activeDomain ?? doc.title, size: compact ? 30 : 36)
            ACDoubleRule()
        }
    }

    private func filterBar(domains: [String], activeDomain: String?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                filterTab(label: localized("全部"), active: activeDomain == nil) {
                    withAnimation(ACMotion.silk) { selectedDomain = nil }
                }
                ForEach(domains, id: \.self) { domain in
                    filterTab(label: domain, active: activeDomain == domain) {
                        withAnimation(ACMotion.silk) { selectedDomain = selectedDomain == domain ? nil : domain }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
        }
        .scrollClipDisabled()
    }

    private func stableSeed(_ text: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for byte in text.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    private func filterTab(label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            HStack(spacing: 5) {
                if active {
                    Text("■")
                        .font(ACFont.tech(7))
                        .foregroundStyle(ACPalette.onAccent)
                }
                Text(label)
                    .font(.editorial(12.5, weight: active ? .bold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? ACPalette.onAccent : Color.ink.opacity(0.76))
            .padding(.horizontal, active ? 12 : 10)
            .padding(.vertical, 6.5)
            .background {
                if active {
                    ACTornPaperBackground(fill: ACPalette.accentFill, stripStyle: .pink, seed: stableSeed(label), animatedTear: true)
                        .rotationEffect(.degrees(-0.8))
                } else {
                    Color.canvas
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.30), lineWidth: 1.1))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth: 1.5, haptic: nil))
    }

    private func uniqueDomains(_ items: [EntryItem]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items {
            if !item.domain.isEmpty && seen.insert(item.domain).inserted { result.append(item.domain) }
        }
        return result
    }

    private func findBar(matchCount: Int, hasQuery: Bool, compact: Bool) -> some View {
        HStack(spacing: 8) {
            ACCropMark(size: 7, opacity: 0.55)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.acPink)
            TextField(localized("在页面中查找"), text: $query)
                .textFieldStyle(.plain)
                .font(.editorial(14, weight: .medium))
                .foregroundStyle(Color.ink)
                .focused($findFocused)
                .frame(maxWidth: compact ? .infinity : 200)
                .submitLabel(.search)
            if hasQuery {
                ACKnockoutStamp(text: "\(matchCount)", accent: matchCount == 0, size: 9.5)
            }
            Button { closeFindBar() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 28, height: 28)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28), lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth: 1.5, haptic: .light))
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 40)
        .background(Color.canvas)
        .overlay(Rectangle().strokeBorder(Color.ink, lineWidth: 1.5))
        .background {
            Rectangle()
                .fill(Color.ink)
                .offset(x: 3, y: 3)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ACSpotIllustration(kind: .archiveCrane, height: 92)
            HStack(spacing: 6) {
                ACCropMark(size: 8, opacity: 0.48)
                Text("NO MATCHING FOLIOS")
                    .font(ACFont.tech(10, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(Color.ink.opacity(0.50))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }
}

private struct IOSWorkspaceIndexRow: View {
    let title: String
    let isCompact: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ACHandIcon(kind: .pageDoc, size: 14)
                Text(title)
                    .font(.editorial(isCompact ? 15.5 : 15, weight: .medium))
                    .foregroundStyle(Color.ink.opacity(enabled ? 0.92 : 0.45))
                    .lineLimit(isCompact ? 2 : 1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, isCompact ? 12 : 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.ink.opacity(0.14)).frame(height: 0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth: 1.5, haptic: .light))
        .disabled(!enabled)
    }
}
