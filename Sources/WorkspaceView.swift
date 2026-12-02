import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    @State private var selectedGroup = "all"
    @State private var query = ""

    private var document: WorkspaceDocument? {
        let _ = model.indexGeneration
        return WorkspaceDocument.read(file.url)
    }

    var body: some View {
        if let doc = document {
            let needle = AppModel.searchFold(query.trimmingCharacters(in:.whitespaces))
            let visibleGroups = filteredGroups(doc.groups,needle:needle)
            let visibleSections = filteredSections(doc.sections,needle:needle)
            ScrollView {
                VStack(alignment:.leading,spacing:28) {
                    header(doc)
                    controlBar(doc)
                    if visibleGroups.isEmpty && visibleSections.isEmpty {
                        emptyState
                    } else {
                        ForEach(visibleGroups) { group in
                            groupBlock(group)
                        }
                        if !visibleSections.isEmpty {
                            Rectangle().fill(Color.faint).frame(height:1).padding(.vertical,4)
                            ForEach(visibleSections) { section in
                                sectionBlock(section)
                            }
                        }
                    }
                }
                .padding(.horizontal,44)
                .padding(.vertical,34)
                .frame(maxWidth:1000,alignment:.leading)
                .frame(maxWidth:.infinity)
            }
            .background(Color.canvas)
        } else {
            VStack(spacing:12) {
                Image(systemName:"square.grid.2x2").font(.system(size:40,weight:.ultraLight)).foregroundStyle(Color.acPink)
                Text(model.localized("无法读取这个组件。")).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.canvas)
        }
    }

    private func header(_ doc: WorkspaceDocument) -> some View {
        HStack(alignment:.bottom,spacing:16) {
            VStack(alignment:.leading,spacing:6) {
                Text(doc.title).font(.system(size:30,weight:.bold,design:.default)).tracking(-0.4)
                if let subtitle = doc.subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(size:13.5)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength:16)
            HStack(spacing:8) {
                ForEach(doc.groups) { group in
                    HStack(spacing:6) {
                        Circle().fill(accent(group.color)).frame(width:7,height:7)
                        Text("\(group.items.count)").font(.system(size:12.5,weight:.semibold).monospacedDigit())
                        Text(group.title).font(.system(size:12)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal,10).padding(.vertical,6)
                    .background(Color.wash,in:Capsule())
                    .overlay(Capsule().strokeBorder(Color.faint))
                }
            }
        }
    }

    private func controlBar(_ doc: WorkspaceDocument) -> some View {
        HStack(spacing:12) {
            HStack(spacing:4) {
                filterPill(id:"all",title:model.localized("全部"),count:doc.groups.reduce(0) { $0 + $1.items.count },color:"pink")
                ForEach(doc.groups) { group in
                    filterPill(id:group.id,title:group.title,count:group.items.count,color:group.color)
                }
            }
            .padding(3)
            .background(Color.wash,in:RoundedRectangle(cornerRadius:10,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.faint))

            Spacer(minLength:12)

            HStack(spacing:7) {
                Image(systemName:"magnifyingglass").font(.system(size:12)).foregroundStyle(.secondary)
                TextField(model.localized("筛选公司、岗位或资料"),text:$query).textFieldStyle(.plain).font(.system(size:12.5))
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName:"xmark.circle.fill").font(.system(size:12)) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal,11).padding(.vertical,7)
            .frame(width:240)
            .background(Color.wash,in:RoundedRectangle(cornerRadius:9,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(Color.faint))
        }
    }

    private func filterPill(id: String, title: String, count: Int, color: String?) -> some View {
        let active = selectedGroup == id
        return Button {
            withAnimation(.easeOut(duration:0.15)) { selectedGroup = id }
        } label: {
            HStack(spacing:5) {
                if id != "all" {
                    Circle().fill(active ? Color.white : accent(color)).frame(width:6,height:6)
                }
                Text(title).font(.system(size:12,weight:active ? .semibold : .medium))
                Text("\(count)").font(.system(size:11,weight:.medium).monospacedDigit()).opacity(active ? 0.85 : 0.6)
            }
            .foregroundStyle(active ? Color.white : Color.primary)
            .padding(.horizontal,10).padding(.vertical,5)
            .background(active ? Color.acPink : .clear,in:RoundedRectangle(cornerRadius:7,style:.continuous))
        }
        .buttonStyle(.plain)
    }

    private func groupBlock(_ group: WorkspaceGroup) -> some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:8) {
                Circle().fill(accent(group.color)).frame(width:8,height:8)
                Text(group.title).font(.system(size:13,weight:.semibold)).foregroundStyle(.secondary)
                Text("\(group.items.count)").font(.system(size:11.5,weight:.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal,7).padding(.vertical,2)
                    .background(Color.wash,in:Capsule())
                Spacer()
            }
            VStack(spacing:10) {
                ForEach(group.items) { card in
                    WorkspacePipelineCard(card:card,groupColor:group.color,openPath:openPath)
                }
            }
        }
    }

    private func sectionBlock(_ section: WorkspaceSection) -> some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:8) {
                Text(section.title).font(.system(size:13,weight:.semibold)).foregroundStyle(.secondary)
                Text("\(section.items.count)").font(.system(size:11.5,weight:.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal,7).padding(.vertical,2)
                    .background(Color.wash,in:Capsule())
                Spacer()
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:270,maximum:360),spacing:12,alignment:.top)],spacing:12) {
                ForEach(section.items) { asset in
                    WorkspaceAssetCard(asset:asset,openPath:openPath)
                }
            }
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
            if selectedGroup != "all" && group.id != selectedGroup { return nil }
            let items = needle.isEmpty ? group.items : group.items.filter { card in
                AppModel.searchFold(card.title).contains(needle)
                || AppModel.searchFold(card.role ?? "").contains(needle)
                || AppModel.searchFold(card.summary ?? "").contains(needle)
                || (card.tags ?? []).contains { AppModel.searchFold($0).contains(needle) }
            }
            return items.isEmpty ? nil : WorkspaceGroup(id:group.id,title:group.title,color:group.color,items:items)
        }
    }

    private func filteredSections(_ sections: [WorkspaceSection], needle: String) -> [WorkspaceSection] {
        guard selectedGroup == "all" || !needle.isEmpty else { return sections }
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

private struct WorkspacePipelineCard: View {
    let card: WorkspaceCard
    let groupColor: String?
    let openPath: (String) -> Void
    @State private var hovered = false

    private var tint: Color { ModuleStyle.tile(card.color ?? groupColor ?? "pink") }

    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack(alignment:.center,spacing:10) {
                RoundedRectangle(cornerRadius:2,style:.continuous).fill(tint).frame(width:3.5,height:20)
                VStack(alignment:.leading,spacing:2) {
                    HStack(spacing:8) {
                        Text(card.title).font(.system(size:15.5,weight:.semibold)).foregroundStyle(.primary)
                        if let role = card.role, !role.isEmpty {
                            Text(role).font(.system(size:12.5)).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength:12)
                if let date = card.date, !date.isEmpty {
                    HStack(spacing:4) {
                        Image(systemName:"calendar").font(.system(size:10.5))
                        Text(date).font(.system(size:11.5).monospacedDigit())
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal,8).padding(.vertical,3.5)
                    .background(Color.canvas.opacity(0.6),in:Capsule())
                    .overlay(Capsule().strokeBorder(Color.faint))
                }
                Text(card.status)
                    .font(.system(size:11,weight:.semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal,9).padding(.vertical,3.5)
                    .background(tint.opacity(0.14),in:Capsule())
            }

            if let summary = card.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size:13))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal:false,vertical:true)
                    .padding(.leading,13.5)
            }

            if !(card.tags ?? []).isEmpty || !(card.links ?? []).isEmpty {
                HStack(alignment:.center,spacing:8) {
                    HStack(spacing:6) {
                        ForEach(card.tags ?? [],id:\.self) { tag in
                            Text(tag)
                                .font(.system(size:11,weight:.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal,7.5).padding(.vertical,3)
                                .background(Color.canvas.opacity(0.55),in:RoundedRectangle(cornerRadius:6,style:.continuous))
                                .overlay(RoundedRectangle(cornerRadius:6,style:.continuous).strokeBorder(Color.faint))
                        }
                    }
                    Spacer(minLength:8)
                    HStack(spacing:6) {
                        ForEach(card.links ?? []) { link in
                            Button { openPath(link.page) } label: {
                                HStack(spacing:4) {
                                    Image(systemName:link.icon ?? "doc.text").font(.system(size:10.5))
                                    Text(link.title).font(.system(size:11.5,weight:.medium))
                                }
                                .foregroundStyle(Color.primary.opacity(0.85))
                                .padding(.horizontal,8.5).padding(.vertical,4)
                                .background(Color.canvas.opacity(0.7),in:RoundedRectangle(cornerRadius:7,style:.continuous))
                                .overlay(RoundedRectangle(cornerRadius:7,style:.continuous).strokeBorder(Color.faint))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.leading,13.5)
            }
        }
        .padding(.horizontal,16).padding(.vertical,15)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(hovered ? Color.wash.opacity(1.6) : Color.wash,in:RoundedRectangle(cornerRadius:12,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(hovered ? Color.acPink.opacity(0.45) : Color.faint,lineWidth:1))
        .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
        .onHover { hovered = $0 }
        .onTapGesture {
            if let page = card.page, !page.isEmpty { openPath(page) }
        }
    }
}

private struct WorkspaceAssetCard: View {
    let asset: WorkspaceAsset
    let openPath: (String) -> Void
    @State private var hovered = false

    private var tint: Color { ModuleStyle.tile(asset.color ?? "sky") }

    var body: some View {
        Button { openPath(asset.page) } label: {
            HStack(alignment:.top,spacing:12) {
                ZStack {
                    RoundedRectangle(cornerRadius:9,style:.continuous).fill(tint.opacity(0.15)).frame(width:34,height:34)
                    Image(systemName:asset.icon ?? "doc.text").font(.system(size:14,weight:.medium)).foregroundStyle(tint)
                }
                VStack(alignment:.leading,spacing:4) {
                    HStack(spacing:6) {
                        Text(asset.title).font(.system(size:13.5,weight:.semibold)).foregroundStyle(.primary).lineLimit(1)
                        Spacer(minLength:4)
                        if let badge = asset.badge, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size:10,weight:.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal,6).padding(.vertical,2)
                                .background(Color.canvas.opacity(0.65),in:RoundedRectangle(cornerRadius:5,style:.continuous))
                                .overlay(RoundedRectangle(cornerRadius:5,style:.continuous).strokeBorder(Color.faint))
                        }
                    }
                    if let subtitle = asset.subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.system(size:12)).foregroundStyle(.secondary).lineLimit(2).lineSpacing(2)
                    }
                }
            }
            .padding(13)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(hovered ? Color.wash.opacity(1.6) : Color.wash,in:RoundedRectangle(cornerRadius:11,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:11,style:.continuous).strokeBorder(hovered ? Color.acPink.opacity(0.45) : Color.faint,lineWidth:1))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
