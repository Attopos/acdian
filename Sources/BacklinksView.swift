import SwiftUI

struct BacklinksDrawer: View {
    @EnvironmentObject var model: AppModel
    let path: String
    let close: () -> Void
    @State private var unlinkedExpanded: Bool?
    @State private var closeHovered = false

    var body: some View {
        let result = model.backlinks(for:path)
        let showUnlinked = unlinkedExpanded ?? !result.unlinked.isEmpty
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                HStack(alignment:.center,spacing:8) {
                    Text(model.localized("反向链接"))
                        .font(.editorial(15,weight:.semibold))
                        .foregroundStyle(Color.ink)
                    Spacer()
                    Button(action:close) {
                        Image(systemName:"xmark")
                            .font(.system(size:10,weight:.semibold))
                            .foregroundStyle(closeHovered ? Color.ink : Color.ink.opacity(0.62))
                            .frame(width:26,height:26)
                            .background(
                                Circle()
                                    .fill(closeHovered ? Color.ink.opacity(0.10) : Color.ink.opacity(0.055))
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2))
                    .onHover { closeHovered = $0 }
                    .help(model.localized("收起"))
                }
                Rectangle()
                    .fill(Color.ink.opacity(0.08))
                    .frame(height:0.8)
            }
            .padding(.horizontal,16)
            .padding(.top,16)
            .padding(.bottom,12)

