import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    @State private var selectedGroup = "all"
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
                    tabBar(doc)
                    if visibleGroups.isEmpty && visibleSections.isEmpty {
                        emptyState
                    } else {
                        if !visibleGroups.isEmpty {
                            VStack(alignment:.leading,spacing:34) {
                                ForEach(visibleGroups) { group in
                                    groupBlock(group,showHeader:selectedGroup == "all")
                                }
                            }
                        }
                        if !visibleSections.isEmpty {
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:340,maximum:520),spacing:18,alignment:.top)],spacing:18) {
                                ForEach(visibleSections) { section in
                                    sectionBlock(section)
                                }
                            }
                            .padding(.top,visibleGroups.isEmpty ? 0 : 10)
                        }
                    }
                }
                .padding(.horizontal,52)
                .padding(.vertical,40)
                .frame(maxWidth:1020,alignment:.leading)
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
        VStack(alignment:.leading,spacing:8) {
            Text(doc.title).font(.system(size:32,weight:.bold,design:.serif)).tracking(-0.3)
            if let subtitle = doc.subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.system(size:14)).foregroundStyle(.secondary).lineSpacing(4)
            }
        }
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

    private func tabBar(_ doc: WorkspaceDocument) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:20) {
                tabButton(id:"all",title:model.localized("全部"),count:doc.groups.reduce(0) { $0 + $1.items.count })
                ForEach(doc.groups) { group in
                    tabButton(id:group.id,title:group.title,count:group.items.count)
                }
                Spacer(minLength:0)
            }
            Rectangle().fill(Color.faint).frame(height:1)
        }
    }

    private func tabButton(id: String, title: String, count: Int) -> some View {
        let active = selectedGroup == id
        return Button {
            withAnimation(.easeOut(duration:0.15)) { selectedGroup = id }
        } label: {
            VStack(spacing:8) {
                HStack(spacing:5) {
                    Text(title).font(.system(size:13,weight:active ? .semibold : .regular))
                        .foregroundStyle(active ? Color.primary : Color.secondary)
                    Text("\(count)").font(.system(size:11.5,weight:.medium).monospacedDigit())
                        .foregroundStyle(active ? Color.acPink : Color.secondary.opacity(0.6))
                }
                Rectangle().fill(active ? Color.acPink : .clear).frame(height:2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func groupBlock(_ group: WorkspaceGroup, showHeader: Bool) -> some View {
        VStack(alignment:.leading,spacing:14) {
            if showHeader {
                HStack(spacing:7) {
                    Circle().fill(accent(group.color)).frame(width:6,height:6)
                    Text(group.title.uppercased()).font(.system(size:11.5,weight:.semibold)).tracking(0.8).foregroundStyle(.secondary)
                    Text("\(group.items.count)").font(.system(size:11,weight:.medium).monospacedDigit()).foregroundStyle(.tertiary)
                    Spacer()
                }
                .padding(.horizontal,2)
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:340,maximum:520),spacing:16,alignment:.top)],spacing:14) {
                ForEach(group.items) { card in
                    WorkspacePipelineRow(card:card,groupID:group.id,groupColor:group.color,openPath:openPath)
                }
            }
        }
    }

    private func sectionBlock(_ section: WorkspaceSection) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                Text(section.title).font(.system(size:12,weight:.semibold)).foregroundStyle(.secondary)
                Text("\(section.items.count)").font(.system(size:11,weight:.medium).monospacedDigit()).foregroundStyle(.tertiary)
                Spacer()
            }
            .padding(.horizontal,2)
            VStack(spacing:0) {
                ForEach(Array(section.items.enumerated()),id:\.element.id) { index, asset in
                    if index > 0 {
                        Rectangle().fill(Color.faint).frame(height:1).padding(.horizontal,14)
                    }
                    WorkspaceAssetRow(asset:asset,openPath:openPath)
                }
            }
            .background(Color.wash.opacity(0.55),in:RoundedRectangle(cornerRadius:10,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.faint,lineWidth:1))
            .clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
        }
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
            if selectedGroup != "all" && needle.isEmpty && group.id != selectedGroup { return nil }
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
        if selectedGroup != "all" && needle.isEmpty { return [] }
        return sections.compactMap { section in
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

private struct WorkspacePipelineRow: View {
    let card: WorkspaceCard
    let groupID: String
    let groupColor: String?
    let openPath: (String) -> Void
    @State private var hovered = false

    private var tint: Color { ModuleStyle.tile(card.color ?? groupColor ?? "pink") }

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(alignment:.center,spacing:8) {
                if let role = card.role, !role.isEmpty {
                    Text(role).font(.system(size:11,weight:.medium)).foregroundStyle(tint)
                        .padding(.horizontal,7).padding(.vertical,2)
                        .background(tint.opacity(0.1),in:Capsule())
                }
                if groupID == "active" && !card.status.isEmpty {
                    Text(card.status).font(.system(size:11,weight:.semibold)).foregroundStyle(tint)
                        .padding(.horizontal,7).padding(.vertical,2)
                        .background(tint.opacity(0.14),in:Capsule())
                }
                Spacer(minLength:8)
                if let date = card.date, !date.isEmpty {
                    Text(date).font(.system(size:11).monospacedDigit()).foregroundStyle(.tertiary)
                }
            }

            Text(card.title)
                .font(.system(size:16,weight:.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal:false,vertical:true)

            if let summary = card.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size:13))
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .lineLimit(3)
                    .fixedSize(horizontal:false,vertical:true)
            }

            if !(card.tags ?? []).isEmpty || !(card.links ?? []).isEmpty {
                HStack(alignment:.center,spacing:10) {
                    HStack(spacing:8) {
                        ForEach(card.tags ?? [],id:\.self) { tag in
                            Text("#\(tag)").font(.system(size:11.5)).foregroundStyle(.tertiary)
                        }
                    }
                    Spacer(minLength:8)
                    HStack(spacing:12) {
                        ForEach(card.links ?? []) { link in
                            WorkspaceInlineLink(link:link,openPath:openPath)
                        }
                    }
                }
                .padding(.top,4)
            }
        }
        .padding(.horizontal,18).padding(.vertical,16)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(hovered ? Color.wash.opacity(0.95) : Color.wash.opacity(0.35),in:RoundedRectangle(cornerRadius:12,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(hovered ? tint.opacity(0.35) : Color.faint,lineWidth:1))
        .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
        .onHover { hovered = $0 }
        .onTapGesture {
            if let page = card.page, !page.isEmpty { openPath(page) }
        }
    }
}

