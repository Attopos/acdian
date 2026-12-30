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

    private struct ItemSection: Identifiable {
        let id: String
        let heading: String?
        let items: [EntryItem]
    }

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
            let ownerModule = model.modules.first(where: { $0.folder == folder }) ?? model.activeModule
            let totem = ACTotemKind.forModule(folder: ownerModule?.folder ?? folder, icon: ownerModule?.icon ?? "")

            GeometryReader { viewport in
                let vw = viewport.size.width
                let vh = viewport.size.height
                let compact = isCompact || vw < 680
                let colWidth: CGFloat = compact ? max(240, vw - 40) : min(max(340, vw - 88), 760)
                let textLeft: CGFloat = compact ? 20 : max(36, ((vw - colWidth) / 2).rounded(.down))
                let maxFeatured = compact ? 2 : (colWidth >= 660 ? 3 : 2)
                let featuredItems: [EntryItem] = needle.isEmpty
                    ? Array(items.filter { !($0.page ?? "").isEmpty }.prefix(maxFeatured))
                    : []
                let featuredIDs = Set(featuredItems.map(\.id))
                let remainingItems = items.filter { !featuredIDs.contains($0.id) }

                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 20 : 26) {
                        header(doc, activeDomain: activeDomain, totem: totem, compact: compact)

                        if showFilterBar {
                            filterBar(domains: domains, activeDomain: activeDomain)
                        }

                        if items.isEmpty {
                            emptyState
                        } else {
                            if !featuredItems.isEmpty {
                                if compact {
                                    VStack(spacing: 10) {
                                        ForEach(featuredItems) { item in
                                            featuredCard(for: item, source: doc.source, compact: true)
                                        }
                                    }
                                } else {
                                    HStack(alignment: .top, spacing: 12) {
                                        ForEach(featuredItems) { item in
                                            featuredCard(for: item, source: doc.source, compact: false)
                                        }
                                    }
                                }
                            }

                            if !remainingItems.isEmpty {
                                let sections = buildSections(remainingItems, activeDomain: activeDomain)
                                VStack(alignment: .leading, spacing: compact ? 22 : 26) {
                                    ForEach(sections) { section in
                                        VStack(alignment: .leading, spacing: 4) {
                                            if let heading = section.heading {
                                                sectionHeader(title: heading)
                                            }
                                            let twoCol = !compact && colWidth >= 560 && isCompactGrid(section.items.map(\.title))
                                            if twoCol {
                                                LazyVGrid(
                                                    columns: [
                                                        GridItem(.flexible(), spacing: 28, alignment: .leading),
                                                        GridItem(.flexible(), spacing: 28, alignment: .leading)
                                                    ],
                                                    alignment: .leading,
                                                    spacing: 0
                                                ) {
                                                    ForEach(section.items) { item in
                                                        IOSWorkspaceIndexRow(title: item.title, isCompact: compact, enabled: !(item.page ?? "").isEmpty) {
                                                            if let page = item.page, !page.isEmpty { openPath(page) }
                                                        }
                                                    }
                                                }
                                            } else {
                                                LazyVStack(alignment: .leading, spacing: 0) {
                                                    ForEach(section.items) { item in
                                                        IOSWorkspaceIndexRow(title: item.title, isCompact: compact, enabled: !(item.page ?? "").isEmpty) {
                                                            if let page = item.page, !page.isEmpty { openPath(page) }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: colWidth, alignment: .leading)
                    .padding(.leading, textLeft)
                    .padding(.top, (compact ? 20 : 38) + (showFindBar ? 56 : 0))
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
                            .padding(.horizontal, 20)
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
                    Text(localized("无法读取这个组件。"))
                        .font(.poster(16, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(Color.ink.opacity(0.74))
                        .multilineTextAlignment(.center)
                }
                .padding(32)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func featuredCard(for item: EntryItem, source: String, compact: Bool) -> some View {
        let resolvedEntry = item.page.flatMap { WorkspaceDocument.resolveEntry($0, in: model.index?.files, source: source) }
        let meta = !item.domain.isEmpty ? item.domain : (!item.date.isEmpty ? item.date : nil)
        return IOSFeaturedExcerptCard(
            model: model,
            entry: resolvedEntry,
            title: item.title,
            meta: meta,
            isCompact: compact
        ) {
            if let page = item.page, !page.isEmpty { openPath(page) }
        }
    }

    private func openFindBar() {
        withAnimation(.easeOut(duration: 0.16)) { showFindBar = true }
        DispatchQueue.main.async { findFocused = true }
    }

    private func closeFindBar() {
        withAnimation(.easeOut(duration: 0.16)) {
            showFindBar = false
            query = ""
        }
        findFocused = false
    }

    private func header(_ doc: WorkspaceDocument, activeDomain: String?, totem: ACTotemKind, compact: Bool) -> some View {
        HStack(alignment: .center, spacing: 14) {
            ACTotemPlaque(kind: totem, size: 46)
            ACPosterTitle(text: activeDomain ?? doc.title, size: compact ? 32 : 36)
            Spacer(minLength: 8)
        }
    }

    private func filterBar(domains: [String], activeDomain: String?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterTab(label: localized("全部"), active: activeDomain == nil) {
                    withAnimation(ACMotion.silk) { selectedDomain = nil }
                }
                ForEach(domains, id: \.self) { domain in
                    filterTab(label: domain, active: activeDomain == domain) {
                        withAnimation(ACMotion.silk) { selectedDomain = selectedDomain == domain ? nil : domain }
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }

    private func filterTab(label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(label)
                .font(.system(size: 13, weight: active ? .semibold : .medium))
                .lineLimit(1)
                .foregroundStyle(active ? ACPalette.rawCotton : Color.ink.opacity(0.72))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(active ? ACPalette.mineralIndigoField : Color.ink.opacity(0.05))
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(ACStampPressStyle(depth: 1.2, haptic: nil))
    }

    private func uniqueDomains(_ items: [EntryItem]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items {
            if !item.domain.isEmpty && seen.insert(item.domain).inserted { result.append(item.domain) }
        }
        return result
    }

    private func buildSections(_ items: [EntryItem], activeDomain: String?) -> [ItemSection] {
        if activeDomain != nil {
            return [ItemSection(id: "flat", heading: nil, items: items)]
        }
        var order: [String] = []
        var buckets: [String: [EntryItem]] = [:]
        var rootItems: [EntryItem] = []
        for item in items {
            if !item.domain.isEmpty {
                if buckets[item.domain] == nil { order.append(item.domain) }
                buckets[item.domain, default: []].append(item)
            } else {
                rootItems.append(item)
            }
        }
        if order.isEmpty || (order.count == 1 && rootItems.isEmpty) {
            return [ItemSection(id: "flat", heading: nil, items: items)]
        }
        var result: [ItemSection] = []
        if !rootItems.isEmpty {
            result.append(ItemSection(id: "root", heading: nil, items: rootItems))
        }
        for key in order {
            if let list = buckets[key] {
                result.append(ItemSection(id: "s:" + key, heading: key, items: list))
            }
        }
        return result
    }

    private func isCompactGrid(_ titles: [String]) -> Bool {
        guard titles.count >= 4 else { return false }
        let shortCount = titles.filter { $0.count <= 14 }.count
        return Double(shortCount) / Double(titles.count) >= 0.7
    }

    private func sectionHeader(title: String) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(ACMotion.silk) { selectedDomain = title }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(ACFont.tech(12, weight: .semibold))
                    .tracking(0.3)
                    .foregroundStyle(ACPalette.mineralIndigo)
                Spacer(minLength: 6)
            }
            .padding(.top, 4)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func findBar(matchCount: Int, hasQuery: Bool, compact: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ACPalette.mineralIndigo)
            TextField(localized("在页面中查找"), text: $query)
                .textFieldStyle(.plain)
                .font(.editorial(14.5, weight: .regular))
                .foregroundStyle(Color.ink)
                .focused($findFocused)
                .frame(maxWidth: compact ? .infinity : 200)
                .submitLabel(.search)
            if hasQuery {
                Text("\(matchCount)")
                    .font(ACFont.tech(11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(matchCount == 0 ? Color.acPink : Color.ink.opacity(0.60))
            }
            Button { closeFindBar() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.ink.opacity(0.68))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.ink.opacity(0.06)))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth: 1.2, haptic: .light))
            .accessibilityLabel(localized("收起"))
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.leading, 14)
        .padding(.trailing, 2)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(ACPalette.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.ink.opacity(0.09), lineWidth: 0.85)
        )
        .shadow(color: .black.opacity(0.06), radius: 14, y: 4)
    }

    private var emptyState: some View {
        ACSpotIllustration(kind: .archiveCrane, height: 92)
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.editorial(15.5, weight: .regular))
                    .foregroundStyle(Color.ink.opacity(enabled ? 0.90 : 0.42))
                    .lineLimit(isCompact ? 2 : 1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth: 1.2, haptic: .light))
        .disabled(!enabled)
    }
}
