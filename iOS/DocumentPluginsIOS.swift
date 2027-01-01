#if os(iOS)
import Foundation
import SwiftUI

@MainActor func registerDefaultPlugins(in kernel: DocumentKernel) {
    kernel.register(MarkdownDocumentPluginIOS(), priority: 10)
    kernel.register(ComponentDocumentPluginIOS(), priority: 10)
    kernel.register(EPUBDocumentPluginIOS(), priority: 10)
    kernel.register(PDFDocumentPluginIOS(), priority: 10)
    kernel.register(ImageDocumentPluginIOS(), priority: 10)
    kernel.register(VideoDocumentPluginIOS(), priority: 10)
    kernel.register(PlainTextDocumentPluginIOS(), priority: 5)
    kernel.fallbackPrimaryView = { context in
        AnyView(AttachmentPreview(file: context.entry, model: context.model, pdfFindSignal: context.pdfFindSignal))
    }
    kernel.fallbackSplitView = { context in
        AnyView(AttachmentPreview(file: context.entry, model: context.model, pdfFindSignal: context.pdfFindSignal))
    }
}

@MainActor final class MarkdownDocumentPluginIOS: DocumentFormatPlugin {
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
        AnyView(EditorWebView(model: context.model))
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(EditorWebView(model: context.model, host: .split))
    }
}

@MainActor final class ComponentDocumentPluginIOS: DocumentFormatPlugin {
    let id = "acdian.component"
    let supportedExtensions: Set<String> = [ComponentStore.fileExtension]
    let role: DocumentRole = .component
    let capabilities: DocumentCapabilities = [.findInPage]

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        let component = ComponentStore.read(context.entry.url)?.component
        switch component {
        case .roadmap:
            return AnyView(EditableRoadmap(model: context.model, file: context.entry).id(context.entry.id))
        case .workspace:
            return AnyView(EditableWorkspace(model: context.model, file: context.entry).id(context.entry.id))
        case .cardIndex, .none:
            return AnyView(EditableCardIndex(model: context.model, file: context.entry))
        }
    }
}

@MainActor final class EPUBDocumentPluginIOS: DocumentFormatPlugin {
    let id = "acdian.epub"
    let supportedExtensions: Set<String> = ["epub"]
    let role: DocumentRole = .reader
    let capabilities: DocumentCapabilities = [
        .findInPage,
        .hidesTabStrip,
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
        AnyView(IOSEPUBReaderScreen(url: context.entry.url, relativePath: context.entry.relativePath, model: context.model).id(context.entry.id))
    }
}

@MainActor final class PDFDocumentPluginIOS: DocumentFormatPlugin {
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
        AnyView(AttachmentPreview(file: context.entry, model: context.model, pdfFindSignal: context.pdfFindSignal))
    }

    func makeSplitView(context: DocumentRenderContext) -> AnyView? {
        AnyView(AttachmentPreview(file: context.entry, model: context.model, isSplit: true))
    }
}

@MainActor final class ImageDocumentPluginIOS: DocumentFormatPlugin {
    let id = "acdian.image"
    let supportedExtensions: Set<String> = MediaKinds.images
    let role: DocumentRole = .media
    let capabilities: DocumentCapabilities = []

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(AttachmentPreview(file: context.entry, model: context.model, pdfFindSignal: context.pdfFindSignal))
    }
}

@MainActor final class VideoDocumentPluginIOS: DocumentFormatPlugin {
    let id = "acdian.video"
    let supportedExtensions: Set<String> = MediaKinds.videos
    let role: DocumentRole = .media
    let capabilities: DocumentCapabilities = []

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(AttachmentPreview(file: context.entry, model: context.model, pdfFindSignal: context.pdfFindSignal))
    }
}

@MainActor final class PlainTextDocumentPluginIOS: DocumentFormatPlugin {
    let id = "acdian.plaintext"
    let supportedExtensions: Set<String> = AppModel.textExtensions
    let role: DocumentRole = .plainText
    let capabilities: DocumentCapabilities = [.searchableContent]

    func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
        AnyView(AttachmentPreview(file: context.entry, model: context.model, pdfFindSignal: context.pdfFindSignal))
    }
}
#endif
