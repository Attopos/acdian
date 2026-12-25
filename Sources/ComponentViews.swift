import SwiftUI
import AppKit

private let zoom: CGFloat = 1.15

struct IndexRail: View {
    let groups: [String]
    @Binding var selection: String?
    var labels: [String:String] = [:]
    private let rowHeight: CGFloat = 20*zoom
    var body: some View {
        VStack(spacing:0) {
            ForEach(groups,id:\.self) { group in
                let selected = group == selection
                Text(labels[group] ?? group)
                    .font(ACFont.tech(10.5*zoom,weight:selected ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(selected ? Color(red:0.067,green:0.063,blue:0.063) : Color.ink.opacity(0.56))
                    .frame(width:30*zoom,height:rowHeight)
                    .background(selected ? Color.acPink : Color.clear)
            }
        }
        .background(Color.canvas.opacity(0.60))
        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onChanged { value in
            let i = Int(value.location.y / rowHeight)
            if groups.indices.contains(i), selection != groups[i] { selection = groups[i] }
        })
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Index")
        .accessibilityValue(selection ?? "")
        .accessibilityAdjustableAction { direction in
            guard let current = selection.flatMap({ groups.firstIndex(of:$0) }) else { selection = groups.first; return }
            let next = direction == .increment ? min(groups.count - 1,current + 1) : max(0,current - 1)
            selection = groups[next]
        }
    }
}

struct ComponentPage: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    var body: some View {
        let title = (file.name as NSString).deletingPathExtension
        let instance: ComponentInstance? = model.memo("compInst:\(model.componentRevision):\(file.relativePath):\(file.modified?.timeIntervalSince1970 ?? 0)") {
            ComponentStore.read(file.url)
        }
        if let instance {
            switch instance.component {
            case .cardIndex: CardIndexView(title:title,folder:instance.source,initialColumns:instance.columns,initialSaved:instance.saved) { columns,saved in
                var updated = instance; updated.columns = columns; updated.saved = saved; model.updateComponent(file,updated)
            }.id(file.relativePath)
            case .roadmap: RoadmapView(model:model,file:file).id(file.relativePath)
            case .workspace: WorkspaceView(file:file).id(file.relativePath)
            }
        } else {
            VStack(spacing:12) {
                HStack(spacing:8) {
                    ACCropMark(size:9,opacity:0.55)
                    ACKnockoutStamp(text:"ERR // COMPONENT",accent:true,size:10.5)
                }
                Text(model.localized("无法读取这个组件。"))
                    .font(.editorial(15,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.72))
            }
            .padding(.horizontal,28)
            .padding(.vertical,24)
            .background(Color.canvas)
            .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(PaperSurface())
        }
    }
}

