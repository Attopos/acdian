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
    @FocusState private var findFocused: Bool

    private var isCompact: Bool { sizeClass == .compact }

    private typealias EntryItem = WorkspaceEntryItem

    private struct DomainGroup: Identifiable {
        let name: String
        let groupOrder: Int
        var id: String { name }
    }

    private struct ItemSection: Identifiable {
        let id: String
        let heading: String?
        let groupOrder: Int
        let items: [EntryItem]
    }

    var body: some View {
        if let doc = document {
            let needle = showFindBar ? AppModel.searchFold(query.trimmingCharacters(in: .whitespacesAndNewlines)) : ""
            let folder = file.relativePath.components(separatedBy: "/").first ?? model.activeModule?.folder ?? ""
            let moduleMotif = ACCutoutMotif.forModule(
                folder: folder,
                icon: model.activeModule?.icon ?? "",
                kindString: "pages"
            ).motif
            let baseItems = doc.unifiedItems(for: file, model: model, needle: "")
            let groups = buildDomainGroups(baseItems)
            let firstTitledGroupOrder = groups.first?.groupOrder ?? 1
            let activeDomain = model.activeSectionPath.flatMap { sel in
                groups.contains(where: { $0.name == sel }) ? sel : nil
            }
            let matchedItems = needle.isEmpty ? baseItems : doc.unifiedItems(for: file, model: model, needle: needle)
            let visible = activeDomain == nil ? matchedItems : matchedItems.filter { $0.domain == activeDomain }

            GeometryReader { viewport in
                let vw = viewport.size.width
                let vh = viewport.size.height
                let compact = isCompact || vw < 680
                let colWidth: CGFloat = compact ? max(240, vw - 40) : min(max(340, vw - 88), 780)
                let textLeft: CGFloat = compact ? 20 : max(36, ((vw - colWidth) / 2).rounded(.down))

                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 20 : 24) {
                        ACEditorialMasthead(
                            title: activeDomain ?? doc.title,
                            breadcrumb: activeDomain != nil ? doc.title : nil,
                            motif: moduleMotif,
                            compact: compact,
                            onClearBreadcrumb: {
                                withAnimation(ACMotion.silk) { model.activeSectionPath = nil }
                            }
                        )

                        if visible.isEmpty {
                            emptyState(hasQuery: !needle.isEmpty)
                        } else {
                            let sections = buildSections(visible, activeDomain: activeDomain)
                            VStack(alignment: .leading, spacing: compact ? 20 : 24) {
                                ForEach(sections) { section in
                                    VStack(alignment: .leading, spacing: 4) {
                                        if activeDomain == nil, let heading = section.heading, !heading.isEmpty {
                                            sectionHeader(title: heading)
                                        }
                                        LazyVStack(alignment: .leading, spacing: 0) {
                                            ForEach(section.items) { item in
                                                workspaceItemRow(
                                                    item,
                                                    source: doc.source,
                                                    compact: compact,
                                                    firstTitledGroupOrder: firstTitledGroupOrder
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: colWidth, alignment: .leading)
                    .padding(.leading, textLeft)
                    .padding(.top, (compact ? 18 : 38) + (showFindBar ? 54 : 0))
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
                .scrollDismissesKeyboard(.interactively)
                .overlay(alignment: compact ? .top : .topTrailing) {
                    if showFindBar {
                        ACFloatingFindBar(
                            query: $query,
                            placeholder: localized("在页面中查找"),
                            matchCount: visible.count,
                            isFocused: $findFocused,
                            onSubmit: {
                                if let first = visible.first(where: { !($0.page ?? "").isEmpty }),
                                   let page = first.page {
                                    openPath(page)
                                }
                            },
                            onClose: closeFindBar
                        )
                        .padding(.top, compact ? 10 : 14)
                        .padding(.horizontal, 20)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if groups.count > 1 {
                        Menu {
                            Button {
                                withAnimation(ACMotion.silk) { model.activeSectionPath = nil }
                            } label: {
                                if activeDomain == nil {
                                    Label(localized("全部"), systemImage: "checkmark")
                                } else {
                                    Text(localized("全部"))
                                }
                            }
                            Divider()
                            ForEach(groups) { group in
                                Button {
                                    withAnimation(ACMotion.silk) { model.activeSectionPath = group.name }
                                } label: {
                                    if activeDomain == group.name {
                                        Label(group.name, systemImage: "checkmark")
                                    } else {
                                        Text(group.name)
                                    }
                                }
                            }
                        } label: {
                            ACCharcoalIcon(
                                glyph: .outline,
                                size: 16.5,
                                active: activeDomain != nil,
                                tint: activeDomain != nil ? .rose : .ink
                            )
                        }
                        .accessibilityLabel(localized("筛选"))
                        .accessibilityIdentifier("workspaceSectionMenu")
                    }

                    Button {
                        if showFindBar { closeFindBar() } else { openFindBar() }
                    } label: {
                        ACCharcoalIcon(
                            glyph: .search,
                            size: 16.5,
                            active: showFindBar,
                            tint: showFindBar ? .rose : .ink
                        )
                    }
                    .accessibilityLabel(localized("在页面中查找"))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("acdianFindInPage"))) { note in
                let isSplitFind = (note.userInfo?["split"] as? Bool) == true
                let thisIsSplit = model.splitEntry?.relativePath == file.relativePath && model.selected != nil
                guard isSplitFind == thisIsSplit else { return }
                openFindBar()
            }
            .onChange(of: fileID) { _, _ in
                showFindBar = false
                query = ""
                findFocused = false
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

    @ViewBuilder
    private func workspaceItemRow(
        _ item: EntryItem,
        source: String?,
        compact: Bool,
        firstTitledGroupOrder: Int
    ) -> some View {
        let hasRichMeta = (item.role?.isEmpty == false)
            || !item.status.isEmpty
            || (item.summary?.isEmpty == false)
            || !item.links.isEmpty
        let shortDate = Self.formatShortDate(item.date)
        let canOpen = !(item.page ?? "").isEmpty

        if hasRichMeta {
            let isRoseStatus = item.groupOrder == 1
                || item.groupOrder == firstTitledGroupOrder
                || item.status.contains("进行")
                || item.status.contains("面")
                || item.status.contains("等")
                || item.status.localizedCaseInsensitiveContains("core")
            IOSWorkspaceDossierRow(
                item: item,
                shortDate: shortDate,
                highlightStatus: isRoseStatus,
                isCompact: compact,
                enabled: canOpen,
                onOpen: {
                    if let page = item.page, !page.isEmpty { openPath(page) }
                },
                onOpenLink: { rawPage in
                    openPath(rawPage)
                }
            )
            .contextMenu { itemContextMenu(item, source: source) }
        } else {
            let entry = item.page.flatMap { WorkspaceDocument.resolveEntry($0, in: model.index?.files, source: source) }
            let author = (entry?.ext == "md") ? entry.flatMap { model.author(for: $0.relativePath) } : nil
            let meta: String? = {
                if let a = author?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
                    return a
                }
                return shortDate
            }()
            IOSWorkspaceIndexRow(
                title: item.title,
                meta: meta,
                isCompact: compact,
                enabled: canOpen
            ) {
                if let page = item.page, !page.isEmpty { openPath(page) }
            }
            .contextMenu { itemContextMenu(item, source: source) }
        }
    }

    @ViewBuilder
    private func itemContextMenu(_ item: EntryItem, source: String?) -> some View {
        if let raw = item.page,
           let entry = WorkspaceDocument.resolveEntry(raw, in: model.index?.files, source: source) {
            if sizeClass != .compact {
                Button { model.openInSplit(entry) } label: { Label(localized("在分屏中打开"), systemImage: "rectangle.split.2x1") }
            }
            if !model.isReadOnly(entry.relativePath) {
                Button(role: .destructive) { model.delete(entry) } label: { Label(localized("移到垃圾桶"), systemImage: "trash") }
            }
        }
    }

    private static func formatShortDate(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(whereSeparator: { $0 == "-" || $0 == "/" || $0 == "." })
        if parts.count == 3,
           parts[0].count == 4,
           let year = Int(parts[0]),
           let month = Int(parts[1]),
           let day = Int(parts[2]),
           (1...12).contains(month),
           (1...31).contains(day) {
            let currentYear = Calendar.current.component(.year, from: Date())
            if year == currentYear {
                return String(format: "%02d-%02d", month, day)
            }
            return String(format: "%04d-%02d-%02d", year, month, day)
        }
        if parts.count == 2,
           parts[0].count == 4,
           let year = Int(parts[0]),
           let month = Int(parts[1]),
           (1...12).contains(month) {
            return String(format: "%04d-%02d", year, month)
        }
        return trimmed
    }

    private func openFindBar() {
        withAnimation(ACMotion.silk) { showFindBar = true }
        DispatchQueue.main.async { findFocused = true }
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            query = ""
        }
        findFocused = false
    }

    private func buildDomainGroups(_ items: [EntryItem]) -> [DomainGroup] {
        var seen: [String: Int] = [:]
        var ordered: [DomainGroup] = []
        for item in items.sorted(by: { $0.groupOrder == $1.groupOrder ? $0.order < $1.order : $0.groupOrder < $1.groupOrder }) {
            guard !item.domain.isEmpty else { continue }
            if seen[item.domain] == nil {
                seen[item.domain] = item.groupOrder
                ordered.append(DomainGroup(name: item.domain, groupOrder: item.groupOrder))
            }
        }
        return ordered
    }

    private func buildSections(_ items: [EntryItem], activeDomain: String?) -> [ItemSection] {
        let ordered = items.sorted { a, b in
            if a.groupOrder != b.groupOrder { return a.groupOrder < b.groupOrder }
            return a.order < b.order
        }
        if activeDomain != nil {
            return [ItemSection(id: "flat", heading: nil, groupOrder: ordered.first?.groupOrder ?? 0, items: ordered)]
        }

        struct BucketKey: Hashable {
            let groupOrder: Int
            let domain: String
        }

        var keys: [BucketKey] = []
        var buckets: [BucketKey: [EntryItem]] = [:]
        for item in ordered {
            let key = BucketKey(groupOrder: item.groupOrder, domain: item.domain)
            if buckets[key] == nil {
                keys.append(key)
            }
            buckets[key, default: []].append(item)
        }

        let sortedKeys = keys.sorted { $0.groupOrder < $1.groupOrder }
        return sortedKeys.compactMap { key in
            guard let list = buckets[key], !list.isEmpty else { return nil }
            let heading = key.domain.isEmpty ? nil : key.domain
            return ItemSection(
                id: "s:\(key.groupOrder):\(key.domain)",
                heading: heading,
                groupOrder: key.groupOrder,
                items: list
            )
        }
    }

    private func sectionHeader(title: String) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(ACMotion.silk) { model.activeSectionPath = title }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.editorial(13, weight: .semibold))
                    .foregroundStyle(Color.acPink)
                Spacer(minLength: 6)
            }
            .padding(.top, 4)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func emptyState(hasQuery: Bool) -> some View {
        ACCutoutArtView(
            motif: hasQuery ? .specimenLoupe : .archiveBox,
            polarity: .roseOnWhite,
            cornerRadius: 16
        )
        .frame(width: 92, height: 92)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }
}

private struct IOSWorkspaceDossierRow: View {
    let item: WorkspaceEntryItem
    let shortDate: String?
    let highlightStatus: Bool
    let isCompact: Bool
    let enabled: Bool
    let onOpen: () -> Void
    let onOpenLink: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.title)
                            .font(.editorial(15.5, weight: .semibold))
                            .foregroundStyle(Color.ink.opacity(enabled ? 0.96 : 0.50))
                            .lineLimit(isCompact ? 2 : 1)
                            .multilineTextAlignment(.leading)

                        if !isCompact, let role = item.role, !role.isEmpty {
                            Text(role)
                                .font(ACFont.tech(11.5))
                                .foregroundStyle(Color.ink.opacity(0.48))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }

                        Spacer(minLength: 6)

                        if !item.status.isEmpty {
                            Text(item.status)
                                .font(ACFont.tech(10.5, weight: .semibold))
                                .foregroundStyle(highlightStatus ? Color.acPink : Color.ink.opacity(0.58))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(highlightStatus ? Color.acPink.opacity(0.10) : Color.ink.opacity(0.055))
                                )
                        }

                        if let shortDate, !shortDate.isEmpty {
                            Text(shortDate)
                                .font(ACFont.tech(11))
                                .monospacedDigit()
                                .foregroundStyle(Color.ink.opacity(0.38))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    if isCompact, let role = item.role, !role.isEmpty {
                        Text(role)
                            .font(ACFont.tech(11.5))
                            .foregroundStyle(Color.ink.opacity(0.48))
                            .lineLimit(1)
                    }

                    if let summary = item.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.ink.opacity(0.54))
                            .lineLimit(2)
                            .lineSpacing(3)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth: 1.2, haptic: .light))
            .disabled(!enabled)

            if !item.links.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.links) { link in
                            Button {
                                onOpenLink(link.page)
                            } label: {
                                Text("↗ " + link.title)
                                    .font(ACFont.tech(10.5, weight: .medium))
                                    .foregroundStyle(Color.ink.opacity(0.64))
                                    .lineLimit(1)
                                    .padding(.horizontal, 8.5)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(Color.ink.opacity(0.05))
                                    )
                                    .contentShape(Capsule(style: .continuous))
                            }
                            .buttonStyle(ACStampPressStyle(depth: 1.0, haptic: .light))
                        }
                    }
                }
                .padding(.top, 1)
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.ink.opacity(0.075))
                .frame(height: 0.65)
        }
    }
}

private struct IOSWorkspaceIndexRow: View {
    let title: String
    var meta: String? = nil
    let isCompact: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(.editorial(15.5, weight: .regular))
                    .foregroundStyle(Color.ink.opacity(enabled ? 0.90 : 0.42))
                    .lineLimit(isCompact ? 2 : 1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if let meta, !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color.ink.opacity(0.44))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.ink.opacity(0.075))
                    .frame(height: 0.65)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth: 1.2, haptic: .light))
        .disabled(!enabled)
    }
}
