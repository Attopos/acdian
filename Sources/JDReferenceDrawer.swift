import SwiftUI

struct RefDocItem: Identifiable {
    let key: String
    let title: String
    let icon: String
    let file: VaultEntry
    var id: String { file.relativePath }
}

struct JDReferenceDrawer: View {
    let items: [RefDocItem]
    @Binding var selectedKey: String
    let close: () -> Void
    let openInEditor: (VaultEntry) -> Void

    private var activeItem: RefDocItem? {
        items.first(where: { $0.key == selectedKey }) ?? items.first
    }

    private var lines: [String] {
        guard let item = activeItem,
              let raw = try? String(contentsOf:item.file.url,encoding:.utf8) else { return [] }
        return raw.components(separatedBy:.newlines)
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                if items.count > 1 {
                    HStack(spacing:3) {
                        ForEach(items) { item in
                            let active = item.id == activeItem?.id
                            Button { selectedKey = item.key } label: {
                                HStack(spacing:4) {
                                    Image(systemName:item.icon).font(.system(size:10.5,weight:.semibold))
                                    Text(item.title).font(.system(size:11.5,weight:active ? .semibold : .medium))
                                }
                                .foregroundStyle(active ? Color.white : Color.secondary)
                                .padding(.horizontal,8).padding(.vertical,4)
                                .background(active ? Color.acPink : .clear,in:RoundedRectangle(cornerRadius:6,style:.continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(Color.canvas.opacity(0.65),in:RoundedRectangle(cornerRadius:8,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(Color.faint))
                } else if let item = activeItem {
                    Image(systemName:item.icon).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.acPink)
                    Text(item.title).font(.system(size:13,weight:.semibold))
                }
                Spacer()
                if let item = activeItem {
                    Button { openInEditor(item.file) } label: {
                        Image(systemName:"arrow.up.forward.square").font(.system(size:12))
                    }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help("在编辑器中打开")
                }
                Button(action:close) {
                    Image(systemName:"xmark").font(.system(size:11,weight:.semibold))
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("收起")
            }
            .padding(.horizontal,14).padding(.vertical,10)
            .background(Color.wash)
            Rectangle().fill(Color.faint).frame(height:1)

            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(Array(lines.enumerated()),id:\.offset) { _, raw in
                        renderedLine(raw)
                    }
                }
                .textSelection(.enabled)
                .padding(16)
                .frame(maxWidth:.infinity,alignment:.leading)
            }
        }
        .background(Color.canvas)
    }

    @ViewBuilder private func renderedLine(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in:.whitespaces)
        if line.isEmpty {
            Color.clear.frame(height:2)
        } else if line == "---" {
            Rectangle().fill(Color.faint).frame(height:1).padding(.vertical,4)
        } else if line.hasPrefix("# ") {
            inlineText(String(line.dropFirst(2))).font(.system(size:16,weight:.bold)).padding(.top,4)
        } else if line.hasPrefix("## ") {
            inlineText(String(line.dropFirst(3))).font(.system(size:13.5,weight:.bold)).foregroundStyle(Color.acPink).padding(.top,6)
        } else if line.hasPrefix("### ") {
            inlineText(String(line.dropFirst(4))).font(.system(size:12.5,weight:.semibold)).padding(.top,4)
        } else if line.hasPrefix("- ") {
            HStack(alignment:.top,spacing:6) {
                Circle().fill(Color.acPink.opacity(0.75)).frame(width:4.5,height:4.5).padding(.top,6)
                inlineText(String(line.dropFirst(2))).font(.system(size:12.5)).lineSpacing(3)
            }
        } else if line.hasPrefix("> ") {
            inlineText(String(line.dropFirst(2))).font(.system(size:12)).foregroundStyle(.secondary)
                .padding(.leading,10)
                .overlay(alignment:.leading) { Rectangle().fill(Color.acPink.opacity(0.6)).frame(width:2.5) }
        } else {
            inlineText(line).font(.system(size:12.5)).lineSpacing(3)
        }
    }

    private func inlineText(_ text: String) -> Text {
        if let attr = try? AttributedString(markdown:text) {
            return Text(attr)
        }
        return Text(text)
    }
}
