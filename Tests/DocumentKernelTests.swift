import Foundation
import SwiftUI

@main
struct DocumentKernelTests {
    @MainActor final class MockPlugin: DocumentFormatPlugin {
        let id: String
        let supportedExtensions: Set<String>
        let role: DocumentRole
        let capabilities: DocumentCapabilities
        var canHandlePredicate: (VaultEntry) -> Bool = { _ in true }
        var willOpenLog: [(String, String)] = []
        var didCloseLog: [String] = []
        var backgroundCount = 0
        var renameLog: [(String, String)] = []
        var deleteLog: [String] = []

        init(
            id: String,
            extensions: Set<String>,
            role: DocumentRole = .reader,
            capabilities: DocumentCapabilities = [.findInPage]
        ) {
            self.id = id
            self.supportedExtensions = extensions
            self.role = role
            self.capabilities = capabilities
        }

        func canHandle(entry: VaultEntry) -> Bool {
            canHandlePredicate(entry)
        }

        func willOpen(entry: VaultEntry, fragment: String, model: AppModel) {
            willOpenLog.append((entry.relativePath, fragment))
        }

        func didClose(relativePath: String, root: URL?, model: AppModel) {
            didCloseLog.append(relativePath)
        }

        func onAppBackgroundOrTerminate(root: URL?) {
            backgroundCount += 1
        }

        func onRenameOrMove(from oldPath: String, to newPath: String, root: URL?) {
            renameLog.append((oldPath, newPath))
        }

        func onDelete(relativePath: String, root: URL?) {
            deleteLog.append(relativePath)
        }

        func makePrimaryView(context: DocumentRenderContext) -> AnyView? {
            AnyView(Text("Primary:\(id):\(context.entry.relativePath)"))
        }

        func makeSplitView(context: DocumentRenderContext) -> AnyView? {
            AnyView(Text("Split:\(id):\(context.entry.relativePath):\(context.pdfFindSignal)"))
        }
    }

