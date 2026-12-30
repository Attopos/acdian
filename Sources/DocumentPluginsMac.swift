#if os(macOS)
import Foundation
import SwiftUI
import AppKit
import PDFKit

@MainActor func registerDefaultPlugins(in kernel: DocumentKernel) {
    kernel.register(MarkdownDocumentPlugin(), priority: 10)
    kernel.register(ComponentDocumentPlugin(), priority: 10)
    kernel.register(EPUBDocumentPlugin(), priority: 10)
    kernel.register(PDFDocumentPlugin(), priority: 10)
    kernel.register(ImageDocumentPlugin(), priority: 10)
    kernel.register(VideoDocumentPlugin(), priority: 10)
    kernel.register(PlainTextDocumentPlugin(), priority: 5)
}

@MainActor final class MarkdownDocumentPlugin: DocumentFormatPlugin {
    let id = "acdian.markdown"
    let supportedExtensions: Set<String> = ["md"]
    let role: DocumentRole = .editor
    let capabilities: DocumentCapabilities = [
        .editableText,
        .searchableContent,
        .findInPage,
        .comments,
        .backlinks,
        .referenceDrawer
    ]

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(MarkdownPrimaryPane(file: context.entry, model: context.model))
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(SplitMarkdownEditor(model: context.model))
    }
}

private struct MarkdownPrimaryPane: View {
    let file: VaultEntry
    @ObservedObject var model: AppModel
    @State private var showRefDrawer = false
    @State private var refDrawerKey = "JD"

    private func refEntries(for entry: VaultEntry) -> [RefDocItem] {
        model.memo("refs:" + entry.relativePath) {
            RefDocItem.discover(for: entry, in: model.index?.files ?? [])
        }
    }

