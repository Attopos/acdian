import SwiftUI
import AppKit
import AVKit
import QuickLookThumbnailing

enum ModuleStyle {
    static func tile(_ name: String) -> Color {
        Color.ink
    }
    static func accentColor(_ name: String) -> Color {
        .acPink
    }
    static func accentHex(_ name: String, dark: Bool = false) -> String {
        ModuleStore.accentHex(name, dark: dark)
    }
    static func glyph(_ name: String, active: Bool) -> LinearGradient {
        let base: Color = active ? .acPink : Color.ink.opacity(0.84)
        return LinearGradient(colors: [base, base], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static let frost = Color.rail
    static let frostEdge = Color.faint
    static let lit = Color.canvas
    static let litEdge = Color.acPink.opacity(0.45)
    static let dark = Color.ink
    private static let validSymbols: Set<String> = Set(ModuleStore.icons.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil })
    static let availableIcons: [String] = ModuleStore.icons.filter { validSymbols.contains($0) }
    static func symbol(_ name: String) -> String { validSymbols.contains(name) || NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil ? name : "folder" }
}

extension AppModel {
    func moduleColor(for entry: VaultEntry?) -> String {
        if let path = entry?.relativePath,
           let owner = modules.first(where: { path.hasPrefix($0.folder + "/") }) {
            return owner.color
        }
        return activeModule?.color ?? "pink"
    }
    var accentColor: Color { .acPink }
    func accentHex(dark: Bool) -> String { ModuleStore.accentHex("pink", dark: dark) }
}

struct ModuleTileIcon: View {
    let icon: String
    let color: String
    var size: CGFloat = 44
    var active = false
    var hovering = false

    var body: some View {
        let radius = round(size * 0.25)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(active ? ACPalette.mineralIndigoField : ACPalette.mineralIndigo.opacity(hovering ? 0.12 : 0.08))
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.ink.opacity(active ? 0.06 : (hovering ? 0.16 : 0.08)), lineWidth: 0.85)
            Image(systemName: ModuleStyle.symbol(icon))
                .font(.system(size: size * 0.42, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? ACPalette.rawCotton : ACPalette.mineralIndigo)
        }
        .frame(width: size, height: size)
        .animation(ACMotion.gentle, value: active)
        .animation(ACMotion.gentle, value: hovering)
    }
}

struct LauncherView: View {
    @EnvironmentObject var model: AppModel
    @State private var editing: ModuleEditorTarget?
    @State private var showHidden = false
    @State private var dragging: String?
    @State private var addHovering = false
    @State private var showFindBar = false
    @State private var findQuery = ""
    @FocusState private var findFocused: Bool
    private let columns = [
        GridItem(.flexible(), spacing: 16, alignment: .top),
        GridItem(.flexible(), spacing: 16, alignment: .top),
        GridItem(.flexible(), spacing: 16, alignment: .top)
    ]

    private func filteredVaultHits(query: String) -> [VaultEntry] {
        let needle = AppModel.searchFold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return [] }
        let files = (model.index?.files ?? []).filter { $0.ext == "md" }
        return Array(
            files
                .filter {
                    AppModel.searchFold(AppModel.editableName($0)).contains(needle)
                        || AppModel.searchFold($0.relativePath).contains(needle)
                }
                .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
                .prefix(12)
        )
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            findQuery = ""
        }
        findFocused = false
    }

    var body: some View {
        let present = model.presentModules
        let hidden = present.filter(\.hidden)
        let baseShown = present.filter { !$0.hidden || showHidden }
        let trimmed = showFindBar ? findQuery.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let needle = AppModel.searchFold(trimmed)
        let shown = needle.isEmpty
            ? baseShown
            : baseShown.filter {
                AppModel.searchFold($0.name).contains(needle) || AppModel.searchFold($0.folder).contains(needle)
            }
        let matchingPages = needle.isEmpty ? [] : filteredVaultHits(query: trimmed)

        BookScrollView(accent: Color.acPink, inset: 18, trailing: 6) {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center, spacing: 12) {
                    Text("ACdian")
                        .font(.editorial(34, weight: .regular))
                        .tracking(-0.7)
                        .foregroundStyle(Color.ink)
                    Spacer(minLength: 0)
                }

                if !shown.isEmpty || needle.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { idx, module in
                            ModuleTile(module: module, slotIndex: idx) { editing = .edit(module) }
                                .opacity(module.hidden ? 0.42 : 1)
                                .onDrag {
                                    dragging = module.id
                                    return NSItemProvider(object: ("acdian-module:" + module.id) as NSString)
                                }
                                .onDrop(of: [.text], isTargeted: nil) { providers in
                                    guard let provider = providers.first else { return false }
                                    let targetID = module.id
                                    _ = provider.loadObject(ofClass: NSString.self) { item, _ in
                                        guard let str = item as? String, str.hasPrefix("acdian-module:") else { return }
                                        let sourceID = String(str.dropFirst("acdian-module:".count))
                                        DispatchQueue.main.async {
                                            model.moveModule(sourceID, before: targetID)
                                            dragging = nil
                                        }
                                    }
                                    return true
                                }
                        }

                        if needle.isEmpty {
                            Button { editing = .new } label: {
                                ACHandIcon(
                                    kind: .plus,
                                    size: 19,
                                    lineWidth: 1.65,
                                    strokeColor: addHovering ? Color.acPink : Color.ink.opacity(0.42)
                                )
                                .frame(height: 152)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(addHovering ? ACPalette.surfaceCard.opacity(0.75) : Color.ink.opacity(0.02))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            addHovering ? Color.acPink.opacity(0.50) : Color.ink.opacity(0.14),
                                            style: StrokeStyle(lineWidth: 1.0, dash: [5, 5])
                                        )
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(ACStampPressStyle(depth: 1.5))
                            .onHover { addHovering = $0 }
                            .animation(ACMotion.gentle, value: addHovering)
                            .help(model.localized("新建模块"))
                            .accessibilityLabel(model.localized("新建模块"))
                            .accessibilityIdentifier("newModule")
                        }
                    }
                }

                if !matchingPages.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(matchingPages) { hit in
                            let folderLabel = hit.relativePath.components(separatedBy: "/").dropLast().joined(separator: " / ")
                            EditorialIndexRow(
                                title: AppModel.editableName(hit),
                                accent: Color.acPink,
                                byline: folderLabel,
                                onOpen: {
                                    closeFindBar()
                                    model.open(hit)
                                }
                            )
                        }
                    }
                }

                if !needle.isEmpty && shown.isEmpty && matchingPages.isEmpty {
                    ACCutoutArtView(motif: .specimenLoupe, polarity: .roseOnWhite, cornerRadius: 16)
                        .frame(width: 96, height: 96)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                }

                if !hidden.isEmpty && needle.isEmpty {
                    Button { withAnimation(.easeInOut(duration: 0.15)) { showHidden.toggle() } } label: {
                        HStack(spacing: 5) {
                            Image(systemName: showHidden ? "eye.slash" : "eye")
                                .font(.system(size: 11.5, weight: .medium))
                            Text("\(hidden.count)")
                                .font(ACFont.tech(11, weight: .medium))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.ink.opacity(0.045))
                        )
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.ink.opacity(0.56))
                    .help(showHidden ? model.localized("收起已隐藏的模块") : model.localized("显示已隐藏的模块 (%@)", model.language.number(hidden.count)))
                }
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 48)
            .frame(maxWidth: 780 + 96, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color.clear)
        .overlay(alignment: .topTrailing) {
            if showFindBar {
                ACFloatingFindBar(
                    query: $findQuery,
                    placeholder: model.localized("在页面中查找"),
                    matchCount: shown.count + matchingPages.count,
                    isFocused: $findFocused,
                    onSubmit: {
                        if let firstModule = shown.first {
                            closeFindBar()
                            model.enterModule(firstModule.id)
                        } else if let firstPage = matchingPages.first {
                            closeFindBar()
                            model.open(firstPage)
                        }
                    },
                    onClose: closeFindBar
                )
                .padding(.top, 14)
                .padding(.trailing, 24)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("acdianFindInPage"))) { _ in
            guard model.selected == nil && model.activeModule == nil && !model.showingTrash && !model.showingMarket else { return }
            withAnimation(ACMotion.silk) { showFindBar = true }
            DispatchQueue.main.async { findFocused = true }
        }
        .sheet(item: $editing) { target in ModuleEditor(target: target).environmentObject(model) }
    }
}

