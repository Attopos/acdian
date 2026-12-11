import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    @State private var query = ""
    @State private var showFindBar = false
    @FocusState private var findFocused: Bool

    private var document: WorkspaceDocument? {
        let _ = model.indexGeneration
        return WorkspaceDocument.read(file.url)
    }

    var body: some View {
        if let doc = document {
            let needle = showFindBar ? AppModel.searchFold(query.trimmingCharacters(in:.whitespaces)) : ""
            let visibleGroups = filteredGroups(doc.groups,needle:needle)
            let visibleSections = filteredSections(doc.sections,needle:needle)
            let matchCount = visibleGroups.reduce(0) { $0 + $1.items.count } + visibleSections.reduce(0) { $0 + $1.items.count }
            ScrollView {
                VStack(alignment:.leading,spacing:28) {
                    header(doc)
                    if visibleGroups.isEmpty && visibleSections.isEmpty {
                        emptyState
                    } else {
                        if !visibleGroups.isEmpty {
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:270,maximum:360),spacing:20,alignment:.top)],spacing:20) {
                                ForEach(visibleGroups) { group in
                                    groupColumn(group)
                                }
                            }
                        }
                        if !visibleSections.isEmpty {
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:270,maximum:360),spacing:20,alignment:.top)],spacing:20) {
                                ForEach(visibleSections) { section in
                                    sectionColumn(section)
                                }
                            }
                            .padding(.top,visibleGroups.isEmpty ? 0 : 4)
                        }
                    }
                }
                .padding(.horizontal,52)
                .padding(.vertical,40)
                .frame(maxWidth:1120,alignment:.leading)
                .frame(maxWidth:.infinity)
            }
            .background(Color.canvas)
            .overlay(alignment:.topTrailing) {
                if showFindBar {
                    findBar(matchCount:matchCount,hasQuery:!needle.isEmpty)
                        .padding(.top,14)
                        .padding(.trailing,20)
                        .transition(.move(edge:.top).combined(with:.opacity))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { note in
                if (note.userInfo?["split"] as? Bool) == true { return }
                withAnimation(.easeOut(duration:0.14)) { showFindBar = true }
                DispatchQueue.main.async { findFocused = true }
            }
            .onChange(of:file.id) { _, _ in
                showFindBar = false
                query = ""
            }
        } else {
            VStack(spacing:12) {
                Image(systemName:"square.grid.2x2").font(.system(size:40,weight:.ultraLight)).foregroundStyle(Color.acPink)
                Text(model.localized("无法读取这个组件。")).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.canvas)
        }
    }

    private func header(_ doc: WorkspaceDocument) -> some View {
        Text(doc.title).font(.system(size:32,weight:.bold,design:.serif)).tracking(-0.3)
    }

    private func findBar(matchCount: Int, hasQuery: Bool) -> some View {
        HStack(spacing:8) {
            Image(systemName:"magnifyingglass").font(.system(size:12)).foregroundStyle(.secondary)
            TextField(model.localized("在页面中查找"),text:$query)
                .textFieldStyle(.plain)
                .font(.system(size:12.5))
                .focused($findFocused)
                .frame(width:190)
                .onExitCommand { closeFindBar() }
            if hasQuery {
                Text("\(matchCount)")
                    .font(.system(size:11,weight:.medium,design:.monospaced))
                    .foregroundStyle(matchCount == 0 ? Color.acPink : .secondary)
                    .padding(.horizontal,6)
                    .frame(height:18)
                    .background(Color.wash,in:RoundedRectangle(cornerRadius:4,style:.continuous))
            }
            Button { closeFindBar() } label: {
                Image(systemName:"xmark").font(.system(size:10.5,weight:.semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape,modifiers:[])
        }
        .padding(.horizontal,12)
        .frame(height:34)
        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:9,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(Color.faint))
        .shadow(color:.black.opacity(0.08),radius:8,y:3)
    }

    private func closeFindBar() {
        withAnimation(.easeOut(duration:0.14)) {
            showFindBar = false
            query = ""
        }
        findFocused = false
    }

    private func groupColumn(_ group: WorkspaceGroup) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:7) {
                Circle().fill(accent(group.color)).frame(width:6,height:6)
                Text(group.title)
                    .font(.system(size:13,weight:.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength:4)
                Text("\(group.items.count)")
                    .font(.system(size:11,weight:.medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal,14)
            .padding(.top,13)
            .padding(.bottom,10)

            Rectangle().fill(Color.faint).frame(height:1).padding(.horizontal,12)

            VStack(alignment:.leading,spacing:2) {
                ForEach(group.items) { card in
                    WorkspaceTitleRow(title:card.title,enabled:!(card.page ?? "").isEmpty) {
                        if let page = card.page, !page.isEmpty { openPath(page) }
                    }
                }
            }
            .padding(.horizontal,6)
            .padding(.vertical,8)
        }
        .frame(maxWidth:.infinity,alignment:.topLeading)
        .background(Color.wash.opacity(0.4),in:RoundedRectangle(cornerRadius:12,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(Color.faint,lineWidth:1))
    }

    private func sectionColumn(_ section: WorkspaceSection) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:7) {
                Text(section.title)
                    .font(.system(size:13,weight:.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength:4)
                Text("\(section.items.count)")
                    .font(.system(size:11,weight:.medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal,14)
            .padding(.top,13)
            .padding(.bottom,10)

            Rectangle().fill(Color.faint).frame(height:1).padding(.horizontal,12)

            VStack(alignment:.leading,spacing:2) {
                ForEach(section.items) { asset in
                    WorkspaceTitleRow(title:asset.title,enabled:!asset.page.isEmpty) {
                        openPath(asset.page)
                    }
                }
            }
            .padding(.horizontal,6)
            .padding(.vertical,8)
        }
        .frame(maxWidth:.infinity,alignment:.topLeading)
        .background(Color.wash.opacity(0.4),in:RoundedRectangle(cornerRadius:12,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(Color.faint,lineWidth:1))
    }

    private var emptyState: some View {
        VStack(spacing:8) {
            Image(systemName:"magnifyingglass").font(.system(size:26,weight:.light)).foregroundStyle(.secondary)
            Text(model.localized("没有匹配的项目")).font(.system(size:13.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth:.infinity).padding(.vertical,48)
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
            return items.isEmpty ? nil : WorkspaceGroup(id:group.id,title:group.title,color:group.color,items:items)
        }
    }

    private func filteredSections(_ sections: [WorkspaceSection], needle: String) -> [WorkspaceSection] {
        sections.compactMap { section in
            let items = needle.isEmpty ? section.items : section.items.filter { asset in
                AppModel.searchFold(asset.title).contains(needle)
                || AppModel.searchFold(asset.subtitle ?? "").contains(needle)
                || AppModel.searchFold(asset.badge ?? "").contains(needle)
            }
            return items.isEmpty ? nil : WorkspaceSection(id:section.id,title:section.title,items:items)
        }
    }

    private func openPath(_ raw: String) {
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

    private func accent(_ name: String?) -> Color {
        ModuleStyle.tile(name ?? "pink")
    }
}

private struct WorkspaceTitleRow: View {
    let title: String
    let enabled: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action:action) {
            HStack(spacing:8) {
                Text(title)
                    .font(.system(size:13.5,weight:hovered ? .medium : .regular))
                    .foregroundStyle(hovered ? Color.primary : Color.primary.opacity(0.84))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength:4)
                if hovered && enabled {
                    Image(systemName:"chevron.right")
                        .font(.system(size:9.5,weight:.semibold))
                        .foregroundStyle(Color.acPink)
                }
            }
            .padding(.horizontal,8)
            .padding(.vertical,7)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(hovered ? Color.wash : .clear,in:RoundedRectangle(cornerRadius:7,style:.continuous))
            .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovered = $0 }
    }
}