    var body: some View {
        let caps = DocumentKernel.shared.capabilities(for: file)
        let refs = caps.contains(.referenceDrawer) ? refEntries(for: file) : []
        HStack(spacing: 0) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let shift: CGFloat = 0
                let layout = ContentView.outlineLayout(width, shift: shift, showOutline: model.showOutline)
                let title = model.isDraft ? model.draftTitle : file.url.deletingPathExtension().lastPathComponent
                let canAddJD = model.selected.map { !model.selectedIsReadOnly && RefDocItem.canCreateJD(for:$0,existing:refs) } ?? false
                let hasRefPills = !showRefDrawer && (!refs.isEmpty || canAddJD)
                let colWidth: CGFloat = model.widePage ? min(1260, max(0, width - 32)) : 876
                let pageLeft = ContentView.pageLeft(width, shift: layout.shift, wide: model.widePage)
                let side = ContentView.pageSide(width)
                let contentOrigin = model.commentTextLeft ?? pageLeft
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        if model.isDraft {
                            DraftTitleView(
                                model: model,
                                side: side,
                                left: pageLeft
                            )
                            .id(model.editorDocumentID)
                        }
                        let pillWidth = refs.reduce(0) { $0 + $1.key.count * 8 + 40 } + (canAddJD ? 64 : 0)
                        LiveMarkdownEditor(
                            model: model,
                            centerShift: layout.shift,
                            leftEdge: layout.edge,
                            topRightInset: hasRefPills ? CGFloat(pillWidth + 12) : 0
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if !model.isDraft && !model.imageViewerOpen {
                        let commentReserve: CGFloat = model.commentTextLeft != nil ? 310 : 0
                        let modFolder = model.activeModule?.folder ?? file.relativePath.split(separator: "/").first.map(String.init) ?? ""
                        HomepageStickerCanvas(
                            moduleFolder: modFolder,
                            pagePath: file.relativePath,
                            scrollTracker: model.pageScrollTracker,
                            contentLeft: contentOrigin,
                            contentWidth: colWidth,
                            leftReserve: 0,
                            rightReserve: commentReserve,
                            viewportHeight: geometry.size.height
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if !model.imageViewerOpen && !model.focusMode {
                        MarkdownReadingMarginOverlay(
                            chrome: model.chrome,
                            hasRefPills: hasRefPills
                        )
                    }
                    if hasRefPills, !model.imageViewerOpen {
                        HStack(spacing: 6) {
                            Spacer()
                            ForEach(refs) { item in
                                RefDocInkTrigger(label: item.key, showDot: true, prefix: nil, helpText: item.title) {
                                    withAnimation(ACPaperMotion.sheetPull) {
                                        refDrawerKey = item.key
                                        showRefDrawer = true
                                    }
                                }
                            }
                            if canAddJD, let sel = model.selected, let root = model.index?.root {
                                RefDocInkTrigger(label: "JD", showDot: false, prefix: "+", helpText: nil) {
                                    if RefDocItem.createJD(for:sel,root:root) {
                                        model.refresh()
                                        withAnimation(ACPaperMotion.sheetPull) {
                                            refDrawerKey = "JD"
                                            showRefDrawer = true
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .padding(.top, 10)
                        .modifier(CommentAwareTrailingPadding(chrome: model.chrome))
                    }
                }
                .overlay(alignment: .trailing) {
                    if model.showOutline && !model.focusMode && !model.imageViewerOpen && !model.headings.isEmpty {
                        OutlineSidebarOverlay(model: model, title: title, height: geometry.size.height)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id("markdown")

            if caps.contains(.referenceDrawer), showRefDrawer, !refs.isEmpty {
                JDReferenceDrawer(items: refs, selectedKey: $refDrawerKey, close: {
                    withAnimation(ACPaperMotion.sheetPull) { showRefDrawer = false }
                }) { target in
                    model.open(target)
                }
                .frame(width: 350)
                .transition(.asymmetric(
                    insertion: .modifier(
                        active: ACPaperGatefoldModifier(progress: 0, edge: .trailing, slideWidth: 350),
                        identity: ACPaperGatefoldModifier(progress: 1, edge: .trailing, slideWidth: 350)
                    ),
                    removal: .modifier(
                        active: ACPaperGatefoldModifier(progress: 0, edge: .trailing, slideWidth: 350),
                        identity: ACPaperGatefoldModifier(progress: 1, edge: .trailing, slideWidth: 350)
                    )
                ))
            }
            if caps.contains(.backlinks), model.showBacklinks, let pagePath = model.currentPagePath {
                BacklinksDrawer(path: pagePath) {
                    withAnimation(ACPaperMotion.sheetPull) { model.showBacklinks = false }
                }
                .frame(width: 310)
                .transition(.asymmetric(
                    insertion: .modifier(
                        active: ACPaperGatefoldModifier(progress: 0, edge: .trailing, slideWidth: 310),
                        identity: ACPaperGatefoldModifier(progress: 1, edge: .trailing, slideWidth: 310)
                    ),
                    removal: .modifier(
                        active: ACPaperGatefoldModifier(progress: 0, edge: .trailing, slideWidth: 310),
                        identity: ACPaperGatefoldModifier(progress: 1, edge: .trailing, slideWidth: 310)
                    )
                ))
            }
        }
        .animation(ACPaperMotion.sheetPull, value: showRefDrawer)
        .animation(ACPaperMotion.sheetPull, value: model.showBacklinks)
        .onChange(of: model.selected?.id) { _, _ in
            if showRefDrawer {
                let hasRefs = model.selected.map {
                    DocumentKernel.shared.capabilities(for: $0).contains(.referenceDrawer) && !refEntries(for: $0).isEmpty
                } ?? false
                if !hasRefs { showRefDrawer = false }
            }
        }
    }
}

private struct RefDocInkTrigger: View {
    let label: String
    let showDot: Bool
    let prefix: String?
    let helpText: String?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if showDot {
                    Circle()
                        .fill(Color.acPink)
                        .frame(width: 5, height: 5)
                }
                if let prefix {
                    Text(prefix)
                        .font(ACFont.tech(11, weight: .semibold))
                }
                Text(label)
                    .font(ACFont.tech(10.5, weight: .semibold))
                    .tracking(0.4)
            }
            .foregroundStyle(hovered ? Color.ink : Color.ink.opacity(showDot ? 0.74 : 0.56))
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovered ? ACPalette.surfaceCard : Color.ink.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.ink.opacity(hovered ? 0.12 : 0.07), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(ACStampPressStyle(depth: 1.2))
        .onHover { hovered = $0 }
        .help(helpText ?? label)
    }
}

private struct MarkdownReadingMarginOverlay: View {
    @ObservedObject var chrome: EditorChromeState
    let hasRefPills: Bool

    var body: some View {
        EmptyView()
    }
}

@MainActor final class ComponentDocumentPlugin: DocumentFormatPlugin {
    let id = "acdian.component"
    let supportedExtensions: Set<String> = [ComponentStore.fileExtension]
    let role: DocumentRole = .component
    let capabilities: DocumentCapabilities = [.findInPage]

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(ComponentPage(file: context.entry).id(context.entry.id))
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(ComponentPage(file: context.entry).id(context.entry.id))
    }
}

@MainActor final class EPUBDocumentPlugin: DocumentFormatPlugin {
    let id = "acdian.epub"
    let supportedExtensions: Set<String> = ["epub"]
    let role: DocumentRole = .reader
    let capabilities: DocumentCapabilities = [
        .findInPage,
        .persistsReadingSession,
        .searchableContent
    ]

    func didClose(relativePath: String, root: URL?, model: AppModel) {
        let bookID = BookStore.resolvedBookID(for: relativePath, root: root)
        BookStore.flushPendingProgress(for: bookID, sync: false)
    }

    func onAppBackgroundOrTerminate(root: URL?) {
        BookStore.flushPendingProgress(sync: true)
    }

    func onDelete(relativePath: String, root: URL?) {
        guard (relativePath as NSString).pathExtension.lowercased() == "epub" else { return }
        let bookID = BookStore.resolvedBookID(for: relativePath, root: root)
        TieredSearchEngine.shared.removeBook(bookID: bookID)
        BookStore.flushPendingProgress(for: bookID, sync: false)
    }

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(EPUBPane(url: context.entry.url, relativePath: context.entry.relativePath, model: context.model, isSplit: false).id(context.entry.id))
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(EPUBPane(url: context.entry.url, relativePath: context.entry.relativePath, model: context.model, isSplit: true).id(context.entry.id))
    }
}

@MainActor final class PDFDocumentPlugin: DocumentFormatPlugin {
    let id = "acdian.pdf"
    let supportedExtensions: Set<String> = ["pdf"]
    let role: DocumentRole = .media
    let capabilities: DocumentCapabilities = [.findInPage, .persistsReadingSession]

    func didClose(relativePath: String, root: URL?, model: AppModel) {
        let bookID = BookStore.resolvedBookID(for: relativePath, root: root)
        BookStore.flushPendingProgress(for: bookID, sync: false)
    }

    func onAppBackgroundOrTerminate(root: URL?) {
        BookStore.flushPendingProgress(sync: true)
    }

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(
            PrimaryPDFContainerView(entry: context.entry, model: context.model)
                .id(context.entry.id)
        )
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(SplitPDFView(url: context.entry.url).id(context.entry.id))
    }
}

private struct PrimaryPDFContainerView: View {
    let entry: VaultEntry
    @ObservedObject var model: AppModel
    @StateObject private var findController = PrimaryPDFFindController()
    @State private var showFindBar = false
    @State private var findQuery = ""
    @FocusState private var findFocused: Bool

    var body: some View {
        PDFPane(url: entry.url, model: model)
            .background(
                PDFFindBridgeView(controller: findController)
                    .allowsHitTesting(false)
            )
            .overlay(alignment: .bottomTrailing) {
                if !model.focusMode {
                    PDFControlsBar(model: model, chrome: model.chrome)
                }
            }
            .overlay(alignment: .topTrailing) {
                if showFindBar {
                    ACFloatingFindBar(
                        query: $findQuery,
                        placeholder: model.localized("在页面中查找"),
                        matchCount: findController.matches.count,
                        currentMatch: findController.matches.isEmpty ? nil : (findController.matchIndex + 1),
                        isFocused: $findFocused,
                        onPrevious: { findController.previousMatch(expectedURL: entry.url) },
                        onNext: { findController.nextMatch(expectedURL: entry.url) },
                        onSubmit: { findController.nextMatch(expectedURL: entry.url) },
                        onClose: { closeFind() }
                    )
                    .padding(.top, 12)
                    .padding(.trailing, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .onChange(of: findQuery) { _, next in
                findController.find(next, expectedURL: entry.url)
            }
            .onChange(of: entry.url) { _, _ in
                closeFind()
            }
            .onReceive(NotificationCenter.default.publisher(for: .PDFViewDocumentChanged)) { _ in
                guard showFindBar && !findQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                findController.find(findQuery, expectedURL: entry.url)
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("acdianFindInPage"))) { note in
                guard (note.userInfo?["split"] as? Bool) != true else { return }
                withAnimation(ACMotion.silk) { showFindBar = true }
                DispatchQueue.main.async { findFocused = true }
            }
            .onExitCommand {
                if showFindBar { closeFind() }
            }
    }

    private func closeFind() {
        withAnimation(ACMotion.silk) {
            showFindBar = false
        }
        findQuery = ""
        findFocused = false
        findController.clearFind(expectedURL: entry.url)
    }
}

@MainActor private final class PrimaryPDFFindController: ObservableObject {
    weak var anchorView: NSView?
    weak var pdfView: PDFView?
    @Published var matches: [PDFSelection] = []
    @Published var matchIndex = 0

    private func collectPDFViews(in root: NSView, into result: inout [PDFView]) {
        if let pv = root as? PDFView {
            result.append(pv)
            return
        }
        for sub in root.subviews {
            collectPDFViews(in: sub, into: &result)
        }
    }

    func resolvePDFView(expectedURL: URL) -> PDFView? {
        guard let anchor = anchorView, let window = anchor.window, let content = window.contentView else {
            if let cached = pdfView, cached.window != nil { return cached }
            return nil
        }
        let anchorRect = anchor.convert(anchor.bounds, to: nil)
        let anchorCenter = CGPoint(x: anchorRect.midX, y: anchorRect.midY)
        var candidates: [PDFView] = []
        var scope: NSView? = anchor.superview
        while let current = scope {
            collectPDFViews(in: current, into: &candidates)
            if !candidates.isEmpty { break }
            scope = current.superview
        }
        if candidates.isEmpty {
            collectPDFViews(in: content, into: &candidates)
        }
        guard !candidates.isEmpty else { return nil }
        let urlMatched = candidates.filter { $0.document?.documentURL == expectedURL }
        let pool = urlMatched.isEmpty ? candidates : urlMatched
        let best = pool.min { a, b in
            let ra = a.convert(a.bounds, to: nil)
            let rb = b.convert(b.bounds, to: nil)
            let da = hypot(ra.midX - anchorCenter.x, ra.midY - anchorCenter.y)
            let db = hypot(rb.midX - anchorCenter.x, rb.midY - anchorCenter.y)
            return da < db
        }
        pdfView = best
        return best
    }

    func find(_ query: String, expectedURL: URL) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearFind(expectedURL: expectedURL)
            return
        }
        guard let view = resolvePDFView(expectedURL: expectedURL), let doc = view.document else {
            matches = []
            matchIndex = 0
            return
        }
        let found = doc.findString(trimmed, withOptions: [.caseInsensitive, .diacriticInsensitive])
        matches = found
        matchIndex = 0
        view.highlightedSelections = found
        if let first = found.first {
            view.go(to: first)
            view.setCurrentSelection(first, animate: true)
        } else {
            view.clearSelection()
        }
    }

    func nextMatch(expectedURL: URL) {
        guard !matches.isEmpty, let view = resolvePDFView(expectedURL: expectedURL) else { return }
        matchIndex = (matchIndex + 1) % matches.count
        let target = matches[matchIndex]
        view.go(to: target)
        view.setCurrentSelection(target, animate: true)
    }

    func previousMatch(expectedURL: URL) {
        guard !matches.isEmpty, let view = resolvePDFView(expectedURL: expectedURL) else { return }
        matchIndex = (matchIndex - 1 + matches.count) % matches.count
        let target = matches[matchIndex]
        view.go(to: target)
        view.setCurrentSelection(target, animate: true)
    }

    func clearFind(expectedURL: URL) {
        matches = []
        matchIndex = 0
        let view = pdfView ?? resolvePDFView(expectedURL: expectedURL)
        view?.highlightedSelections = nil
        view?.clearSelection()
    }
}

private struct PDFFindBridgeView: NSViewRepresentable {
    let controller: PrimaryPDFFindController

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        controller.anchorView = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        controller.anchorView = nsView
    }
}

@MainActor final class ImageDocumentPlugin: DocumentFormatPlugin {
    let id = "acdian.image"
    let supportedExtensions: Set<String> = MediaKinds.images
    let role: DocumentRole = .media
    let capabilities: DocumentCapabilities = []

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(ImagePane(url: context.entry.url).id(context.entry.id))
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(ImagePane(url: context.entry.url).id(context.entry.id))
    }
}

@MainActor final class VideoDocumentPlugin: DocumentFormatPlugin {
    let id = "acdian.video"
    let supportedExtensions: Set<String> = MediaKinds.videos
    let role: DocumentRole = .media
    let capabilities: DocumentCapabilities = []

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(VideoPane(url: context.entry.url).id(context.entry.id))
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(VideoPane(url: context.entry.url).id(context.entry.id))
    }
}

@MainActor final class PlainTextDocumentPlugin: DocumentFormatPlugin {
    let id = "acdian.plaintext"
    let supportedExtensions: Set<String> = AppModel.textExtensions
    let role: DocumentRole = .plainText
    let capabilities: DocumentCapabilities = [.searchableContent]

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(
            BookScrollView(accent: context.model.accentColor, inset: 18, trailing: 6) {
                Text(context.model.text)
                    .font(.system(size: 13, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(28)
            }
            .id(context.entry.id)
        )
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(
            BookScrollView(accent: context.model.accentColor, inset: 18, trailing: 6) {
                Text(context.model.splitText)
                    .font(.system(size: 13, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(28)
            }
            .id(context.entry.id)
        )
    }
}
#endif