struct ModuleTile: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    var slotIndex: Int? = nil
    let edit: () -> Void
    @State private var hovering = false

    var body: some View {
        let isActive = model.activeModuleID == module.id
        let kindString = module.kind == .books ? "books" : (module.kind == .attachments ? "attachments" : "pages")
        let spec = ACCutoutMotif.forModule(
            folder: module.folder,
            icon: module.icon,
            kindString: kindString,
            index: slotIndex
        )
        Button { model.enterModule(module.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                ACCutoutArtView(motif: spec.motif, polarity: spec.polarity)
                    .frame(height: 104)
                    .frame(maxWidth: .infinity)

                HStack(spacing: 8) {
                    Text(module.name)
                        .font(.editorial(15.5, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    if isActive {
                        Circle()
                            .fill(Color.acPink)
                            .frame(width: 6, height: 6)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ACPalette.surfaceCard)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isActive ? Color.acPink.opacity(0.45) : Color.ink.opacity(hovering ? 0.18 : 0.085),
                        lineWidth: 0.85
                    )
            )
            .shadow(
                color: .black.opacity(hovering ? 0.08 : 0.025),
                radius: hovering ? 16 : 6,
                x: 0,
                y: hovering ? 5 : 2
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(ACStampPressStyle(depth: 2))
        .help(module.folder)
        .onHover { hover in withAnimation(ACMotion.gentle) { hovering = hover } }
        .contextMenu {
            Button { model.enterModule(module.id) } label: { Label(model.localized("打开"), systemImage: "arrow.up.forward.app") }
            Button(action: edit) { Label(model.localized("编辑模块…"), systemImage: "slider.horizontal.3") }
            Button { model.setModuleHidden(module.id, !module.hidden) } label: { Label(module.hidden ? model.localized("取消隐藏") : model.localized("隐藏"), systemImage: module.hidden ? "eye" : "eye.slash") }
            Divider()
            Button { if let root = model.index?.root { NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent(module.folder)]) } } label: { Label(model.localized("在 Finder 中显示"), systemImage: "folder") }
            Button(role: .destructive) { model.removeModule(module.id) } label: { Label(model.localized("从模块中移除（保留文件夹）"), systemImage: "minus.circle") }
            if module.kind == .pages && !module.readOnly {
                Button(role: .destructive) { model.confirmDeleteModule(module.id) } label: { Label(model.localized("删除模块…"), systemImage: "trash") }
            }
        }
        .accessibilityIdentifier("module-\(module.folder)")
    }
}

enum ModuleEditorTarget: Identifiable {
    case new, edit(PageModule)
    var id: String { if case .edit(let module) = self { return module.id }; return "+" }
}

struct ModuleEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let target: ModuleEditorTarget
    @State private var name = ""
    @State private var icon = "sparkles"
    @State private var color = "pink"
    @State private var hoveredIcon: String?
    @State private var cancelHovered = false
    @State private var deleteHovered = false
    @State private var submitHovered = false
    private var isNew: Bool { if case .new = target { return true }; return false }
    private var canCommit: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ACPrintSheetHeader(
                code: "",
                title: isNew ? model.localized("新建模块") : model.localized("编辑模块"),
                collage: nil,
                onClose: { dismiss() }
            )

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    ModuleTileIcon(icon: icon, color: color, size: 40, active: true)
                    TextField(model.localized("模块名称"), text: $name)
                        .textFieldStyle(.plain)
                        .font(.editorial(16, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(ACPalette.surfaceCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.ink.opacity(0.14), lineWidth: 0.85)
                        )
                        .onSubmit(commit)
                }

                BookScrollView(accent: .acPink, inset: 8, trailing: 2) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 10), spacing: 6) {
                        ForEach(ModuleStyle.availableIcons, id: \.self) { symbol in
                            let selected = icon == symbol
                            let hovered = hoveredIcon == symbol && !selected
                            Button { icon = symbol } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? ACPalette.mineralIndigoField : (hovered ? Color.ink.opacity(0.065) : ACPalette.surfaceCard))
                                    if !selected {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.ink.opacity(hovered ? 0.16 : 0.07), lineWidth: 0.8)
                                    }
                                    Image(systemName: symbol)
                                        .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? ACPalette.rawCotton : (hovered ? Color.ink : Color.ink.opacity(0.72)))
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(ACStampPressStyle(depth: 1.2))
                            .onHover { hoveredIcon = $0 ? symbol : (hoveredIcon == symbol ? nil : hoveredIcon) }
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.leading, 8)
                    .padding(.trailing, 14)
                }
                .frame(height: 186)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.ink.opacity(0.032))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.ink.opacity(0.08), lineWidth: 0.85)
                )
            }
            .padding(20)

            HStack(spacing: 10) {
                if case .edit(let module) = target, module.kind == .pages {
                    Button(role: .destructive) {
                        dismiss()
                        DispatchQueue.main.async { model.confirmDeleteModule(module.id) }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.acPink)
                            .frame(width: 32, height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.acPink.opacity(deleteHovered ? 0.16 : 0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(Color.acPink.opacity(deleteHovered ? 0.38 : 0.18), lineWidth: 0.85)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(ACStampPressStyle(depth: 1.5))
                    .onHover { deleteHovered = $0 }
                    .help(model.localized("删除模块…"))
                    .accessibilityLabel(model.localized("删除模块…"))
                }

                Spacer()

                Button { dismiss() } label: {
                    Text(model.localized("取消"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.ink.opacity(cancelHovered ? 0.95 : 0.76))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7.5)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.ink.opacity(cancelHovered ? 0.085 : 0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.ink.opacity(0.08), lineWidth: 0.8)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(ACStampPressStyle(depth: 1.5))
                .onHover { cancelHovered = $0 }
                .keyboardShortcut(.cancelAction)

                Button(action: commit) {
                    Text(isNew ? model.localized("创建") : model.localized("保存"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(ACPalette.rawCotton)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7.5)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(ACPalette.mineralIndigoField.opacity(submitHovered && canCommit ? 0.90 : 1.0))
                        )
                        .shadow(color: .black.opacity(canCommit ? 0.08 : 0), radius: 8, x: 0, y: 2)
                        .animation(ACMotion.gentle, value: submitHovered)
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(ACStampPressStyle(depth: 1.8))
                .onHover { submitHovered = $0 }
                .keyboardShortcut(.defaultAction)
                .disabled(!canCommit)
                .opacity(canCommit ? 1 : 0.42)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.ink.opacity(0.08)).frame(height: 0.8)
            }
        }
        .frame(width: 460)
        .background(PaperSurface())
        .tint(.acPink)
        .onAppear {
            if case .edit(let module) = target {
                name = module.name
                icon = module.icon
                color = module.color
            }
        }
    }

    private func commit() {
        guard canCommit else { return }
        switch target {
        case .new:
            if model.createModule(name: name, icon: icon, color: color) { dismiss() }
        case .edit(let module):
            model.updateModule(module.id, name: name, icon: icon, color: color)
            dismiss()
        }
    }
}

