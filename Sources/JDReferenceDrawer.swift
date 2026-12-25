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
        VStack(spacing:0) {
            HStack(spacing:8) {
                if items.count > 1 {
                    HStack(spacing:6) {
                        ForEach(items) { item in
                            let active = item.id == activeItem?.id
                            Button {
                                if active { close() } else { selectedKey = item.key }
                            } label: {
                                HStack(spacing:4) {
                                    Image(systemName:item.icon).font(.system(size:10.5,weight:.semibold))
                                    Text(item.key).font(.system(size:11.5,weight:.semibold))
                                }
                                .foregroundStyle(active ? Color.white : Color.primary)
                                .padding(.horizontal,9).padding(.vertical,4.5)
                                .background(active ? Color.acPink : Color.canvas.opacity(0.7),in:Capsule())
                                .overlay(Capsule().strokeBorder(active ? Color.acPink : Color.faint,lineWidth:1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if let item = activeItem {
                    Image(systemName:item.icon).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.acPink)
                    Text(item.key).font(.system(size:13,weight:.semibold))
                }
                Spacer()
                if let item = activeItem, !model.isReadOnly(item.file.relativePath) {
                    Button {
                        isEditing.toggle()
                    } label: {
                        Image(systemName:isEditing ? "checkmark.circle.fill" : "pencil")
                            .font(.system(size:12.5,weight:.medium))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(isEditing ? Color.acPink : .secondary)
                    .help(model.localized(isEditing ? "完成编辑" : "编辑"))
                }
                if let item = activeItem {
                    Button { openInEditor(item.file) } label: {
                        Image(systemName:"arrow.up.forward.square").font(.system(size:12))
                    }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(model.localized("在编辑器中打开"))
                }
                Button(action:close) {
                    Image(systemName:"xmark").font(.system(size:11,weight:.semibold))
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help(model.localized("收起"))
            }
            .padding(.horizontal,14).padding(.vertical,10)
            .background(Color.wash)
            Rectangle().fill(Color.faint).frame(height:1)

            if isEditing {
                TextEditor(text:$draftText)
                    .font(.system(size:12.5))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(Color.canvas)
                    .onChange(of:draftText) { _, newValue in
                        scheduleSave(newValue)
                    }
            } else {
                #if os(macOS)
                BookScrollView(accent:.acPink,inset:12,trailing:3) {
                    VStack(alignment:.leading,spacing:8) {
                        ForEach(Array(lines.enumerated()),id:\.offset) { _, raw in
                            renderedLine(raw)
                        }
                    }
                    .textSelection(.enabled)
                    .padding(16)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
                #else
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
                #endif
            }
        }
        .background(Color.canvas)
        .onAppear { loadActive() }
        .onDisappear { flushPendingSave() }
        .onChange(of:isEditing) { _, editing in if !editing { flushPendingSave() } }
        .onChange(of:activeItem?.id) { _, _ in loadActive() }
        .onChange(of:activeItem?.file.modified) { _, _ in reloadFromDiskIfIdle() }
        .onChange(of:model.indexGeneration) { _, _ in reloadFromDiskIfIdle() }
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
