import SwiftUI
import AppKit

struct CommandPaletteView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var text = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let shortcut: String
        let keywords: String
        let action: () -> Void
    }

    var body: some View {
        let items = filteredItems()
        ZStack(alignment:.top) {
            Color.black.opacity(scheme == .dark ? 0.45 : 0.16)
                .ignoresSafeArea()
                .onTapGesture { close() }
            VStack(spacing:0) {
                HStack(spacing:10) {
                    Image(systemName:"command").font(.system(size:15,weight:.medium)).foregroundStyle(Color.acPink)
                    TextField(model.localized("输入命令或搜索操作…"),text:$text)
                        .textFieldStyle(.plain)
                        .font(.system(size:18))
                        .focused($focused)
                        .onSubmit { runSelected(items) }
                        .onExitCommand { close() }
                    if !text.isEmpty {
                        Button { text = "" } label: {
                            Image(systemName:"xmark.circle.fill").font(.system(size:13)).foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal,18).frame(height:58)

                Rectangle().fill(Color.faint).frame(height:1)

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment:.leading,spacing:0) {
                            ForEach(Array(items.enumerated()),id:\.element.id) { index,item in
                                CommandPaletteRow(item:item,query:cleanNeedle,selected:index == selection)
                                    .id(index)
                                    .onTapGesture { execute(item) }
                            }
                            if items.isEmpty {
                                Text(model.localized("没有匹配的命令"))
                                    .font(.system(size:12))
                                    .foregroundStyle(.tertiary)
                                    .padding(18)
                            }
                        }
                        .padding(.vertical,6)
                    }
                    .frame(maxHeight:480)
                    .fixedSize(horizontal:false,vertical:true)
                    .onChange(of:selection) { _,value in proxy.scrollTo(value) }
                }
            }
            .frame(width:640)
            .background(Color.rail,in:RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.acPink,lineWidth:1))
            .padding(.top,84)
        }
        .onAppear {
            if !model.commandInitialQuery.isEmpty {
                text = model.commandInitialQuery
                model.commandInitialQuery = ""
            }
            DispatchQueue.main.async { focused = true }
        }
        .onChange(of:text) { _,_ in selection = 0 }
        .onKeyPress(.downArrow) { selection = min(selection + 1,max(items.count - 1,0)); return .handled }
        .onKeyPress(.upArrow) { selection = max(selection - 1,0); return .handled }
        .onKeyPress(.return) { runSelected(items); return .handled }
        .onExitCommand { close() }
    }

    private var isTemplateOnly: Bool {
        let lower = text.trimmingCharacters(in:.whitespaces).lowercased()
        return lower.hasPrefix("template:") || lower.hasPrefix("模板:") || lower.hasPrefix("模板：")
    }

    private var cleanNeedle: String {
        let trimmed = text.trimmingCharacters(in:.whitespacesAndNewlines)
        if isTemplateOnly, let colon = trimmed.firstIndex(where: { $0 == ":" || $0 == "：" }) {
            return trimmed[trimmed.index(after:colon)...].trimmingCharacters(in:.whitespaces)
        }
        return trimmed
    }

    private func allItems() -> [Item] {
        var list: [Item] = []
        let isMD = model.selected?.ext == "md"
        list.append(Item(id:"new-page",title:model.localized("新建页面"),subtitle:"",icon:"doc.badge.plus",shortcut:"⌘N",keywords:"new page create 新建页面 笔记") { model.newPageFromEditor() })
        list.append(Item(id:"quick-jump",title:model.localized("跳转到页面…"),subtitle:"",icon:"arrow.right.doc.on.clipboard",shortcut:"⌘O",keywords:"jump open quick switcher 跳转 打开") { model.showingJump = true })
        list.append(Item(id:"vault-search",title:model.localized("搜索全部页面"),subtitle:"",icon:"magnifyingglass",shortcut:"⇧⌘F",keywords:"search all global 全局搜索 查找") { model.showingSearch = true })
        if isMD {
            list.append(Item(id:"backlinks",title:model.localized("显示或隐藏反向链接"),subtitle:"",icon:"arrow.turn.up.left",shortcut:"⇧⌘B",keywords:"backlinks mentions 反向链接 双链 提及") { withAnimation(.easeOut(duration:0.18)) { model.showBacklinks.toggle() } })
        }
        list.append(Item(id:"wide-page",title:model.localized(model.widePage ? "标准页宽" : "宽版页面"),subtitle:"",icon:"arrow.left.and.right.square",shortcut:"⌥⌘W",keywords:"wide page narrow width 宽版 页宽 布局") { model.toggleWidePage() })
        list.append(Item(id:"toggle-sidebar",title:model.localized("显示或隐藏侧栏"),subtitle:"",icon:"sidebar.left",shortcut:"⌃⌘S",keywords:"sidebar toggle 侧栏") { withAnimation(.easeInOut(duration:0.18)) { model.showSidebar.toggle() } })
        list.append(Item(id:"toggle-outline",title:model.localized("显示或隐藏目录"),subtitle:"",icon:"list.bullet.indent",shortcut:"⇧⌘L",keywords:"outline toc contents 目录 大纲") { model.showOutline.toggle() })
        if isMD {
            list.append(Item(id:"find-page",title:model.localized("在页面中查找"),subtitle:"",icon:"text.magnifyingglass",shortcut:"⌘F",keywords:"find in page 页内查找") { model.findInPage(replace:false) })
            list.append(Item(id:"find-replace",title:model.localized("查找并替换"),subtitle:"",icon:"arrow.left.arrow.right",shortcut:"⌥⌘F",keywords:"replace 替换") { model.findInPage(replace:true) })
            if !model.selectedIsReadOnly {
                list.append(Item(id:"insert-attachment",title:model.localized("插入附件…"),subtitle:"",icon:"paperclip",shortcut:"⇧⌘I",keywords:"attachment image file 附件 图片") { model.importAttachment() })
            }
            list.append(Item(id:"save-page",title:model.localized("保存页面"),subtitle:"",icon:"square.and.arrow.down",shortcut:"⌘S",keywords:"save 保存") { model.saveFromEditor() })
        }
        list.append(Item(id:"zoom-in",title:model.localized("增大字号"),subtitle:"\(Int(model.fontSize)) px",icon:"plus.magnifyingglass",shortcut:"⌘+",keywords:"zoom in font size 放大 字号") { model.zoomIn() })
        list.append(Item(id:"zoom-out",title:model.localized("减小字号"),subtitle:"\(Int(model.fontSize)) px",icon:"minus.magnifyingglass",shortcut:"⌘-",keywords:"zoom out font size 缩小 字号") { model.zoomOut() })
        list.append(Item(id:"zoom-reset",title:model.localized("实际大小"),subtitle:"16 px",icon:"textformat.size",shortcut:"⌘0",keywords:"reset zoom font 默认字号 实际大小") { model.resetZoom() })

        for tpl in model.templateFiles {
            let name = AppModel.editableName(tpl)
            let folder = (tpl.relativePath as NSString).deletingLastPathComponent
            list.append(Item(id:"tpl:\(tpl.relativePath)",title:"\(model.localized("套用模板"))：\(name)",subtitle:folder,icon:"sparkles",shortcut:"",keywords:"template tpl 模板 套用 \(name) \(tpl.relativePath)") {
                model.applyTemplate(tpl)
            })
        }

        for mod in model.presentModules where !mod.hidden {
            list.append(Item(id:"mod:\(mod.id)",title:"\(model.localized("切换到模块"))：\(mod.name)",subtitle:mod.folder,icon:mod.icon,shortcut:"",keywords:"module switch 模块 切换 \(mod.name) \(mod.folder)") {
                model.enterModule(mod.id)
            })
        }

        if model.splitEntry != nil {
            list.append(Item(id:"swap-split",title:model.localized("左右互换"),subtitle:"",icon:"arrow.left.arrow.right.square",shortcut:"",keywords:"split swap 分屏 互换") { model.swapSplitSides() })
            list.append(Item(id:"close-split",title:model.localized("关闭分屏"),subtitle:"",icon:"rectangle.portrait",shortcut:"",keywords:"close split 关闭分屏") { _ = model.closeSplit() })
        }
        if let page = model.persistedPage {
            list.append(Item(id:"reveal-finder",title:model.localized("在 Finder 中显示"),subtitle:page.name,icon:"folder",shortcut:"",keywords:"finder reveal 打开目录") { model.services.reveal(page.url) })
        }
        list.append(Item(id:"all-pages",title:model.localized("所有页面"),subtitle:"",icon:"square.grid.2x2",shortcut:"⇧⌘A",keywords:"home launcher 所有页面 首页") { model.goHome() })
        list.append(Item(id:"components",title:model.localized("组件"),subtitle:"",icon:"puzzlepiece.extension",shortcut:"",keywords:"components market roadmap 组件 路线图") { model.showMarket() })
        list.append(Item(id:"trash",title:model.localized("垃圾桶"),subtitle:"",icon:"trash",shortcut:"",keywords:"trash deleted 垃圾桶 回收站") { model.showTrash() })
        list.append(Item(id:"refresh",title:model.localized("刷新页面"),subtitle:"",icon:"arrow.clockwise",shortcut:"⌘R",keywords:"refresh reload 刷新") { model.refresh() })
        for mode in AppAppearance.allCases {
            list.append(Item(id:"theme:\(mode.rawValue)",title:"\(model.localized("外观"))：\(model.localized(mode.title))",subtitle:"",icon:mode == .dark ? "moon" : mode == .light ? "sun.max" : "circle.lefthalf.filled",shortcut:"",keywords:"theme appearance dark light 外观 主题 深色 浅色 \(mode.rawValue)") {
                model.appearance = mode
            })
        }
        return list
    }

    private func filteredItems() -> [Item] {
        var candidates = allItems()
        if isTemplateOnly {
            candidates = candidates.filter { $0.id.hasPrefix("tpl:") }
        }
        let needle = AppModel.searchFold(cleanNeedle)
        guard !needle.isEmpty else { return candidates }
        let words = needle.split(whereSeparator:\.isWhitespace).map(String.init)
        return candidates.compactMap { item -> (Item, Int)? in
            let titleFold = AppModel.searchFold(item.title)
            let haystack = titleFold + " " + AppModel.searchFold(item.subtitle) + " " + AppModel.searchFold(item.keywords)
            guard words.allSatisfy({ haystack.contains($0) }) else { return nil }
            let score = titleFold.hasPrefix(words[0]) ? 3 : titleFold.contains(words[0]) ? 2 : 1
            return (item, score)
        }
        .sorted { $0.1 > $1.1 }
        .map(\.0)
    }

    private func runSelected(_ items: [Item]) {
        guard items.indices.contains(selection) else { return }
        execute(items[selection])
    }

    private func execute(_ item: Item) {
        close()
        item.action()
    }

    private func close() {
        model.showingCommands = false
    }
}

