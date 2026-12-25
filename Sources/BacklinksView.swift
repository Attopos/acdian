import SwiftUI

struct BacklinksDrawer: View {
    @EnvironmentObject var model: AppModel
    let path: String
    let close: () -> Void
    @State private var unlinkedExpanded: Bool?

    var body: some View {
        let result = model.backlinks(for:path)
        let total = result.linked.count + result.unlinked.count
        let showUnlinked = unlinkedExpanded ?? !result.unlinked.isEmpty
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text("BACKLINKS")
                            .font(ACFont.tech(11.5,weight:.bold))
                            .tracking(1.5)
                            .foregroundStyle(Color.canvas)
                        Text(model.localized("反向链接"))
                            .font(.editorial(12,weight:.medium))
                            .foregroundStyle(Color.canvas.opacity(0.74))
                    }
                    Spacer()
                    ACKnockoutStamp(text:String(format:"%02d",total),accent:true,size:10.5)
                    Button(action:close) {
                        Image(systemName:"xmark")
                            .font(.system(size:10,weight:.bold))
                            .foregroundStyle(Color.canvas)
                            .frame(width:22,height:22)
                            .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.32),lineWidth:1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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
                Rectangle().fill(Color.acPink).frame(height:2.5)
            }
            .padding(.horizontal,14)
            .padding(.top,14)
            .padding(.bottom,10)

            if result.linked.isEmpty && result.unlinked.isEmpty {
                VStack(spacing:10) {
                    ACCropMark(size:11,opacity:0.48)
                    ACKnockoutStamp(text:"00 // NONE",accent:false,size:10)
                    Text(model.localized("暂无其他页面链接到本页"))
                        .font(.editorial(12.5,weight:.regular))
                        .foregroundStyle(Color.ink.opacity(0.48))
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                BookScrollView(accent:Color.acPink,inset:12,trailing:3) {
                    LazyVStack(alignment:.leading,spacing:14) {
                        LazyVStack(alignment:.leading,spacing:0) {
                            HStack(spacing:6) {
                                ACCropMark(size:7,opacity:0.48)
                                Text(model.localized("已链接提及"))
                                    .font(ACFont.tech(10.5,weight:.bold))
                                    .tracking(0.8)
                                    .foregroundStyle(Color.ink.opacity(0.75))
                                ACKnockoutStamp(text:String(format:"%02d",result.linked.count),accent:!result.linked.isEmpty,size:9.5)
                                Spacer()
                            }
                            .padding(.bottom,7)
                            .overlay(alignment:.bottom) {
                                Rectangle().fill(Color.ink.opacity(0.35)).frame(height:1)
                            }
                            if result.linked.isEmpty {
                                Text(model.localized("暂无其他页面链接到本页"))
                                    .font(ACFont.tech(11,weight:.regular))
                                    .foregroundStyle(Color.ink.opacity(0.45))
                                    .padding(.vertical,10)
                            } else {
                                ForEach(result.linked) { item in
                                    BacklinkCard(item:item,linkAction:nil)
                                }
                            }
                        }

                        VStack(alignment:.leading,spacing:0) {
                            Button {
                                withAnimation(.easeOut(duration:0.15)) { unlinkedExpanded = !showUnlinked }
                            } label: {
                                HStack(spacing:6) {
                                    Image(systemName:showUnlinked ? "chevron.down" : "chevron.right")
                                        .font(.system(size:8.5,weight:.bold))
                                        .foregroundStyle(Color.ink.opacity(0.55))
                                    Text(model.localized("未链接提及"))
                                        .font(ACFont.tech(10.5,weight:.bold))
                                        .tracking(0.8)
                                        .foregroundStyle(Color.ink.opacity(0.75))
                                    ACKnockoutStamp(text:String(format:"%02d",result.unlinked.count),accent:false,size:9.5)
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
                                if result.unlinked.isEmpty {
                                    Text(model.localized("未发现未链接的同名提及"))
                                        .font(ACFont.tech(11,weight:.regular))
                                        .foregroundStyle(Color.ink.opacity(0.45))
                                        .padding(.vertical,10)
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
                    .padding(.horizontal,14)
                    .padding(.bottom,16)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
            }

            HStack {
                ACCropMark(size:8,opacity:0.50)
                Spacer()
                Text("INDEX // ⌘⇧B")
                    .font(ACFont.tech(9.5,weight:.medium))
                    .tracking(0.8)
                    .foregroundStyle(Color.ink.opacity(0.42))
            }
            .padding(.horizontal,14)
            .padding(.vertical,10)
            .overlay(alignment:.top) {
                Rectangle().fill(Color.ink.opacity(0.22)).frame(height:1).padding(.horizontal,14)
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

    var body: some View {
        let folder = (item.entry.relativePath as NSString).deletingLastPathComponent
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:6) {
                Rectangle()
                    .fill(hovering ? Color.acPink : Color.ink.opacity(0.45))
                    .frame(width:5,height:5)
                TaggedTitle(name:AppModel.editableName(item.entry),size:12.5,weight:.semibold)
                    .foregroundStyle(hovering ? Color.canvas : Color.ink)
                Spacer(minLength:4)
                if let linkAction {
                    Button(action:linkAction) {
                        Text(model.localized("链接"))
                            .font(ACFont.tech(10,weight:.bold))
                            .foregroundStyle(Color(red:0.067,green:0.063,blue:0.063))
                            .padding(.horizontal,7).padding(.vertical,2.5)
                            .background(Color.acPink)
                    }
                    .buttonStyle(.plain)
                    .help(model.localized("转为双向链接"))
                } else if hovering {
                    Text("↗")
                        .font(ACFont.tech(10,weight:.bold))
                        .foregroundStyle(Color(red:0.067,green:0.063,blue:0.063))
                        .padding(.horizontal,4.5)
                        .padding(.vertical,1)
                        .background(Color.acPink)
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
                    foreground:hovering ? Color(red:0.067,green:0.063,blue:0.063) : Color.ink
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
        .onHover { hovering = $0 }
        .onTapGesture { model.openHit(item.entry,text:item.jumpText,offset:item.rangeLocation) }
        .contextMenu {
            Button { model.openInSplit(item.entry) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
                .disabled(item.entry.relativePath == model.currentPagePath || item.entry.relativePath == model.splitPath)
        }
    }
}
