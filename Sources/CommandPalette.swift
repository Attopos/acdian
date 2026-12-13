import SwiftUI
import AppKit

struct CommandPaletteView: View {
    @EnvironmentObject var model: AppModel
    @State private var text = ""
    @State private var selection = 0
    @State private var scope = 0
    @State private var built = BuiltResults(items:[],showScopes:false,pageCount:0,bodyCount:0,cmdCount:0)
    @FocusState private var focused: Bool
    private var vaultKey: String { "\(model.indexGeneration)|\(model.searchRevision)" }

    struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        var snippet: String = ""
        let icon: String
        let shortcut: String
        let keywords: String
        let action: () -> Void
    }

    var body: some View {
        let items = built.items
        PaletteOverlay(width:640,onClose:close) {
            HStack(spacing:10) {
                Image(systemName:isCommandOnly ? "command" : "magnifyingglass").font(.system(size:15,weight:.medium)).foregroundStyle(Color.acPink)
                TextField(model.localized("搜索页面、正文或输入命令…"),text:$text)
                    .textFieldStyle(.plain)
                    .font(.system(size:18))
                    .focused($focused)
                    .onSubmit { runSelected(items) }
                    .onExitCommand { close() }
                if !text.isEmpty {
                    Button { text = ""; scope = 0 } label: {
                        Image(systemName:"xmark.circle.fill").font(.system(size:13)).foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal,18).frame(height:58)

            if built.showScopes {
                HStack(spacing:6) {
                    scopeChip(id:0,title:model.localized("全部"),count:built.pageCount + built.cmdCount + built.bodyCount)
                    scopeChip(id:1,title:model.localized("文件名"),count:built.pageCount)
                    scopeChip(id:2,title:model.localized("正文提到"),count:built.bodyCount)
                    scopeChip(id:3,title:model.localized("命令"),count:built.cmdCount)
                    Spacer(minLength:0)
                }
                .padding(.horizontal,16).padding(.bottom,10)
            }

            Rectangle().fill(Color.faint).frame(height:1)

            ScrollViewReader { proxy in
                BookScrollView(accent:model.accentColor,inset:12,trailing:4) {
                    LazyVStack(alignment:.leading,spacing:0) {
                        ForEach(Array(items.enumerated()),id:\.element.id) { index,item in
                            CommandPaletteRow(item:item,query:cleanNeedle,selected:index == selection,accent:model.accentColor)
                                .id(index)
                                .onTapGesture { execute(item) }
                        }
                        if items.isEmpty {
                            Text(model.localized("没有匹配的结果"))
                                .font(.system(size:12))
                                .foregroundStyle(.tertiary)
                                .padding(18)
                        }
                    }
                    .padding(.vertical,6)
                }
                .frame(height:items.isEmpty ? 52 : min(CGFloat(items.count) * 48 + 12,480))
                .onChange(of:selection) { _,value in proxy.scrollTo(value) }
            }
        }
        .onAppear {
            model.refreshSilently(force:true)
            if !model.commandInitialQuery.isEmpty {
                text = model.commandInitialQuery
                model.commandInitialQuery = ""
            }
            built = buildResults()
            DispatchQueue.main.async { focused = true }
        }
        .onChange(of:text) { _,_ in selection = 0; scope = 0; built = buildResults() }
        .onChange(of:scope) { _,_ in selection = 0; built = buildResults() }
        .onChange(of:vaultKey) { _,_ in
            let next = buildResults()
            built = next
            if selection >= next.items.count { selection = max(next.items.count - 1,0) }
        }
        .background(PaletteKeyHandler(
            isActive: model.showingCommands,
            onDown: { selection = min(selection + 1,max(items.count - 1,0)) },
            onUp: { selection = max(selection - 1,0) },
            onReturn: { runSelected(items) },
            onEscape: { close() }
        ).allowsHitTesting(false))
    }

    private func scopeChip(id: Int, title: String, count: Int) -> some View {
        let active = scope == id
        return Button { scope = id } label: {
            HStack(spacing:4) {
                Text(title).font(.system(size:11,weight:active ? .semibold : .regular))
                Text("\(count)").font(.system(size:10.5,weight:.medium).monospacedDigit()).opacity(active ? 0.9 : 0.55)
            }
            .foregroundStyle(active ? Color.acPink : Color.secondary)
            .padding(.horizontal,8).padding(.vertical,3.5)
            .background(active ? Color.acPink.opacity(0.13) : Color.wash,in:Capsule())
        }
        .buttonStyle(.plain)
    }

    private var trimmedText: String { text.trimmingCharacters(in:.whitespacesAndNewlines) }

    private var isTemplateOnly: Bool {
        let lower = trimmedText.lowercased()
        return lower.hasPrefix("template:") || lower.hasPrefix("模板:") || lower.hasPrefix("模板：")
    }

    private var isCommandOnly: Bool { trimmedText.hasPrefix(">") }

    private var isTagOnly: Bool { trimmedText.hasPrefix("#") }

    private var cleanNeedle: String {
        if isTemplateOnly, let colon = trimmedText.firstIndex(where: { $0 == ":" || $0 == "：" }) {
            return trimmedText[trimmedText.index(after:colon)...].trimmingCharacters(in:.whitespaces)
        }
        if isCommandOnly || isTagOnly { return String(trimmedText.dropFirst()).trimmingCharacters(in:.whitespaces) }
        return trimmedText
    }

    private func allCommands() -> [Item] {
        var list: [Item] = []
        let isMD = model.selected?.ext == "md"
        if isMD {
            list.append(Item(id:"ai-summarize-page",title:model.localized("AI 总结当前页"),subtitle:model.aiModel,icon:"sparkles",shortcut:"",keywords:"ai summary summarize deepseek 总结 提炼 摘要") { model.summarizeCurrentPage() })
            list.append(Item(id:"backlinks",title:model.localized("显示或隐藏反向链接"),subtitle:"",icon:"arrow.turn.up.left",shortcut:"⇧⌘B",keywords:"backlinks mentions 反向链接 双链 提及") { withAnimation(.easeOut(duration:0.18)) { model.showBacklinks.toggle() } })
            list.append(Item(id:"wide-page",title:model.localized(model.widePage ? "标准页宽" : "宽版页面"),subtitle:"",icon:"arrow.left.and.right.square",shortcut:"⌥⌘W",keywords:"wide page narrow width 宽版 页宽 布局") { model.toggleWidePage() })
        }
        if let mod = model.activeModule {
            list.append(Item(id:"ai-summarize-module",title:model.localized("AI 总结当前模块"),subtitle:mod.name,icon:"sparkles",shortcut:"",keywords:"ai module summary overview deepseek 模块 总结 导览") { model.summarizeActiveModule() })
        }
        list.append(Item(id:"book-library",title:model.localized("书库"),subtitle:"Attachments/books",icon:"books.vertical",shortcut:"",keywords:"book library epub pdf read shelf 书库 书架 电子书 阅读") {
            model.openBookLibrary()
        })
        list.append(Item(id:"sticker-library",title:model.localized("贴纸库"),subtitle:"Attachments/stickers",icon:"sparkles.rectangle.stack",shortcut:"",keywords:"sticker library tray collection ex libris 贴纸 库 收藏") {
            model.openStickerLibrary()
        })
        if model.splitEntry != nil {
            list.append(Item(id:"swap-split",title:model.localized("左右互换"),subtitle:"",icon:"arrow.left.arrow.right.square",shortcut:"",keywords:"split swap 分屏 互换") { model.swapSplitSides() })
            list.append(Item(id:"close-split",title:model.localized("关闭分屏"),subtitle:"",icon:"rectangle.portrait",shortcut:"",keywords:"close split 关闭分屏") { _ = model.closeSplit() })
        }
        if let page = model.persistedPage {
            list.append(Item(id:"reveal-finder",title:model.localized("在 Finder 中显示"),subtitle:page.name,icon:"folder",shortcut:"",keywords:"finder reveal 打开目录") { model.services.reveal(page.url) })
        }
        list.append(Item(id:"trash",title:model.localized("垃圾桶"),subtitle:"",icon:"trash",shortcut:"",keywords:"trash deleted 垃圾桶 回收站") { model.showTrash() })
        return list
    }

    private func filterCommands(_ candidates: [Item], needle: String) -> [Item] {
        let folded = AppModel.searchFold(needle)
        guard !folded.isEmpty else { return candidates }
        let words = folded.split(whereSeparator:\.isWhitespace).map(String.init)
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

    private func pageItem(_ entry: VaultEntry, snippet: String = "", query: String = "") -> Item {
        let folder = (entry.relativePath as NSString).deletingLastPathComponent
        return Item(
            id:"\(snippet.isEmpty ? "page" : "body"):\(entry.relativePath)",
            title:AppModel.editableName(entry),
            subtitle:folder == "." ? "" : folder,
            snippet:snippet,
            icon:FileRow.symbol(ext:entry.ext),
            shortcut:"",
            keywords:""
        ) {
            if snippet.isEmpty { model.openInFocusedColumn(entry) }
            else { model.openHit(entry,text:query) }
        }
    }

    private struct BuiltResults {
        let items: [Item]
        let showScopes: Bool
        let pageCount: Int
        let bodyCount: Int
        let cmdCount: Int
    }

    private func buildResults() -> BuiltResults {
        if isTemplateOnly {
            let tplItems = model.templateFiles.map { tpl -> Item in
                let folder = (tpl.relativePath as NSString).deletingLastPathComponent
                return Item(id:"tpl:\(tpl.relativePath)",title:AppModel.editableName(tpl),subtitle:folder == "." ? "" : folder,icon:"doc.badge.plus",shortcut:"",keywords:tpl.relativePath) {
                    model.applyTemplate(tpl)
                }
            }
            let cmds = filterCommands(tplItems,needle:cleanNeedle)
            return BuiltResults(items:cmds,showScopes:false,pageCount:cmds.count,bodyCount:0,cmdCount:0)
        }
        if isTagOnly {
            let tagged = model.pagesWithTag(cleanNeedle).map { pageItem($0) }
            return BuiltResults(items:tagged,showScopes:false,pageCount:tagged.count,bodyCount:0,cmdCount:0)
        }
        if isCommandOnly {
            let cmds = filterCommands(allCommands(),needle:cleanNeedle)
            return BuiltResults(items:cmds,showScopes:false,pageCount:0,bodyCount:0,cmdCount:cmds.count)
        }
        if cleanNeedle.isEmpty {
            let cmds = allCommands()
            return BuiltResults(items:cmds,showScopes:false,pageCount:0,bodyCount:0,cmdCount:cmds.count)
        }
        let search = model.paletteSearch(cleanNeedle)
        let pageItems = search.names.map { pageItem($0) }
        let bodyItems = search.content.map { pageItem($0.entry,snippet:$0.snippet,query:cleanNeedle) }
        let cmdItems = filterCommands(allCommands(),needle:cleanNeedle)
        let combined: [Item]
        switch scope {
        case 1: combined = pageItems
        case 2: combined = bodyItems
        case 3: combined = cmdItems
        default: combined = pageItems + cmdItems + bodyItems
        }
        return BuiltResults(items:combined,showScopes:true,pageCount:pageItems.count,bodyCount:bodyItems.count,cmdCount:cmdItems.count)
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
    let accent: Color

    var body: some View {
        HStack(alignment:item.snippet.isEmpty ? .center : .top,spacing:12) {
            Image(systemName:item.icon)
                .font(.system(size:13.5,weight:.medium))
                .foregroundStyle(accent)
                .frame(width:18)
                .padding(.top,item.snippet.isEmpty ? 0 : 2)
            VStack(alignment:.leading,spacing:3) {
                HStack(spacing:8) {
                    Text.highlighted(item.title,needle:query)
                        .font(.system(size:13.5,weight:.medium))
                        .lineLimit(1)
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle)
                            .font(.system(size:11.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                if !item.snippet.isEmpty {
                    Text.highlighted(item.snippet,needle:query)
                        .font(.system(size:12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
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
        .padding(.leading,18).padding(.trailing,26).padding(.vertical,9)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(selected ? accent.opacity(0.14) : .clear)
        .contentShape(Rectangle())
    }
}
