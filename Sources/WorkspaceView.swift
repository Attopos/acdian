import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    @State private var query = ""
    @State private var showFindBar = false
    @StateObject private var scroll = BookScrollState()
    @FocusState private var findFocused: Bool

    private var document: WorkspaceDocument? {
        model.memo("ws:" + file.relativePath) {
            WorkspaceDocument.read(file.url)?.mergingUnlisted(from: model.index?.files ?? [])
        }
    }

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
            let accent = ModuleStyle.accentColor(model.moduleColor(for: file))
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
                let colWidth = min(max(360, viewport.size.width - 112), 780)
                let textLeft = max(48, ((viewport.size.width - colWidth) / 2).rounded(.down))
                TrackedBookScrollView(state: scroll, accent: accent, inset: 22, trailing: 6) {
                    VStack(alignment: .leading, spacing: 24) {
                        ACEditorialMasthead(
                            title: activeDomain ?? doc.title,
                            breadcrumb: activeDomain != nil ? doc.title : nil,
                            motif: moduleMotif,
                            onClearBreadcrumb: {
                                withAnimation(ACMotion.silk) { model.activeSectionPath = nil }
                            }
                        )

                        if visible.isEmpty {
                            emptyState(hasQuery: !needle.isEmpty)
                        } else {
                            let filterKey = "\(activeDomain ?? "")|\(needle)"
                            let sections = buildSections(visible, activeDomain: activeDomain)
                            VStack(alignment: .leading, spacing: 24) {
                                ForEach(sections) { section in
                                    VStack(alignment: .leading, spacing: 2) {
                                        if activeDomain == nil, let heading = section.heading, !heading.isEmpty {
                                            EditorialSectionHeader(title: heading) {
                                                withAnimation(ACMotion.silk) {
                                                    model.activeSectionPath = heading
                                                }
                                            }
                                        }

                                        LazyVStack(alignment: .leading, spacing: 0) {
                                            ForEach(section.items) { item in
                                                workspaceItemRow(
                                                    item,
                                                    source: doc.source,
                                                    accent: accent,
                                                    firstTitledGroupOrder: firstTitledGroupOrder
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                            .id(filterKey)
                            .transition(.opacity)
                            .animation(ACMotion.silk, value: filterKey)
                        }
                    }
                    .frame(width: colWidth, alignment: .leading)
                    .padding(.leading, textLeft)
                    .padding(.top, 42)
                    .padding(.bottom, 120)
                    .frame(width: viewport.size.width, alignment: .topLeading)
                    .frame(minHeight: viewport.size.height, alignment: .topLeading)
                    .overlay {
                        if !folder.isEmpty {
                            HomepageStickerCanvas(
                                moduleFolder: folder,
                                contentLeft: textLeft,
                                contentWidth: colWidth,
                                leftReserve: 0,
                                viewportHeight: viewport.size.height
                            )
                        }
                    }
                }
                .background(Color.clear)
                .contextMenu {
                    if model.activeModule != nil {
                        Button { model.openStickerLibrary() } label: { Label(model.localized("贴纸库…"), systemImage: "sparkles.rectangle.stack") }
                        Button { model.editingStickers.toggle() } label: {
                            Label(
                                model.localized(model.editingStickers ? "完成贴纸编辑" : "编辑贴纸"),
                                systemImage: model.editingStickers ? "checkmark.circle" : "slider.horizontal.below.square.and.square.filled"
                            )
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if showFindBar {
                        ACFloatingFindBar(
                            query: $query,
                            placeholder: model.localized("在页面中查找"),
                            matchCount: visible.count,
                            isFocused: $findFocused,
                            onSubmit: {
                                if let first = visible.first(where: { !($0.page ?? "").isEmpty }) {
                                    activate(first, source: doc.source)
                                }
                            },
                            onClose: closeFindBar
                        )
                        .padding(.top, 14)
                        .padding(.trailing, 24)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("acdianFindInPage"))) { note in
                    guard !model.showingTrash && !model.showingMarket else { return }
                    if model.selected != nil {
                        let isSplitFind = (note.userInfo?["split"] as? Bool) == true
                        let thisIsSplit = model.splitEntry?.relativePath == file.relativePath
                        let thisIsMain = model.selected?.relativePath == file.relativePath
                        guard (isSplitFind && thisIsSplit) || (!isSplitFind && thisIsMain) else { return }
                    }
                    withAnimation(ACMotion.silk) { showFindBar = true }
                    DispatchQueue.main.async { findFocused = true }
                }
                .onChange(of: file.id) { _, _ in
                    showFindBar = false
                    query = ""
                }
            }
        } else {
            VStack(spacing: 14) {
                ACSignalArtwork(kind: .portal, height: 92)
                Text(model.localized("无法读取这个组件。"))
                    .font(.editorial(14.5, weight: .medium))
                    .foregroundStyle(Color.ink.opacity(0.72))
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PaperSurface())
        }
    }

    private func activate(_ item: EntryItem, source: String?) {
        if let page = item.page, !page.isEmpty {
            openPath(page, source: source)
        }
    }

    @ViewBuilder
    private func itemContextMenu(_ item: EntryItem, source: String?) -> some View {
        if let raw = item.page, let entry = resolveEntry(raw, source: source) {
            Button { model.openInSplit(entry) } label: { Label(model.localized("在分屏中打开"), systemImage: "rectangle.split.2x1") }
            Button { model.services.reveal(entry.url) } label: { Label(model.localized("在 Finder 中显示"), systemImage: "folder") }
            if !model.isReadOnly(entry.relativePath) {
                MoveToMenu(entry: entry)
                Divider()
                Button(role: .destructive) { model.delete(entry) } label: { Label(model.localized("删除"), systemImage: "trash") }
            }
        }
    }

    @ViewBuilder
    private func workspaceItemRow(
        _ item: EntryItem,
        source: String?,
        accent: Color,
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
            WorkspaceDossierRow(
                item: item,
                shortDate: shortDate,
                highlightStatus: isRoseStatus,
                enabled: canOpen,
                onOpen: { activate(item, source: source) },
                onOpenLink: { rawPage in openPath(rawPage, source: source) }
            )
            .contextMenu { itemContextMenu(item, source: source) }
        } else {
            let entry = item.page.flatMap { resolveEntry($0, source: source) }
            let author = (entry?.ext == "md") ? entry.flatMap { model.author(for: $0.relativePath) } : nil
            let meta: String? = {
                if let a = author?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
                    return a
                }
                return shortDate
            }()
            EditorialIndexRow(
                title: item.title,
                accent: accent,
                byline: meta,
                enabled: canOpen
            ) {
                activate(item, source: source)
            }
            .contextMenu { itemContextMenu(item, source: source) }
        }
    }

    fileprivate static func formatShortDate(_ raw: String) -> String? {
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

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            query = ""
        }
        findFocused = false
    }

    private func emptyState(hasQuery: Bool) -> some View {
        ACCutoutArtView(
            motif: hasQuery ? .specimenLoupe : .archiveBox,
            polarity: .roseOnWhite,
            cornerRadius: 16
        )
        .frame(width: 96, height: 96)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func resolveEntry(_ raw: String, source: String?) -> VaultEntry? {
        WorkspaceDocument.resolveEntry(raw, in: model.index?.files, source: source)
    }

    private func openPath(_ raw: String, source: String?) {
        if let match = resolveEntry(raw, source: source) { model.open(match) }
    }
}

private struct WorkspaceDossierRow: View {
    let item: WorkspaceEntryItem
    let shortDate: String?
    let highlightStatus: Bool
    let enabled: Bool
    let onOpen: () -> Void
    let onOpenLink: (String) -> Void
    @State private var hovered = false

    var body: some View {
        let lit = hovered && enabled
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(item.title)
                            .font(.editorial(15.5, weight: .semibold))
                            .foregroundStyle(lit ? Color.acPink : Color.ink.opacity(enabled ? 1.0 : 0.55))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if let role = item.role, !role.isEmpty {
                            Text(role)
                                .font(ACFont.tech(11.5))
                                .foregroundStyle(Color.ink.opacity(0.48))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }

                        Spacer(minLength: 8)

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
            .buttonStyle(.plain)
            .disabled(!enabled)

            if !item.links.isEmpty {
                HStack(spacing: 6) {
                    ForEach(item.links) { link in
                        WorkspaceDossierLinkPill(title: link.title) {
                            onOpenLink(link.page)
                        }
                    }
                    Spacer(minLength: 0)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if enabled { onOpen() }
                        }
                }
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.ink.opacity(lit ? 0.035 : 0))
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.ink.opacity(0.07))
                .frame(height: 0.65)
                .padding(.horizontal, 10)
        }
        .padding(.horizontal, -10)
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle, value: lit)
    }
}

private struct WorkspaceDossierLinkPill: View {
    let title: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text("↗ " + title)
                .font(ACFont.tech(10.5, weight: .medium))
                .foregroundStyle(hovered ? Color.acPink : Color.ink.opacity(0.62))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(hovered ? Color.acPink.opacity(0.10) : Color.ink.opacity(0.045))
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(ACStampPressStyle(depth: 1))
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle, value: hovered)
    }
}
