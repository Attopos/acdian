import SwiftUI

struct JDReferenceDrawer: View {
    let file: VaultEntry
    let close: () -> Void
    let openInEditor: () -> Void

    private var lines: [String] {
        guard let raw = try? String(contentsOf:file.url,encoding:.utf8) else { return [] }
        return raw.components(separatedBy:.newlines)
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                Image(systemName:"doc.text.magnifyingglass").font(.system(size:12,weight:.semibold)).foregroundStyle(Color.acPink)
                Text("岗位 JD").font(.system(size:13,weight:.semibold))
                Spacer()
                Button(action:openInEditor) {
                    Image(systemName:"arrow.up.forward.square").font(.system(size:12))
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("打开 JD.md 编辑")
                Button(action:close) {
                    Image(systemName:"xmark").font(.system(size:11,weight:.semibold))
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("收起")
            }
            .padding(.horizontal,16).padding(.vertical,12)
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
        } else if line.hasPrefix("#### ") {
            inlineText(String(line.dropFirst(5))).font(.system(size:12,weight:.semibold)).foregroundStyle(.secondary).padding(.top,3)
        } else if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") || line.hasPrefix("- [ ] ") {
            let done = !line.hasPrefix("- [ ] ")
            HStack(alignment:.top,spacing:6) {
                Image(systemName:done ? "checkmark.square.fill" : "square").font(.system(size:12)).foregroundStyle(done ? Color.acPink : Color.secondary).padding(.top,2)
                inlineText(String(line.dropFirst(6))).font(.system(size:12.5)).foregroundStyle(done ? .secondary : .primary).lineSpacing(3)
            }
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            HStack(alignment:.top,spacing:6) {
                Circle().fill(Color.acPink.opacity(0.75)).frame(width:4.5,height:4.5).padding(.top,6)
                inlineText(String(line.dropFirst(2))).font(.system(size:12.5)).lineSpacing(3)
            }
        } else if let numbered = numberedParts(line) {
            HStack(alignment:.top,spacing:5) {
                Text(numbered.marker).font(.system(size:12,weight:.medium).monospacedDigit()).foregroundStyle(Color.acPink.opacity(0.85)).frame(minWidth:16,alignment:.trailing).padding(.top,0.5)
                inlineText(numbered.body).font(.system(size:12.5)).lineSpacing(3)
            }
        } else if line.hasPrefix("> ") {
            inlineText(String(line.dropFirst(2))).font(.system(size:12)).foregroundStyle(.secondary)
                .padding(.leading,10)
                .overlay(alignment:.leading) { Rectangle().fill(Color.acPink.opacity(0.6)).frame(width:2.5) }
        } else {
            inlineText(line).font(.system(size:12.5)).lineSpacing(3)
        }
    }

    private func numberedParts(_ line: String) -> (marker: String, body: String)? {
        guard let dot = line.firstIndex(where: { $0 == "." || $0 == ")" }), dot > line.startIndex else { return nil }
        let digits = line[..<dot]
        guard digits.allSatisfy(\.isNumber) else { return nil }
        let after = line.index(after:dot)
        guard after < line.endIndex, line[after].isWhitespace else { return nil }
        return (String(line[...dot]), line[after...].trimmingCharacters(in:.whitespaces))
    }

    private func inlineText(_ text: String) -> Text {
        if let attr = try? AttributedString(markdown:text) {
            return Text(attr)
        }
        return Text(text)
    }
}