struct ModuleHomeView: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    @State private var showFindBar = false
    @State private var findQuery = ""
    @State private var asyncTLDRs: [String: String] = [:]
    @StateObject private var scroll = BookScrollState()
    @FocusState private var findFocused: Bool

    private static let journalDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d"
        return f
    }()

    private struct FolderSection: Identifiable {
        let folderName: String
        let nextSectionPath: String
        let pages: [VaultEntry]
        var id: String { nextSectionPath }
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            findQuery = ""
        }
        findFocused = false
    }

    var body: some View {
        let prefix = module.folder + "/"
        let accent = ModuleStyle.accentColor(module.color)
        let moduleSpec = ACCutoutMotif.forModule(folder: module.folder, icon: module.icon, kindString: "pages")
        let pages: [VaultEntry] = model.memo("pages:" + module.folder) {
            (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" }
        }
        let sorted: [VaultEntry] = model.memo("sorted:" + module.folder) {
            pages.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        }
        let rawSection = model.activeSectionPath?.trimmingCharacters(in: CharacterSet(charactersIn: "/").union(.whitespacesAndNewlines))
        let activeSection: String? = {
            guard let sec = rawSection, !sec.isEmpty else { return nil }
            let folderPath = module.folder + "/" + sec
            if AppModel.entry(folderPath, in: model.index?.entries ?? [])?.isDirectory == true {
                return sec
            }
            let subPrefix = folderPath + "/"
            return sorted.contains(where: { $0.relativePath.hasPrefix(subPrefix) }) ? sec : nil
        }()
        let activeSectionDisplayTitle = activeSection?.replacingOccurrences(of: "/", with: " / ")
        let scopeFolder = activeSection.map { module.folder + "/" + $0 } ?? module.folder
        let scopePrefix = scopeFolder + "/"
        let needle = showFindBar ? AppModel.searchFold(findQuery.trimmingCharacters(in: .whitespacesAndNewlines)) : ""

        let scopedPages = sorted.filter { $0.relativePath.hasPrefix(scopePrefix) }
        let visible = needle.isEmpty
            ? scopedPages
            : scopedPages.filter { page in
                AppModel.searchFold(AppModel.editableName(page)).contains(needle)
                    || AppModel.searchFold(page.relativePath).contains(needle)
            }

        let explicitFolderOrder: [String]? = model.memo("folderOrder:\(scopeFolder)") {
            guard let root = model.index?.root else { return nil }
            return PageOrganizer.loadOrder(root: root)[scopeFolder]
        }
        let partitioned = partitionPages(
            visible,
            scopePrefix: scopePrefix,
            activeSection: activeSection,
            explicitOrder: explicitFolderOrder
        )
        let tldrTaskPages = Array(visible.prefix(96))
        let tldrTaskKey = "\(module.id)|\(model.indexGeneration)|" + tldrTaskPages.map(\.relativePath).joined(separator: "|")

        GeometryReader { viewport in
            let colWidth = min(max(360, viewport.size.width - 112), 780)
            let textLeft = max(48, ((viewport.size.width - colWidth) / 2).rounded(.down))
            TrackedBookScrollView(state: scroll, accent: accent, inset: 22, trailing: 6) {
                VStack(alignment: .leading, spacing: 24) {
                    ACEditorialMasthead(
                        title: activeSectionDisplayTitle ?? module.name,
                        breadcrumb: activeSection != nil ? module.name : nil,
                        motif: moduleSpec.motif,
                        onClearBreadcrumb: {
                            withAnimation(ACMotion.silk) { model.activeSectionPath = nil }
                        }
                    )

                    if visible.isEmpty {
                        if needle.isEmpty {
                            ACHandEmptyPageView { model.newPageFromEditor() }
                                .help(model.localized("新建页面 ⌘N"))
                                .padding(.top, 28)
                        } else {
                            ACCutoutArtView(motif: .specimenLoupe, polarity: .roseOnWhite, cornerRadius: 16)
                                .frame(width: 88, height: 88)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                        }
                    } else {
                        let filterKey = "\(activeSection ?? "")|\(needle)"
                        VStack(alignment: .leading, spacing: 24) {
                            if !partitioned.direct.isEmpty {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(partitioned.direct) { page in
                                        journalRow(
                                            page,
                                            activeSection: activeSection,
                                            isUngrouped: true,
                                            hasSearchQuery: !needle.isEmpty
                                        )
                                    }
                                }
                            }

                            ForEach(partitioned.sections) { section in
                                VStack(alignment: .leading, spacing: 2) {
                                    EditorialSectionHeader(title: section.folderName) {
                                        withAnimation(ACMotion.silk) {
                                            model.activeSectionPath = section.nextSectionPath
                                        }
                                    }

                                    LazyVStack(alignment: .leading, spacing: 0) {
                                        ForEach(section.pages) { page in
                                            journalRow(
                                                page,
                                                activeSection: activeSection,
                                                isUngrouped: false,
                                                hasSearchQuery: !needle.isEmpty
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        .id(filterKey)
                        .transition(.opacity)
                        .animation(ACMotion.silk, value: filterKey)
                    }
                }
                .frame(width: colWidth, alignment: .leading)
                .padding(.leading, textLeft)
                .padding(.top, 42)
                .padding(.bottom, 120)
                .frame(width: viewport.size.width, alignment: .topLeading)
                .frame(minHeight: viewport.size.height, alignment: .topLeading)
                .overlay {
                    HomepageStickerCanvas(
                        moduleFolder: module.folder,
                        contentLeft: textLeft,
                        contentWidth: colWidth,
                        leftReserve: 0,
                        viewportHeight: viewport.size.height
                    )
                }
            }
            .background(Color.clear)
            .task(id: tldrTaskKey) {
                await loadMissingTLDRs(for: tldrTaskPages)
            }
            .contextMenu {
                Button { model.openStickerLibrary() } label: { Label(model.localized("贴纸库…"), systemImage: "sparkles.rectangle.stack") }
                Button { model.editingStickers.toggle() } label: {
                    Label(
                        model.localized(model.editingStickers ? "完成贴纸编辑" : "编辑贴纸"),
                        systemImage: model.editingStickers ? "checkmark.circle" : "slider.horizontal.below.square.and.square.filled"
                    )
                }
            }
            .overlay(alignment: .topTrailing) {
                if showFindBar {
                    ACFloatingFindBar(
                        query: $findQuery,
                        placeholder: model.localized("在页面中查找"),
                        matchCount: visible.count,
                        isFocused: $findFocused,
                        onSubmit: {
                            if let first = visible.first {
                                model.open(first)
                            }
                        },
                        onClose: closeFindBar
                    )
                    .padding(.top, 14)
                    .padding(.trailing, 24)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("acdianFindInPage"))) { _ in
                let hasComponentHome: Bool = {
                    guard let home = module.home, home.hasSuffix("." + ComponentStore.fileExtension) else { return false }
                    return model.index?.files.contains(where: { $0.relativePath == home }) == true
                }()
                guard model.selected == nil
                        && !model.showingTrash
                        && !model.showingMarket
                        && model.activeModule?.id == module.id
                        && !hasComponentHome else { return }
                withAnimation(ACMotion.silk) { showFindBar = true }
                DispatchQueue.main.async { findFocused = true }
            }
            .onChange(of: module.id) { _, _ in
                showFindBar = false
                findQuery = ""
                asyncTLDRs = [:]
                model.editingStickers = false
            }
        }
    }

    private func partitionPages(
        _ pages: [VaultEntry],
        scopePrefix: String,
        activeSection: String?,
        explicitOrder: [String]?
    ) -> (direct: [VaultEntry], sections: [FolderSection]) {
        var direct: [VaultEntry] = []
        var folderOrder: [String] = []
        var buckets: [String: [VaultEntry]] = [:]

        for page in pages {
            let rel = String(page.relativePath.dropFirst(scopePrefix.count))
            if let slash = rel.firstIndex(of: "/") {
                let childFolder = String(rel[..<slash])
                if !childFolder.isEmpty {
                    if buckets[childFolder] == nil {
                        folderOrder.append(childFolder)
                    }
                    buckets[childFolder, default: []].append(page)
                } else {
                    direct.append(page)
                }
            } else {
                direct.append(page)
            }
        }

        let orderedFolders = PageOrganizer.arrange(folderOrder, names: explicitOrder, name: { $0 })
        let sections: [FolderSection] = orderedFolders.compactMap { folderName in
            guard let list = buckets[folderName], !list.isEmpty else { return nil }
            let nextPath = activeSection.map { $0 + "/" + folderName } ?? folderName
            return FolderSection(folderName: folderName, nextSectionPath: nextPath, pages: list)
        }
        return (direct, sections)
    }

    private func resolvedTLDR(for relativePath: String) -> String? {
        if let hit = model.cachedExplicitTLDR(for: relativePath) {
            return hit.isEmpty ? nil : hit
        }
        if let loaded = asyncTLDRs[relativePath] {
            return loaded.isEmpty ? nil : loaded
        }
        return nil
    }

    private func loadMissingTLDRs(for pages: [VaultEntry]) async {
        var misses: [(String, URL)] = []
        for page in pages where page.ext == "md" {
            if model.cachedExplicitTLDR(for: page.relativePath) == nil && asyncTLDRs[page.relativePath] == nil {
                misses.append((page.relativePath, page.url))
            }
        }
        guard !misses.isEmpty else { return }
        let loaded: [String: String] = await Task.detached(priority: .userInitiated) {
            var map: [String: String] = [:]
            for (path, url) in misses {
                if Task.isCancelled { break }
                map[path] = AppModel.loadExplicitTLDR(at: url) ?? ""
            }
            return map
        }.value
        guard !Task.isCancelled else { return }
        for (path, text) in loaded {
            asyncTLDRs[path] = text
        }
    }

    @ViewBuilder
    private func pageContextMenu(_ page: VaultEntry) -> some View {
        Button { model.openInSplit(page) } label: { Label(model.localized("在分屏中打开"), systemImage: "rectangle.split.2x1") }
        Button { model.services.reveal(page.url) } label: { Label(model.localized("在 Finder 中显示"), systemImage: "folder") }
        if !model.isReadOnly(page.relativePath) {
            MoveToMenu(entry: page)
            Divider()
            Button(role: .destructive) { model.delete(page) } label: { Label(model.localized("删除"), systemImage: "trash") }
        }
    }

    private func journalRow(
        _ page: VaultEntry,
        activeSection: String?,
        isUngrouped: Bool,
        hasSearchQuery: Bool
    ) -> some View {
        let author = (page.ext == "md" ? model.author(for: page.relativePath) : nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        let meta: String? = {
            if let author { return author }
            if activeSection == nil && (isUngrouped || hasSearchQuery), let modified = page.modified {
                return Self.journalDateFormatter.string(from: modified)
            }
            return nil
        }()
        let tldr = resolvedTLDR(for: page.relativePath)
        return EditorialJournalRow(
            title: AppModel.editableName(page),
            byline: meta,
            tldr: tldr,
            onOpen: { model.open(page) }
        )
        .contextMenu { pageContextMenu(page) }
    }
}

struct EditorialSectionHeader: View {
    let title: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 6) {
                Text(title)
                    .font(.editorial(13, weight: .semibold))
                    .foregroundStyle(hovered ? Color.ink : Color.acPink)
                Spacer(minLength: 0)
            }
            .padding(.top, 6)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle, value: hovered)
    }
}

struct EditorialJournalRow: View {
    let title: String
    var byline: String? = nil
    var tldr: String? = nil
    var enabled: Bool = true
    let onOpen: () -> Void
    @State private var hovered = false

    var body: some View {
        let lit = hovered && enabled
        let cleanTLDR = tldr?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(title)
                        .font(.editorial(15, weight: cleanTLDR != nil ? .medium : .regular))
                        .foregroundStyle(lit ? Color.acPink : Color.ink.opacity(enabled ? 0.90 : 0.45))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 12)

                    if let byline, !byline.isEmpty {
                        Text(byline)
                            .font(ACFont.tech(11.5, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(Color.ink.opacity(lit ? 0.58 : 0.42))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                if let cleanTLDR {
                    Text(cleanTLDR)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(Color.ink.opacity(0.52))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, cleanTLDR != nil ? 11 : 10.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.ink.opacity(lit ? 0.035 : 0))
            )
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.ink.opacity(0.07))
                    .frame(height: 0.65)
                    .padding(.horizontal, 10)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth: 1.5))
        .padding(.horizontal, -10)
        .disabled(!enabled)
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle, value: lit)
    }
}

