import SwiftUI

struct EditableWorkspace: View {
    @ObservedObject var model: AppModel
    let file: VaultEntry

    private var document: WorkspaceDocument? {
        let _ = model.indexGeneration
        return WorkspaceDocument.read(file.url)?.mergingUnlisted(from: model.index?.files ?? [])
    }

    var body: some View {
        ZStack {
            PaperSurface()
            IOSWorkspaceContent(
                document: document,
                file: file,
                model: model,
                openPath: { raw in
                    if let match = WorkspaceDocument.resolveEntry(raw, in: model.index?.files) {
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
