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
    @State private var selectedDomain: String?
    @FocusState private var findFocused: Bool

    private var isCompact: Bool { sizeClass == .compact }

    private struct EntryItem: Identifiable {
        let id: String
        let title: String
        let domain: String
        let page: String?
        let date: String
        let order: Int
    }

    var body: some View {
        if let doc = document {
            let needle = showFindBar ? AppModel.searchFold(query.trimmingCharacters(in: .whitespaces)) : ""
            let allItems = unifiedItems(doc, needle: needle)
            let domains = uniqueDomains(allItems)
            let hasRoot = allItems.contains { $0.domain.isEmpty }
            let showFilterBar = domains.count > 1 || (domains.count == 1 && hasRoot)
            let activeDomain = selectedDomain.flatMap { domains.contains($0) ? $0 : nil }
            let items = activeDomain == nil ? allItems : allItems.filter { $0.domain == activeDomain }

            ScrollView {
                VStack(alignment: .leading, spacing: isCompact ? 16 : 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        header(doc)
                        if showFilterBar {
                            filterBar(domains: domains, activeDomain: activeDomain)
                        }
                    }
                    if items.isEmpty {
                        emptyState
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {
                                    Rectangle().fill(Color.faint).frame(height: 1).padding(.horizontal, isCompact ? 4 : 10)
                                }
                                IOSWorkspaceIndexRow(title: item.title, isCompact: isCompact, enabled: !(item.page ?? "").isEmpty) {
                                    if let page = item.page, !page.isEmpty { openPath(page) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, isCompact ? 16 : 36)
                .padding(.vertical, isCompact ? 16 : 28)
                .padding(.top, showFindBar ? 48 : 0)
                .frame(maxWidth: isCompact ? .infinity : 740, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Color.canvas)
            .overlay(alignment: isCompact ? .top : .topTrailing) {
                if showFindBar {
                    findBar(matchCount: items.count, hasQuery: !needle.isEmpty)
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
                selectedDomain = nil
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
            .padding(.horizontal, isCompact ? 4 : 10)
    }

    private func filterBar(domains: [String], activeDomain: String?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                filterTab(label: localized("全部"), active: activeDomain == nil) {
                    withAnimation(.easeOut(duration: 0.15)) { selectedDomain = nil }
                }
                ForEach(domains, id: \.self) { domain in
                    filterTab(label: domain, active: activeDomain == domain) {
                        withAnimation(.easeOut(duration: 0.15)) { selectedDomain = selectedDomain == domain ? nil : domain }
                    }
                }
            }
            .padding(.horizontal, isCompact ? 4 : 10)
        }
    }

    private func filterTab(label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 13, weight: active ? .medium : .regular))
                    .foregroundStyle(active ? Color.acPink : Color.secondary.opacity(0.75))
                    .lineLimit(1)
                Rectangle()
                    .fill(active ? Color.acPink : .clear)
                    .frame(height: 1.5)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.top, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func uniqueDomains(_ items: [EntryItem]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items {
            if !item.domain.isEmpty && seen.insert(item.domain).inserted { result.append(item.domain) }
        }
        return result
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

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
            Text(localized("没有匹配的项目")).font(.system(size: 13.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 48)
    }

    private func unifiedItems(_ doc: WorkspaceDocument, needle: String) -> [EntryItem] {
        var list: [EntryItem] = []
        var order = 0
        for group in doc.groups {
            for card in group.items {
                order += 1
                let match = needle.isEmpty
                    || AppModel.searchFold(card.title).contains(needle)
                    || AppModel.searchFold(group.title).contains(needle)
                    || AppModel.searchFold(card.role ?? "").contains(needle)
                    || AppModel.searchFold(card.summary ?? "").contains(needle)
                    || (card.tags ?? []).contains { AppModel.searchFold($0).contains(needle) }
                    || (card.links ?? []).contains { AppModel.searchFold($0.title).contains(needle) }
                if match {
                    list.append(EntryItem(id: "g:\(group.id):\(card.id)", title: card.title, domain: group.title, page: card.page, date: card.date ?? "", order: order))
                }
            }
        }
        for section in doc.sections {
            for asset in section.items {
                order += 1
                let match = needle.isEmpty
                    || AppModel.searchFold(asset.title).contains(needle)
                    || AppModel.searchFold(section.title).contains(needle)
                    || AppModel.searchFold(asset.subtitle ?? "").contains(needle)
                    || AppModel.searchFold(asset.badge ?? "").contains(needle)
                if match {
                    list.append(EntryItem(id: "s:\(section.id):\(asset.id)", title: asset.title, domain: section.title, page: asset.page, date: "", order: order))
                }
            }
        }
        return list.sorted { a, b in
            if a.date != b.date { return a.date > b.date }
            return a.order < b.order
        }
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
                Image(systemName: "doc.text")
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Color.secondary.opacity(0.42))
                    .frame(width: 15, alignment: .center)
                Text(title)
                    .font(.system(size: isCompact ? 15.5 : 14.5, weight: .regular, design: .serif))
                    .foregroundStyle(Color.ink.opacity(0.88))
                    .lineLimit(isCompact ? 2 : 1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, isCompact ? 4 : 10)
            .padding(.vertical, isCompact ? 12 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
