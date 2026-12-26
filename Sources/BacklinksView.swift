import SwiftUI

struct BacklinksDrawer: View {
    @EnvironmentObject var model: AppModel
    let path: String
    let close: () -> Void
    @State private var unlinkedExpanded: Bool?

    var body: some View {
        let result = model.backlinks(for:path)
        let showUnlinked = unlinkedExpanded ?? !result.unlinked.isEmpty
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    Text(model.localized("反向链接"))
                        .font(.editorial(14,weight:.bold))
                        .foregroundStyle(Color.canvas)
                    Spacer()
                    Button(action:close) {
                        Image(systemName:"xmark")
                            .font(.system(size:10,weight:.bold))
                            .foregroundStyle(Color.canvas)
                            .frame(width:22,height:22)
                            .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.32),lineWidth:1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .help(model.localized("收起"))
                }
                .padding(.horizontal,14)
                .padding(.vertical,12)
                .background {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x51A8C2D7,opacity:0.12)
                    }
                }
                ACBrushUnderlineView(height:6,animatedDraw:true,seed:0x51A8C2D7)
                    .padding(.top,2)
            }
            .overlay(alignment:.topTrailing) {
                ACCollageCutout(kind:.paperclip,height:26,shadow:true)
                    .rotationEffect(.degrees(8))
                    .offset(x:-50,y:-10)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal,14)
            .padding(.top,14)
            .padding(.bottom,10)

            if result.linked.isEmpty && result.unlinked.isEmpty {
                ACSignalArtwork(kind:.hands,height:94)
                    .padding(.horizontal,16)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                let linkedTitle = model.language == .english ? "Linked" : model.language == .spanish ? "Enlazadas" : "已链接"
                let unlinkedTitle = model.language == .english ? "Unlinked" : model.language == .spanish ? "Sin enlazar" : "未链接"
                BookScrollView(accent:Color.acPink,inset:12,trailing:3) {
                    LazyVStack(alignment:.leading,spacing:14) {
                        if !result.linked.isEmpty {
                            LazyVStack(alignment:.leading,spacing:0) {
                                HStack(spacing:6) {
                                    Image(systemName:"link")
                                        .font(.system(size:10,weight:.bold))
                                        .foregroundStyle(Color.acPink)
                                    Text(linkedTitle)
                                        .font(ACFont.tech(10.5,weight:.bold))
                                        .tracking(0.8)
                                        .foregroundStyle(Color.ink.opacity(0.75))
                                    Spacer()
                                }
                                .padding(.bottom,7)
                                .overlay(alignment:.bottom) {
                                    Rectangle().fill(Color.ink.opacity(0.35)).frame(height:1)
                                }
                                ForEach(result.linked) { item in
                                    BacklinkCard(item:item,linkAction:nil)
                                }
                            }
                        }

                        if !result.unlinked.isEmpty {
                            VStack(alignment:.leading,spacing:0) {
                                Button {
                                    withAnimation(.easeOut(duration:0.15)) { unlinkedExpanded = !showUnlinked }
                                } label: {
                                    HStack(spacing:6) {
                                        Image(systemName:showUnlinked ? "chevron.down" : "chevron.right")
                                            .font(.system(size:8.5,weight:.bold))
                                            .foregroundStyle(Color.ink.opacity(0.55))
                                        Image(systemName:"link.badge.plus")
                                            .font(.system(size:10,weight:.bold))
                                            .foregroundStyle(Color.ink.opacity(0.65))
                                        Text(unlinkedTitle)
                                            .font(ACFont.tech(10.5,weight:.bold))
                                            .tracking(0.8)
                                            .foregroundStyle(Color.ink.opacity(0.75))
                                        Spacer()
                                    }
                                    .padding(.bottom,7)
                                    .overlay(alignment:.bottom) {
                                        Rectangle().fill(Color.ink.opacity(0.35)).frame(height:1)
                                    }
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
                    .padding(.bottom,16)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }
        .background(PaperSurface())
        .overlay(alignment:.leading) {
            Rectangle().fill(Color.ink).frame(width:1.5)
        }
        .onChange(of:path) { _, _ in unlinkedExpanded = nil }
    }
}

private struct BacklinkCard: View {
    @EnvironmentObject var model: AppModel
    let item: AppModel.BacklinkItem
    let linkAction: (() -> Void)?
    @State private var hovering = false
    @State private var justLinked = false

    var body: some View {
        let folder = (item.entry.relativePath as NSString).deletingLastPathComponent
        VStack(alignment:.leading,spacing:5) {
            HStack(alignment:.center,spacing:6) {
                Rectangle()
                    .fill(hovering ? Color.acPink : Color.ink.opacity(0.45))
                    .frame(width:5,height:5)
                TaggedTitle(name:AppModel.editableName(item.entry),size:12.5,weight:.semibold)
                    .foregroundStyle(hovering ? Color.canvas : Color.ink)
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
                                ACBrushCheckView(size:12,animated:true)
                            } else {
                                Image(systemName:"link")
                                    .font(.system(size:10.5,weight:.bold))
                                    .foregroundStyle(ACPalette.onAccent)
                            }
                        }
                        .frame(width:22,height:20)
                        .background(justLinked ? Color.canvas : ACPalette.accentFill)
                        .overlay(Rectangle().strokeBorder(justLinked ? Color.acPink : Color.clear,lineWidth:1.2))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .fixedSize()
                    .layoutPriority(1)
                    .help(model.localized("转为双向链接"))
                    .accessibilityLabel(model.localized("链接"))
                } else if hovering {
                    Text("↗")
                        .font(ACFont.tech(10,weight:.bold))
                        .foregroundStyle(ACPalette.onAccent)
                        .padding(.horizontal,4.5)
                        .padding(.vertical,1)
                        .background(ACPalette.accentFill)
                        .fixedSize()
                        .layoutPriority(1)
                }
            }
            if !folder.isEmpty {
                Text(folder)
                    .font(ACFont.tech(10,weight:.regular))
                    .foregroundStyle(hovering ? Color.canvas.opacity(0.65) : Color.ink.opacity(0.45))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if !item.snippet.isEmpty {
                Text.highlighted(
                    item.snippet,
                    needle:item.matchText,
                    opacity:hovering ? 0.92 : 0.28,
                    foreground:hovering ? ACPalette.onAccent : Color.ink
                )
                .font(.system(size:11.5))
                .foregroundStyle(hovering ? Color.canvas.opacity(0.84) : Color.ink.opacity(0.72))
                .lineLimit(3)
                .lineSpacing(2)
            }
        }
        .padding(.horizontal,10)
        .padding(.vertical,9)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
            if hovering {
                ZStack {
                    Color.ink
                    ACWornInkOverlay(seed:0x7B19D4E3,opacity:0.09)
                }
            }
        }
        .overlay(alignment:.bottom) {
            if !hovering {
                Rectangle().fill(Color.faint).frame(height:0.75)
            }
        }
        .contentShape(Rectangle())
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