    @MainActor static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("acdian-kernel-tests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        let root = base.standardizedFileURL.resolvingSymlinksInPath()
        let booksDir = root.appendingPathComponent(BookStore.folderPath, isDirectory: true)
        try fm.createDirectory(at: booksDir, withIntermediateDirectories: true)

        let suiteName = "acdian-kernel-tests-\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suiteName)!
        let testBookRel = "\(BookStore.folderPath)/KernelFlushTest.epub"
        let testBookID = "b1:kerneltest00000000000000000001"
        defer {
            BookStore.flushPendingProgress(sync: true)
            UserDefaults.standard.removeObject(forKey: "acdian.bookProgress.\(testBookID)")
            UserDefaults.standard.removeObject(forKey: "acdian.bookProgress.\(testBookRel)")
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
            try? fm.removeItem(at: base)
        }

        var checks = 0
        func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
            if try !condition() {
                throw NSError(domain: "DocumentKernelTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
            }
            checks += 1
        }

        let model = AppModel(loadInitialVault: false, preferences: prefs, pagesRoot: root)

        let kernel = DocumentKernel()
        let lowPlugin = MockPlugin(id: "mock.low", extensions: ["xyz"], role: .plainText, capabilities: [.editableText])
        let highPlugin = MockPlugin(id: "mock.high", extensions: ["xyz"], role: .reader, capabilities: [.findInPage, .hidesTabStrip])
        highPlugin.canHandlePredicate = { !$0.name.hasPrefix("skip-") }

        kernel.register(lowPlugin, priority: 1)
        kernel.register(highPlugin, priority: 10)

        let xyzURL = root.appendingPathComponent("sample.xyz")
        try Data("hello".utf8).write(to: xyzURL)
        let xyzEntry = VaultEntry(relativePath: "sample.xyz", url: xyzURL, name: "sample.xyz", isDirectory: false, children: nil, modified: Date(), size: 5)
        let skippedEntry = VaultEntry(relativePath: "skip-it.xyz", url: root.appendingPathComponent("skip-it.xyz"), name: "skip-it.xyz", isDirectory: false, children: nil, modified: Date(), size: 5)
        let unknownEntry = VaultEntry(relativePath: "archive.bin", url: root.appendingPathComponent("archive.bin"), name: "archive.bin", isDirectory: false, children: nil, modified: Date(), size: 3)

        try check(kernel.plugin(for: xyzEntry)?.id == "mock.high", "Higher priority plugin wins dispatch for matching extension")
        try check(kernel.plugin(for: skippedEntry)?.id == "mock.low", "canHandle predicate falls through to lower priority plugin")
        try check(kernel.plugin(forExtension: "XYZ")?.id == "mock.high", "Extension lookup is case-insensitive")
        try check(kernel.plugin(for: unknownEntry) == nil, "Unregistered extension returns nil plugin")

        let replacedHigh = MockPlugin(id: "mock.high", extensions: ["xyz"], role: .component, capabilities: [.searchableContent])
        kernel.register(replacedHigh, priority: 20)
        try check(kernel.plugin(for: xyzEntry)?.id == "mock.high" && kernel.capabilities(for: xyzEntry) == [.searchableContent], "Re-registering same plugin id replaces prior instance cleanly")
        try check(kernel.capabilities(for: nil).isEmpty, "Capabilities for nil entry is empty")

        let primaryView = kernel.primaryView(for: xyzEntry, model: model)
        let splitView = kernel.splitView(for: xyzEntry, model: model)
        let fallbackView = kernel.primaryView(for: unknownEntry, model: model)
        _ = (primaryView, splitView, fallbackView)
        checks += 1

        kernel.notifyWillOpen(entry: xyzEntry, fragment: "sec-1", model: model)
        kernel.notifyDidClose(relativePath: "sample.xyz", root: root, model: model)
        kernel.notifyRenameOrMove(from: "sample.xyz", to: "moved.xyz", root: root)
        kernel.notifyDelete(relativePath: "moved.xyz", root: root)
        kernel.notifyAppBackgroundOrTerminate(root: root)

        try check(replacedHigh.willOpenLog.count == 1 && replacedHigh.willOpenLog[0].0 == "sample.xyz" && replacedHigh.willOpenLog[0].1 == "sec-1", "notifyWillOpen reaches registered plugin")
        try check(replacedHigh.didCloseLog == ["sample.xyz"], "notifyDidClose reaches registered plugin")
        try check(replacedHigh.renameLog.count == 1 && replacedHigh.renameLog[0].0 == "sample.xyz" && replacedHigh.renameLog[0].1 == "moved.xyz", "notifyRenameOrMove reaches registered plugin")
        try check(replacedHigh.deleteLog == ["moved.xyz"], "notifyDelete reaches registered plugin")
        try check(replacedHigh.backgroundCount == 1 && lowPlugin.backgroundCount == 1, "notifyAppBackgroundOrTerminate broadcasts to all registered plugins")

        kernel.unregister(id: "mock.high")
        try check(kernel.plugin(for: xyzEntry)?.id == "mock.low", "Unregistering higher priority plugin falls back to remaining plugin")
        kernel.unregister(id: "mock.low")
        try check(kernel.plugin(forExtension: "xyz") == nil, "Unregistering last plugin clears extension dispatch")

        DocumentKernel.registerPlatformDefaults()
        let mdEntry = VaultEntry(relativePath: "Note.md", url: root.appendingPathComponent("Note.md"), name: "Note.md", isDirectory: false, children: nil, modified: Date(), size: 10)
        let epubEntry = VaultEntry(relativePath: testBookRel, url: root.appendingPathComponent(testBookRel), name: "KernelFlushTest.epub", isDirectory: false, children: nil, modified: Date(), size: 100)
        let pdfEntry = VaultEntry(relativePath: "Paper.pdf", url: root.appendingPathComponent("Paper.pdf"), name: "Paper.pdf", isDirectory: false, children: nil, modified: Date(), size: 100)
        let compEntry = VaultEntry(relativePath: "Map.acdian", url: root.appendingPathComponent("Map.acdian"), name: "Map.acdian", isDirectory: false, children: nil, modified: Date(), size: 100)

        let epubPlugin = DocumentKernel.shared.plugin(for: epubEntry)
        let epubCaps = DocumentKernel.shared.capabilities(for: epubEntry)
        let mdCaps = DocumentKernel.shared.capabilities(for: mdEntry)
        let pdfPlugin = DocumentKernel.shared.plugin(for: pdfEntry)
        let compPlugin = DocumentKernel.shared.plugin(for: compEntry)

        try check(epubPlugin?.role == .reader, "Platform defaults register EPUB plugin with reader role")
        try check(epubCaps.contains([.findInPage, .hidesTabStrip, .persistsReadingSession, .searchableContent]), "EPUB plugin exposes findInPage, hidesTabStrip, persistsReadingSession, searchableContent")
        try check(!epubCaps.contains(.editableText), "EPUB plugin does not claim editableText")
        try check(mdCaps.contains([.editableText, .findInPage, .comments, .backlinks, .referenceDrawer]), "Markdown plugin exposes full editor capabilities")
        try check(pdfPlugin != nil && DocumentKernel.shared.capabilities(for: pdfEntry).contains(.findInPage), "PDF plugin is registered and supports findInPage")
        try check(compPlugin?.role == .component, "Component plugin is registered for .acdian files")

        var pendingProg = BookReadingProgress(chapterIndex: 2, scrollFraction: 0.48, chapterCount: 8, lastReadAt: Date(timeIntervalSince1970: 1_700_100_000))
        pendingProg.bookID = testBookID
        pendingProg.fractionFallback = 0.48
        BookStore.saveProgress(pendingProg, for: testBookID, legacyRelativePath: testBookRel, root: root)
        DocumentKernel.shared.notifyAppBackgroundOrTerminate(root: root)

        let progressFile = booksDir.appendingPathComponent(".acdian-reading-progress.json")
        let flushedData = try Data(contentsOf: progressFile)
        let flushedMap = try JSONDecoder().decode([String: BookReadingProgress].self, from: flushedData)
        try check(abs((flushedMap[testBookID]?.fractionFallback ?? 0) - 0.48) < 0.0001, "notifyAppBackgroundOrTerminate flushes pending EPUB reading progress immediately")

        print("DocumentKernel: \(checks) checks passed")
    }
}
