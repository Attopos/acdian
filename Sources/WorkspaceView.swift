import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    @State private var query = ""
    @State private var showFindBar = false
    @State private var selectedDomain: String?
    @State private var selectedSub: String?
    @FocusState private var findFocused: Bool

    private var document: WorkspaceDocument? {
        let _ = model.indexGeneration
        return WorkspaceDocument.read(file.url)
    }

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
            let needle = showFindBar ? AppModel.searchFold(query.trimmingCharacters(in:.whitespaces)) : ""
            let allItems = unifiedItems(doc,needle:needle)
            let groups = buildDomainGroups(allItems)
            let hasRoot = allItems.contains { $0.domain.isEmpty }
            let showRail = groups.count > 1 || (groups.count == 1 && hasRoot)
            let activeDomain = selectedDomain.flatMap { top in groups.contains { $0.name == top } ? top : nil }
            let items = activeDomain == nil ? allItems : allItems.filter { $0.domain == activeDomain }
            ScrollView {
                HStack(alignment:.top,spacing:48) {
                    if showRail {
                        SubtagRail(groups:groups,totalCount:allItems.count,allLabel:model.localized("全部"),selectedTop:$selectedDomain,selectedSub:$selectedSub)
                            .frame(width:208,alignment:.leading)
                            .padding(.top,14)
                    }
                    VStack(alignment:.leading,spacing:22) {
                        VStack(alignment:.leading,spacing:6) {
                            header(doc)
                            if activeDomain == nil, let mod = model.activeModule, let resume = model.lastReadPage(in:mod) {
                                ContinueReadingRow(title:AppModel.editableName(resume)) { model.open(resume) }
                            }
                        }
                        if items.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(alignment:.leading,spacing:0) {
                                ForEach(Array(items.enumerated()),id:\.element.id) { index, item in
                                    if index > 0 {
                                        Rectangle().fill(Color.faint).frame(height:1).padding(.horizontal,10)
                                    }
                                    WorkspaceIndexRow(title:item.title,domain:item.domain,showDomainOnHover:activeDomain == nil && !item.domain.isEmpty,enabled:!(item.page ?? "").isEmpty,onOpen:{
                                        if let page = item.page, !page.isEmpty { openPath(page) }
                                    },onDomain:{ picked in
                                        withAnimation(.easeOut(duration:0.15)) { selectedDomain = selectedDomain == picked ? nil : picked }
                                    })
                                    .contextMenu {
                                        if let raw = item.page, let entry = resolveEntry(raw) {
                                            Button { model.openInSplit(entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                                            Button { model.services.reveal(entry.url) } label: { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
                                            if !model.isReadOnly(entry.relativePath) {
                                                MoveToMenu(entry:entry)
                                                Divider()
                                                Button(role:.destructive) { model.delete(entry) } label: { Label(model.localized("删除"),systemImage:"trash") }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
                .padding(.horizontal,48)
                .padding(.vertical,44)
                .frame(maxWidth:showRail ? 1020 : 760,alignment:.leading)
                .frame(maxWidth:.infinity)
            }
            .background(PaperSurface())
            .overlay(alignment:.topTrailing) {
                if showFindBar {
                    findBar(matchCount:items.count,hasQuery:!needle.isEmpty)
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
                selectedDomain = nil
                selectedSub = nil
            }
        } else {
            VStack(spacing:12) {
                Image(systemName:"square.grid.2x2").font(.system(size:40,weight:.ultraLight)).foregroundStyle(Color.acPink)
                Text(model.localized("无法读取这个组件。")).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(PaperSurface())
        }
    }

    private func header(_ doc: WorkspaceDocument) -> some View {
        Text(doc.title).font(.system(size:32,weight:.bold,design:.serif)).tracking(-0.3).padding(.horizontal,10)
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

    private var emptyState: some View {
        VStack(spacing:8) {
            Image(systemName:"magnifyingglass").font(.system(size:26,weight:.light)).foregroundStyle(.secondary)
            Text(model.localized("没有匹配的项目")).font(.system(size:13.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth:.infinity).padding(.vertical,48)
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
                    list.append(EntryItem(id:"g:\(group.id):\(card.id)",title:card.title,domain:group.title,page:card.page,date:card.date ?? "",order:order))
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
                    list.append(EntryItem(id:"s:\(section.id):\(asset.id)",title:asset.title,domain:section.title,page:asset.page,date:"",order:order))
                }
            }
        }
        return list.sorted { a, b in
            if a.date != b.date { return a.date > b.date }
            return a.order < b.order
        }
    }

    private func buildDomainGroups(_ items: [EntryItem]) -> [SubtagGroup] {
        var order: [String] = []
        var counts: [String:Int] = [:]
        for item in items where !item.domain.isEmpty {
            if counts[item.domain] == nil { order.append(item.domain) }
            counts[item.domain,default:0] += 1
        }
        return order.map { SubtagGroup(name:$0,count:counts[$0] ?? 0,children:[]) }
    }

    private func resolveEntry(_ raw: String) -> VaultEntry? {
        guard let files = model.index?.files else { return nil }
        if let exact = files.first(where: { $0.relativePath == raw }) { return exact }
        let stem = (raw as NSString).lastPathComponent
        return files.first(where: { $0.name == stem || ($0.name as NSString).deletingPathExtension == stem })
    }

    private func openPath(_ raw: String) {
        if let match = resolveEntry(raw) { model.open(match) }
    }
}

private struct WorkspaceIndexRow: View {
    let title: String
    let domain: String
    let showDomainOnHover: Bool
    let enabled: Bool
    let onOpen: () -> Void
    let onDomain: (String) -> Void
    @State private var hovered = false
    @State private var domainHovered = false

    var body: some View {
        HStack(alignment:.firstTextBaseline,spacing:16) {
            Button(action:onOpen) {
                Text(title)
                    .font(.system(size:14.5,weight:hovered ? .medium : .regular))
                    .foregroundStyle(hovered ? Color.primary : Color.primary.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            if showDomainOnHover && hovered {
                Button { onDomain(domain) } label: {
                    Text(domain)
                        .font(.system(size:11.5))
                        .foregroundStyle(domainHovered ? Color.acPink : Color.secondary.opacity(0.55))
                        .lineLimit(1)
                        .padding(.horizontal,4).padding(.vertical,2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { domainHovered = $0 }
            }
        }
        .padding(.horizontal,10)
        .padding(.vertical,11)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(hovered ? Color.wash : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
        .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
        .onHover { hovered = $0 }
    }
}
