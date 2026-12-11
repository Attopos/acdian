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
                    if visibleGroups.isEmpty && visibleSections.isEmpty {
                        emptyState
                    } else {
                        if !visibleGroups.isEmpty {
                            if isCompact {
                                VStack(alignment: .leading, spacing: 14) {
                                    ForEach(visibleGroups) { group in
                                        groupColumn(group)
                                    }
                                }
                            } else {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 18, alignment: .top)], spacing: 18) {
                                    ForEach(visibleGroups) { group in
                                        groupColumn(group)
                                    }
                                }
                            }
                        }
                        if !visibleSections.isEmpty {
                            if isCompact {
                                VStack(alignment: .leading, spacing: 14) {
                                    ForEach(visibleSections) { section in
                                        sectionColumn(section)
                                    }
                                }
                            } else {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 18, alignment: .top)], spacing: 18) {
                                    ForEach(visibleSections) { section in
                                        sectionColumn(section)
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
                .frame(maxWidth: isCompact ? .infinity : 1040, alignment: .leading)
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
        Text(doc.title)
            .font(.system(size: isCompact ? 26 : 30, weight: .bold, design: .serif))
            .tracking(-0.3)
            .foregroundStyle(Color.ink)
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

    private func groupColumn(_ group: WorkspaceGroup) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Circle().fill(accent(group.color)).frame(width: 6, height: 6)
                Text(group.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(group.items.count)")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 10)

            Rectangle().fill(Color.faint).frame(height: 1).padding(.horizontal, 12)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(group.items) { card in
                    IOSWorkspaceTitleRow(title: card.title, enabled: !(card.page ?? "").isEmpty) {
                        if let page = card.page, !page.isEmpty { openPath(page) }
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.wash.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.faint, lineWidth: 1))
    }

    private func sectionColumn(_ section: WorkspaceSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Text(section.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(section.items.count)")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 10)

            Rectangle().fill(Color.faint).frame(height: 1).padding(.horizontal, 12)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(section.items) { asset in
                    IOSWorkspaceTitleRow(title: asset.title, enabled: !asset.page.isEmpty) {
                        openPath(asset.page)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.wash.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.faint, lineWidth: 1))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
            Text(localized("没有匹配的项目")).font(.system(size: 13.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 48)
    }

    private func filteredGroups(_ groups: [WorkspaceGroup], needle: String) -> [WorkspaceGroup] {
        groups.compactMap { group in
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
        sections.compactMap { section in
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

private struct IOSWorkspaceTitleRow: View {
    let title: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Color.ink.opacity(0.88))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
