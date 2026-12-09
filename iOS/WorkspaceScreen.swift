import SwiftUI

struct EditableWorkspace: View {
    @ObservedObject var model: AppModel
    let file: VaultEntry

    private var document: WorkspaceDocument? {
        let _ = model.indexGeneration
        return WorkspaceDocument.read(file.url)
    }

    var body: some View {
        IOSWorkspaceContent(
            document: document,
            fileID: file.id,
            localized: { model.localized($0) },
            openPath: { raw in
                guard let files = model.index?.files else { return }
                if let exact = files.first(where: { $0.relativePath == raw }) {
                    model.open(exact)
                    return
                }
                let stem = (raw as NSString).lastPathComponent
                if let match = files.first(where: { $0.name == stem || ($0.name as NSString).deletingPathExtension == stem }) {
                    model.open(match)
                }
            }
        )
    }
}

struct WorkspaceScreen: View {
    @EnvironmentObject private var store: ReaderStore
    @EnvironmentObject private var router: ReaderRouter
    let file: VaultEntry
    let data: Data

    private var document: WorkspaceDocument? {
        try? JSONDecoder().decode(WorkspaceDocument.self, from: data)
    }

    var body: some View {
        IOSWorkspaceContent(
            document: document,
            fileID: file.id,
            localized: { store.localized($0) },
            openPath: { raw in
                guard let files = store.index?.files else { return }
                if let exact = files.first(where: { $0.relativePath == raw }) {
                    router.push(exact.relativePath, fragment: "")
                    return
                }
                let stem = (raw as NSString).lastPathComponent
                if let match = files.first(where: { $0.name == stem || ($0.name as NSString).deletingPathExtension == stem }) {
                    router.push(match.relativePath, fragment: "")
                }
            }
        )
        .toolbar {
            if let source = document?.source, !source.isEmpty, store.folder(source) != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: Route.folder(source)) {
                        Image(systemName: "list.bullet")
                    }
                    .accessibilityLabel(store.localized("页面"))
                }
            }
        }
    }
}

private struct IOSWorkspaceContent: View {
    let document: WorkspaceDocument?
    let fileID: String
    let localized: (String) -> String
    let openPath: (String) -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedGroup = "all"
    @State private var query = ""
    @State private var showFindBar = false
    @FocusState private var findFocused: Bool

    private var isCompact: Bool { sizeClass == .compact }