struct EditorialIndexRow: View {
    let title: String
    let accent: Color
    var byline: String? = nil
    var enabled: Bool = true
    let onOpen: () -> Void
    @State private var hovered = false

    var body: some View {
        let lit = hovered && enabled
        Button(action: onOpen) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(title)
                    .font(.editorial(15, weight: .regular))
                    .foregroundStyle(lit ? Color.acPink : Color.ink.opacity(enabled ? 0.88 : 0.45))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 12)

                if let byline, !byline.isEmpty {
                    Text(byline)
                        .font(ACFont.tech(11.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(Color.ink.opacity(lit ? 0.60 : 0.42))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.ink.opacity(lit ? 0.035 : 0))
            )
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.ink.opacity(0.07))
                    .frame(height: 0.65)
                    .padding(.horizontal, 10)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth: 1.5))
        .padding(.horizontal, -10)
        .disabled(!enabled)
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle, value: lit)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

struct AttachmentsView: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    enum Filter: String, CaseIterable, Identifiable { case all, images, videos, unused; var id: String { rawValue } }
    @State private var usage: [String: [String]] = [:]
    @State private var addedDates: [String: Date] = [:]
    @State private var counted = false
    @State private var confirmingClean = false
    @State private var cleanHovering = false
    @State private var showFindBar = false
    @State private var filterQuery = ""
    @FocusState private var findFocused: Bool
    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 16, alignment: .top)]

    private var activeFilter: Filter {
        switch model.activeSectionPath {
        case "images": return .images
        case "videos": return .videos
        case "unused": return .unused
        default: return .all
        }
    }

    private nonisolated static func addedDate(of file: VaultEntry) -> Date {
        let vals = try? file.url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey])
        return vals?.addedToDirectoryDate ?? vals?.creationDate ?? vals?.contentModificationDate ?? file.modified ?? .distantPast
    }

    private static func isProtectedSubfolder(_ relativePath: String) -> Bool {
        relativePath.hasPrefix(StickerStore.folderPath + "/") || relativePath.hasPrefix(BookStore.folderPath + "/")
    }

    private func closeFindBar() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
            filterQuery = ""
        }
        findFocused = false
    }

    var body: some View {
        let filter = activeFilter
        let prefix = module.folder + "/"
        let rawMedia: [VaultEntry] = model.memo("rawMedia:" + module.folder) {
            (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && MediaKinds.isMedia($0.ext) }
        }
        let media: [VaultEntry] = rawMedia.sorted { a, b in
            let da = addedDates[a.relativePath] ?? a.modified ?? .distantPast
            let db = addedDates[b.relativePath] ?? b.modified ?? .distantPast
            if da != db { return da > db }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        let totalBytes: Int64 = model.memo("mediaBytes:" + module.folder) {
            Int64(rawMedia.reduce(0) { $0 + $1.size })
        }
        let stickerFiles = Set(model.stickers.map(\.file))
        let isProtected: (String) -> Bool = { path in
            Self.isProtectedSubfolder(path) || stickerFiles.contains(path)
        }
        let unusedFiles: [VaultEntry] = (counted && model.allPagesSearched)
            ? media.filter { usage[$0.relativePath] == nil && !isProtected($0.relativePath) }
            : []
        let needle = showFindBar ? AppModel.searchFold(filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)) : ""
        let categoryShown = media.filter { file in
            switch filter {
            case .all: return true
            case .images: return MediaKinds.images.contains(file.ext)
            case .videos: return MediaKinds.videos.contains(file.ext)
            case .unused: return counted && model.allPagesSearched && usage[file.relativePath] == nil && !isProtected(file.relativePath)
            }
        }
        let shown = needle.isEmpty
            ? categoryShown
            : categoryShown.filter { file in
                AppModel.searchFold(file.name).contains(needle)
                    || (usage[file.relativePath] ?? []).contains { AppModel.searchFold($0).contains(needle) }
            }
        let accent = ModuleStyle.accentColor(module.color)
        BookScrollView(accent: accent, inset: 22, trailing: 6) {
            VStack(alignment: .leading, spacing: 20) {
                ACEditorialMasthead(
                    title: filter == .all ? module.name : title(filter),
                    breadcrumb: filter == .all ? nil : module.name,
                    motif: .prismFrame,
                    onClearBreadcrumb: {
                        withAnimation(ACMotion.silk) { model.activeSectionPath = nil }
                    }
                )

                HStack(alignment: .center, spacing: 12) {
                    Text(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file).uppercased())
                        .font(ACFont.tech(11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.ink.opacity(0.46))

                    Spacer(minLength: 8)

                    if !unusedFiles.isEmpty {
                        Button {
                            confirmingClean = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "trash")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(model.localized("清除未使用"))
                                    .font(ACFont.tech(11.5, weight: .semibold))
                            }
                            .foregroundStyle(Color.acPink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.acPink.opacity(cleanHovering ? 0.15 : 0.09))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.acPink.opacity(cleanHovering ? 0.34 : 0.18), lineWidth: 0.8)
                            )
                            .animation(ACMotion.gentle, value: cleanHovering)
                            .contentShape(Capsule(style: .continuous))
                        }
                        .buttonStyle(ACStampPressStyle(depth: 1.2))
                        .onHover { cleanHovering = $0 }
                        .help(model.localized("清除未使用"))
                    }
                }

                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(shown) { file in
                        AttachmentCard(file: file, pages: usage[file.relativePath] ?? [], counted: counted, protected: isProtected(file.relativePath))
                    }
                }
                .padding(.top, 4)

                if shown.isEmpty {
                    ACCutoutArtView(
                        motif: filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .prismFrame : .specimenLoupe,
                        polarity: .roseOnWhite,
                        cornerRadius: 16
                    )
                    .frame(width: 96, height: 96)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                    .padding(.top, 16)
                }
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 44)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(Color.clear)
        .overlay(alignment: .topTrailing) {
            if showFindBar {
                ACFloatingFindBar(
                    query: $filterQuery,
                    placeholder: model.localized("在页面中查找"),
                    matchCount: shown.count,
                    isFocused: $findFocused,
                    onSubmit: {
                        if let first = shown.first {
                            model.open(first)
                        }
                    },
                    onClose: closeFindBar
                )
                .padding(.top, 14)
                .padding(.trailing, 24)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("acdianFindInPage"))) { _ in
            guard model.selected == nil
                    && !model.showingTrash
                    && !model.showingMarket
                    && model.activeModule?.id == module.id
                    && module.kind == .attachments else { return }
            withAnimation(ACMotion.silk) { showFindBar = true }
            DispatchQueue.main.async { findFocused = true }
        }
        .onChange(of: module.id) { _, _ in
            showFindBar = false
            filterQuery = ""
        }
        .confirmationDialog(
            model.localized("清除未使用"),
            isPresented: $confirmingClean,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                model.deleteBatch(unusedFiles)
            } label: {
                let bytes = Int64(unusedFiles.reduce(0) { $0 + $1.size })
                let sizeStr = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                Text("\(model.localized("移到垃圾桶")) (\(sizeStr))")
            }
            Button(model.localized("取消"), role: .cancel) {}
        }
        .task(id: "\(model.indexGeneration)-\(module.folder)") { await loadAddedDates() }
        .task(id: "\(model.index?.files.count ?? 0)-\(model.searchedPageCount)-\(module.folder)") { await countUsage() }
    }

    private func title(_ filter: Filter) -> String {
        switch filter {
        case .all: return model.localized("全部")
        case .images: return model.localized("图片")
        case .videos: return model.localized("视频")
        case .unused: return model.localized("未被引用")
        }
    }

    private func loadAddedDates() async {
        let prefix = module.folder + "/"
        let items = (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && MediaKinds.isMedia($0.ext) }
        let dates = await Task.detached(priority: .utility) {
            var map: [String: Date] = [:]
            map.reserveCapacity(items.count)
            for item in items {
                if Task.isCancelled { return [String: Date]() }
                map[item.relativePath] = Self.addedDate(of: item)
            }
            return map
        }.value
        guard !Task.isCancelled else { return }
        addedDates = dates
    }

    private func countUsage() async {
        guard let index = model.index else { return }
        let pages = model.searchedPages, folder = module.folder
        let result = await Task.detached(priority: .utility) {
            AttachmentReferences.usage(pages: pages, index: index, folder: folder)
        }.value
        usage = result
        counted = true
    }
}

