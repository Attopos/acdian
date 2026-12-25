import SwiftUI

struct RefDocItem: Identifiable {
    let key: String
    let title: String
    let icon: String
    let file: VaultEntry
    var id: String { file.relativePath }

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

    private var activeItem: RefDocItem? {
        items.first(where: { $0.key == selectedKey }) ?? items.first
    }

    private var lines: [String] {
        draftText.components(separatedBy:.newlines)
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
            VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text("REFERENCE")
                            .font(ACFont.tech(11.5,weight:.bold))
                            .tracking(1.5)
                            .foregroundStyle(Color.canvas)
                        Text(activeItem.map { model.localized($0.title) } ?? "JD")
                            .font(.editorial(12,weight:.medium))
                            .foregroundStyle(Color.canvas.opacity(0.74))
                            .lineLimit(1)
                    }
                    Spacer(minLength:4)
                    if let item = activeItem, !model.isReadOnly(item.file.relativePath) {
                        Button {
                            isEditing.toggle()
                        } label: {
                            Image(systemName:isEditing ? "checkmark" : "pencil")
                                .font(.system(size:10.5,weight:.bold))
                                .foregroundStyle(isEditing ? ACPalette.pureCarbon : Color.canvas)
                                .frame(width:22,height:22)
                                .background(isEditing ? Color.acPink : Color.clear)
                                .overlay(Rectangle().strokeBorder(isEditing ? Color.acPink : Color.canvas.opacity(0.32),lineWidth:1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                        .help(model.localized(isEditing ? "完成编辑" : "编辑"))
                    }
                    if let item = activeItem {
                        Button { openInEditor(item.file) } label: {
                            Image(systemName:"arrow.up.right")
                                .font(.system(size:10,weight:.bold))
                                .foregroundStyle(Color.canvas)
                                .frame(width:22,height:22)
                                .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.32),lineWidth:1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                        .help(model.localized("在编辑器中打开"))
                    }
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
                        ACWornInkOverlay(seed:0x2C74F19E,opacity:0.12)
                    }
                }
                ACBrushUnderlineView(height:6,animatedDraw:true,seed:0x2C74F19E)
                    .padding(.top,2)
            }
            .overlay(alignment:.topTrailing) {
                ACCollageCutout(kind:.paperclip,height:28,shadow:true)
                    .rotationEffect(.degrees(8))
                    .offset(x:-102,y:-11)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal,14)
            .padding(.top,14)
            .padding(.bottom,items.count > 1 ? 8 : 10)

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
                .padding(.horizontal,14)
                .padding(.bottom,10)
                .overlay(alignment:.bottom) {
                    Rectangle().fill(Color.faint).frame(height:0.75).padding(.horizontal,14)
                }
            }

            if isEditing {
                TextEditor(text:$draftText)
                    .font(ACFont.tech(12.5))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(Color.ink)
                    .padding(10)
                    .background(Color.canvas.opacity(0.65))
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1))
                    .padding(.horizontal,14)
                    .padding(.vertical,10)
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
                    .padding(.vertical,12)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
            }

            HStack {
                ACCropMark(size:8,opacity:0.50)
                Spacer()
                Text("\((activeItem?.key ?? "REF").uppercased()) // FLAP")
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
    }

    @ViewBuilder private func macRenderedLine(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in:.whitespaces)
        if line.isEmpty {
            Color.clear.frame(height:2)
        } else if line == "---" {
            ACDoubleRule(color:Color.ink.opacity(0.65)).padding(.vertical,4)
        } else if line.hasPrefix("# ") {
            inlineText(String(line.dropFirst(2)))
                .font(.editorial(17,weight:.bold))
                .foregroundStyle(Color.ink)
                .padding(.top,4)
        } else if line.hasPrefix("## ") {
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:6) {
                    Rectangle().fill(Color.acPink).frame(width:5,height:5)
                    inlineText(String(line.dropFirst(3)))
                        .font(.editorial(14,weight:.bold))
                        .foregroundStyle(Color.ink)
                }
                Rectangle().fill(Color.faint).frame(height:0.75)
            }
            .padding(.top,8)
        } else if line.hasPrefix("### ") {
            inlineText(String(line.dropFirst(4)))
                .font(.editorial(13,weight:.semibold))
                .foregroundStyle(Color.ink.opacity(0.92))
                .padding(.top,4)
        } else if line.hasPrefix("- ") {
            HStack(alignment:.top,spacing:7) {
                Rectangle().fill(Color.acPink).frame(width:4.5,height:4.5).padding(.top,6)
                inlineText(String(line.dropFirst(2)))
                    .font(.system(size:12.5))
                    .foregroundStyle(Color.ink.opacity(0.88))
                    .lineSpacing(3.5)
            }
        } else if line.hasPrefix("> ") {
            inlineText(String(line.dropFirst(2)))
                .font(.system(size:12))
                .foregroundStyle(Color.ink.opacity(0.70))
                .padding(.leading,10)
                .overlay(alignment:.leading) { Rectangle().fill(Color.acPink).frame(width:2.5) }
        } else {
            inlineText(line)
                .font(.system(size:12.5))
                .foregroundStyle(Color.ink.opacity(0.88))
                .lineSpacing(3.5)
        }
    }
    #endif

    #if !os(macOS)
    private var iosDrawerBody: some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text("REFERENCE")
                            .font(ACFont.tech(11.5,weight:.bold))
                            .tracking(1.5)
                            .foregroundStyle(Color.canvas)
                        Text(activeItem.map { model.localized($0.title) } ?? "JD")
                            .font(.editorial(12,weight:.medium))
                            .foregroundStyle(Color.canvas.opacity(0.74))
                            .lineLimit(1)
                    }
                    Spacer(minLength:4)
                    if let item = activeItem, !model.isReadOnly(item.file.relativePath) {
                        Button {
                            isEditing.toggle()
                        } label: {
                            Image(systemName:isEditing ? "checkmark" : "pencil")
                                .font(.system(size:11.5,weight:.bold))
                                .foregroundStyle(isEditing ? ACPalette.pureCarbon : Color.canvas)
                                .frame(width:28,height:28)
                                .background(isEditing ? Color.acPink : Color.clear)
                                .overlay(Rectangle().strokeBorder(isEditing ? Color.acPink : Color.canvas.opacity(0.32),lineWidth:1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                        .help(model.localized(isEditing ? "完成编辑" : "编辑"))
                    }
                    if let item = activeItem {
                        Button { openInEditor(item.file) } label: {
                            Image(systemName:"arrow.up.right")
                                .font(.system(size:11,weight:.bold))
                                .foregroundStyle(Color.canvas)
                                .frame(width:28,height:28)
                                .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.32),lineWidth:1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                        .help(model.localized("在编辑器中打开"))
                    }
                    Button(action:close) {
                        Image(systemName:"xmark")
                            .font(.system(size:11,weight:.bold))
                            .foregroundStyle(Color.canvas)
                            .frame(width:28,height:28)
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
                        ACWornInkOverlay(seed:0x2C74F19E,opacity:0.12)
                    }
                }
                ACBrushUnderlineView(height:6,animatedDraw:true,seed:0x2C74F19E)
                    .padding(.top,2)
            }
            .overlay(alignment:.topTrailing) {
                ACCollageCutout(kind:.paperclip,height:26,shadow:true)
                    .rotationEffect(.degrees(8))
                    .offset(x:-118,y:-10)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal,14)
            .padding(.top,14)
            .padding(.bottom,items.count > 1 ? 8 : 10)

            if items.count > 1 {
                HStack(spacing:6) {
                    ForEach(items) { item in
                        let active = item.id == activeItem?.id
                        Button {
                            if active { close() } else { selectedKey = item.key }
                        } label: {
                            HStack(spacing:5) {
                                if active {
                                    Rectangle().fill(Color.acPink).frame(width:5,height:5)
                                } else {
                                    Image(systemName:item.icon).font(.system(size:10,weight:.bold))
                                }
                                Text(item.key)
                                    .font(ACFont.tech(10.5,weight:.bold))
                                    .tracking(0.5)
                            }
                            .foregroundStyle(active ? Color.canvas : Color.ink.opacity(0.78))
                            .padding(.horizontal,10)
                            .padding(.vertical,6)
                            .background {
                                if active {
                                    ZStack {
                                        Color.ink
                                        ACWornInkOverlay(seed:0x4E81B5C2,opacity:0.11)
                                    }
                                } else {
                                    Color.canvas.opacity(0.65)
                                }
                            }
                            .overlay(Rectangle().strokeBorder(active ? Color.ink : Color.ink.opacity(0.32),lineWidth:1.2))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                    }
                    Spacer(minLength:0)
                }
                .padding(.horizontal,14)
                .padding(.bottom,10)
                .overlay(alignment:.bottom) {
                    Rectangle().fill(Color.faint).frame(height:0.75).padding(.horizontal,14)
                }
            }

            if isEditing {
                TextEditor(text:$draftText)
                    .font(ACFont.tech(13))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(Color.ink)
                    .padding(10)
                    .background(Color.canvas.opacity(0.65))
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1))
                    .padding(.horizontal,14)
                    .padding(.vertical,10)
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
                    .padding(.vertical,12)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
            }

            HStack {
                ACCropMark(size:8,opacity:0.50)
                Spacer()
                Text("\((activeItem?.key ?? "REF").uppercased()) // FLAP")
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
    }

    @ViewBuilder private func renderedLine(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in:.whitespaces)
        if line.isEmpty {
            Color.clear.frame(height:2)
        } else if line == "---" {
            ACDoubleRule(color:Color.ink.opacity(0.65)).padding(.vertical,4)
        } else if line.hasPrefix("# ") {
            inlineText(String(line.dropFirst(2)))
                .font(.editorial(17,weight:.bold))
                .foregroundStyle(Color.ink)
                .padding(.top,4)
        } else if line.hasPrefix("## ") {
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:6) {
                    Rectangle().fill(Color.acPink).frame(width:5,height:5)
                    inlineText(String(line.dropFirst(3)))
                        .font(.editorial(14,weight:.bold))
                        .foregroundStyle(Color.ink)
                }
                Rectangle().fill(Color.faint).frame(height:0.75)
            }
            .padding(.top,8)
        } else if line.hasPrefix("### ") {
            inlineText(String(line.dropFirst(4)))
                .font(.editorial(13,weight:.semibold))
                .foregroundStyle(Color.ink.opacity(0.92))
                .padding(.top,4)
        } else if line.hasPrefix("- ") {
            HStack(alignment:.top,spacing:7) {
                Rectangle().fill(Color.acPink).frame(width:5,height:5).padding(.top,6)
                inlineText(String(line.dropFirst(2)))
                    .font(.system(size:13))
                    .foregroundStyle(Color.ink.opacity(0.88))
                    .lineSpacing(3.5)
            }
        } else if line.hasPrefix("> ") {
            inlineText(String(line.dropFirst(2)))
                .font(.system(size:12.5))
                .foregroundStyle(Color.ink.opacity(0.70))
                .padding(.leading,10)
                .overlay(alignment:.leading) { Rectangle().fill(Color.acPink).frame(width:2.5) }
        } else {
            inlineText(line)
                .font(.system(size:13))
                .foregroundStyle(Color.ink.opacity(0.88))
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
            HStack(spacing:5) {
                Image(systemName:item.icon).font(.system(size:10,weight:.bold))
                Text(item.key).font(ACFont.tech(10.5,weight:.bold))
            }
            .foregroundStyle(active ? Color(red:0.067,green:0.063,blue:0.063) : (hovered ? Color.canvas : Color.ink.opacity(0.78)))
            .padding(.horizontal,9)
            .padding(.vertical,5)
            .background {
                if active {
                    ZStack {
                        Color.acPink
                        ACWornInkOverlay(seed:0x4E81B5C2,opacity:0.09)
                    }
                } else if hovered {
                    Color.ink
                } else {
                    Color.clear
                }
            }
            .overlay(Rectangle().strokeBorder(active ? Color.acPink : Color.ink.opacity(hovered ? 1 : 0.30),lineWidth:1))
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5))
        .onHover { hovered = $0 }
    }
}
#endif
