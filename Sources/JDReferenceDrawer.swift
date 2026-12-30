import SwiftUI

struct RefDocItem: Identifiable {
    let key: String
    let title: String
    let icon: String
    let file: VaultEntry
    var id: String { file.relativePath }
    var glyph: ACCharcoalGlyph {
        switch key {
        case "JD": return .loupe
        case "HR Call": return .speechBridge
        default: return .pageDoc
        }
    }

    static func discover(for file: VaultEntry, in files: [VaultEntry]) -> [RefDocItem] {
        let specs: [(key: String, filename: String, title: String, icon: String)] = [
            ("JD","JD.md","岗位 JD","doc.text.magnifyingglass"),
            ("HR Call","HR Call.md","HR Call","phone.bubble.left"),
            ("Intro","自我介绍.md","定制自我介绍","person.wave.2")
        ]
        var found: [RefDocItem] = []
        var dir = (file.relativePath as NSString).deletingLastPathComponent
        while !dir.isEmpty {
            for spec in specs where !found.contains(where: { $0.key == spec.key }) {
                let candidate = dir + "/" + spec.filename
                if candidate != file.relativePath, let match = files.first(where: { $0.relativePath == candidate }) {
                    found.append(RefDocItem(key:spec.key,title:spec.title,icon:spec.icon,file:match))
                }
            }
            let next = (dir as NSString).deletingLastPathComponent
            if next == dir { break }
            dir = next
        }
        return found
    }

    static func canCreateJD(for file: VaultEntry, existing: [RefDocItem]) -> Bool {
        guard !existing.contains(where: { $0.key == "JD" }) else { return false }
        let parts = file.relativePath.split(separator:"/").map(String.init)
        guard parts.count >= 3, parts[0] == "Arena", parts[1] != "Lib" else { return false }
        return file.name != "JD.md"
    }

    @discardableResult
    static func createJD(for file: VaultEntry, root: URL) -> Bool {
        let dir = (file.relativePath as NSString).deletingLastPathComponent
        guard !dir.isEmpty else { return false }
        let dest = root.appendingPathComponent(dir,isDirectory:true).appendingPathComponent("JD.md")
        if FileManager.default.fileExists(atPath:dest.path)
            || CloudFiles.isNotDownloaded(dest)
            || FileManager.default.fileExists(atPath:CloudFiles.placeholder(of:dest).path) {
            if CloudFiles.isNotDownloaded(dest) { CloudFiles.requestDownload(dest) }
            return true
        }
        let starter = "## 岗位职责\n\n## 任职要求\n"
        do {
            try FileCoordination.write(Data(starter.utf8),to:dest)
            return true
        } catch {
            return false
        }
    }
}

struct JDReferenceDrawer: View {
    @EnvironmentObject var model: AppModel
    let items: [RefDocItem]
    @Binding var selectedKey: String
    let close: () -> Void
    let openInEditor: (VaultEntry) -> Void
    @State private var isEditing = false
    @State private var draftText = ""
    @State private var diskText = ""
    @State private var loadedItem: RefDocItem?
    @State private var loadingItem = false
    @State private var saveWork: DispatchWorkItem?
    @State private var editHovered = false
    @State private var openHovered = false
    @State private var closeHovered = false

    private var activeItem: RefDocItem? {
        items.first(where: { $0.key == selectedKey }) ?? items.first
    }

    private var lines: [String] {
        guard let item = activeItem else { return draftText.components(separatedBy:.newlines) }
        let fileStem = item.file.url.deletingPathExtension().lastPathComponent
        var cleaned = AppModel.strippingFrontmatterAndDuplicateHeading(draftText,name:item.title)
        cleaned = AppModel.strippingFrontmatterAndDuplicateHeading(cleaned,name:model.localized(item.title))
        cleaned = AppModel.strippingFrontmatterAndDuplicateHeading(cleaned,name:fileStem)
        cleaned = AppModel.strippingFrontmatterAndDuplicateHeading(cleaned,name:item.key)
        return cleaned.components(separatedBy:.newlines)
    }