struct AttachmentCard: View {
    @EnvironmentObject var model: AppModel
    let file: VaultEntry
    let pages: [String]
    let counted: Bool
    var protected: Bool = false
    @State private var thumbnail: NSImage?
    @State private var hovering = false
    @State private var renaming = false
    @State private var draftName = ""
    @FocusState private var nameFocused: Bool

    private func beginRename() {
        draftName = (file.name as NSString).deletingPathExtension
        renaming = true
        DispatchQueue.main.async { nameFocused = true }
    }

    private func commitRename() {
        guard renaming else { return }
        renaming = false
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let finalName: String
        if !file.ext.isEmpty && !trimmed.lowercased().hasSuffix("." + file.ext) {
            finalName = trimmed + "." + file.ext
        } else {
            finalName = trimmed
        }
        guard finalName != file.name else { return }
        model.renamingPath = file.relativePath
        model.finishRenaming(file.relativePath, to: finalName)
    }

    var body: some View {
        let unused = counted && !protected && pages.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            Button { model.open(file) } label: {
                Color.ink.opacity(0.038)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let thumbnail {
                            Image(nsImage: thumbnail).resizable().scaledToFill()
                        } else {
                            Image(systemName: MediaKinds.videos.contains(file.ext) ? "film" : "photo")
                                .font(.system(size: 22, weight: .light))
                                .foregroundStyle(Color.ink.opacity(0.28))
                        }
                    }
                    .overlay {
                        if MediaKinds.videos.contains(file.ext) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ACPalette.rawCotton)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.black.opacity(0.55)))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if unused {
                            Circle()
                                .fill(Color.acPink)
                                .frame(width: 7, height: 7)
                                .overlay(Circle().strokeBorder(ACPalette.surfaceCard, lineWidth: 1.2))
                                .padding(8)
                                .help(model.localized("未被引用"))
                        }
                    }
                    .clipped()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(Color.ink.opacity(0.07))
                .frame(height: 0.8)

            VStack(alignment: .leading, spacing: 4) {
                if renaming {
                    TextField("", text: $draftName)
                        .textFieldStyle(.plain)
                        .font(ACFont.tech(10.5, weight: .medium))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.ink.opacity(0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.ink.opacity(0.18), lineWidth: 0.85)
                        )
                        .focused($nameFocused)
                        .onSubmit { commitRename() }
                        .onExitCommand { renaming = false }
                        .onChange(of: nameFocused) { _, focused in if !focused { commitRename() } }
                } else {
                    Text(file.name)
                        .font(ACFont.tech(10.5, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { beginRename() }
                        .onTapGesture(count: 1) { model.open(file) }
                }
                Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))
                    .font(ACFont.tech(9.5))
                    .foregroundStyle(Color.ink.opacity(0.46))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
        }
        .background(ACPalette.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.ink.opacity(hovering ? 0.18 : 0.08), lineWidth: 0.85)
        )
        .shadow(
            color: .black.opacity(hovering ? 0.07 : 0.025),
            radius: hovering ? 14 : 6,
            x: 0,
            y: hovering ? 4 : 2
        )
        .animation(ACMotion.gentle, value: hovering)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .help(file.relativePath)
        .onHover { hovering = $0 }
        .contextMenu {
            if !pages.isEmpty {
                Menu(model.localized("引用它的页面")) {
                    ForEach(pages.sorted(), id: \.self) { path in
                        Button((path as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: "")) {
                            if let page = model.index?.files.first(where: { $0.relativePath == path }) { model.open(page) }
                        }
                    }
                }
            }
            Button { beginRename() } label: { Label(model.localized("重命名"), systemImage: "pencil") }
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Label(model.localized("在 Finder 中显示"), systemImage: "folder") }
            Divider()
            Button(role: .destructive) { model.delete(file) } label: { Label(model.localized("移到垃圾桶"), systemImage: "trash") }
        }
        .task(id: file.relativePath) { thumbnail = await AttachmentThumbnails.image(for: file) }
    }
}

enum AttachmentThumbnails {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 60
        c.totalCostLimit = 24 * 1024 * 1024
        return c
    }()

    static func image(for file: VaultEntry) async -> NSImage? {
        let key = "\(file.url.path)|\(file.modified?.timeIntervalSince1970 ?? 0)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let request = QLThumbnailGenerator.Request(fileAt: file.url, size: CGSize(width: 240, height: 150), scale: 2, representationTypes: .thumbnail)
        guard let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage else { return nil }
        let cost = Int(image.size.width * image.size.height * 4)
        cache.setObject(image, forKey: key, cost: max(1, cost))
        return image
    }
}

struct VideoPane: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.player = AVPlayer(url: url)
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {}
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}

struct ModuleDrawerOverlay: View {
    var topInset: CGFloat = TabStrip.height
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var open = false
    @State private var mounted = false
    @State private var openProgress: CGFloat = 0
    @State private var foldToken = UUID()
    @State private var hoverEdge = false
    @State private var hoverPanel = false
    @State private var hoveredID: String?
    @State private var inspectedModuleID: String?
    @State private var expandedTreeKeys: Set<String> = []
    @State private var drawerBooks: [BookItem] = []
    @State private var closeTask: DispatchWorkItem?
    @State private var openWork: DispatchWorkItem?
    @State private var inspectWork: DispatchWorkItem?
    @State private var editingModule: ModuleEditorTarget?

