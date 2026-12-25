import SwiftUI

struct BacklinksDrawer: View {
    @EnvironmentObject var model: AppModel
    let path: String
    let close: () -> Void
    @State private var unlinkedExpanded: Bool?

    var body: some View {
        let result = model.backlinks(for:path)
        let showUnlinked = unlinkedExpanded ?? !result.unlinked.isEmpty
        VStack(spacing:0) {
            HStack(spacing:8) {
                Image(systemName:"arrow.turn.up.left").font(.system(size:12,weight:.semibold)).foregroundStyle(model.accentColor)
                Text(model.localized("反向链接")).font(.system(size:13,weight:.semibold))
                Spacer()
                Button(action:close) {
                    Image(systemName:"xmark").font(.system(size:11,weight:.semibold))
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help(model.localized("收起"))
            }
            .padding(.horizontal,16).padding(.vertical,12)
            .background(Color.wash)
            Rectangle().fill(Color.faint).frame(height:1)

            if result.linked.isEmpty && result.unlinked.isEmpty {
                Image(systemName:"link")
                    .font(.system(size:32,weight:.ultraLight))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                BookScrollView(accent:model.accentColor,inset:12,trailing:3) {
                    LazyVStack(alignment:.leading,spacing:16) {
                        LazyVStack(alignment:.leading,spacing:8) {
                            HStack(spacing:6) {
                                Text(model.localized("已链接提及")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
                                Text("\(result.linked.count)").font(.system(size:10.5,weight:.medium).monospacedDigit()).foregroundStyle(.tertiary)
                                Spacer()
                            }
                            if result.linked.isEmpty {
                                Text(model.localized("暂无其他页面链接到本页")).font(.system(size:12)).foregroundStyle(.tertiary).padding(.vertical,8)
                            } else {
                                ForEach(result.linked) { item in
                                    BacklinkCard(item:item,linkAction:nil)
                                }
                            }
                        }

                        Divider()

                        VStack(alignment:.leading,spacing:8) {
                            Button {
                                withAnimation(.easeOut(duration:0.15)) { unlinkedExpanded = !showUnlinked }
                            } label: {
                                HStack(spacing:6) {
                                    Image(systemName:showUnlinked ? "chevron.down" : "chevron.right").font(.system(size:9,weight:.semibold)).foregroundStyle(.tertiary)
                                    Text(model.localized("未链接提及")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
                                    Text("\(result.unlinked.count)").font(.system(size:10.5,weight:.medium).monospacedDigit()).foregroundStyle(.tertiary)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if showUnlinked {
                                if result.unlinked.isEmpty {
                                    Text(model.localized("未发现未链接的同名提及")).font(.system(size:12)).foregroundStyle(.tertiary).padding(.vertical,6)
                                } else {
                                    ForEach(result.unlinked) { item in
                                        BacklinkCard(item:item) {
                                            model.linkUnlinkedMention(item,to:path)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }
        .background(Color.canvas)
        .onChange(of:path) { _, _ in unlinkedExpanded = nil }
    }
}

private struct BacklinkCard: View {
    @EnvironmentObject var model: AppModel
    let item: AppModel.BacklinkItem
    let linkAction: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        let folder = (item.entry.relativePath as NSString).deletingLastPathComponent
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Image(systemName:"doc.text").font(.system(size:11)).foregroundStyle(model.accentColor)
                TaggedTitle(name:AppModel.editableName(item.entry),size:12.5,weight:.semibold)
                Spacer(minLength:4)
                if let linkAction {
                    Button(action:linkAction) {
                        Text(model.localized("链接"))
                            .font(.system(size:10.5,weight:.semibold))
                            .foregroundStyle(model.accentColor)
                            .padding(.horizontal,7).padding(.vertical,2)
                            .background(model.accentColor.opacity(0.12),in:Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(model.localized("转为双向链接"))
                }
            }
            if !folder.isEmpty {
                Text(folder).font(.system(size:10.5)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
            }
            if !item.snippet.isEmpty {
                Text.highlighted(item.snippet,needle:item.matchText,opacity:0.24,foreground:model.accentColor)
                    .font(.system(size:11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .lineSpacing(2)
            }
        }
        .padding(10)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(hovering ? Color.wash.opacity(1.4) : Color.wash.opacity(0.7),in:RoundedRectangle(cornerRadius:8,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.faint,lineWidth:1))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.openHit(item.entry,text:item.jumpText,offset:item.rangeLocation) }
        .contextMenu {
            Button { model.openInSplit(item.entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                .disabled(item.entry.relativePath == model.currentPagePath || item.entry.relativePath == model.splitPath)
        }
    }
}