struct CardIndexView: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let folder: String
    var initialColumns = ComponentInstance.defaultColumns
    var initialSaved: [String] = []
    var save: (_ columns: Int, _ saved: [String]) -> Void = { _,_ in }
    @State private var columnCount: Int?
    @State private var savedList: [String]?
    @State private var group: String?
    @State private var query = ""
    @State private var debouncedQuery = ""
    @State private var notes: [String:String] = [:]
    @State private var foldedNotes: [String:String] = [:]
    private struct Card: Identifiable { let page: VaultEntry; let name: String; let foldedName: String; let key: String; let group: String; var id: String { page.relativePath } }
    private var perRow: Int { columnCount ?? initialColumns }
    private var saved: [String] { savedList ?? initialSaved }
    static let all = "\u{2217}all", starred = "\u{2217}saved"
    var body: some View {
        let prefix = folder.isEmpty ? "" : folder + "/"
        let cards: [Card] = model.memo("cards:" + folder) {
            (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" }.map { page in
                let name = String(page.name.dropLast(3)), first = name.prefix(1).uppercased()
                return Card(page:page,name:name,foldedName:AppModel.searchFold(name),key:String(page.relativePath.dropFirst(prefix.count).dropLast(3)),group:first.range(of:"^[A-Z]$",options:.regularExpression) != nil ? first : "#")
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        let groups = [Self.all,Self.starred] + Array(Set(cards.map(\.group))).sorted()
        let needle = AppModel.searchFold(debouncedQuery.trimmingCharacters(in:.whitespaces))
        let current = (group ?? model.frontTabCardGroup).flatMap { groups.contains($0) ? $0 : nil } ?? Self.starred
        let savedKeys = Set(saved)
        let byKey: [String:Card] = current == Self.starred ? Dictionary(cards.map { ($0.key,$0) },uniquingKeysWith: { first,_ in first }) : [:]
        let starredCards: [Card] = saved.compactMap { byKey[$0] }
        let shown: [Card] = needle.isEmpty ? (current == Self.all ? cards : current == Self.starred ? starredCards : cards.filter { $0.group == current }) : Array(cards.filter { $0.foldedName.contains(needle) || (foldedNotes[$0.id] ?? "").contains(needle) }
            .sorted { $0.foldedName.hasPrefix(needle) && !$1.foldedName.hasPrefix(needle) }.prefix(500))
        HStack(alignment:.top,spacing:18*zoom) {
            if !cards.isEmpty {
                IndexRail(groups:groups,selection:Binding(get:{ needle.isEmpty ? current : nil },set:{ group = $0; model.frontTabCardGroup = $0; query = ""; debouncedQuery = "" }),labels:[Self.all:model.localized("全部"),Self.starred:"★"]).padding(.top,126*zoom)
                    .help(model.localized("★ 是收藏的卡片，按收藏先后排列"))
            }
            VStack(alignment:.leading,spacing:14*zoom) {
                VStack(alignment:.leading,spacing:10*zoom) {
                    HStack(spacing:8) {
                        ACCropMark(size:9,opacity:0.55)
                        Text("COMPONENTS // CARD INDEX")
                            .font(ACFont.tech(10.5,weight:.semibold))
                            .tracking(1.4)
                            .foregroundStyle(Color.ink.opacity(0.56))
                        Spacer()
                        ACKnockoutStamp(text:String(format:"%02d CARDS",shown.count),accent:false,size:10)
                        ACKnockoutStamp(text:String(format:"★ %02d",saved.count),accent:true,size:10)
                    }
                    HStack(alignment:.lastTextBaseline,spacing:10*zoom) {
                        Text(title)
                            .font(.editorial(38*zoom,weight:.bold))
                            .tracking(-1.0)
                            .foregroundStyle(Color.ink)
                        Spacer()
                        HStack(spacing:0) {
                            Button { setColumns(perRow - 1) } label: {
                                Image(systemName:"minus")
                                    .font(.system(size:10*zoom,weight:.bold))
                                    .frame(width:24*zoom,height:24*zoom)
                                    .contentShape(Rectangle())
                            }
                            .disabled(perRow <= ComponentInstance.columnRange.lowerBound)
                            Rectangle().fill(Color.ink.opacity(0.28)).frame(width:1,height:24*zoom)
                            Label(model.language.number(perRow),systemImage:"square.grid.3x3")
                                .font(ACFont.tech(10.5*zoom,weight:.bold))
                                .frame(minWidth:46*zoom,minHeight:24*zoom)
                            Rectangle().fill(Color.ink.opacity(0.28)).frame(width:1,height:24*zoom)
                            Button { setColumns(perRow + 1) } label: {
                                Image(systemName:"plus")
                                    .font(.system(size:10*zoom,weight:.bold))
                                    .frame(width:24*zoom,height:24*zoom)
                                    .contentShape(Rectangle())
                            }
                            .disabled(perRow >= ComponentInstance.columnRange.upperBound)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.ink)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.85),lineWidth:1.2))
                        .help(model.localized("每行卡片数"))
                    }
                    ACDoubleRule()
                }
                HStack(spacing:9*zoom) {
                    ACCropMark(size:8,opacity:0.50)
                    Image(systemName:"magnifyingglass")
                        .font(.system(size:12*zoom,weight:.semibold))
                        .foregroundStyle(Color.ink.opacity(0.60))
                    TextField(model.localized("搜索"),text:$query)
                        .textFieldStyle(.plain)
                        .font(.editorial(13.5*zoom,weight:.regular))
                        .foregroundStyle(Color.ink)
                        .onSubmit { if let first = shown.first { model.open(first.page) } }
                    if !query.isEmpty {
                        Button { query = ""; debouncedQuery = "" } label: {
                            Image(systemName:"xmark")
                                .font(.system(size:9.5*zoom,weight:.bold))
                                .foregroundStyle(Color.ink)
                                .frame(width:20*zoom,height:20*zoom)
                                .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal,11*zoom)
                .padding(.vertical,9*zoom)
                .background(Color.canvas.opacity(0.75))
                .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.85),lineWidth:1.2))
                ScrollViewReader { proxy in
                    BookScrollView(accent:Color.acPink,inset:18,trailing:6) {
                        Color.clear.frame(height:0).id("cardIndexTop")
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:11*zoom,alignment:.top),count:perRow),spacing:11*zoom) {
                            ForEach(shown) { card in
                                IndexCard(name:card.name,note:notes[card.id] ?? "",perRow:perRow,saved:savedKeys.contains(card.key),toggleSaved:{ toggleSaved(card.key) }) { model.open(card.page) }
                            }
                        }
                        .padding(.top,2)
                        .padding(.trailing,4)
                        .padding(.bottom,24*zoom)
                        if shown.isEmpty {
                            HStack(spacing:8) {
                                ACCropMark(size:8,opacity:0.45)
                                Text(model.localized(needle.isEmpty && current == Self.starred ? "还没有收藏。点卡片右上角的星标收藏。" : "没有找到匹配的文件"))
                                    .font(ACFont.tech(11.5*zoom,weight:.medium))
                                    .foregroundStyle(Color.ink.opacity(0.48))
                            }
                            .padding(.top,40*zoom)
                        }
                    }
                    .onChange(of:current) { _, _ in proxy.scrollTo("cardIndexTop",anchor:.top) }
                    .onChange(of:needle) { _, _ in proxy.scrollTo("cardIndexTop",anchor:.top) }
                }
            }
        }
        .padding(.horizontal,36*zoom).padding(.top,30*zoom).frame(maxWidth:1100*zoom,maxHeight:.infinity,alignment:.topLeading).frame(maxWidth:.infinity)
        .background(PaperSurface())
        .onChange(of:initialColumns) { columnCount = nil }
        .onChange(of:initialSaved) { savedList = nil }
        .task(id:query) {
            let trimmed = query.trimmingCharacters(in:.whitespaces)
            if trimmed.isEmpty {
                debouncedQuery = ""
                return
            }
            try? await Task.sleep(nanoseconds:120_000_000)
            guard !Task.isCancelled else { return }
            debouncedQuery = trimmed
        }
        .task(id:"\(folder)-\(model.searchedPageCount)") {
            let pages = model.searchedPages.filter { $0.path.hasPrefix(prefix) }
            let computed = await Task.detached(priority:.userInitiated) { () -> ([String:String], [String:String]) in
                var rawMap: [String:String] = [:]
                var foldedMap: [String:String] = [:]
                rawMap.reserveCapacity(pages.count)
                foldedMap.reserveCapacity(pages.count)
                for page in pages where rawMap[page.path] == nil {
                    let note = ComponentStore.cardNote(page.text)
                    rawMap[page.path] = note
                    foldedMap[page.path] = AppModel.searchFold(note)
                }
                return (rawMap, foldedMap)
            }.value
            notes = computed.0
            foldedNotes = computed.1
        }
    }
}
extension CardIndexView {
    fileprivate func setColumns(_ value: Int) {
        let clamped = min(max(value,ComponentInstance.columnRange.lowerBound),ComponentInstance.columnRange.upperBound)
        guard clamped != perRow else { return }
        columnCount = clamped; save(clamped,saved)
    }
    fileprivate func toggleSaved(_ key: String) {
        let updated = ComponentInstance.toggled(key,in:saved)
        savedList = updated; save(perRow,updated)
    }
}
struct IndexCard: View {
    let name: String
    let note: String
    var perRow = ComponentInstance.defaultColumns
    var saved = false
    var toggleSaved: () -> Void = {}
    let open: () -> Void
    @State private var hovering = false
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let compact = perRow >= 7
        ZStack(alignment:.topTrailing) {
            card
            Button(action:toggleSaved) {
                Image(systemName:saved ? "star.fill" : "star")
                    .font(.system(size:(compact ? 10 : 11.5)*zoom,weight:.bold))
                    .foregroundStyle(saved ? Color(red:0.067,green:0.063,blue:0.063) : (hovering ? Color.canvas.opacity(0.75) : Color.ink.opacity(0.35)))
                    .frame(width:(compact ? 20 : 24)*zoom,height:(compact ? 20 : 24)*zoom)
                    .background(saved ? Color.acPink : Color.clear)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding((compact ? 4 : 6)*zoom)
            .help(model.localized(saved ? "取消收藏" : "收藏"))
            .accessibilityLabel(model.localized(saved ? "取消收藏" : "收藏"))
        }
        .background {
            if hovering {
                Rectangle()
                    .fill(Color.acPink)
                    .offset(x:3,y:3)
            }
        }
        .offset(x:hovering ? -1 : 0,y:hovering ? -1 : 0)
        .animation(ACMotion.gentle,value:hovering)
        .onHover { hovering = $0 }
    }
    private var card: some View {
        Button(action:open) {
            let compact = perRow >= 7, roomy = perRow <= 4
            VStack(alignment:.leading,spacing:(compact ? 4 : 7)*zoom) {
                Rectangle()
                    .fill(hovering || saved ? Color.acPink : Color.ink)
                    .frame(width:(compact ? 14 : 20)*zoom,height:2.5)
                Text(name)
                    .font(.editorial((roomy ? 22 : compact ? 15 : 18)*zoom,weight:.bold))
                    .foregroundStyle(hovering ? Color.canvas : Color.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.trailing,(compact ? 16 : 22)*zoom)
                Text(note)
                    .font(.system(size:(compact ? 10.5 : 12)*zoom))
                    .foregroundStyle(hovering ? Color.canvas.opacity(0.78) : Color.ink.opacity(0.68))
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }
            .padding((compact ? 9 : 12)*zoom).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .aspectRatio(1,contentMode:.fit)
            .background {
                if hovering {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x55A4C1E8,opacity:0.10)
                    }
                } else {
                    Color.canvas
                }
            }
            .overlay(Rectangle().strokeBorder(Color.ink.opacity(hovering ? 1 : 0.82),lineWidth:1.2))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(name)
    }
}

