import SwiftUI
import AppKit

private let zoom: CGFloat = 1.15

struct IndexRail: View {
    let groups: [String]
    @Binding var selection: String?
    var labels: [String:String] = [:]
    private let rowHeight: CGFloat = 20*zoom
    var body: some View {
        let railShape = RoundedRectangle(cornerRadius:10,style:.continuous)
        VStack(spacing:0) {
            ForEach(groups,id:\.self) { group in
                let selected = group == selection
                Text(labels[group] ?? group)
                    .font(ACFont.tech(10.5*zoom,weight:selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(selected ? ACPalette.onAccent : Color.ink.opacity(0.54))
                    .frame(width:32*zoom,height:rowHeight)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius:6,style:.continuous)
                                .fill(ACPalette.accentFill)
                                .padding(.horizontal,3)
                                .padding(.vertical,2)
                        }
                    }
            }
        }
        .background(ACPalette.surfaceCard,in:railShape)
        .overlay(railShape.strokeBorder(Color.ink.opacity(0.08),lineWidth:0.8))
        .shadow(color:.black.opacity(0.04),radius:10,x:0,y:3)
        .contentShape(railShape)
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
            case .cardIndex: CardIndexView(title:title,folder:instance.source,filePath:file.relativePath,initialColumns:instance.columns,initialSaved:instance.saved) { columns,saved in
                var updated = instance; updated.columns = columns; updated.saved = saved; model.updateComponent(file,updated)
            }.id(file.relativePath)
            case .roadmap: RoadmapView(model:model,file:file).id(file.relativePath)
            case .workspace: WorkspaceView(file:file).id(file.relativePath)
            }
        } else {
            VStack(spacing:14) {
                ACSignalArtwork(kind:.portal,height:92)
                Text(model.localized("无法读取这个组件。"))
                    .font(.editorial(14.5,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.72))
            }
            .padding(28)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(PaperSurface())
        }
    }
}

