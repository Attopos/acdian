import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    @State private var query = ""
    @State private var commandText = ""
    @State private var clipConfirmed = false
    @State private var showFindBar = false
    @State private var selectedDomain: String?
    @State private var selectedSub: String?
    @State private var asyncExcerpts: [String: String] = [:]
    @StateObject private var scroll = BookScrollState()
    @FocusState private var findFocused: Bool

    private var document: WorkspaceDocument? {
        model.memo("ws:" + file.relativePath) {
            WorkspaceDocument.read(file.url)?.mergingUnlisted(from: model.index?.files ?? [])
        }
    }

    private typealias EntryItem = WorkspaceEntryItem

    var body: some View {
        if let doc = document {
            let trimmedCmd = commandText.trimmingCharacters(in: .whitespacesAndNewlines)
            let isClipCmd = StudioInlineCommandBar.looksLikeClipPayload(trimmedCmd)
            let inlineNeedle = isClipCmd ? "" : AppModel.searchFold(trimmedCmd)
            let findNeedle = showFindBar ? AppModel.searchFold(query.trimmingCharacters(in: .whitespaces)) : ""
            let needle = !inlineNeedle.isEmpty ? inlineNeedle : findNeedle
            let accent = ModuleStyle.accentColor(model.moduleColor(for: file))
            let folder = file.relativePath.components(separatedBy: "/").first ?? model.activeModule?.folder ?? ""
            let allItems = doc.unifiedItems(for: file, model: model, needle: needle)
            let groups = buildDomainGroups(allItems)
            let hasRoot = allItems.contains { $0.domain.isEmpty }
            let hasRail = groups.count > 1 || (groups.count == 1 && hasRoot)
            let activeDomain = selectedDomain.flatMap { top in groups.contains { $0.name == top } ? top : nil }
            let items = activeDomain == nil ? allItems : allItems.filter { $0.domain == activeDomain }

            let featuredCount: Int = {
                guard needle.isEmpty, items.count >= 2 else { return 0 }
                return min(3, items.count)
            }()
            let featuredItems = Array(items.prefix(featuredCount))
            let featuredIDs = Set(featuredItems.map(\.id))
            let archiveItems = items.filter { !featuredIDs.contains($0.id) }
            let featuredTaskKey = featuredItems.compactMap(\.page).joined(separator: "|")

            GeometryReader { viewport in
                let colWidth = min(max(360, viewport.size.width - 112), 780)
                let textLeft = max(48, ((viewport.size.width - colWidth) / 2).rounded(.down))
                TrackedBookScrollView(state: scroll, accent: accent, inset: 22, trailing: 6) {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(alignment: .center, spacing: 11) {
                                Text(activeDomain ?? doc.title)
                                    .font(.editorial(34, weight: .regular))
                                    .tracking(-0.6)
                                    .foregroundStyle(Color.ink)
                                    .lineLimit(1)
                                ACMastheadMotif()
                                Spacer(minLength: 0)
                            }

                            StudioInlineCommandBar(
                                text: $commandText,
                                placeholder: model.localized("搜索笔记，或粘贴链接剪藏…"),
                                confirmed: clipConfirmed
                            ) {
                                submitWorkspaceCommand(items: items, source: doc.source, folder: folder)
                            }

                            if hasRail {
                                StudioFilterBar(
                                    groups: groups,
                                    allLabel: model.localized("全部"),
                                    selectedTop: $selectedDomain,
                                    selectedSub: $selectedSub,
                                    activeTop: activeDomain,
                                    activeSub: nil
                                )
                            }
                        }

                        if items.isEmpty {
                            emptyState
                        } else {
                            let filterKey = "\(activeDomain ?? "")|\(needle)"
                            VStack(alignment: .leading, spacing: 26) {
                                if !featuredItems.isEmpty {
                                    featuredDeck(featuredItems, source: doc.source, activeDomain: activeDomain, colWidth: colWidth)
                                }

                                if !archiveItems.isEmpty {
                                    let sections = buildSections(archiveItems, activeDomain: activeDomain)
                                    VStack(alignment: .leading, spacing: 22) {
                                        ForEach(sections) { section in
                                            VStack(alignment: .leading, spacing: 4) {
                                                if let heading = section.heading {
                                                    EditorialSectionHeader(title: heading, count: section.items.count, accent: accent) {
                                                        withAnimation(ACMotion.silk) { selectedDomain = heading }
                                                    }
                                                }
                                                LazyVStack(alignment: .leading, spacing: 0) {
                                                    ForEach(section.items) { item in
                                                        workspaceItemRow(item, source: doc.source, activeDomain: activeDomain, accent: accent)
                                                    }
                                                }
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
                .task(id: featuredTaskKey) {
                    await loadMissingExcerpts(for: featuredItems, source: doc.source)
                }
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
                        findBar(matchCount: items.count, hasQuery: !needle.isEmpty)
                            .padding(.top, 14)
                            .padding(.trailing, 20)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("acdianFindInPage"))) { note in
                    let isSplitFind = (note.userInfo?["split"] as? Bool) == true
                    let thisIsSplit = model.splitEntry?.relativePath == file.relativePath && model.selected != nil
                    guard isSplitFind == thisIsSplit else { return }
                    withAnimation(ACMotion.silk) { showFindBar = true }
                    DispatchQueue.main.async { findFocused = true }
                }
                .onChange(of: file.id) { _, _ in
                    showFindBar = false
                    query = ""
                    commandText = ""
                    selectedDomain = nil
                    selectedSub = nil
                    asyncExcerpts = [:]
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

    private struct ItemSection: Identifiable {
        let id: String
        let heading: String?
        let items: [EntryItem]
    }

    private func submitWorkspaceCommand(items: [EntryItem], source: String?, folder: String) {
        let trimmed = commandText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if StudioInlineCommandBar.looksLikeClipPayload(trimmed) {
            let target = (!folder.isEmpty && !model.isReadOnly(folder)) ? folder : ShareClipConstants.inboxFolder
            model.clipInput(trimmed, folder: target)
            commandText = ""
            withAnimation(ACMotion.gentle) { clipConfirmed = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(ACMotion.gentle) { clipConfirmed = false }
            }
            return
        }
        if let first = items.first, let page = first.page, !page.isEmpty {
            commandText = ""
            openPath(page, source: source)
        }
    }

    @ViewBuilder
    private func featuredDeck(_ items: [EntryItem], source: String?, activeDomain: String?, colWidth: CGFloat) -> some View {
        let specs = resolveWorkspaceArtSpecs(for: items)
        if items.count >= 2 && colWidth >= 560 {
            HStack(alignment: .top, spacing: 16) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    featuredCard(for: item, source: source, activeDomain: activeDomain, artSpec: specs[idx], fillHeight: true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    featuredCard(for: item, source: source, activeDomain: activeDomain, artSpec: specs[idx], fillHeight: false)
                }
            }
        }
    }

    private func resolveWorkspaceArtSpecs(for items: [EntryItem]) -> [(motif: ACCutoutMotif, polarity: ACCutoutPolarity)] {
        var used = Set<ACCutoutMotif>()
        return items.enumerated().map { idx, item in
            ACCutoutMotif.forFeaturedCard(path: item.page ?? item.id, tag: item.domain, slot: idx, used: &used)
        }
    }

    private func featuredCard(for item: EntryItem, source: String?, activeDomain: String?, artSpec: (motif: ACCutoutMotif, polarity: ACCutoutPolarity), fillHeight: Bool) -> some View {
        let entry = item.page.flatMap { resolveEntry($0, source: source) }
        let tag: String? = item.domain.isEmpty ? nil : item.domain
        let dateText: String? = item.date.isEmpty ? nil : item.date.uppercased()
        let author: String? = {
            if let entry, entry.ext == "md", let a = model.author(for: entry.relativePath), !a.isEmpty {
                return a
            }
            return nil
        }()
        let excerpt: String? = {
            guard let entry, entry.ext == "md" else { return nil }
            if let hit = model.cachedExcerpt(for: entry.relativePath), !hit.isEmpty {
                return hit
            }
            if let loaded = asyncExcerpts[entry.relativePath], !loaded.isEmpty {
                return loaded
            }
            return nil
        }()
        let canOpen = !(item.page ?? "").isEmpty

        return StudioFeaturedCard(
            title: item.title,
            tag: tag,
            dateText: dateText,
            byline: author,
            excerpt: excerpt,
            motif: artSpec.motif,
            polarity: artSpec.polarity,
            fillHeight: fillHeight,
            enabled: canOpen,
            onOpen: {
                if let page = item.page, !page.isEmpty {
                    openPath(page, source: source)
                }
            }
        )
        .contextMenu { itemContextMenu(item, source: source) }
    }

    private func loadMissingExcerpts(for items: [EntryItem], source: String?) async {
        var misses: [(String, URL)] = []
        for item in items {
            guard let raw = item.page, !raw.isEmpty,
                  let entry = resolveEntry(raw, source: source),
                  entry.ext == "md" else { continue }
            if model.cachedExcerpt(for: entry.relativePath) == nil && asyncExcerpts[entry.relativePath] == nil {
                misses.append((entry.relativePath, entry.url))
            }
        }
        guard !misses.isEmpty else { return }
        let loaded: [String: String] = await Task.detached(priority: .userInitiated) {
            var map: [String: String] = [:]
            for (path, url) in misses {
                if Task.isCancelled { break }
                map[path] = AppModel.loadHeadExcerpt(at: url, maxChars: 136) ?? ""
            }
            return map
        }.value
        guard !Task.isCancelled else { return }
        for (path, text) in loaded {
            asyncExcerpts[path] = text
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

    private func workspaceItemRow(_ item: EntryItem, source: String?, activeDomain: String?, accent: Color) -> some View {
        let entry = item.page.flatMap { resolveEntry($0, source: source) }
        let author = (entry?.ext == "md") ? entry.flatMap { model.author(for: $0.relativePath) } : nil
        let meta: String? = {
            if let author, !author.isEmpty { return author }
            if !item.date.isEmpty { return item.date }
            return (activeDomain == nil && !item.domain.isEmpty) ? item.domain : nil
        }()
        return EditorialIndexRow(
            title: item.title,
            accent: accent,
            byline: meta,
            enabled: !(item.page ?? "").isEmpty
        ) {
            if let page = item.page, !page.isEmpty { openPath(page, source: source) }
        }
        .contextMenu { itemContextMenu(item, source: source) }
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

    private func findBar(matchCount: Int, hasQuery: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.ink.opacity(0.48))

            TextField("", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(Color.ink)
                .focused($findFocused)
                .frame(width: 186)
                .accessibilityLabel(model.localized("在页面中查找"))
                .onExitCommand { closeFindBar() }

            if hasQuery {
                Text("\(matchCount)")
                    .font(ACFont.tech(10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(matchCount == 0 ? Color.acPink : Color.ink.opacity(0.54))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(matchCount == 0 ? Color.acPink.opacity(0.12) : Color.ink.opacity(0.055))
                    )
            }

            Button { closeFindBar() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.ink.opacity(0.62))
                    .frame(width: 22, height: 22)
                    .background(
                        Circle()
                            .fill(Color.ink.opacity(0.055))
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(ACStampPressStyle(depth: 1.0))
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(ACPalette.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.ink.opacity(0.11), lineWidth: 0.85)
        )
        .shadow(color: .black.opacity(0.07), radius: 14, x: 0, y: 4)
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            query = ""
        }
        findFocused = false
    }

    private var emptyState: some View {
        ACSpotIllustration(kind: .archiveCrane, height: 96)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
    }

    private func buildDomainGroups(_ items: [EntryItem]) -> [SubtagGroup] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for item in items where !item.domain.isEmpty {
            if counts[item.domain] == nil { order.append(item.domain) }
            counts[item.domain, default: 0] += 1
        }
        return order.map { SubtagGroup(name: $0, count: counts[$0] ?? 0, children: []) }
    }

    private func resolveEntry(_ raw: String, source: String?) -> VaultEntry? {
        WorkspaceDocument.resolveEntry(raw, in: model.index?.files, source: source)
    }

    private func openPath(_ raw: String, source: String?) {
        if let match = resolveEntry(raw, source: source) { model.open(match) }
    }
}
