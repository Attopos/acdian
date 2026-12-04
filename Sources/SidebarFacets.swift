import SwiftUI

enum FacetStyle {
    static let rowHeight: CGFloat = 25
    static func tagColor(_ tag: String) -> Color {
        switch tag.uppercased() {
        case "ENG": return ModuleStyle.tile("sky")
        case "DES": return .acPink
        case "BIZ": return ModuleStyle.tile("amber")
        case "CS": return ModuleStyle.tile("teal")
        case "ARTICLE": return ModuleStyle.tile("plum")
        default: return ModuleStyle.tile("graphite")
        }
    }
}

struct FacetRowBackground: ViewModifier {
    let selected: Bool
    let hovering: Bool
    func body(content: Content) -> some View {
        content
            .padding(.horizontal,8).frame(height:FacetStyle.rowHeight)
            .background(selected ? Color.canvas : hovering ? Color.wash : .clear)
            .overlay { if selected { Rectangle().strokeBorder(Color.faint,lineWidth:1) } }
            .overlay(alignment:.leading) { if selected { Rectangle().fill(Color.acPink).frame(width:2) } }
            .contentShape(Rectangle())
    }
}

struct FacetRow<Label: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder var label: Label
    @State private var hovering = false
    var body: some View {
        Button(action:action) {
            HStack(spacing:8) { label; Spacer(minLength:0) }
                .font(.system(size:12.5,weight:selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.primary : Color.secondary)
                .modifier(FacetRowBackground(selected:selected,hovering:hovering))
        }.buttonStyle(.plain).onHover { hovering = $0 }
    }
}

struct TagChip: View {
    let tag: String
    var body: some View {
        Text(tag).font(.system(size:10.5,weight:.bold)).foregroundStyle(FacetStyle.tagColor(tag))
            .padding(.horizontal,4).frame(height:16)
            .overlay(Rectangle().strokeBorder(FacetStyle.tagColor(tag),lineWidth:1))
    }
}

struct TaggedTitle: View {
    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    var body: some View {
        let parts = AppModel.titleTags(name)
        HStack(spacing:5) {
            ForEach(parts.tags,id:\.self) { tag in
                Text(tag).font(.system(size:size*0.78,weight:.medium)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    .padding(.horizontal,5).frame(height:size+3)
                    .background(Color.wash,in:Capsule())
                    .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.18),lineWidth:0.5))
            }
            if !parts.title.isEmpty || parts.tags.isEmpty { Text(parts.tags.isEmpty ? name : parts.title).font(.system(size:size,weight:weight)).lineLimit(1) }
        }
    }
}

struct SidebarFilterPopover: View {
    @EnvironmentObject var model: AppModel
    private func toggle<T: Hashable>(_ set: inout Set<T>, _ value: T) { if set.contains(value) { set.remove(value) } else { set.insert(value) } }
    static func kindTitle(_ kind: AppModel.FileKind) -> String {
        switch kind { case .page: return "页面"; case .component: return "组件"; case .pdf: return "PDF"; case .media: return "图片与视频" }
    }
    static func kindSymbol(_ kind: AppModel.FileKind) -> String {
        switch kind { case .page: return "doc.text"; case .component: return "rectangle.grid.2x2"; case .pdf: return "doc.richtext"; case .media: return "photo" }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            VStack(alignment:.leading,spacing:2) {
                HStack {
                    Text(model.localized("类型")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if model.facetsActive {
                        Button(model.localized("清除筛选")) { model.clearFacets() }
                            .buttonStyle(.plain).font(.system(size:11)).foregroundStyle(Color.acPink)
                    }
                }.padding(.horizontal,8).padding(.bottom,2)
                ForEach(AppModel.FileKind.allCases,id:\.self) { kind in
                    FacetRow(selected:model.facetKinds.contains(kind),action:{ toggle(&model.facetKinds,kind) }) {
                        Image(systemName:Self.kindSymbol(kind)).font(.system(size:11)).frame(width:14)
                        Text(model.localized(Self.kindTitle(kind)))
                    }
                }
            }
            let tags = model.scopedTags
            if !tags.isEmpty {
                Divider()
                VStack(alignment:.leading,spacing:2) {
                    Text(model.localized("标签")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal,8).padding(.bottom,2)
                    ForEach(tags.prefix(12),id:\.self) { tag in
                        FacetRow(selected:model.facetTags.contains(tag),action:{ toggle(&model.facetTags,tag) }) { TagChip(tag:tag) }
                    }
                }
            }
        }
        .padding(8)
        .frame(width:200)
    }
}

struct ActiveFacetPills: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if model.facetsActive {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:5) {
                    ForEach(AppModel.FileKind.allCases.filter { model.facetKinds.contains($0) },id:\.self) { kind in
                        pill(model.localized(SidebarFilterPopover.kindTitle(kind))) { model.facetKinds.remove(kind) }
                    }
                    ForEach(model.facetTags.sorted(),id:\.self) { tag in
                        pill(tag) { model.facetTags.remove(tag) }
                    }
                }
            }
        }
    }
    private func pill(_ title: String, remove: @escaping () -> Void) -> some View {
        Button(action:remove) {
            HStack(spacing:4) {
                Text(title).font(.system(size:11,weight:.medium)).lineLimit(1)
                Image(systemName:"xmark").font(.system(size:8,weight:.bold))
            }
            .foregroundStyle(Color.acPink)
            .padding(.horizontal,7).frame(height:20)
            .background(Color.acPink.opacity(0.1),in:Capsule())
        }.buttonStyle(.plain)
    }
}

struct SidebarFilterField: View {
    @EnvironmentObject var model: AppModel
    var focused: FocusState<Bool>.Binding
    @State private var showFilters = false
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Image(systemName:"magnifyingglass").font(.system(size:11,weight:.medium)).foregroundStyle(.tertiary)
                TextField(model.localized("筛选"),text:$model.query).textFieldStyle(.plain).font(.system(size:12)).focused(focused)
                    .onExitCommand { model.query = ""; focused.wrappedValue = false }
                if !model.query.isEmpty {
                    Button { model.query = "" } label: { Image(systemName:"xmark.circle.fill").font(.system(size:11)) }
                        .buttonStyle(.plain).foregroundStyle(.tertiary).help(model.localized("清除筛选"))
                }
                Button { showFilters.toggle() } label: {
                    Image(systemName:model.facetsActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                        .font(.system(size:12,weight:.medium))
                        .foregroundStyle(model.facetsActive ? Color.acPink : Color.secondary.opacity(0.75))
                        .frame(width:20,height:20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.localized("筛选"))
                .popover(isPresented:$showFilters,arrowEdge:.bottom) {
                    SidebarFilterPopover().environmentObject(model)
                }
            }
            .foregroundStyle(.secondary).padding(.leading,8).padding(.trailing,5).frame(height:28)
            .background(Color.canvas,in:RoundedRectangle(cornerRadius:6))
            .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(Color.faint))
            ActiveFacetPills()
        }
    }
}