struct ComponentMarketView: View {
    @EnvironmentObject var model: AppModel
    @State private var adding: ComponentKind?
    private let columns = [GridItem(.adaptive(minimum:240,maximum:320),spacing:16,alignment:.top)]
    var body: some View {
        let placed = model.componentInstances
        BookScrollView(accent:Color.acPink,inset:18,trailing:6) {
            VStack(alignment:.leading,spacing:26) {
                VStack(alignment:.leading,spacing:14) {
                    HStack(spacing:8) {
                        ACCropMark(size:9,opacity:0.55)
                        Text("COMPONENTS // ARCHIVE MODULES")
                            .font(ACFont.tech(10.5,weight:.semibold))
                            .tracking(1.4)
                            .foregroundStyle(Color.ink.opacity(0.56))
                        Spacer()
                        ACKnockoutStamp(text:String(format:"%02d TYPES",ComponentKind.allCases.count),accent:false,size:10)
                        ACKnockoutStamp(text:String(format:"%02d ACTIVE",placed.count),accent:true,size:10)
                    }
                    HStack(alignment:.lastTextBaseline,spacing:14) {
                        Text(model.localized("组件"))
                            .font(.editorial(42,weight:.bold))
                            .tracking(-1.2)
                            .foregroundStyle(Color.ink)
                        Spacer()
                        Text("CATALOGUE")
                            .font(ACFont.tech(11,weight:.bold))
                            .tracking(2.0)
                            .foregroundStyle(Color.ink.opacity(0.36))
                    }
                    ACDoubleRule()
                }

                LazyVGrid(columns:columns,alignment:.leading,spacing:16) {
                    ForEach(Array(ComponentKind.allCases.enumerated()),id:\.element.id) { idx, kind in
                        let count = placed.filter { $0.instance.component == kind }.count
                        ComponentMarketCard(kind:kind,index:idx + 1,count:count) {
                            adding = kind
                        }
                    }
                }

                if !placed.isEmpty {
                    VStack(alignment:.leading,spacing:12) {
                        HStack(spacing:8) {
                            ACCropMark(size:8,opacity:0.52)
                            Text(model.localized("已添加"))
                                .font(ACFont.tech(11,weight:.bold))
                                .tracking(1.1)
                                .foregroundStyle(Color.ink.opacity(0.75))
                            ACKnockoutStamp(text:String(format:"%02d",placed.count),accent:true,size:10)
                            Spacer()
                        }
                        ACDoubleRule()
                        VStack(spacing:0) {
                            ForEach(placed,id:\.file.relativePath) { item in
                                PlacedComponentRow(item:item)
                            }
                        }
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.85),lineWidth:1.2))
                    }
                    .padding(.top,6)
                }
            }.padding(.horizontal,40).padding(.vertical,36).frame(maxWidth:900,alignment:.leading).frame(maxWidth:.infinity)
        }
        .background(PaperSurface())
        .sheet(item:$adding) { kind in AddComponentSheet(kind:kind).environmentObject(model) }
    }
}