    private func flushPendingSave() {
        saveWork?.cancel()
        saveWork = nil
        guard let item = loadedItem, draftText != diskText, !model.isReadOnly(item.file.relativePath) else { return }
        let textToSave = draftText
        do {
            let outcome = try VaultFileIO.saveMerging(textToSave,at:item.file.url,base:diskText,allowedRoot:model.index?.root)
            switch outcome {
            case .saved:
                diskText = textToSave
            case .merged(let merged):
                diskText = merged
                if draftText == textToSave {
                    loadingItem = true
                    draftText = merged
                    loadingItem = false
                }
            }
            model.refreshSilently(force:true)
        } catch {
            model.error = model.localizedError(error)
        }
    }

    private func scheduleSave(_ text: String) {
        guard !loadingItem, let item = loadedItem, item.id == activeItem?.id, text != diskText else { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { flushPendingSave() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline:.now() + 0.3,execute:work)
    }

    private func loadActive() {
        flushPendingSave()
        loadingItem = true
        defer { loadingItem = false }
        guard let item = activeItem else {
            loadedItem = nil
            isEditing = false
            draftText = ""
            diskText = ""
            return
        }
        if model.isReadOnly(item.file.relativePath) { isEditing = false }
        loadedItem = item
        let content = (try? VaultFileIO.readMarkdown(at:item.file.url,allowedRoot:model.index?.root)) ?? ""
        diskText = content
        draftText = content
    }

    private func reloadFromDiskIfIdle() {
        guard !isEditing, saveWork == nil, draftText == diskText, let item = activeItem else { return }
        guard let content = try? VaultFileIO.readMarkdown(at:item.file.url,allowedRoot:model.index?.root) else { return }
        guard content != diskText else { return }
        loadingItem = true
        loadedItem = item
        diskText = content
        draftText = content
        loadingItem = false
    }

    var body: some View {
        Group {
            #if os(macOS)
            macDrawerBody
            #else
            iosDrawerBody
            #endif
        }
        .onAppear { loadActive() }
        .onDisappear { flushPendingSave() }
        .onChange(of:isEditing) { _, editing in if !editing { flushPendingSave() } }
        .onChange(of:activeItem?.id) { _, _ in loadActive() }
        .onChange(of:activeItem?.file.modified) { _, _ in reloadFromDiskIfIdle() }
        .onChange(of:model.indexGeneration) { _, _ in reloadFromDiskIfIdle() }
    }

    #if os(macOS)
    private var macDrawerBody: some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                HStack(alignment:.center,spacing:6) {
                    Text(activeItem.map { model.localized($0.title) } ?? "JD")
                        .font(.editorial(15,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                    Spacer(minLength:4)
                    if let item = activeItem, !model.isReadOnly(item.file.relativePath) {
                        Button {
                            isEditing.toggle()
                        } label: {
                            Group {
                                if isEditing {
                                    ACBrushCheckView(size:14,animated:true)
                                } else {
                                    ACCharcoalIcon(glyph:.pencil,size:13.5,hovered:editHovered)
                                }
                            }
                            .frame(width:26,height:26)
                            .background(
                                RoundedRectangle(cornerRadius:7,style:.continuous)
                                    .fill(isEditing ? Color.acPink.opacity(0.14) : (editHovered ? Color.ink.opacity(0.10) : Color.ink.opacity(0.055)))
                            )
                            .overlay {
                                if isEditing {
                                    RoundedRectangle(cornerRadius:7,style:.continuous)
                                        .strokeBorder(Color.acPink.opacity(0.35),lineWidth:0.8)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                        .onHover { editHovered = $0 }
                        .help(model.localized(isEditing ? "完成编辑" : "编辑"))
                    }
                    if let item = activeItem {
                        Button { openInEditor(item.file) } label: {
                            ACCharcoalIcon(glyph:.arrowUpRight,size:13,hovered:openHovered)
                                .frame(width:26,height:26)
                                .background(
                                    RoundedRectangle(cornerRadius:7,style:.continuous)
                                        .fill(openHovered ? Color.ink.opacity(0.10) : Color.ink.opacity(0.055))
                                )
                                .contentShape(RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                        .onHover { openHovered = $0 }
                        .help(model.localized("在编辑器中打开"))
                    }
                    Button(action:close) {
                        ACCharcoalIcon(glyph:.close,size:11.5,hovered:closeHovered)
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
                if items.count <= 1 {
                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height:0.8)
                }
            }
            .padding(.horizontal,16)
            .padding(.top,16)
            .padding(.bottom,items.count > 1 ? 10 : 8)

            if items.count > 1 {
                HStack(spacing:6) {
                    ForEach(items) { item in
                        let active = item.id == activeItem?.id
                        MacRefTabButton(item:item,active:active) {
                            if active { close() } else { selectedKey = item.key }
                        }
                    }
                    Spacer(minLength:0)
                }
                .padding(.horizontal,16)
                .padding(.bottom,10)
                .overlay(alignment:.bottom) {
                    Rectangle().fill(Color.ink.opacity(0.08)).frame(height:0.8).padding(.horizontal,16)
                }
            }

            if isEditing {
                TextEditor(text:$draftText)
                    .font(ACFont.tech(12.5))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(Color.ink)
                    .padding(11)
                    .background(
                        RoundedRectangle(cornerRadius:10,style:.continuous)
                            .fill(ACPalette.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:10,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
                    )
                    .padding(.horizontal,14)
                    .padding(.vertical,12)
                    .onChange(of:draftText) { _, newValue in
                        scheduleSave(newValue)
                    }
            } else {
                BookScrollView(accent:.acPink,inset:12,trailing:3) {
                    VStack(alignment:.leading,spacing:8) {
                        ForEach(Array(lines.enumerated()),id:\.offset) { _, raw in
                            macRenderedLine(raw)
                        }
                    }
                    .textSelection(.enabled)
                    .padding(.horizontal,16)
                    .padding(.vertical,14)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }
        .background(PaperSurface().overlay(Color.rail.opacity(0.38)))
        .overlay(alignment:.leading) {
            Rectangle().fill(Color.ink.opacity(0.10)).frame(width:0.8)
        }
    }

    @ViewBuilder private func macRenderedLine(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in:.whitespaces)
        if line.isEmpty {
            Color.clear.frame(height:2)
        } else if line == "---" {
            Rectangle().fill(Color.ink.opacity(0.08)).frame(height:0.8).padding(.vertical,6)
        } else if line.hasPrefix("# ") {
            inlineText(String(line.dropFirst(2)))
                .font(.editorial(17,weight:.bold))
                .foregroundStyle(Color.ink)
                .padding(.top,4)
        } else if line.hasPrefix("## ") {
            HStack(spacing:7) {
                Circle().fill(Color.ink.opacity(0.36)).frame(width:5,height:5)
                inlineText(String(line.dropFirst(3)))
                    .font(.editorial(14,weight:.semibold))
                    .foregroundStyle(Color.ink)
            }
            .padding(.top,8)
            .padding(.bottom,2)
        } else if line.hasPrefix("### ") {
            inlineText(String(line.dropFirst(4)))
                .font(.editorial(13,weight:.semibold))
                .foregroundStyle(Color.ink.opacity(0.90))
                .padding(.top,4)
        } else if line.hasPrefix("- ") {
            HStack(alignment:.top,spacing:8) {
                Circle().fill(Color.ink.opacity(0.36)).frame(width:4.5,height:4.5).padding(.top,6.5)
                inlineText(String(line.dropFirst(2)))
                    .font(.system(size:12.5))
                    .foregroundStyle(Color.ink.opacity(0.86))
                    .lineSpacing(3.5)
            }
        } else if line.hasPrefix("> ") {
            inlineText(String(line.dropFirst(2)))
                .font(.system(size:12))
                .foregroundStyle(Color.ink.opacity(0.68))
                .padding(.leading,11)
                .overlay(alignment:.leading) { Capsule(style:.continuous).fill(Color.ink.opacity(0.36)).frame(width:2.5) }
        } else {
            inlineText(line)
                .font(.system(size:12.5))
                .foregroundStyle(Color.ink.opacity(0.86))
                .lineSpacing(3.5)
        }
    }
    #endif

    #if !os(macOS)
    private var iosDrawerBody: some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                HStack(alignment:.center,spacing:8) {
                    Text(activeItem.map { model.localized($0.title) } ?? "JD")
                        .font(.editorial(15,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                    Spacer(minLength:4)
                    if let item = activeItem, !model.isReadOnly(item.file.relativePath) {
                        Button {
                            isEditing.toggle()
                        } label: {
                            Group {
                                if isEditing {
                                    ACBrushCheckView(size:14,animated:true)
                                } else {
                                    ACCharcoalIcon(glyph:.pencil,size:14)
                                }
                            }
                            .frame(width:28,height:28)
                            .background(
                                RoundedRectangle(cornerRadius:8,style:.continuous)
                                    .fill(isEditing ? Color.acPink.opacity(0.14) : Color.ink.opacity(0.06))
                            )
                            .overlay {
                                if isEditing {
                                    RoundedRectangle(cornerRadius:8,style:.continuous)
                                        .strokeBorder(Color.acPink.opacity(0.35),lineWidth:0.8)
                                }
                            }
                            .frame(width:44,height:44)
                            .contentShape(Rectangle())
                        }
                        .padding(-8)
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                        .help(model.localized(isEditing ? "完成编辑" : "编辑"))
                    }
                    if let item = activeItem {
                        Button { openInEditor(item.file) } label: {
                            ACCharcoalIcon(glyph:.arrowUpRight,size:13.5)
                                .frame(width:28,height:28)
                                .background(
                                    RoundedRectangle(cornerRadius:8,style:.continuous)
                                        .fill(Color.ink.opacity(0.06))
                                )
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .padding(-8)
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                        .help(model.localized("在编辑器中打开"))
                    }
                    Button(action:close) {
                        ACCharcoalIcon(glyph:.close,size:12)
                            .frame(width:28,height:28)
                            .background(
                                Circle()
                                    .fill(Color.ink.opacity(0.06))
                            )
                            .frame(width:44,height:44)
                            .contentShape(Rectangle())
                    }
                    .padding(-8)
                    .buttonStyle(ACStampPressStyle(depth:1.2))
                    .help(model.localized("收起"))
                }
                if items.count <= 1 {
                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height:0.8)
                }
            }
            .padding(.horizontal,16)
            .padding(.top,16)
            .padding(.bottom,items.count > 1 ? 10 : 8)

            if items.count > 1 {
                HStack(spacing:6) {
                    ForEach(items) { item in
                        let active = item.id == activeItem?.id
                        Button {
                            if active { close() } else { selectedKey = item.key }
                        } label: {
                            HStack(spacing:5) {
                                if active {
                                    Circle().fill(Color.acPink).frame(width:5,height:5)
                                } else {
                                    ACCharcoalIcon(glyph:item.glyph,size:12,tint:.muted)
                                }
                                Text(item.key)
                                    .font(ACFont.tech(10.5,weight:active ? .semibold : .medium))
                                    .tracking(0.3)
                            }
                            .foregroundStyle(active ? Color.ink : Color.ink.opacity(0.64))
                            .padding(.horizontal,10)
                            .padding(.vertical,6)
                            .background(
                                RoundedRectangle(cornerRadius:8,style:.continuous)
                                    .fill(active ? ACPalette.surfaceCard : Color.ink.opacity(0.045))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius:8,style:.continuous)
                                    .strokeBorder(Color.ink.opacity(active ? 0.10 : 0.05),lineWidth:0.8)
                            )
                            .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                    }
                    Spacer(minLength:0)
                }
                .padding(.horizontal,16)
                .padding(.bottom,10)
                .overlay(alignment:.bottom) {
                    Rectangle().fill(Color.ink.opacity(0.08)).frame(height:0.8).padding(.horizontal,16)
                }
            }

            if isEditing {
                TextEditor(text:$draftText)
                    .font(ACFont.tech(13))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(Color.ink)
                    .padding(11)
                    .background(
                        RoundedRectangle(cornerRadius:10,style:.continuous)
                            .fill(ACPalette.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius:10,style:.continuous)
                            .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
                    )
                    .padding(.horizontal,14)
                    .padding(.vertical,12)
                    .onChange(of:draftText) { _, newValue in
                        scheduleSave(newValue)
                    }
            } else {
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        ForEach(Array(lines.enumerated()),id:\.offset) { _, raw in
                            renderedLine(raw)
                        }
                    }
                    .textSelection(.enabled)
                    .padding(.horizontal,16)
                    .padding(.vertical,14)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }
        .background(PaperSurface())
    }

    @ViewBuilder private func renderedLine(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in:.whitespaces)
        if line.isEmpty {
            Color.clear.frame(height:2)
        } else if line == "---" {
            Rectangle().fill(Color.ink.opacity(0.08)).frame(height:0.8).padding(.vertical,6)
        } else if line.hasPrefix("# ") {
            inlineText(String(line.dropFirst(2)))
                .font(.editorial(17,weight:.bold))
                .foregroundStyle(Color.ink)
                .padding(.top,4)
        } else if line.hasPrefix("## ") {
            HStack(spacing:7) {
                Circle().fill(Color.ink.opacity(0.36)).frame(width:5,height:5)
                inlineText(String(line.dropFirst(3)))
                    .font(.editorial(14,weight:.semibold))
                    .foregroundStyle(Color.ink)
            }
            .padding(.top,8)
            .padding(.bottom,2)
        } else if line.hasPrefix("### ") {
            inlineText(String(line.dropFirst(4)))
                .font(.editorial(13,weight:.semibold))
                .foregroundStyle(Color.ink.opacity(0.90))
                .padding(.top,4)
        } else if line.hasPrefix("- ") {
            HStack(alignment:.top,spacing:8) {
                Circle().fill(Color.ink.opacity(0.36)).frame(width:5,height:5).padding(.top,6.5)
                inlineText(String(line.dropFirst(2)))
                    .font(.system(size:13))
                    .foregroundStyle(Color.ink.opacity(0.86))
                    .lineSpacing(3.5)
            }
        } else if line.hasPrefix("> ") {
            inlineText(String(line.dropFirst(2)))
                .font(.system(size:12.5))
                .foregroundStyle(Color.ink.opacity(0.68))
                .padding(.leading,11)
                .overlay(alignment:.leading) { Capsule(style:.continuous).fill(Color.ink.opacity(0.36)).frame(width:2.5) }
        } else {
            inlineText(line)
                .font(.system(size:13))
                .foregroundStyle(Color.ink.opacity(0.86))
                .lineSpacing(3.5)
        }
    }
    #endif

    private func inlineText(_ text: String) -> Text {
        if let attr = try? AttributedString(markdown:text) {
            return Text(attr)
        }
        return Text(text)
    }
}

#if os(macOS)
private struct MacRefTabButton: View {
    let item: RefDocItem
    let active: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action:action) {
            HStack(spacing:5.5) {
                if active {
                    Circle().fill(Color.acPink).frame(width:5,height:5)
                } else {
                    ACCharcoalIcon(glyph:item.glyph,size:12,hovered:hovered,tint:.muted)
                }
                Text(item.key)
                    .font(ACFont.tech(10.5,weight:active ? .semibold : .medium))
            }
            .foregroundStyle(active ? Color.ink : (hovered ? Color.ink.opacity(0.88) : Color.ink.opacity(0.58)))
            .padding(.horizontal,10)
            .padding(.vertical,5.5)
            .background {
                RoundedRectangle(cornerRadius:8,style:.continuous)
                    .fill(active ? ACPalette.surfaceCard : (hovered ? Color.wash : Color.clear))
                    .shadow(color:.black.opacity(active ? 0.04 : 0),radius:4,y:1)
            }
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius:8,style:.continuous)
                        .strokeBorder(Color.ink.opacity(0.10),lineWidth:0.8)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius:8,style:.continuous))
        }
        .buttonStyle(ACStampPressStyle(depth:1.2))
        .onHover { hovered = $0 }
    }
}
#endif