            if result.linked.isEmpty && result.unlinked.isEmpty {
                ACSignalArtwork(kind:.hands,height:94)
                    .padding(.horizontal,16)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                let linkedTitle = model.language == .english ? "Linked" : model.language == .spanish ? "Enlazadas" : "已链接"
                let unlinkedTitle = model.language == .english ? "Unlinked" : model.language == .spanish ? "Sin enlazar" : "未链接"
                BookScrollView(accent:Color.acPink,inset:12,trailing:3) {
                    LazyVStack(alignment:.leading,spacing:16) {
                        if !result.linked.isEmpty {
                            LazyVStack(alignment:.leading,spacing:8) {
                                HStack(spacing:6) {
                                    Image(systemName:"link")
                                        .font(.system(size:10,weight:.semibold))
                                        .foregroundStyle(Color.acPink)
                                    Text(linkedTitle)
                                        .font(ACFont.tech(10.5,weight:.semibold))
                                        .tracking(0.6)
                                        .foregroundStyle(Color.ink.opacity(0.58))
                                    Text("\(result.linked.count)")
                                        .font(ACFont.tech(10,weight:.medium))
                                        .monospacedDigit()
                                        .foregroundStyle(Color.ink.opacity(0.42))
                                    Spacer()
                                }
                                .padding(.horizontal,2)
                                ForEach(result.linked) { item in
                                    BacklinkCard(item:item,linkAction:nil)
                                }
                            }
                        }

                        if !result.unlinked.isEmpty {
                            VStack(alignment:.leading,spacing:8) {
                                Button {
                                    withAnimation(.easeOut(duration:0.16)) { unlinkedExpanded = !showUnlinked }
                                } label: {
                                    HStack(spacing:6) {
                                        Image(systemName:showUnlinked ? "chevron.down" : "chevron.right")
                                            .font(.system(size:8.5,weight:.semibold))
                                            .foregroundStyle(Color.ink.opacity(0.48))
                                        Image(systemName:"link.badge.plus")
                                            .font(.system(size:10,weight:.semibold))
                                            .foregroundStyle(Color.ink.opacity(0.55))
                                        Text(unlinkedTitle)
                                            .font(ACFont.tech(10.5,weight:.semibold))
                                            .tracking(0.6)
                                            .foregroundStyle(Color.ink.opacity(0.58))
                                        Text("\(result.unlinked.count)")
                                            .font(ACFont.tech(10,weight:.medium))
                                            .monospacedDigit()
                                            .foregroundStyle(Color.ink.opacity(0.42))
                                        Spacer()
                                    }
                                    .padding(.horizontal,2)
                                    .padding(.vertical,2)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if showUnlinked {
                                    ForEach(result.unlinked) { item in
                                        BacklinkCard(item:item) {
                                            model.linkUnlinkedMention(item,to:path)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal,14)
                    .padding(.bottom,18)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }
        .background(PaperSurface().overlay(Color.rail.opacity(0.38)))
        .overlay(alignment:.leading) {
            Rectangle().fill(Color.ink.opacity(0.10)).frame(width:0.8)
        }
        .onChange(of:path) { _, _ in unlinkedExpanded = nil }
    }
}

private struct BacklinkCard: View {
    @EnvironmentObject var model: AppModel
    let item: AppModel.BacklinkItem
    let linkAction: (() -> Void)?
    @State private var hovering = false
    @State private var linkHovering = false
    @State private var justLinked = false

    var body: some View {
        let folder = (item.entry.relativePath as NSString).deletingLastPathComponent
        VStack(alignment:.leading,spacing:5) {
            HStack(alignment:.center,spacing:6) {
                Circle()
                    .fill(hovering ? Color.acPink : Color.ink.opacity(0.28))
                    .frame(width:5,height:5)
                TaggedTitle(name:AppModel.editableName(item.entry),size:12.5,weight:.semibold)
                    .foregroundStyle(Color.ink)
                    .layoutPriority(0)
                Spacer(minLength:4)
                if let linkAction {
                    Button {
                        guard !justLinked else { return }
                        withAnimation(ACPaperMotion.stampPress) { justLinked = true }
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.34) {
                            linkAction()
                        }
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.65) {
                            justLinked = false
                        }
                    } label: {
                        Group {
                            if justLinked {
                                ACBrushCheckView(size:14,animated:true)
                            } else {
                                Image(systemName:"link")
                                    .font(.system(size:10.5,weight:.semibold))
                                    .foregroundStyle(Color.acPink)
                            }
                        }
                        .frame(width:24,height:22)
                        .background(
                            RoundedRectangle(cornerRadius:6,style:.continuous)
                                .fill(justLinked ? Color.clear : Color.acPink.opacity(linkHovering ? 0.20 : 0.11))
                        )
                        .contentShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2))
                    .onHover { linkHovering = $0 }
                    .fixedSize()
                    .layoutPriority(1)
                    .help(model.localized("转为双向链接"))
                    .accessibilityLabel(model.localized("链接"))
                }
            }
            if !folder.isEmpty {
                Text(folder)
                    .font(ACFont.tech(10,weight:.regular))
                    .foregroundStyle(Color.ink.opacity(0.46))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if !item.snippet.isEmpty {
                Text.highlighted(
                    item.snippet,
                    needle:item.matchText,
                    opacity:0.22,
                    foreground:Color.ink
                )
                .font(.system(size:11.5))
                .foregroundStyle(Color.ink.opacity(0.70))
                .lineLimit(3)
                .lineSpacing(2.5)
            }
        }
        .padding(.horizontal,11)
        .padding(.vertical,10)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
            RoundedRectangle(cornerRadius:10,style:.continuous)
                .fill(ACPalette.surfaceCard)
                .overlay(
                    RoundedRectangle(cornerRadius:10,style:.continuous)
                        .fill(hovering ? Color.wash : Color.clear)
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius:10,style:.continuous)
                .strokeBorder(Color.ink.opacity(hovering ? 0.14 : 0.08),lineWidth:0.8)
        }
        .contentShape(RoundedRectangle(cornerRadius:10,style:.continuous))
        .onTapGesture {
            model.openHit(item.entry,text:item.jumpText,offset:item.rangeLocation)
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button { model.openInSplit(item.entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                .disabled(item.entry.relativePath == model.currentPagePath || item.entry.relativePath == model.splitPath)
        }
    }
}