private struct ComponentMarketCard: View {
    @EnvironmentObject var model: AppModel
    let kind: ComponentKind
    let index: Int
    let count: Int
    let add: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(alignment:.center,spacing:8) {
                Text(String(format:"%02d",index))
                    .font(ACFont.tech(11,weight:.bold))
                    .foregroundStyle(hovering ? Color.acPink : Color.ink.opacity(0.50))
                Spacer()
                ACKnockoutStamp(
                    text:count == 0 ? model.localized("未使用") : model.localized("使用中 · %@",model.language.number(count)),
                    accent:count > 0,
                    size:9.5
                )
            }
            HStack(spacing:12) {
                ModuleTileIcon(icon:kind.icon,color:kind.color,size:40,active:count > 0,hovering:hovering)
                Text(model.localized(kind.title))
                    .font(.editorial(18,weight:.bold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
            }
            Text(model.localized(kind.summary))
                .font(.system(size:12))
                .foregroundStyle(Color.ink.opacity(0.70))
                .lineSpacing(3)
                .fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            Button(action:add) {
                HStack(spacing:6) {
                    Image(systemName:"plus").font(.system(size:10.5,weight:.bold))
                    Text(model.localized("添加到模块…")).font(ACFont.tech(11,weight:.bold))
                }
                .foregroundStyle(Color(red:0.067,green:0.063,blue:0.063))
                .padding(.horizontal,13)
                .padding(.vertical,7)
                .background {
                    ZStack {
                        ACChamferedShape(chamfer:6).fill(Color.acPink)
                        ACWornInkOverlay(seed:0x44C8E91A,opacity:0.10)
                            .clipShape(ACChamferedShape(chamfer:6))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth:.infinity,minHeight:176,alignment:.topLeading)
        .background(Color.canvas)
        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
        .background {
            if hovering {
                Rectangle()
                    .fill(Color.acPink)
                    .offset(x:3,y:3)
            }
        }
        .offset(x:hovering ? -1 : 0,y:hovering ? -1 : 0)
        .animation(ACMotion.gentle,value:hovering)
        .onHover { hovering = $0 }
    }
}

private struct PlacedComponentRow: View {
    @EnvironmentObject var model: AppModel
    let item: (file: VaultEntry, instance: ComponentInstance)
    @State private var hovering = false

    var body: some View {
        HStack(spacing:12) {
            Rectangle()
                .fill(hovering ? Color.acPink : Color.ink.opacity(0.45))
                .frame(width:5,height:5)
            VStack(alignment:.leading,spacing:2) {
                Text((item.file.name as NSString).deletingPathExtension)
                    .font(.editorial(14.5,weight:.bold))
                    .foregroundStyle(hovering ? Color.canvas : Color.ink)
                Text(model.localized(item.instance.component.title) + " // " + item.instance.source)
                    .font(ACFont.tech(10.5,weight:.regular))
                    .foregroundStyle(hovering ? Color.canvas.opacity(0.65) : Color.ink.opacity(0.48))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button { model.open(item.file) } label: {
                Text(model.localized("打开"))
                    .font(ACFont.tech(10.5,weight:.bold))
                    .foregroundStyle(hovering ? Color(red:0.067,green:0.063,blue:0.063) : Color.ink)
                    .padding(.horizontal,10)
                    .padding(.vertical,5)
                    .background(hovering ? Color.acPink : Color.clear)
                    .overlay(Rectangle().strokeBorder(hovering ? Color.acPink : Color.ink.opacity(0.65),lineWidth:1.2))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { model.delete(item.file) } label: {
                Image(systemName:"trash")
                    .font(.system(size:11.5,weight:.medium))
                    .foregroundStyle(hovering ? Color.canvas.opacity(0.75) : Color.ink.opacity(0.55))
                    .frame(width:26,height:26)
                    .overlay(Rectangle().strokeBorder(hovering ? Color.canvas.opacity(0.28) : Color.ink.opacity(0.25),lineWidth:1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.localized("移到垃圾桶"))
        }
        .padding(.horizontal,14)
        .padding(.vertical,10)
        .background {
            if hovering {
                ZStack {
                    Color.ink
                    ACWornInkOverlay(seed:0x8C31F402,opacity:0.09)
                }
            }
        }
        .overlay(alignment:.bottom) {
            if !hovering {
                Rectangle().fill(Color.faint).frame(height:0.75)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct AddComponentSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let kind: ComponentKind
    @State private var name = ""
    @State private var place = ""
    @State private var source = ""
    @State private var hideSource = false
    var body: some View {
        let folders = allFolders()
        let disabled = name.trimmingCharacters(in:.whitespaces).isEmpty || source.isEmpty
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:2) {
                    Text("COMPONENTS // NEW")
                        .font(ACFont.tech(10,weight:.bold))
                        .tracking(1.4)
                        .foregroundStyle(Color.canvas.opacity(0.72))
                    Text(model.localized("添加 %@",model.localized(kind.title)))
                        .font(.editorial(17,weight:.bold))
                        .foregroundStyle(Color.canvas)
                }
                Spacer()
                ACKnockoutStamp(text:kind.rawValue.uppercased(),accent:true,size:9.5)
            }
            .padding(.horizontal,20)
            .padding(.vertical,14)
            .background {
                ZStack {
                    Color.ink
                    ACWornInkOverlay(seed:0x32A7B8D1,opacity:0.12)
                }
            }
            Rectangle().fill(Color.acPink).frame(height:2.5)
            VStack(alignment:.leading,spacing:14) {
                TextField(model.localized("名称"),text:$name)
                    .textFieldStyle(.plain)
                    .font(.editorial(14,weight:.medium))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal,10)
                    .padding(.vertical,8)
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.75),lineWidth:1.2))
                Picker(model.localized("放在"),selection:$place) {
                    Text(model.localized("顶层")).tag("")
                    ForEach(folders,id:\.self) { Text($0).tag($0) }
                }
                Picker(model.localized("显示的文件夹"),selection:$source) {
                    ForEach(folders,id:\.self) { Text($0).tag($0) }
                }
                if kind.hidesSourceByDefault || hideSource {
                    Toggle(model.localized("在侧栏中隐藏这个文件夹"),isOn:$hideSource)
                }
                HStack(spacing:10) {
                    Spacer()
                    Button { dismiss() } label: {
                        Text(model.localized("取消"))
                            .font(ACFont.tech(11,weight:.semibold))
                            .foregroundStyle(Color.ink)
                            .padding(.horizontal,14)
                            .padding(.vertical,7)
                            .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.75),lineWidth:1.2))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    Button {
                        if model.createComponent(kind,name:name,in:place,source:source,hideSource:hideSource) { dismiss() }
                    } label: {
                        Text(model.localized("添加"))
                            .font(ACFont.tech(11,weight:.bold))
                            .foregroundStyle(disabled ? Color.ink.opacity(0.38) : Color(red:0.067,green:0.063,blue:0.063))
                            .padding(.horizontal,16)
                            .padding(.vertical,7)
                            .background {
                                if disabled {
                                    Rectangle().fill(Color.wash)
                                } else {
                                    ACChamferedShape(chamfer:6).fill(Color.acPink)
                                }
                            }
                            .overlay {
                                if disabled {
                                    Rectangle().strokeBorder(Color.ink.opacity(0.22),lineWidth:1)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .disabled(disabled)
                }
                .padding(.top,4)
            }
            .padding(20)
        }
        .frame(width:480)
        .background(PaperSurface())
        .tint(.acPink)
        .onAppear {
            name = model.localized(kind.title); hideSource = kind.hidesSourceByDefault
            place = model.activeModule?.folder ?? model.presentModules.first?.folder ?? ""
            source = folders.first(where: { $0.hasPrefix(place + "/") }) ?? place
        }
    }
    private func allFolders() -> [String] {
        var list: [String] = []
        func walk(_ entries: [VaultEntry]) { for entry in entries where entry.isDirectory { list.append(entry.relativePath); walk(entry.children ?? []) } }
        walk(model.index?.entries ?? [])
        return list
    }
}