private struct WorkspaceInlineLink: View {
    let link: WorkspaceLink
    let openPath: (String) -> Void
    @State private var hovered = false

    var body: some View {
        Button { openPath(link.page) } label: {
            HStack(spacing:3) {
                Text(link.title).font(.system(size:11.5,weight:.medium))
                Image(systemName:"arrow.up.right").font(.system(size:9.5,weight:.semibold))
            }
            .foregroundStyle(hovered ? Color.acPink : Color.secondary)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct WorkspaceAssetRow: View {
    let asset: WorkspaceAsset
    let openPath: (String) -> Void
    @State private var hovered = false

    var body: some View {
        Button { openPath(asset.page) } label: {
            HStack(alignment:.top,spacing:10) {
                Image(systemName:asset.icon ?? "doc.text")
                    .font(.system(size:13,weight:.medium))
                    .foregroundStyle(hovered ? Color.acPink : Color.secondary.opacity(0.65))
                    .frame(width:18,height:20)
                VStack(alignment:.leading,spacing:3) {
                    HStack(spacing:6) {
                        Text(asset.title).font(.system(size:13,weight:.medium)).foregroundStyle(.primary).lineLimit(1)
                        Spacer(minLength:4)
                        if let badge = asset.badge, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size:9.5,weight:.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal,5).frame(height:16)
                                .background(Color.wash,in:RoundedRectangle(cornerRadius:4,style:.continuous))
                        }
                    }
                    if let subtitle = asset.subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.system(size:12)).foregroundStyle(.tertiary).lineLimit(2).lineSpacing(2)
                    }
                }
            }
            .padding(.horizontal,14).padding(.vertical,11)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(hovered ? Color.wash : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