    private static let detailColumnWidth: CGFloat = 232
    private static let readableExts: Set<String> = ["md", "html", "pdf", "acdian"]

    private struct WorkspaceCategoryNode: Identifiable {
        struct Leaf: Identifiable {
            let id: String
            let title: String
            let rawPage: String
            let resolved: VaultEntry?
        }
        let id: String
        let title: String
        let treeKey: String
        let items: [Leaf]
    }

    private struct FolderTreeNode: Identifiable {
        let entry: VaultEntry
        let children: [FolderTreeNode]
        var id: String { entry.relativePath }
        var isDirectory: Bool { entry.isDirectory }
    }

    private enum DetailTreeKind {
        case workspace(source: String, categories: [WorkspaceCategoryNode])
        case folder(nodes: [FolderTreeNode])
        case attachments
        case books
        case empty
    }

    private func workspaceDocument(for homeFile: VaultEntry) -> WorkspaceDocument? {
        model.memo("drawerWs:\(homeFile.relativePath):\(homeFile.modified?.timeIntervalSince1970 ?? 0)") {
            WorkspaceDocument.read(homeFile.url)?.mergingUnlisted(from: model.index?.files ?? [])
        }
    }

    private func buildWorkspaceCategories(for mod: PageModule, wsDoc: WorkspaceDocument) -> [WorkspaceCategoryNode] {
        var nodes: [WorkspaceCategoryNode] = []
        for group in wsDoc.groups where !group.title.isEmpty {
            let leaves: [WorkspaceCategoryNode.Leaf] = group.items.compactMap { card in
                guard let raw = card.page, !raw.isEmpty else { return nil }
                let resolved = WorkspaceDocument.resolveEntry(raw, in: model.index?.files, source: wsDoc.source)
                return WorkspaceCategoryNode.Leaf(
                    id: "g:\(group.id):\(card.id)",
                    title: card.title,
                    rawPage: raw,
                    resolved: resolved
                )
            }
            guard !leaves.isEmpty else { continue }
            nodes.append(WorkspaceCategoryNode(
                id: "wg:\(group.id)",
                title: group.title,
                treeKey: "ws:\(mod.id):\(group.title)",
                items: leaves
            ))
        }
        for section in wsDoc.sections where !section.title.isEmpty {
            let leaves: [WorkspaceCategoryNode.Leaf] = section.items.compactMap { asset in
                guard !asset.page.isEmpty else { return nil }
                let resolved = WorkspaceDocument.resolveEntry(asset.page, in: model.index?.files, source: wsDoc.source)
                return WorkspaceCategoryNode.Leaf(
                    id: "s:\(section.id):\(asset.id)",
                    title: asset.title,
                    rawPage: asset.page,
                    resolved: resolved
                )
            }
            guard !leaves.isEmpty else { continue }
            nodes.append(WorkspaceCategoryNode(
                id: "ws:\(section.id)",
                title: section.title,
                treeKey: "ws:\(mod.id):\(section.title)",
                items: leaves
            ))
        }
        return nodes
    }

    private func buildFolderNodes(entries: [VaultEntry], home: String?) -> [FolderTreeNode] {
        var result: [FolderTreeNode] = []
        for entry in entries {
            guard !entry.name.hasPrefix("."), entry.relativePath != home else { continue }
            if entry.isDirectory {
                let rawChildren = entry.children ?? []
                let subNodes = buildFolderNodes(entries: rawChildren, home: home)
                let isEmptyUserFolder = rawChildren.allSatisfy { $0.name.hasPrefix(".") }
                if !subNodes.isEmpty || isEmptyUserFolder {
                    result.append(FolderTreeNode(entry: entry, children: subNodes))
                }
            } else if Self.readableExts.contains(entry.ext) {
                result.append(FolderTreeNode(entry: entry, children: []))
            }
        }
        return result
    }

    private func detailKind(for mod: PageModule) -> DetailTreeKind {
        switch mod.kind {
        case .attachments:
            return .attachments
        case .books:
            return drawerBooks.isEmpty ? .empty : .books
        case .pages:
            if let home = mod.home,
               home.hasSuffix("." + ComponentStore.fileExtension),
               let homeFile = model.index?.files.first(where: { $0.relativePath == home }),
               let wsDoc = workspaceDocument(for: homeFile) {
                let categories = buildWorkspaceCategories(for: mod, wsDoc: wsDoc)
                return categories.isEmpty ? .empty : .workspace(source: wsDoc.source, categories: categories)
            }
            let children = AppModel.entry(mod.folder, in: model.index?.entries ?? [])?.children ?? []
            let nodes = buildFolderNodes(entries: children, home: mod.home)
            return nodes.isEmpty ? .empty : .folder(nodes: nodes)
        }
    }

    private func syncInspectedState(modules: [PageModule], resetInspected: Bool) {
        let targetID = model.activeModuleID ?? modules.first?.id
        if resetInspected || inspectedModuleID == nil || !modules.contains(where: { $0.id == inspectedModuleID }) {
            inspectedModuleID = targetID
        }
        guard let activeID = model.activeModuleID,
              let mod = modules.first(where: { $0.id == activeID }) else { return }
        autoExpandAncestors(for: mod)
    }

    private func autoExpandAncestors(for mod: PageModule) {
        switch detailKind(for: mod) {
        case .workspace(_, let categories):
            if model.activeModuleID == mod.id, let sec = model.activeSectionPath, !sec.isEmpty {
                expandedTreeKeys.insert("ws:\(mod.id):\(sec)")
            }
            if let selPath = model.selected?.relativePath {
                for cat in categories where cat.items.contains(where: { $0.resolved?.relativePath == selPath }) {
                    expandedTreeKeys.insert(cat.treeKey)
                }
            }
        case .folder:
            let prefix = mod.folder + "/"
            if model.activeModuleID == mod.id, let sec = model.activeSectionPath, !sec.isEmpty {
                var acc = mod.folder
                for part in sec.split(separator: "/") {
                    acc += "/" + part
                    expandedTreeKeys.insert("dir:" + acc)
                }
            }
            if let selPath = model.selected?.relativePath, selPath.hasPrefix(prefix) {
                var acc = mod.folder
                for part in selPath.dropFirst(prefix.count).split(separator: "/").dropLast() {
                    acc += "/" + part
                    expandedTreeKeys.insert("dir:" + acc)
                }
            }
        case .attachments, .books, .empty:
            break
        }
    }

    private func toggleTreeKey(_ key: String) {
        withAnimation(ACMotion.silk) {
            if expandedTreeKeys.contains(key) {
                expandedTreeKeys.remove(key)
            } else {
                expandedTreeKeys.insert(key)
            }
        }
    }