private struct CommandPaletteRow: View {
    let item: CommandPaletteView.Item
    let query: String
    let selected: Bool

    var body: some View {
        HStack(spacing:12) {
            Image(systemName:item.icon)
                .font(.system(size:13.5,weight:.medium))
                .foregroundStyle(Color.acPink)
                .frame(width:18)
            highlighted(item.title)
                .font(.system(size:13.5,weight:.medium))
                .lineLimit(1)
            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.system(size:11.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength:8)
            if !item.shortcut.isEmpty {
                Text(item.shortcut)
                    .font(.system(size:11,weight:.medium).monospaced())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal,7).padding(.vertical,2.5)
                    .background(Color.wash,in:RoundedRectangle(cornerRadius:5,style:.continuous))
            }
        }
        .padding(.horizontal,18).padding(.vertical,9)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(selected ? Color.acPink.opacity(0.14) : .clear)
        .contentShape(Rectangle())
    }

    private func highlighted(_ text: String) -> Text {
        var attr = AttributedString(text)
        let clean = query.trimmingCharacters(in:.whitespacesAndNewlines)
        if !clean.isEmpty, let range = attr.range(of:clean,options:[.caseInsensitive,.diacriticInsensitive]) {
            attr[range].backgroundColor = Color.acPink.opacity(0.28)
        }
        return Text(attr)
    }
}
