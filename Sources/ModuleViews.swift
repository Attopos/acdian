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
            ACCharcoalIcon(
                glyph: ACCharcoalGlyph.forSymbol(icon),
                size: round(size * 0.44),
                hovered: hovering,
                tint: active ? .onAccent : .rose
            )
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
    @State private var hiddenHovering = false
    @State private var showFindBar = false
    @State private var findQuery = ""
    @FocusState private var findFocused: Bool
    private let featuredColumns = [
        GridItem(.flexible(), spacing: 16, alignment: .top),
        GridItem(.flexible(), spacing: 16, alignment: .top)
    ]
    private let directoryColumns = [
        GridItem(.flexible(), spacing: 32, alignment: .top),
        GridItem(.flexible(), spacing: 32, alignment: .top)
    ]

    private func frontispieceDateString(locale: Locale) -> String {
        let now = Date()
        let lang = locale.identifier.lowercased()
        let weekdayFmt = DateFormatter()
        weekdayFmt.locale = locale
        weekdayFmt.dateFormat = "EEEE"
        let weekday = weekdayFmt.string(from: now)
        let dateFmt = DateFormatter()
        if lang.hasPrefix("zh") {
            dateFmt.locale = Locale(identifier: "en_US_POSIX")
            dateFmt.dateFormat = "yyyy.MM.dd"
            return "\(dateFmt.string(from: now)) · \(weekday)"
        } else if lang.hasPrefix("es") {
            dateFmt.locale = locale
            dateFmt.dateFormat = "d MMM yyyy"
            return "\(dateFmt.string(from: now)) · \(weekday)".replacingOccurrences(of: ".", with: "").uppercased()
        } else {
            dateFmt.locale = Locale(identifier: "en_US_POSIX")
            dateFmt.dateFormat = "MMM d, yyyy"
            return "\(dateFmt.string(from: now)) · \(weekday)".uppercased()
        }
    }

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

    private func handleModuleDrop(providers: [NSItemProvider], targetID: String) -> Bool {
        guard let provider = providers.first else { return false }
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
        let useFrontispieceZones = needle.isEmpty && shown.count >= 3
        let featuredModules: [PageModule] = useFrontispieceZones
            ? Array(shown.filter { $0.kind == .pages && !$0.readOnly }.prefix(2))
            : []
        let featuredIDs = Set(featuredModules.map(\.id))
        let directoryModules: [PageModule] = useFrontispieceZones
            ? shown.filter { !featuredIDs.contains($0.id) }
            : shown

        BookScrollView(accent: Color.acPink, inset: 18, trailing: 6) {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        Rectangle()
                            .fill(Color.acPink)
                            .frame(width: 4.5, height: 4.5)
                        Text(frontispieceDateString(locale: model.language.locale))
                            .font(ACFont.mono(10.5, weight: .medium))
                            .tracking(1.3)
                            .foregroundStyle(Color.ink.opacity(0.46))
                    }

                    Text("ACdian")
                        .font(.editorial(38, weight: .regular))
                        .tracking(-0.8)
                        .foregroundStyle(Color.ink)

                    Rectangle()
                        .fill(Color.ink.opacity(0.10))
                        .frame(height: 0.8)
                        .padding(.top, 4)
                }

                if !featuredModules.isEmpty {
                    LazyVGrid(columns: featuredColumns, alignment: .leading, spacing: 16) {
                        ForEach(Array(featuredModules.enumerated()), id: \.element.id) { idx, module in
                            FeaturedDeskCard(module: module, slotIndex: idx) {
                                editing = .edit(module)
                            }
                            .opacity(module.hidden ? 0.42 : 1)
                            .onDrag {
                                dragging = module.id
                                return NSItemProvider(object: ("acdian-module:" + module.id) as NSString)
                            }
                            .onDrop(of: [.text], isTargeted: nil) { providers in
                                handleModuleDrop(providers: providers, targetID: module.id)
                            }
                        }
                    }
                }

                if !directoryModules.isEmpty {
                    LazyVGrid(columns: directoryColumns, alignment: .leading, spacing: 0) {
                        ForEach(Array(directoryModules.enumerated()), id: \.element.id) { idx, module in
                            FramelessDirectoryModuleRow(
                                module: module,
                                showTopRule: idx < 2
                            ) {
                                editing = .edit(module)
                            }
                            .opacity(module.hidden ? 0.42 : 1)
                            .onDrag {
                                dragging = module.id
                                return NSItemProvider(object: ("acdian-module:" + module.id) as NSString)
                            }
                            .onDrop(of: [.text], isTargeted: nil) { providers in
                                handleModuleDrop(providers: providers, targetID: module.id)
                            }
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

                if needle.isEmpty {
                    HStack(alignment: .center, spacing: 20) {
                        Button { editing = .new } label: {
                            HStack(spacing: 6) {
                                ACCharcoalIcon(
                                    glyph: .plus,
                                    size: 13.5,
                                    hovered: addHovering,
                                    tint: addHovering ? .rose : .muted
                                )
                                Text(model.localized("新建模块"))
                                    .font(.editorial(13.5, weight: .regular))
                                    .foregroundStyle(addHovering ? Color.acPink : Color.ink.opacity(0.50))
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { addHovering = $0 }
                        .animation(ACMotion.gentle, value: addHovering)
                        .help(model.localized("新建模块"))
                        .accessibilityLabel(model.localized("新建模块"))
                        .accessibilityIdentifier("newModule")

                        if !hidden.isEmpty {
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) { showHidden.toggle() }
                            } label: {
                                HStack(spacing: 5) {
                                    ACCharcoalIcon(
                                        glyph: showHidden ? .eyeOff : .eye,
                                        size: 14,
                                        hovered: hiddenHovering,
                                        tint: .muted
                                    )
                                    Text("\(hidden.count)")
                                        .font(ACFont.tech(11.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(Color.ink.opacity(hiddenHovering ? 0.78 : 0.46))
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hiddenHovering = $0 }
                            .animation(ACMotion.gentle, value: hiddenHovering)
                            .help(showHidden ? model.localized("收起已隐藏的模块") : model.localized("显示已隐藏的模块 (%@)", model.language.number(hidden.count)))
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 46)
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

private struct ModuleContextMenuItems: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    let edit: () -> Void

    var body: some View {
        Button { model.enterModule(module.id) } label: { Label(model.localized("打开"), systemImage: "arrow.up.forward.app") }
        Button(action: edit) { Label(model.localized("编辑模块…"), systemImage: "slider.horizontal.3") }
        Button { model.setModuleHidden(module.id, !module.hidden) } label: { Label(module.hidden ? model.localized("取消隐藏") : model.localized("隐藏"), systemImage: module.hidden ? "eye" : "eye.slash") }
        Divider()
        Button {
            if let root = model.index?.root {
                NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent(module.folder)])
            }
        } label: { Label(model.localized("在 Finder 中显示"), systemImage: "folder") }
        Button(role: .destructive) { model.removeModule(module.id) } label: { Label(model.localized("从模块中移除（保留文件夹）"), systemImage: "minus.circle") }
        if module.kind == .pages && !module.readOnly {
            Button(role: .destructive) { model.confirmDeleteModule(module.id) } label: { Label(model.localized("删除模块…"), systemImage: "trash") }
        }
    }
}

struct FeaturedDeskCard: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    var slotIndex: Int? = nil
    let edit: () -> Void
    @State private var hovering = false
    @State private var headerHovered = false

    var body: some View {
        let isActive = model.activeModuleID == module.id
        let kindString = module.kind == .books ? "books" : (module.kind == .attachments ? "attachments" : "pages")
        let spec = ACCutoutMotif.forModule(
            folder: module.folder,
            icon: module.icon,
            kindString: kindString,
            index: slotIndex
        )
        let deskEntries = model.moduleDeskEntries(for: module, limit: 3)
        let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        VStack(alignment: .leading, spacing: 12) {
            Button {
                model.enterModule(module.id)
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    ACCutoutArtView(motif: spec.motif, polarity: spec.polarity, cornerRadius: 10, zoom: 1.34)
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.ink.opacity(0.08), lineWidth: 0.75)
                        )

                    Text(module.name)
                        .font(.editorial(18, weight: .medium))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 6)

                    ACCharcoalIcon(
                        glyph: .arrowUpRight,
                        size: 13.5,
                        hovered: headerHovered,
                        tint: headerHovered ? .rose : .muted
                    )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { headerHovered = $0 }
            .help(module.folder)

            Rectangle()
                .fill(Color.ink.opacity(0.075))
                .frame(height: 0.65)

            VStack(alignment: .leading, spacing: 2) {
                if deskEntries.isEmpty {
                    Button {
                        model.enterModule(module.id)
                    } label: {
                        HStack(spacing: 6) {
                            Text(model.localized("打开"))
                                .font(.editorial(13.5, weight: .regular))
                                .foregroundStyle(Color.ink.opacity(0.38))
                            Spacer(minLength: 0)
                        }
                        .frame(height: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(deskEntries) { entry in
                        FeaturedDeskEntryRow(entry: entry) {
                            model.openModuleDeskEntry(entry)
                        }
                    }
                }
            }
            .frame(minHeight: 88, alignment: .topLeading)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(cardShape.fill(ACPalette.surfaceCard))
        .overlay(
            cardShape.strokeBorder(
                isActive ? Color.acPink.opacity(0.42) : Color.ink.opacity(hovering ? 0.18 : 0.085),
                lineWidth: 0.8
            )
        )
        .shadow(
            color: .black.opacity(hovering ? 0.055 : 0.018),
            radius: hovering ? 12 : 5,
            x: 0,
            y: hovering ? 4 : 1.5
        )
        .contentShape(cardShape)
        .onHover { hover in withAnimation(ACMotion.gentle) { hovering = hover } }
        .contextMenu {
            ModuleContextMenuItems(module: module, edit: edit)
        }
        .accessibilityIdentifier("module-\(module.folder)")
    }
}

private struct FeaturedDeskEntryRow: View {
    let entry: AppModel.ModuleDeskEntry
    let action: () -> Void
    @State private var rowHovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.title)
                    .font(.editorial(13.8, weight: .regular))
                    .foregroundStyle(rowHovered ? Color.acPink : Color.ink.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if let meta = entry.meta, !meta.isEmpty {
                    Text(meta)
                        .font(ACFont.tech(11))
                        .foregroundStyle(Color.ink.opacity(0.40))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { rowHovered = $0 }
        .animation(ACMotion.gentle, value: rowHovered)
    }
}

struct FramelessDirectoryModuleRow: View {
    @EnvironmentObject var model: AppModel
    let module: PageModule
    var showTopRule: Bool = false
    let edit: () -> Void
    @State private var hovering = false

    var body: some View {
        let isActive = model.activeModuleID == module.id
        let kindString = module.kind == .books ? "books" : (module.kind == .attachments ? "attachments" : "pages")
        let glyph = ACCharcoalGlyph.forModule(
            folder: module.folder,
            icon: module.icon,
            kindString: kindString
        )
        let preview = model.moduleLatestPreview(for: module)

        Button {
            model.enterModule(module.id)
        } label: {
            HStack(alignment: .center, spacing: 11) {
                ACCharcoalIcon(
                    glyph: glyph,
                    size: 16.5,
                    active: isActive,
                    hovered: hovering
                )
                .frame(width: 20)

                Text(module.name)
                    .font(.editorial(15.5, weight: .medium))
                    .foregroundStyle(hovering ? Color.acPink : Color.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if let preview, !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.ink.opacity(0.40))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(height: 48)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                if showTopRule {
                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height: 0.65)
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.ink.opacity(0.08))
                    .frame(height: 0.65)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(module.folder)
        .onHover { hover in withAnimation(ACMotion.gentle) { hovering = hover } }
        .contextMenu {
            ModuleContextMenuItems(module: module, edit: edit)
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
    private static let charcoalSymbolPresets = [
        "sparkles", "paperplane", "flag", "character.bubble", "graduationcap",
        "paintbrush.pointed", "terminal", "map", "doc.text.magnifyingglass",
        "book.closed", "photo.on.rectangle.angled", "lock.shield", "folder"
    ]
    private var isNew: Bool { if case .new = target { return true }; return false }
    private var canCommit: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        let currentGlyph = ACCharcoalGlyph.forSymbol(icon)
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

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 7), spacing: 7) {
                    ForEach(Self.charcoalSymbolPresets, id: \.self) { symbol in
                        let glyph = ACCharcoalGlyph.forSymbol(symbol)
                        let selected = glyph == currentGlyph
                        let hovered = hoveredIcon == symbol && !selected
                        Button { icon = symbol } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? ACPalette.mineralIndigoField : (hovered ? Color.ink.opacity(0.065) : ACPalette.surfaceCard))
                                if !selected {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.ink.opacity(hovered ? 0.16 : 0.07), lineWidth: 0.8)
                                }
                                ACCharcoalIcon(
                                    glyph: glyph,
                                    size: 16,
                                    hovered: hovered,
                                    tint: selected ? .onAccent : .ink
                                )
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(ACStampPressStyle(depth: 1.2))
                        .onHover { hoveredIcon = $0 ? symbol : (hoveredIcon == symbol ? nil : hoveredIcon) }
                    }
                }
                .padding(10)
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
                        ACCharcoalIcon(glyph: .trash, size: 14, hovered: deleteHovered, tint: .rose)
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
                                ACCharcoalIcon(glyph: .trash, size: 12.5, hovered: cleanHovering, tint: .rose)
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
                            ACCharcoalIcon(
                                glyph: MediaKinds.videos.contains(file.ext) ? .film : .photo,
                                size: 22,
                                tint: .muted
                            )
                        }
                    }
                    .overlay {
                        if MediaKinds.videos.contains(file.ext) {
                            ACCharcoalIcon(glyph: .film, size: 14, tint: .onAccent)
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

struct ClaudeSidebarColumn: View {
    var isDocked: Bool = true
    var onNavigate: (() -> Void)? = nil
    @EnvironmentObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var blindBoxState = BlindBoxOverlayState.shared
    @State private var expandedModuleIDs: Set<String> = []
    @State private var editingModule: ModuleEditorTarget?
    @State private var brandHovered = false
    @State private var toggleHovered = false
    @State private var hoveredAction: String?
    @State private var addModuleHovered = false
    @State private var hoveredModuleID: String?
    @State private var hoveredChevronID: String?
    @State private var hoveredSectionID: String?
    @State private var hoveredRecentPath: String?
    @State private var hoveredFooterKey: String?

    private func syncExpandedForActiveModule() {
        let modules = model.presentModules.filter { !$0.hidden }
        guard let activeID = model.activeModuleID,
              let mod = modules.first(where: { $0.id == activeID }) else {
            expandedModuleIDs = []
            return
        }
        let sections = model.moduleFirstLevelSections(for: mod)
        if model.activeSectionPath != nil && !sections.isEmpty {
            expandedModuleIDs = [activeID]
        } else if sections.count >= 1 && sections.count <= 6 {
            expandedModuleIDs = [activeID]
        } else {
            expandedModuleIDs = []
        }
    }

    var body: some View {
        let modules = model.presentModules.filter { !$0.hidden }
        let recents = model.recentSidebarPages(limit: 6)
        let headerLeading: CGFloat = isDocked ? (model.fullScreen ? 14 : 78) : 14

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                Button {
                    model.splitFocused = false
                    model.goHome()
                    onNavigate?()
                } label: {
                    HStack(spacing: 8) {
                        BrandMark(size: 22, style: model.iconStyle)
                        Text("ACdian")
                            .font(.editorial(15.5, weight: .semibold))
                            .tracking(-0.3)
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                    }
                    .opacity(brandHovered ? 0.84 : 1.0)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { brandHovered = $0 }
                .animation(ACMotion.gentle, value: brandHovered)

                Spacer(minLength: 4)

                Button {
                    model.toggleSidebarPinned()
                    onNavigate?()
                } label: {
                    ACCharcoalIcon(glyph: .sidebar, size: 15.5, hovered: toggleHovered)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.ink.opacity(toggleHovered ? 0.055 : 0))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { toggleHovered = $0 }
                .animation(ACMotion.gentle, value: toggleHovered)
                .help(model.localized(isDocked ? "收起侧边栏" : "固定侧边栏") + " ⌘\\")
                .accessibilityLabel(model.localized(isDocked ? "收起侧边栏" : "固定侧边栏"))
            }
            .padding(.leading, headerLeading)
            .padding(.trailing, 10)
            .frame(height: TabStrip.height)

            VStack(alignment: .leading, spacing: 2) {
                quickActionRow(
                    key: "new",
                    title: model.localized("新建页面"),
                    shortcut: "⌘N",
                    active: false,
                    prominent: true
                ) {
                    ZStack {
                        Circle()
                            .fill(Color.acPink)
                            .frame(width: 20, height: 20)
                        ACCharcoalIcon(glyph: .plus, size: 11.5, lineWidth: 1.9, tint: .onAccent)
                    }
                } action: {
                    model.newPageFromEditor()
                    onNavigate?()
                }

                quickActionRow(
                    key: "search",
                    title: model.localized("搜索"),
                    shortcut: "⇧⌘F",
                    active: model.showingSearch,
                    prominent: false
                ) {
                    ACCharcoalIcon(
                        glyph: .search,
                        size: 15,
                        active: model.showingSearch,
                        hovered: hoveredAction == "search"
                    )
                    .frame(width: 20)
                } action: {
                    model.showingJump = false
                    model.showingSearch = true
                    onNavigate?()
                }

                quickActionRow(
                    key: "clip",
                    title: model.localized("快捷剪藏"),
                    shortcut: "⇧⌘V",
                    active: model.showingClip,
                    prominent: false
                ) {
                    ACCharcoalIcon(
                        glyph: .inboxTray,
                        size: 15,
                        active: model.showingClip,
                        hovered: hoveredAction == "clip"
                    )
                    .frame(width: 20)
                } action: {
                    model.showingClip = true
                    onNavigate?()
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 8)

            BookScrollView(accent: Color.acPink, inset: 8, trailing: 2) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 4) {
                        Text(model.localized("空间"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.ink.opacity(0.44))
                        Spacer(minLength: 4)
                        Button {
                            editingModule = .new
                        } label: {
                            ACCharcoalIcon(glyph: .plus, size: 12.5, hovered: addModuleHovered)
                                .frame(width: 22, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color.ink.opacity(addModuleHovered ? 0.055 : 0))
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .onHover { addModuleHovered = $0 }
                        .animation(ACMotion.gentle, value: addModuleHovered)
                        .help(model.localized("新建模块"))
                        .accessibilityLabel(model.localized("新建模块"))
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 4)
                    .padding(.top, 4)
                    .padding(.bottom, 4)

                    VStack(alignment: .leading, spacing: 1.5) {
                        ForEach(modules) { mod in
                            moduleRowBlock(for: mod)
                        }
                    }

                    if !recents.isEmpty {
                        Text(model.localized("最近"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.ink.opacity(0.44))
                            .padding(.horizontal, 8)
                            .padding(.top, 14)
                            .padding(.bottom, 4)

                        VStack(alignment: .leading, spacing: 1.5) {
                            ForEach(recents) { entry in
                                recentPageRow(for: entry)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(alignment: .center, spacing: 4) {
                Button {
                    openSettings()
                    onNavigate?()
                } label: {
                    let hovered = hoveredFooterKey == "settings"
                    HStack(spacing: 6) {
                        ACCharcoalIcon(glyph: .sliders, size: 14, hovered: hovered)
                        Text(model.localized("设置"))
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(hovered ? Color.ink : Color.ink.opacity(0.68))
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.ink.opacity(hovered ? 0.05 : 0))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hoveredFooterKey = $0 ? "settings" : (hoveredFooterKey == "settings" ? nil : hoveredFooterKey) }
                .animation(ACMotion.gentle, value: hoveredFooterKey == "settings")
                .help(model.localized("设置") + " ⌘,")
                .accessibilityLabel(model.localized("设置"))

                Spacer(minLength: 4)

                HStack(spacing: 2) {
                    footerUtilityButton(
                        key: "blindbox",
                        glyph: .dice,
                        helpText: model.localized("盲盒漫游"),
                        active: blindBoxState.isOpen
                    ) {
                        withAnimation(ACPaperMotion.sheetTurn) {
                            blindBoxState.toggle()
                        }
                        onNavigate?()
                    }

                    footerUtilityButton(
                        key: "stickers",
                        glyph: .sticker,
                        helpText: model.localized("贴纸库…"),
                        active: model.showingStickerLibrary
                    ) {
                        model.openStickerLibrary()
                        onNavigate?()
                    }

                    footerUtilityButton(
                        key: "trash",
                        glyph: .trash,
                        helpText: model.localized("垃圾桶"),
                        active: model.showingTrash
                    ) {
                        model.showTrash()
                        onNavigate?()
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.ink.opacity(0.08))
                    .frame(height: 0.75)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.rail.opacity(isDocked ? 0.46 : 0))
        .onAppear {
            syncExpandedForActiveModule()
        }
        .onChange(of: model.index == nil) { wasNil, isNil in
            if wasNil && !isNil && expandedModuleIDs.isEmpty {
                syncExpandedForActiveModule()
            }
        }
        .onChange(of: model.activeModuleID) { _, _ in
            withAnimation(ACMotion.silk) {
                syncExpandedForActiveModule()
            }
        }
        .onChange(of: model.activeSectionPath) { _, nextSection in
            if nextSection != nil, let activeID = model.activeModuleID {
                withAnimation(ACMotion.silk) {
                    _ = expandedModuleIDs.insert(activeID)
                }
            }
        }
        .sheet(item: $editingModule) { target in
            ModuleEditor(target: target).environmentObject(model)
        }
    }

    @ViewBuilder
    private func quickActionRow<Icon: View>(
        key: String,
        title: String,
        shortcut: String,
        active: Bool,
        prominent: Bool,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        let hovered = hoveredAction == key
        Button(action: action) {
            HStack(spacing: 9) {
                icon()
                Text(title)
                    .font(.system(size: 13.5, weight: (prominent || active) ? .medium : .regular))
                    .foregroundStyle((prominent || active) ? Color.ink : Color.ink.opacity(0.84))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if hovered {
                    Text(shortcut)
                        .font(ACFont.tech(10.5, weight: .medium))
                        .foregroundStyle(Color.ink.opacity(0.40))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.ink.opacity(active ? 0.068 : (hovered ? 0.042 : 0)))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hoveredAction = $0 ? key : (hoveredAction == key ? nil : hoveredAction) }
        .animation(ACMotion.gentle, value: hovered)
    }

    @ViewBuilder
    private func moduleRowBlock(for mod: PageModule) -> some View {
        let sections = model.moduleFirstLevelSections(for: mod)
        let isExpanded = expandedModuleIDs.contains(mod.id)
        let isModuleHome = !model.showingTrash && !model.showingMarket && model.selected == nil && model.activeModuleID == mod.id
        let isModuleActive = isModuleHome && (model.activeSectionPath == nil || !isExpanded || sections.isEmpty)
        let isHover = hoveredModuleID == mod.id
        let chevronHover = hoveredChevronID == mod.id
        let kindStr = mod.kind == .books ? "books" : (mod.kind == .attachments ? "attachments" : "pages")

        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 0) {
                Button {
                    model.splitFocused = false
                    if isModuleHome && model.activeSectionPath == nil && expandedModuleIDs.contains(mod.id) {
                        withAnimation(ACMotion.silk) {
                            _ = expandedModuleIDs.remove(mod.id)
                        }
                    } else {
                        model.showModuleHome(mod.id, section: nil)
                        withAnimation(ACMotion.silk) {
                            expandedModuleIDs = (sections.count >= 1 && sections.count <= 6) ? [mod.id] : []
                        }
                        onNavigate?()
                    }
                } label: {
                    HStack(spacing: 9) {
                        ACCharcoalIcon(
                            glyph: ACCharcoalGlyph.forModule(folder: mod.folder, icon: mod.icon, kindString: kindStr),
                            size: 15.5,
                            active: isModuleActive,
                            hovered: isHover
                        )
                        .frame(width: 20)

                        Text(mod.name)
                            .font(.system(size: 13.5, weight: isModuleActive ? .semibold : .regular))
                            .foregroundStyle(isModuleActive ? Color.ink : Color.ink.opacity(0.82))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !sections.isEmpty {
                    Button {
                        withAnimation(ACMotion.silk) {
                            if expandedModuleIDs.contains(mod.id) {
                                expandedModuleIDs.remove(mod.id)
                            } else {
                                expandedModuleIDs.insert(mod.id)
                            }
                        }
                    } label: {
                        ACCharcoalIcon(
                            glyph: isExpanded ? .chevronDown : .chevronRight,
                            size: 11,
                            hovered: chevronHover,
                            tint: .muted
                        )
                        .frame(width: 22, height: 26)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveredChevronID = $0 ? mod.id : (hoveredChevronID == mod.id ? nil : hoveredChevronID) }
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, sections.isEmpty ? 8 : 4)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.ink.opacity(isModuleActive ? 0.068 : (isHover ? 0.038 : 0)))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onHover { hoveredModuleID = $0 ? mod.id : (hoveredModuleID == mod.id ? nil : hoveredModuleID) }
            .animation(ACMotion.gentle, value: isHover)
            .contextMenu {
                Button {
                    model.splitFocused = false
                    model.showModuleHome(mod.id, section: nil)
                    onNavigate?()
                } label: {
                    Label(model.localized("打开"), systemImage: "arrow.up.forward.app")
                }
                Button {
                    editingModule = .edit(mod)
                } label: {
                    Label(model.localized("编辑模块…"), systemImage: "slider.horizontal.3")
                }
                Button {
                    model.setModuleHidden(mod.id, !mod.hidden)
                } label: {
                    Label(mod.hidden ? model.localized("取消隐藏") : model.localized("隐藏"), systemImage: mod.hidden ? "eye" : "eye.slash")
                }
                Divider()
                Button {
                    if let root = model.index?.root {
                        NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent(mod.folder)])
                    }
                } label: {
                    Label(model.localized("在 Finder 中显示"), systemImage: "folder")
                }
                Button(role: .destructive) {
                    model.removeModule(mod.id)
                } label: {
                    Label(model.localized("从模块中移除（保留文件夹）"), systemImage: "minus.circle")
                }
                if mod.kind == .pages && !mod.readOnly {
                    Button(role: .destructive) {
                        model.confirmDeleteModule(mod.id)
                    } label: {
                        Label(model.localized("删除模块…"), systemImage: "trash")
                    }
                }
            }

            if isExpanded && !sections.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(sections) { sec in
                        let secID = "\(mod.id)::\(sec.key)"
                        let isSecActive = isModuleHome && model.activeSectionPath == sec.key
                        let secHover = hoveredSectionID == secID
                        Button {
                            model.splitFocused = false
                            model.showModuleHome(mod.id, section: sec.key)
                            onNavigate?()
                        } label: {
                            HStack(spacing: 6) {
                                Text(sec.title)
                                    .font(.system(size: 12.5, weight: isSecActive ? .semibold : .regular))
                                    .foregroundStyle(isSecActive ? Color.acPink : (secHover ? Color.ink.opacity(0.88) : Color.ink.opacity(0.62)))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.ink.opacity(secHover && !isSecActive ? 0.032 : 0))
                            )
                            .overlay(alignment: .leading) {
                                if isSecActive {
                                    Capsule(style: .continuous)
                                        .fill(Color.acPink)
                                        .frame(width: 2, height: 14)
                                        .offset(x: -10.5)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hoveredSectionID = $0 ? secID : (hoveredSectionID == secID ? nil : hoveredSectionID) }
                        .animation(ACMotion.gentle, value: secHover)
                    }
                }
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.ink.opacity(0.10))
                        .frame(width: 1)
                        .padding(.vertical, 3)
                }
                .padding(.leading, 19)
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func recentPageRow(for entry: VaultEntry) -> some View {
        let isPageActive = !model.showingTrash && !model.showingMarket && model.selected?.relativePath == entry.relativePath
        let hovered = hoveredRecentPath == entry.relativePath
        Button {
            model.splitFocused = false
            model.open(entry)
            onNavigate?()
        } label: {
            HStack(spacing: 7) {
                ACCharcoalIcon(
                    glyph: .pageDoc,
                    size: 13.5,
                    active: isPageActive,
                    hovered: hovered,
                    tint: isPageActive ? .ink : .muted
                )
                .frame(width: 18)
                Text(AppModel.editableName(entry))
                    .font(.system(size: 13, weight: isPageActive ? .medium : .regular))
                    .foregroundStyle(isPageActive ? Color.ink : (hovered ? Color.ink.opacity(0.90) : Color.ink.opacity(0.72)))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.ink.opacity(isPageActive ? 0.068 : (hovered ? 0.036 : 0)))
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hoveredRecentPath = $0 ? entry.relativePath : (hoveredRecentPath == entry.relativePath ? nil : hoveredRecentPath) }
        .animation(ACMotion.gentle, value: hovered)
        .help(entry.relativePath)
    }

    @ViewBuilder
    private func footerUtilityButton(
        key: String,
        glyph: ACCharcoalGlyph,
        helpText: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let hovered = hoveredFooterKey == key
        Button(action: action) {
            ACCharcoalIcon(glyph: glyph, size: 15, active: active, hovered: hovered)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.ink.opacity(active ? 0.068 : (hovered ? 0.05 : 0)))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hoveredFooterKey = $0 ? key : (hoveredFooterKey == key ? nil : hoveredFooterKey) }
        .animation(ACMotion.gentle, value: hovered)
        .help(helpText)
        .accessibilityLabel(helpText)
    }
}

struct ClaudeFloatingSidebarOverlay: View {
    var topInset: CGFloat = TabStrip.height
    @EnvironmentObject var model: AppModel
    @ObservedObject private var blindBoxState = BlindBoxOverlayState.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var open = false
    @State private var hoverEdge = false
    @State private var hoverPanel = false
    @State private var closeTask: DispatchWorkItem?

    var body: some View {
        let dark = colorScheme == .dark
        let cardShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                if topInset > 0 {
                    Color.clear
                        .frame(height: topInset)
                        .allowsHitTesting(false)
                }
                Color.clear
                    .frame(width: 12)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .overlay(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(Color.ink.opacity(open ? 0 : 0.16))
                            .frame(width: 3, height: 26)
                            .padding(.leading, 3.5)
                            .animation(ACMotion.gentle, value: open)
                    }
                    .onHover { inside in
                        hoverEdge = inside
                        syncHover()
                    }
            }

            ClaudeSidebarColumn(isDocked: false, onNavigate: closeImmediately)
                .frame(width: ACLayout.claudeSidebarWidth)
                .frame(maxHeight: .infinity)
                .background {
                    ZStack {
                        PaperSurface()
                        Color.rail.opacity(0.65)
                    }
                }
                .clipShape(cardShape)
                .overlay(
                    cardShape
                        .strokeBorder(Color.ink.opacity(0.10), lineWidth: 0.85)
                )
                .shadow(
                    color: .black.opacity(open ? (dark ? 0.42 : 0.10) : 0),
                    radius: 22,
                    x: 6,
                    y: 4
                )
                .padding(.leading, 8)
                .padding(.top, max(8, topInset + 4))
                .padding(.bottom, 10)
                .offset(x: open ? 0 : -(ACLayout.claudeSidebarWidth + 24))
                .opacity(open ? 1 : 0)
                .allowsHitTesting(open)
                .onHover { inside in
                    hoverPanel = inside
                    syncHover()
                }
                .animation(ACPaperMotion.sheetPull, value: open)
        }
        .frame(maxHeight: .infinity, alignment: .leading)
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: model.activeOverlay != nil || model.editingStickers || blindBoxState.isOpen) { _, blocked in
            if blocked && open {
                closeImmediately()
            }
        }
        .onDisappear {
            cancelClose()
            open = false
            hoverEdge = false
            hoverPanel = false
        }
    }

    private func syncHover() {
        if hoverEdge || hoverPanel {
            guard model.activeOverlay == nil && !model.editingStickers && !blindBoxState.isOpen else { return }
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
            if NSApp.keyWindow?.attachedSheet != nil { return }
            open = false
        }
        closeTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: task)
    }

    private func closeImmediately() {
        cancelClose()
        hoverEdge = false
        hoverPanel = false
        open = false
    }
}