    @ViewBuilder
    private func drawerSheet(
        modules: [PageModule],
        inspected: PageModule?,
        detail: DetailTreeKind,
        hasSecondColumn: Bool,
        panelW: CGFloat
    ) -> some View {
        let dark = colorScheme == .dark
        ZStack(alignment: .topLeading) {
            PaperSurface()
                .overlay(Color.rail.opacity(0.45))
                .frame(width: panelW)
                .clipped()
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(Color.ink.opacity(0.09))
                        .frame(width: 0.8)
                }
                .shadow(color: .black.opacity(dark ? 0.38 : 0.08), radius: 22, x: 6, y: 0)

            HStack(alignment: .top, spacing: 0) {
                BookScrollView(accent: Color.acPink, inset: 10, trailing: 3) {
                    moduleRows(modules: modules, inspectedID: inspected?.id)
                }
                .frame(width: ACLayout.moduleRailWidth)

                if hasSecondColumn, let inspected {
                    detailColumn(for: inspected, detail: detail)
                        .frame(width: Self.detailColumnWidth)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(Color.ink.opacity(0.075))
                                .frame(width: 0.75)
                        }
                        .transition(.opacity)
                }
            }
            .frame(width: panelW, alignment: .leading)
        }
        .frame(width: panelW)
        .frame(maxHeight: .infinity, alignment: .leading)
    }

    private func moduleRows(modules: [PageModule], inspectedID: String?) -> some View {
        VStack(alignment: .center, spacing: 9) {
            ForEach(modules) { mod in
                let isHover = hoveredID == mod.id || (inspectedID == mod.id && model.activeModuleID != mod.id)
                let isActive = model.activeModuleID == mod.id
                FolioSlipNode(
                    module: mod,
                    active: isActive,
                    hovered: isHover
                ) {
                    inspectWork?.cancel()
                    inspectWork = nil
                    model.splitFocused = false
                    model.showModuleHome(mod.id, section: nil)
                    closeImmediately()
                }
                .overlay {
                    RightClickCatcher {
                        closeImmediately()
                        editingModule = .edit(mod)
                    }
                }
                .onHover { inside in
                    hoveredID = inside ? mod.id : (hoveredID == mod.id ? nil : hoveredID)
                    inspectWork?.cancel()
                    inspectWork = nil
                    if inside {
                        if inspectedModuleID == nil {
                            inspectedModuleID = mod.id
                        } else if inspectedModuleID != mod.id {
                            let target = mod.id
                            let work = DispatchWorkItem {
                                guard hoveredID == target else { return }
                                withAnimation(ACMotion.silk) {
                                    inspectedModuleID = target
                                }
                            }
                            inspectWork = work
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
    }

    private func detailColumn(for inspected: PageModule, detail: DetailTreeKind) -> some View {
        let isModuleHomeActive = model.activeModuleID == inspected.id
            && model.selected == nil
            && !model.showingTrash
            && !model.showingMarket
        let isAllActive: Bool = {
            if inspected.kind == .attachments {
                let s = model.activeSectionPath
                return isModuleHomeActive && (s == nil || !["images", "videos", "unused"].contains(s!))
            }
            return isModuleHomeActive && model.activeSectionPath == nil
        }()

        return VStack(alignment: .leading, spacing: 0) {
            Text(inspected.name)
                .font(ACFont.tech(10.5, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(Color.ink.opacity(0.42))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 6)

            BookScrollView(accent: Color.acPink, inset: 8, trailing: 3) {
                VStack(alignment: .leading, spacing: 2) {
                    DrawerScopeRow(
                        title: model.localized("全部"),
                        active: isAllActive
                    ) {
                        model.splitFocused = false
                        model.showModuleHome(inspected.id, section: nil)
                        closeImmediately()
                    }

                    switch detail {
                    case .workspace(let source, let categories):
                        ForEach(categories) { cat in
                            workspaceCategoryBranch(cat, moduleID: inspected.id, source: source)
                        }

                    case .folder(let nodes):
                        ForEach(nodes) { node in
                            folderTreeBranch(node, inspected: inspected)
                        }

                    case .attachments:
                        ForEach([
                            ("images", model.localized("图片")),
                            ("videos", model.localized("视频")),
                            ("unused", model.localized("未被引用"))
                        ], id: \.0) { scopeKey, label in
                            DrawerScopeRow(
                                title: label,
                                active: isModuleHomeActive && model.activeSectionPath == scopeKey
                            ) {
                                model.splitFocused = false
                                model.showModuleHome(inspected.id, section: scopeKey)
                                closeImmediately()
                            }
                        }

                    case .books:
                        ForEach(drawerBooks) { book in
                            DrawerLeafRow(
                                title: book.title,
                                active: model.selected?.relativePath == book.relativePath
                                    && !model.showingTrash
                                    && !model.showingMarket
                            ) {
                                model.splitFocused = false
                                model.openBook(book.relativePath)
                                closeImmediately()
                            }
                        }

                    case .empty:
                        EmptyView()
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 2)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .id(inspected.id)
    }

    @ViewBuilder
    private func workspaceCategoryBranch(
        _ category: WorkspaceCategoryNode,
        moduleID: String,
        source: String
    ) -> some View {
        let isExpanded = expandedTreeKeys.contains(category.treeKey)
        let isActive = model.activeModuleID == moduleID
            && model.selected == nil
            && model.activeSectionPath == category.title
            && !model.showingTrash
            && !model.showingMarket

        VStack(alignment: .leading, spacing: 1) {
            DrawerExpandableRow(
                title: category.title,
                expanded: isExpanded,
                hasChildren: !category.items.isEmpty,
                active: isActive,
                onToggle: { toggleTreeKey(category.treeKey) },
                onSelect: {
                    model.splitFocused = false
                    model.showModuleHome(moduleID, section: category.title)
                    closeImmediately()
                }
            )

            if isExpanded && !category.items.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(category.items) { leaf in
                        let resolved = leaf.resolved
                            ?? WorkspaceDocument.resolveEntry(leaf.rawPage, in: model.index?.files, source: source)
                        let leafActive = resolved != nil
                            && model.selected?.relativePath == resolved?.relativePath
                            && !model.showingTrash
                            && !model.showingMarket
                        DrawerLeafRow(
                            title: leaf.title,
                            active: leafActive,
                            enabled: resolved != nil
                        ) {
                            guard let entry = resolved else { return }
                            model.splitFocused = false
                            model.open(entry)
                            closeImmediately()
                        }
                    }
                }
                .padding(.leading, 8)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.ink.opacity(0.11))
                        .frame(width: 1)
                        .padding(.vertical, 3)
                }
                .padding(.leading, 14)
            }
        }
    }

    private func folderTreeBranch(_ node: FolderTreeNode, inspected: PageModule) -> AnyView {
        if node.isDirectory {
            let key = "dir:" + node.entry.relativePath
            let isExpanded = expandedTreeKeys.contains(key)
            let prefixCount = inspected.folder.count + 1
            let subpath = node.entry.relativePath.hasPrefix(inspected.folder + "/")
                ? String(node.entry.relativePath.dropFirst(prefixCount))
                : node.entry.name
            let isActive = model.activeModuleID == inspected.id
                && model.selected == nil
                && model.activeSectionPath == subpath
                && !model.showingTrash
                && !model.showingMarket

            return AnyView(
                VStack(alignment: .leading, spacing: 1) {
                    DrawerExpandableRow(
                        title: node.entry.name,
                        expanded: isExpanded,
                        hasChildren: !node.children.isEmpty,
                        active: isActive,
                        onToggle: { toggleTreeKey(key) },
                        onSelect: {
                            model.splitFocused = false
                            model.showModuleHome(inspected.id, section: subpath)
                            closeImmediately()
                        }
                    )

                    if isExpanded && !node.children.isEmpty {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(node.children) { child in
                                folderTreeBranch(child, inspected: inspected)
                            }
                        }
                        .padding(.leading, 8)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(Color.ink.opacity(0.11))
                                .frame(width: 1)
                                .padding(.vertical, 3)
                        }
                        .padding(.leading, 14)
                    }
                }
            )
        } else {
            let isActive = model.selected?.relativePath == node.entry.relativePath
                && !model.showingTrash
                && !model.showingMarket
            return AnyView(
                DrawerLeafRow(
                    title: AppModel.editableName(node.entry),
                    active: isActive
                ) {
                    model.splitFocused = false
                    model.open(node.entry)
                    closeImmediately()
                }
            )
        }
    }

    private func reloadDrawerBooks() async {
        guard let root = model.index?.root else {
            drawerBooks = []
            return
        }
        let found = await Task.detached(priority: .userInitiated) {
            BookStore.libraryBooks(root: root)
        }.value
        if !Task.isCancelled {
            drawerBooks = found
        }
    }

    var body: some View {
        let modules = model.presentModules.filter { !$0.hidden }
        if !modules.isEmpty {
            let inspected = modules.first(where: { $0.id == (inspectedModuleID ?? model.activeModuleID) }) ?? modules.first
            let detail = inspected.map { detailKind(for: $0) } ?? .empty
            let hasSecondColumn: Bool = {
                if case .empty = detail { return false }
                return inspected != nil
            }()
            let panelW: CGFloat = hasSecondColumn
                ? (ACLayout.moduleRailWidth + Self.detailColumnWidth)
                : ACLayout.moduleRailWidth

            VStack(spacing: 0) {
                if topInset > 0 {
                    Color.clear
                        .frame(height: topInset)
                        .allowsHitTesting(false)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Color.clear
                            .frame(width: ACLayout.edgeTriggerWidth, height: min(max(120, geo.size.height - 80), 720))
                            .contentShape(Rectangle())
                            .overlay(alignment: .leading) {
                                Capsule(style: .continuous)
                                    .fill(Color.ink.opacity(open ? 0 : 0.18))
                                    .frame(width: 3, height: 28)
                                    .padding(.leading, 3.5)
                                    .animation(ACMotion.gentle, value: open)
                            }
                            .onHover { inside in
                                hoverEdge = inside
                                syncHover()
                            }

                        if mounted {
                            Color.black
                                .opacity((colorScheme == .dark ? 0.24 : 0.055) * Double(openProgress))
                                .ignoresSafeArea()
                                .allowsHitTesting(false)

                            ACPaperPullOutDrawer(
                                progress: openProgress,
                                edge: .leading,
                                bodyWidth: panelW,
                                tornOverhang: 0,
                                height: geo.size.height
                            ) {
                                drawerSheet(
                                    modules: modules,
                                    inspected: inspected,
                                    detail: detail,
                                    hasSecondColumn: hasSecondColumn,
                                    panelW: panelW
                                )
                            }
                            .frame(width: panelW, height: geo.size.height, alignment: .leading)
                            .animation(ACMotion.silk, value: panelW)
                            .contentShape(Rectangle())
                            .allowsHitTesting(open)
                            .onHover { inside in
                                hoverPanel = inside
                                syncHover()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .task(id: "\(model.index?.root.path ?? "")-\(model.bookLibraryRevision)") {
                await reloadDrawerBooks()
            }
            .onChange(of: open) { _, isOpen in
                let token = UUID()
                foldToken = token
                openWork?.cancel()
                openWork = nil
                if isOpen {
                    syncInspectedState(modules: modules, resetInspected: true)
                    Task { await reloadDrawerBooks() }
                    mounted = true
                    let work = DispatchWorkItem {
                        guard foldToken == token, open else { return }
                        withAnimation(ACPaperMotion.sheetPull) {
                            openProgress = 1
                        }
                    }
                    openWork = work
                    DispatchQueue.main.async(execute: work)
                } else {
                    inspectWork?.cancel()
                    inspectWork = nil
                    withAnimation(ACPaperMotion.sheetPull) {
                        openProgress = 0
                    } completion: {
                        if foldToken == token && !open {
                            mounted = false
                        }
                    }
                }
            }
            .onChange(of: model.activeModuleID) { _, _ in
                syncInspectedState(modules: modules, resetInspected: true)
            }
            .onChange(of: model.selected?.relativePath) { _, _ in
                syncInspectedState(modules: modules, resetInspected: false)
            }
            .onChange(of: model.activeSectionPath) { _, _ in
                syncInspectedState(modules: modules, resetInspected: false)
            }
            .onChange(of: model.activeOverlay != nil || model.editingStickers) { _, blocked in
                if blocked && open {
                    closeImmediately()
                }
            }
            .onDisappear {
                cancelClose()
                openWork?.cancel()
                openWork = nil
                inspectWork?.cancel()
                inspectWork = nil
                open = false
                mounted = false
                openProgress = 0
                hoverEdge = false
                hoverPanel = false
                hoveredID = nil
            }
            .sheet(item: $editingModule) { target in ModuleEditor(target: target).environmentObject(model) }
        }
    }

    private func syncHover() {
        if hoverEdge || hoverPanel {
            guard model.activeOverlay == nil && !model.editingStickers else { return }
            cancelClose()
            if !open { open = true }
        } else {
            scheduleClose()
        }
    }

    private func cancelClose() {
        closeTask?.cancel()
        closeTask = nil
    }

    private func scheduleClose() {
        cancelClose()
        let task = DispatchWorkItem {
            guard !hoverEdge && !hoverPanel else { return }
            openWork?.cancel()
            openWork = nil
            inspectWork?.cancel()
            inspectWork = nil
            open = false
            hoveredID = nil
        }
        closeTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: task)
    }

    private func closeImmediately() {
        cancelClose()
        openWork?.cancel()
        openWork = nil
        inspectWork?.cancel()
        inspectWork = nil
        hoverEdge = false
        hoverPanel = false
        open = false
        hoveredID = nil
    }
}

private struct DrawerScopeRow: View {
    let title: String
    let active: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? Color.ink : Color.ink.opacity(hovered ? 0.90 : 0.72))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.ink.opacity(active ? 0.06 : (hovered ? 0.036 : 0)))
            )
            .overlay(alignment: .leading) {
                if active {
                    Capsule(style: .continuous)
                        .fill(Color.acPink)
                        .frame(width: 2, height: 14)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle, value: hovered)
    }
}

private struct DrawerExpandableRow: View {
    let title: String
    let expanded: Bool
    let hasChildren: Bool
    let active: Bool
    let onToggle: () -> Void
    let onSelect: () -> Void
    @State private var hovered = false
    @State private var chevronHovered = false

    var body: some View {
        HStack(spacing: 2) {
            if hasChildren {
                Button(action: onToggle) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(chevronHovered ? Color.acPink : Color.ink.opacity(0.42))
                        .frame(width: 18, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { chevronHovered = $0 }
            } else {
                Color.clear.frame(width: 18, height: 24)
            }

            Button(action: onSelect) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? Color.ink : Color.ink.opacity(hovered ? 0.92 : 0.76))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 5.5)
                .padding(.trailing, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.ink.opacity(active ? 0.06 : (hovered ? 0.036 : 0)))
        )
        .overlay(alignment: .leading) {
            if active {
                Capsule(style: .continuous)
                    .fill(Color.acPink)
                    .frame(width: 2, height: 14)
            }
        }
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle, value: hovered)
    }
}