struct CardIndexView: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let folder: String
    var filePath: String = ""
    var initialColumns = ComponentInstance.defaultColumns
    var initialSaved: [String] = []
    var save: (_ columns: Int, _ saved: [String]) -> Void = { _,_ in }
    @State private var columnCount: Int?
    @State private var savedList: [String]?
    @State private var group: String?
    @State private var showFindBar = false
    @State private var query = ""
    @State private var debouncedQuery = ""
    @State private var notes: [String:String] = [:]
    @State private var foldedNotes: [String:String] = [:]
    @FocusState private var findFocused: Bool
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
        let needle = showFindBar ? AppModel.searchFold(debouncedQuery.trimmingCharacters(in:.whitespaces)) : ""
        let current = (group ?? model.frontTabCardGroup).flatMap { groups.contains($0) ? $0 : nil } ?? Self.starred
        let savedKeys = Set(saved)
        let byKey: [String:Card] = current == Self.starred ? Dictionary(cards.map { ($0.key,$0) },uniquingKeysWith: { first,_ in first }) : [:]
        let starredCards: [Card] = saved.compactMap { byKey[$0] }
        let shown: [Card] = needle.isEmpty ? (current == Self.all ? cards : current == Self.starred ? starredCards : cards.filter { $0.group == current }) : Array(cards.filter { $0.foldedName.contains(needle) || (foldedNotes[$0.id] ?? "").contains(needle) }
            .sorted { $0.foldedName.hasPrefix(needle) && !$1.foldedName.hasPrefix(needle) }.prefix(500))
        let stepperShape = RoundedRectangle(cornerRadius:10,style:.continuous)
        HStack(alignment:.top,spacing:18*zoom) {
            if !cards.isEmpty {
                IndexRail(groups:groups,selection:Binding(get:{ needle.isEmpty ? current : nil },set:{ group = $0; model.frontTabCardGroup = $0; query = ""; debouncedQuery = "" }),labels:[Self.all:model.localized("全部"),Self.starred:"★"]).padding(.top,64*zoom)
                    .help(model.localized("★ 是收藏的卡片，按收藏先后排列"))
            }
            VStack(alignment:.leading,spacing:14*zoom) {
                VStack(alignment:.leading,spacing:12*zoom) {
                    HStack(alignment:.center,spacing:10*zoom) {
                        Text(title)
                            .font(.editorial(34*zoom,weight:.regular))
                            .tracking(-0.6)
                            .foregroundStyle(Color.ink)
                        Spacer()
                        HStack(spacing:0) {
                            Button { setColumns(perRow - 1) } label: {
                                Image(systemName:"minus")
                                    .font(.system(size:10*zoom,weight:.semibold))
                                    .frame(width:26*zoom,height:26*zoom)
                                    .contentShape(Rectangle())
                            }
                            .disabled(perRow <= ComponentInstance.columnRange.lowerBound)
                            .opacity(perRow <= ComponentInstance.columnRange.lowerBound ? 0.35 : 1)
                            Rectangle().fill(Color.ink.opacity(0.08)).frame(width:0.8,height:14*zoom)
                            Label(model.language.number(perRow),systemImage:"square.grid.3x3")
                                .font(ACFont.tech(10.5*zoom,weight:.semibold))
                                .foregroundStyle(Color.ink.opacity(0.76))
                                .frame(minWidth:48*zoom,minHeight:26*zoom)
                            Rectangle().fill(Color.ink.opacity(0.08)).frame(width:0.8,height:14*zoom)
                            Button { setColumns(perRow + 1) } label: {
                                Image(systemName:"plus")
                                    .font(.system(size:10*zoom,weight:.semibold))
                                    .frame(width:26*zoom,height:26*zoom)
                                    .contentShape(Rectangle())
                            }
                            .disabled(perRow >= ComponentInstance.columnRange.upperBound)
                            .opacity(perRow >= ComponentInstance.columnRange.upperBound ? 0.35 : 1)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.ink.opacity(0.82))
                        .background(ACPalette.surfaceCard,in:stepperShape)
                        .overlay(stepperShape.strokeBorder(Color.ink.opacity(0.09),lineWidth:0.8))
                        .shadow(color:.black.opacity(0.03),radius:8,x:0,y:2)
                        .help(model.localized("每行卡片数"))
                    }
                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height:0.8)
                }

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
                            ACCutoutArtView(
                                motif:needle.isEmpty ? .quoteFolio : .specimenLoupe,
                                polarity:.roseOnWhite,
                                cornerRadius:16
                            )
                            .frame(width:96,height:96)
                            .frame(maxWidth:.infinity)
                            .padding(.top,44*zoom)
                        }
                    }
                    .onChange(of:current) { _, _ in proxy.scrollTo("cardIndexTop",anchor:.top) }
                    .onChange(of:needle) { _, _ in proxy.scrollTo("cardIndexTop",anchor:.top) }
                }
            }
        }
        .padding(.horizontal,36*zoom).padding(.top,30*zoom).frame(maxWidth:1100*zoom,maxHeight:.infinity,alignment:.topLeading).frame(maxWidth:.infinity)
        .background(PaperSurface())
        .overlay(alignment:.topTrailing) {
            if showFindBar {
                ACFloatingFindBar(
                    query:$query,
                    placeholder:model.localized("在页面中查找"),
                    matchCount:shown.count,
                    isFocused:$findFocused,
                    onSubmit:{
                        if let first = shown.first { model.open(first.page) }
                    },
                    onClose:{
                        withAnimation(ACMotion.silk) {
                            showFindBar = false
                            query = ""
                            debouncedQuery = ""
                        }
                        findFocused = false
                    }
                )
                .padding(.top,14)
                .padding(.trailing,24)
                .transition(.move(edge:.top).combined(with:.opacity))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { note in
            guard !model.showingTrash && !model.showingMarket else { return }
            if model.selected != nil && !filePath.isEmpty {
                let isSplitFind = (note.userInfo?["split"] as? Bool) == true
                let thisIsSplit = model.splitEntry?.relativePath == filePath
                let thisIsMain = model.selected?.relativePath == filePath
                guard (isSplitFind && thisIsSplit) || (!isSplitFind && thisIsMain) else { return }
            } else if model.selected != nil {
                guard (note.userInfo?["split"] as? Bool) != true else { return }
            }
            withAnimation(ACMotion.silk) { showFindBar = true }
            DispatchQueue.main.async { findFocused = true }
        }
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
                    .font(.system(size:(compact ? 9.5 : 11)*zoom,weight:.semibold))
                    .foregroundStyle(saved ? ACPalette.onAccent : Color.ink.opacity(hovering ? 0.56 : 0.28))
                    .frame(width:(compact ? 20 : 24)*zoom,height:(compact ? 20 : 24)*zoom)
                    .background(
                        Circle()
                            .fill(saved ? ACPalette.accentFill : (hovering ? Color.ink.opacity(0.06) : Color.clear))
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(ACStampPressStyle(depth:1))
            .padding((compact ? 5 : 7)*zoom)
            .help(model.localized(saved ? "取消收藏" : "收藏"))
            .accessibilityLabel(model.localized(saved ? "取消收藏" : "收藏"))
        }
        .shadow(color:.black.opacity(hovering ? 0.08 : 0.03),radius:hovering ? 14 : 8,x:0,y:hovering ? 5 : 2)
        .offset(y:hovering ? -1.5 : 0)
        .animation(ACMotion.gentle,value:hovering)
        .onHover { hovering = $0 }
    }
    private var card: some View {
        let compact = perRow >= 7, roomy = perRow <= 4
        let cardShape = RoundedRectangle(cornerRadius:compact ? 10 : 13,style:.continuous)
        return Button(action:open) {
            VStack(alignment:.leading,spacing:(compact ? 5 : 7.5)*zoom) {
                Capsule(style:.continuous)
                    .fill(saved ? Color.acPink : (hovering ? ACPalette.mineralIndigo : Color.ink.opacity(0.18)))
                    .frame(width:(compact ? 13 : 18)*zoom,height:2.2)
                Text(name)
                    .font(.editorial((roomy ? 21 : compact ? 14.5 : 17.5)*zoom,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .padding(.trailing,(compact ? 16 : 22)*zoom)
                Text(note)
                    .font(.system(size:(compact ? 10.5 : 12)*zoom))
                    .foregroundStyle(Color.ink.opacity(hovering ? 0.74 : 0.60))
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }
            .padding((compact ? 10 : 13)*zoom)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .aspectRatio(1,contentMode:.fit)
            .background(ACPalette.surfaceCard,in:cardShape)
            .overlay(
                cardShape.strokeBorder(
                    saved ? Color.acPink.opacity(0.32) : Color.ink.opacity(hovering ? 0.16 : 0.08),
                    lineWidth:0.85
                )
            )
            .contentShape(cardShape)
        }.buttonStyle(ACStampPressStyle(depth:1.5)).help(name)
    }
}

struct ComponentMarketView: View {
    @EnvironmentObject var model: AppModel
    @State private var adding: ComponentKind?
    private let columns = [GridItem(.adaptive(minimum:240,maximum:320),spacing:16,alignment:.top)]
    var body: some View {
        let placed = model.componentInstances
        let listShape = RoundedRectangle(cornerRadius:13,style:.continuous)
        BookScrollView(accent:Color.acPink,inset:18,trailing:6) {
            VStack(alignment:.leading,spacing:26) {
                VStack(alignment:.leading,spacing:14) {
                    HStack(alignment:.lastTextBaseline,spacing:14) {
                        ACPosterTitle(text:model.localized("组件"),size:38)
                        Spacer()
                    }
                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height:0.8)
                }

                LazyVGrid(columns:columns,alignment:.leading,spacing:16) {
                    ForEach(ComponentKind.allCases) { kind in
                        let active = placed.contains { $0.instance.component == kind }
                        ComponentMarketCard(kind:kind,active:active) {
                            adding = kind
                        }
                    }
                }

                if !placed.isEmpty {
                    VStack(alignment:.leading,spacing:10) {
                        Text(model.localized("已添加"))
                            .font(ACFont.tech(11,weight:.semibold))
                            .tracking(0.6)
                            .foregroundStyle(Color.ink.opacity(0.54))
                        VStack(spacing:2) {
                            ForEach(placed,id:\.file.relativePath) { item in
                                PlacedComponentRow(item:item)
                            }
                        }
                        .padding(6)
                        .background(ACPalette.surfaceCard,in:listShape)
                        .overlay(listShape.strokeBorder(Color.ink.opacity(0.08),lineWidth:0.8))
                        .shadow(color:.black.opacity(0.03),radius:10,x:0,y:3)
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
    let active: Bool
    let add: () -> Void
    @State private var hovering = false

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius:14,style:.continuous)
        let btnShape = RoundedRectangle(cornerRadius:9,style:.continuous)
        VStack(alignment:.leading,spacing:14) {
            HStack(alignment:.center,spacing:8) {
                ModuleTileIcon(icon:kind.icon,color:kind.color,size:40,active:active,hovering:hovering)
                Text(model.localized(kind.title))
                    .font(.editorial(17.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Spacer(minLength:4)
                if active {
                    Circle()
                        .fill(Color.acPink)
                        .frame(width:6.5,height:6.5)
                }
            }
            Spacer(minLength:0)
            HStack {
                Spacer()
                Button(action:add) {
                    Image(systemName:"plus")
                        .font(.system(size:12,weight:.semibold))
                        .foregroundStyle(ACPalette.onAccent)
                        .frame(width:32,height:28)
                        .background(ACPalette.accentFill,in:btnShape)
                        .contentShape(btnShape)
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .help(model.localized("添加到模块…"))
                .accessibilityLabel(model.localized("添加到模块…"))
            }
        }
        .padding(16)
        .frame(maxWidth:.infinity,minHeight:136,alignment:.topLeading)
        .background(ACPalette.surfaceCard,in:cardShape)
        .overlay(cardShape.strokeBorder(Color.ink.opacity(hovering ? 0.16 : 0.08),lineWidth:0.85))
        .shadow(color:.black.opacity(hovering ? 0.08 : 0.035),radius:hovering ? 16 : 10,x:0,y:hovering ? 5 : 3)
        .offset(y:hovering ? -1.5 : 0)
        .animation(ACMotion.gentle,value:hovering)
        .onHover { hovering = $0 }
    }
}

private struct PlacedComponentRow: View {
    @EnvironmentObject var model: AppModel
    let item: (file: VaultEntry, instance: ComponentInstance)
    @State private var hovering = false

    var body: some View {
        let rowShape = RoundedRectangle(cornerRadius:9,style:.continuous)
        let actionShape = RoundedRectangle(cornerRadius:7,style:.continuous)
        HStack(spacing:11) {
            Circle()
                .fill(hovering ? Color.acPink : ACPalette.mineralIndigo.opacity(0.45))
                .frame(width:5.5,height:5.5)
            VStack(alignment:.leading,spacing:2) {
                Text((item.file.name as NSString).deletingPathExtension)
                    .font(.editorial(14.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                Text(model.localized(item.instance.component.title) + " · " + item.instance.source)
                    .font(ACFont.tech(10.5,weight:.regular))
                    .foregroundStyle(Color.ink.opacity(0.50))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button { model.open(item.file) } label: {
                Image(systemName:"arrow.up.right")
                    .font(.system(size:11,weight:.semibold))
                    .foregroundStyle(Color.ink.opacity(0.76))
                    .frame(width:26,height:26)
                    .background(Color.ink.opacity(hovering ? 0.07 : 0.035),in:actionShape)
                    .contentShape(actionShape)
            }
            .buttonStyle(ACStampPressStyle(depth:1.2))
            .help(model.localized("打开"))
            .accessibilityLabel(model.localized("打开"))
            Button { model.delete(item.file) } label: {
                Image(systemName:"trash")
                    .font(.system(size:11.5,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.52))
                    .frame(width:26,height:26)
                    .background(Color.ink.opacity(hovering ? 0.07 : 0.035),in:actionShape)
                    .contentShape(actionShape)
            }
            .buttonStyle(ACStampPressStyle(depth:1.2))
            .help(model.localized("移到垃圾桶"))
        }
        .padding(.horizontal,12)
        .padding(.vertical,9)
        .background {
            if hovering {
                rowShape.fill(Color.wash)
            }
        }
        .contentShape(rowShape)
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
        let fieldShape = RoundedRectangle(cornerRadius:9,style:.continuous)
        let btnShape = RoundedRectangle(cornerRadius:9,style:.continuous)
        VStack(alignment:.leading,spacing:0) {
            ACPrintSheetHeader(
                code:"",
                title:model.localized("添加 %@",model.localized(kind.title)),
                collage:.pressGears,
                onClose:{ dismiss() }
            )
            VStack(alignment:.leading,spacing:14) {
                TextField(model.localized("名称"),text:$name)
                    .textFieldStyle(.plain)
                    .font(.editorial(14,weight:.medium))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal,12)
                    .padding(.vertical,9)
                    .background(ACPalette.surfaceCard,in:fieldShape)
                    .overlay(fieldShape.strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8))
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
                            .font(ACFont.tech(11.5,weight:.medium))
                            .foregroundStyle(Color.ink.opacity(0.76))
                            .padding(.horizontal,15)
                            .padding(.vertical,7.5)
                            .background(Color.ink.opacity(0.05),in:btnShape)
                            .overlay(btnShape.strokeBorder(Color.ink.opacity(0.08),lineWidth:0.8))
                            .contentShape(btnShape)
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .keyboardShortcut(.cancelAction)
                    Button {
                        if model.createComponent(kind,name:name,in:place,source:source,hideSource:hideSource) { dismiss() }
                    } label: {
                        Text(model.localized("添加"))
                            .font(ACFont.tech(11.5,weight:.semibold))
                            .foregroundStyle(disabled ? Color.ink.opacity(0.36) : ACPalette.onAccent)
                            .padding(.horizontal,17)
                            .padding(.vertical,7.5)
                            .background(disabled ? Color.wash : ACPalette.accentFill,in:btnShape)
                            .overlay {
                                if disabled {
                                    btnShape.strokeBorder(Color.ink.opacity(0.08),lineWidth:0.8)
                                }
                            }
                            .contentShape(btnShape)
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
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