    var body: some View {
        if let doc = document {
            let needle = showFindBar ? AppModel.searchFold(query.trimmingCharacters(in: .whitespaces)) : ""
            let visibleGroups = filteredGroups(doc.groups, needle: needle)
            let visibleSections = filteredSections(doc.sections, needle: needle)
            let matchCount = visibleGroups.reduce(0) { $0 + $1.items.count } + visibleSections.reduce(0) { $0 + $1.items.count }

            ScrollView {
                VStack(alignment: .leading, spacing: isCompact ? 18 : 24) {
                    header(doc)
                    tabBar(doc)
                    if visibleGroups.isEmpty && visibleSections.isEmpty {
                        emptyState
                    } else {
                        if !visibleGroups.isEmpty {
                            VStack(alignment: .leading, spacing: isCompact ? 16 : 20) {
                                ForEach(visibleGroups) { group in
                                    groupBlock(group, showHeader: selectedGroup == "all" || !needle.isEmpty)
                                }
                            }
                        }
                        if !visibleSections.isEmpty {
                            if isCompact {
                                VStack(alignment: .leading, spacing: 14) {
                                    ForEach(visibleSections) { section in
                                        sectionBlock(section)
                                    }
                                }
                            } else {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320, maximum: 500), spacing: 16, alignment: .top)], spacing: 16) {
                                    ForEach(visibleSections) { section in
                                        sectionBlock(section)
                                    }
                                }
                                .padding(.top, visibleGroups.isEmpty ? 0 : 4)
                            }
                        }
                    }
                }
                .padding(.horizontal, isCompact ? 16 : 36)
                .padding(.vertical, isCompact ? 16 : 28)
                .padding(.top, showFindBar ? 48 : 0)
                .frame(maxWidth: isCompact ? .infinity : 920, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Color.canvas)
            .overlay(alignment: isCompact ? .top : .topTrailing) {
                if showFindBar {
                    findBar(matchCount: matchCount, hasQuery: !needle.isEmpty)
                        .padding(.top, isCompact ? 8 : 14)
                        .padding(.horizontal, isCompact ? 16 : 20)
                        .transition(.move(edge: .top).combined(with: .opacity))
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
                selectedGroup = "all"
            }
        } else {
            ReaderEmptyState(icon: "square.grid.2x2", message: localized("无法读取这个组件。"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.canvas)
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

    private func header(_ doc: WorkspaceDocument) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(doc.title)
                .font(.system(size: isCompact ? 24 : 28, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(Color.ink)
            if let subtitle = doc.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: isCompact ? 13 : 13.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func findBar(matchCount: Int, hasQuery: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(.secondary)
            TextField(localized("在页面中查找"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($findFocused)
                .frame(maxWidth: isCompact ? .infinity : 200)
                .submitLabel(.search)
            if hasQuery {
                Text("\(matchCount)")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(matchCount == 0 ? Color.acPink : .secondary)
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(Color.wash, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            Button { closeFindBar() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 40)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.faint))
        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
    }

    private func tabBar(_ doc: WorkspaceDocument) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: isCompact ? 16 : 20) {
                    tabButton(id: "all", title: localized("全部"), count: doc.groups.reduce(0) { $0 + $1.items.count })
                    ForEach(doc.groups) { group in
                        tabButton(id: group.id, title: group.title, count: group.items.count)
                    }
                }
            }
            Rectangle().fill(Color.faint).frame(height: 1)
        }
    }

    private func tabButton(id: String, title: String, count: Int) -> some View {
        let active = selectedGroup == id
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { selectedGroup = id }
        } label: {
            VStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: isCompact ? 13.5 : 13, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? Color.ink : .secondary)
                    Text("\(count)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(active ? Color.acPink : .secondary.opacity(0.7))
                }
                Rectangle()
                    .fill(active ? Color.acPink : .clear)
                    .frame(height: 2)
            }
            .padding(.top, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func groupBlock(_ group: WorkspaceGroup, showHeader: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if showHeader {
                HStack(spacing: 7) {
                    Circle().fill(accent(group.color)).frame(width: 6, height: 6)
                    Text(group.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Text("\(group.items.count)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary)
                }
                .padding(.leading, 2)
            }
            VStack(spacing: 0) {
                ForEach(Array(group.items.enumerated()), id: \.element.id) { idx, card in
                    IOSWorkspaceCardRow(card: card, isCompact: isCompact, accent: accent(card.color ?? group.color), openPath: openPath)
                    if idx < group.items.count - 1 {
                        Rectangle().fill(Color.faint).frame(height: 1).padding(.horizontal, isCompact ? 14 : 16)
                    }
                }
            }
            .background(Color.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.faint))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func sectionBlock(_ section: WorkspaceSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(section.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
            VStack(spacing: 0) {
                ForEach(Array(section.items.enumerated()), id: \.element.id) { idx, asset in
                    IOSWorkspaceAssetRow(asset: asset, isCompact: isCompact, openPath: openPath)
                    if idx < section.items.count - 1 {
                        Rectangle().fill(Color.faint).frame(height: 1).padding(.leading, 40)
                    }
                }
            }
            .background(Color.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.faint))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
            Text(localized("没有匹配的项目")).font(.system(size: 13.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func filteredGroups(_ groups: [WorkspaceGroup], needle: String) -> [WorkspaceGroup] {
        groups.compactMap { group in
            if selectedGroup != "all" && needle.isEmpty && group.id != selectedGroup { return nil }
            let items = (needle.isEmpty ? group.items : group.items.filter { card in
                AppModel.searchFold(card.title).contains(needle)
                || AppModel.searchFold(card.role ?? "").contains(needle)
                || AppModel.searchFold(card.summary ?? "").contains(needle)
                || (card.tags ?? []).contains { AppModel.searchFold($0).contains(needle) }
                || (card.links ?? []).contains { AppModel.searchFold($0.title).contains(needle) }
            }).sorted { ($0.date ?? "") > ($1.date ?? "") }
            return items.isEmpty ? nil : WorkspaceGroup(id: group.id, title: group.title, color: group.color, items: items)
        }
    }

    private func filteredSections(_ sections: [WorkspaceSection], needle: String) -> [WorkspaceSection] {
        if selectedGroup != "all" && needle.isEmpty { return [] }
        return sections.compactMap { section in
            let items = needle.isEmpty ? section.items : section.items.filter { asset in
                AppModel.searchFold(asset.title).contains(needle)
                || AppModel.searchFold(asset.subtitle ?? "").contains(needle)
                || AppModel.searchFold(asset.badge ?? "").contains(needle)
            }
            return items.isEmpty ? nil : WorkspaceSection(id: section.id, title: section.title, items: items)
        }
    }

    private func accent(_ name: String?) -> Color {
        ModuleStyle.tile(name ?? "pink")
    }
}

private struct IOSWorkspaceCardRow: View {
    let card: WorkspaceCard
    let isCompact: Bool
    let accent: Color
    let openPath: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.title)
                    .font(.system(size: isCompact ? 15.5 : 15, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !isCompact, let role = card.role, !role.isEmpty {
                    Text(role)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if !isCompact, let date = card.date, !date.isEmpty {
                    Text(date)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                if !card.status.isEmpty {
                    Text(card.status)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(accent.opacity(0.12), in: Capsule())
                }
            }

            if isCompact, ((card.role?.isEmpty == false) || (card.date?.isEmpty == false)) {
                HStack(spacing: 8) {
                    if let role = card.role, !role.isEmpty {
                        Text(role).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if let date = card.date, !date.isEmpty {
                        Text(date).font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary)
                    }
                }
            }

            if let summary = card.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size: isCompact ? 13.5 : 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(isCompact ? 3 : 2)
                    .lineSpacing(2.5)
            }

            let tags = card.tags ?? []
            let links = card.links ?? []
            if !tags.isEmpty || !links.isEmpty {
                if isCompact {
                    VStack(alignment: .leading, spacing: 8) {
                        if !tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(tags, id: \.self) { tag in
                                        Text("#" + tag).font(.system(size: 11.5)).foregroundStyle(.tertiary)
                                    }
                                }
                            }
                        }
                        if !links.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(links) { link in
                                        Button { openPath(link.page) } label: {
                                            HStack(spacing: 4) {
                                                Text(link.title).font(.system(size: 12, weight: .medium))
                                                Image(systemName: "arrow.up.right").font(.system(size: 9.5, weight: .semibold))
                                            }
                                            .foregroundStyle(Color.acPink)
                                            .padding(.horizontal, 9)
                                            .frame(height: 28)
                                            .background(Color.wash, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                } else {
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            ForEach(tags, id: \.self) { tag in
                                Text("#" + tag).font(.system(size: 11.5)).foregroundStyle(.tertiary)
                            }
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 12) {
                            ForEach(links) { link in
                                Button { openPath(link.page) } label: {
                                    HStack(spacing: 3) {
                                        Text(link.title).font(.system(size: 12, weight: .medium))
                                        Image(systemName: "arrow.up.right").font(.system(size: 9.5, weight: .semibold))
                                    }
                                    .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(.horizontal, isCompact ? 14 : 16)
        .padding(.vertical, isCompact ? 13 : 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if let page = card.page, !page.isEmpty { openPath(page) }
        }
    }
}

private struct IOSWorkspaceAssetRow: View {
    let asset: WorkspaceAsset
    let isCompact: Bool
    let openPath: (String) -> Void

    var body: some View {
        Button { openPath(asset.page) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: asset.icon ?? "doc.text")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary.opacity(0.75))
                    .frame(width: 20, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(asset.title)
                            .font(.system(size: isCompact ? 14 : 13.5, weight: .medium))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let badge = asset.badge, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .frame(height: 17)
                                .background(Color.wash, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    if let subtitle = asset.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                            .lineSpacing(2)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, isCompact ? 12 : 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