private struct DrawerLeafRow: View {
    let title: String
    let active: Bool
    var enabled: Bool = true
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let lit = hovered && enabled
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                    .foregroundStyle(
                        active
                            ? Color.ink
                            : Color.ink.opacity(enabled ? (lit ? 0.90 : 0.65) : 0.35)
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.ink.opacity(active ? 0.06 : (lit ? 0.034 : 0)))
            )
            .overlay(alignment: .leading) {
                if active {
                    Capsule(style: .continuous)
                        .fill(Color.acPink)
                        .frame(width: 2, height: 13)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle, value: lit)
    }
}

private struct FolioSlipNode: View {
    @Environment(\.colorScheme) private var colorScheme
    let module: PageModule
    let active: Bool
    let hovered: Bool
    let action: () -> Void

    var body: some View {
        let dark = colorScheme == .dark
        let isHover = hovered && !active
        let spec = ACCutoutMotif.forModule(
            folder: module.folder,
            icon: module.icon,
            kindString: module.kind == .books ? "books" : (module.kind == .attachments ? "attachments" : "pages")
        )
        let tileShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            VStack(spacing: 4) {
                ACCutoutArtView(
                    motif: spec.motif,
                    polarity: active ? .whiteOnRose : .roseOnWhite,
                    cornerRadius: 12,
                    zoom: 1.36
                )
                .frame(width: 46, height: 46)
                .overlay(
                    tileShape.strokeBorder(
                        active ? Color.acPink.opacity(0.45) : Color.ink.opacity(isHover ? 0.20 : 0.09),
                        lineWidth: active ? 1.15 : 0.75
                    )
                )
                .shadow(
                    color: .black.opacity(active ? (dark ? 0.30 : 0.11) : (isHover ? (dark ? 0.22 : 0.07) : 0.025)),
                    radius: active ? 8 : (isHover ? 6 : 3),
                    x: 0,
                    y: active ? 3 : 1
                )
                .scaleEffect(isHover ? 1.045 : 1.0)
                .offset(y: isHover ? -1 : 0)

                Text(module.name)
                    .font(ACFont.tech(9.5, weight: .regular))
                    .tracking(0.1)
                    .foregroundStyle(Color.ink.opacity(active ? 0.56 : (isHover ? 0.48 : 0.34)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)
                    .multilineTextAlignment(.center)
                    .frame(width: 92)
            }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity)
            .animation(ACMotion.gentle, value: isHover)
            .animation(ACMotion.gentle, value: active)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth: 1.2))
        .help(module.name)
        .accessibilityLabel(module.name)
    }
}

private struct RightClickCatcher: NSViewRepresentable {
    let action: () -> Void
    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.action = action
        return view
    }
    func updateNSView(_ nsView: CatcherView, context: Context) { nsView.action = action }
    final class CatcherView: NSView {
        var action: () -> Void = {}
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, event.type == .rightMouseDown || event.type == .rightMouseUp else { return nil }
            return super.hitTest(point)
        }
        override func rightMouseDown(with event: NSEvent) { action() }
    }
}
