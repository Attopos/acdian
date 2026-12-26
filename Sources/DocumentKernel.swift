import Foundation
import SwiftUI

enum DocumentRole: String, Equatable {
    case editor, reader, component, media, plainText, fallback
}

struct DocumentCapabilities: OptionSet {
    let rawValue: Int
    static let editableText = DocumentCapabilities(rawValue: 1 << 0)
    static let searchableContent = DocumentCapabilities(rawValue: 1 << 1)
    static let findInPage = DocumentCapabilities(rawValue: 1 << 2)
    static let comments = DocumentCapabilities(rawValue: 1 << 3)
    static let backlinks = DocumentCapabilities(rawValue: 1 << 4)
    static let referenceDrawer = DocumentCapabilities(rawValue: 1 << 5)
    static let hidesTabStrip = DocumentCapabilities(rawValue: 1 << 6)
    static let persistsReadingSession = DocumentCapabilities(rawValue: 1 << 7)
}

struct DocumentRenderContext {
    let entry: VaultEntry
    let model: AppModel
    let isSplit: Bool
    let pdfFindSignal: Int

    init(entry: VaultEntry, model: AppModel, isSplit: Bool, pdfFindSignal: Int = 0) {
        self.entry = entry
        self.model = model
        self.isSplit = isSplit
        self.pdfFindSignal = pdfFindSignal
    }
}

@MainActor protocol DocumentFormatPlugin: AnyObject {
    var id: String { get }
    var supportedExtensions: Set<String> { get }
    var role: DocumentRole { get }
    var capabilities: DocumentCapabilities { get }
    func canHandle(entry: VaultEntry) -> Bool
    func willOpen(entry: VaultEntry, fragment: String, model: AppModel)
    func didClose(relativePath: String, root: URL?, model: AppModel)
    func onAppBackgroundOrTerminate(root: URL?)
    func onRenameOrMove(from oldPath: String, to newPath: String, root: URL?)
    func onDelete(relativePath: String, root: URL?)
    func makePrimaryView(context: DocumentRenderContext) -> AnyView?
    func makeSplitView(context: DocumentRenderContext) -> AnyView?
}

extension DocumentFormatPlugin {
    func canHandle(entry: VaultEntry) -> Bool {
        supportedExtensions.contains(entry.ext.lowercased())
    }
    func willOpen(entry: VaultEntry, fragment: String, model: AppModel) {}
    func didClose(relativePath: String, root: URL?, model: AppModel) {}
    func onAppBackgroundOrTerminate(root: URL?) {}
    func onRenameOrMove(from oldPath: String, to newPath: String, root: URL?) {}
    func onDelete(relativePath: String, root: URL?) {}
    func makeSplitView(context: DocumentRenderContext) -> AnyView? { nil }
}

@MainActor final class DocumentKernel {
    static let shared = DocumentKernel()

    private struct Registration {
        let plugin: DocumentFormatPlugin
        let priority: Int
        let sequence: Int
    }

    private var registrations: [Registration] = []
    private var openPluginIDByPath: [String: String] = [:]
    private var nextSequence = 0
    private var defaultsRegistered = false
    var fallbackPrimaryView: ((DocumentRenderContext) -> AnyView)?
    var fallbackSplitView: ((DocumentRenderContext) -> AnyView)?

    init() {}

    func register(_ plugin: DocumentFormatPlugin, priority: Int = 0) {
        registrations.removeAll { $0.plugin.id == plugin.id }
        nextSequence += 1
        registrations.append(Registration(plugin: plugin, priority: priority, sequence: nextSequence))
        registrations.sort {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.sequence > $1.sequence
        }
    }

    func unregister(id: String) {
        registrations.removeAll { $0.plugin.id == id }
        openPluginIDByPath = openPluginIDByPath.filter { $0.value != id }
    }

    func plugin(for entry: VaultEntry) -> DocumentFormatPlugin? {
        let ext = entry.ext.lowercased()
        for item in registrations {
            if item.plugin.supportedExtensions.isEmpty || item.plugin.supportedExtensions.contains(ext) {
                if item.plugin.canHandle(entry: entry) {
                    return item.plugin
                }
            }
        }
        return nil
    }

    func plugin(forExtension ext: String) -> DocumentFormatPlugin? {
        let lower = ext.lowercased()
        for item in registrations where item.plugin.supportedExtensions.contains(lower) {
            return item.plugin
        }
        return nil
    }

    func capabilities(for entry: VaultEntry?) -> DocumentCapabilities {
        guard let entry else { return [] }
        return plugin(for: entry)?.capabilities ?? []
    }

    func primaryView(for entry: VaultEntry, model: AppModel, pdfFindSignal: Int = 0) -> AnyView {
        let context = DocumentRenderContext(entry: entry, model: model, isSplit: false, pdfFindSignal: pdfFindSignal)
        if let matched = plugin(for: entry)?.makePrimaryView(context: context) {
            return matched
        }
        if let customFallback = fallbackPrimaryView {
            return customFallback(context)
        }
        return AnyView(defaultFallbackView(entry: entry, model: model))
    }

    func splitView(for entry: VaultEntry, model: AppModel, pdfFindSignal: Int = 0) -> AnyView {
        let context = DocumentRenderContext(entry: entry, model: model, isSplit: true, pdfFindSignal: pdfFindSignal)
        if let matched = plugin(for: entry) {
            if let split = matched.makeSplitView(context: context) {
                return split
            }
            if let primary = matched.makePrimaryView(context: context) {
                return primary
            }
        }
        if let customFallback = fallbackSplitView {
            return customFallback(context)
        }
        return AnyView(defaultFallbackView(entry: entry, model: model))
    }

    func notifyWillOpen(entry: VaultEntry, fragment: String, model: AppModel) {
        if let target = plugin(for: entry) {
            openPluginIDByPath[entry.relativePath] = target.id
            target.willOpen(entry: entry, fragment: fragment, model: model)
        }
    }

    func notifyDidClose(relativePath: String, root: URL?, model: AppModel) {
        if let openedID = openPluginIDByPath.removeValue(forKey: relativePath),
           let target = registrations.first(where: { $0.plugin.id == openedID })?.plugin {
            target.didClose(relativePath: relativePath, root: root, model: model)
            return
        }
        let url = root?.appendingPathComponent(relativePath) ?? URL(fileURLWithPath: relativePath)
        let name = (relativePath as NSString).lastPathComponent
        let synthetic = VaultEntry(relativePath: relativePath, url: url, name: name, isDirectory: false, children: nil, modified: nil, size: 0)
        if let target = plugin(for: synthetic) {
            target.didClose(relativePath: relativePath, root: root, model: model)
        }
    }

    func notifyAppBackgroundOrTerminate(root: URL?) {
        for item in registrations {
            item.plugin.onAppBackgroundOrTerminate(root: root)
        }
    }

    func notifyRenameOrMove(from oldPath: String, to newPath: String, root: URL?) {
        if oldPath != newPath {
            let oldPrefix = oldPath + "/"
            var updated: [String: String] = [:]
            updated.reserveCapacity(openPluginIDByPath.count)
            for (path, pluginID) in openPluginIDByPath {
                if path == oldPath {
                    updated[newPath] = pluginID
                } else if path.hasPrefix(oldPrefix) {
                    updated[newPath + path.dropFirst(oldPath.count)] = pluginID
                } else {
                    updated[path] = pluginID
                }
            }
            openPluginIDByPath = updated
        }
        for item in registrations {
            item.plugin.onRenameOrMove(from: oldPath, to: newPath, root: root)
        }
    }

    func notifyDelete(relativePath: String, root: URL?) {
        let prefix = relativePath + "/"
        openPluginIDByPath = openPluginIDByPath.filter { $0.key != relativePath && !$0.key.hasPrefix(prefix) }
        for item in registrations {
            item.plugin.onDelete(relativePath: relativePath, root: root)
        }
    }

    static func registerPlatformDefaults() {
        guard !shared.defaultsRegistered else { return }
        shared.defaultsRegistered = true
        registerDefaultPlugins(in: shared)
    }

    private func defaultFallbackView(entry: VaultEntry, model: AppModel) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "doc")
                .font(.system(size: 40, weight: .ultraLight))
                .foregroundStyle(Color.acPink)
            Text(entry.name)
                .font(.title3)
            Button {
                model.services.open(entry.url)
            } label: {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 34, height: 34)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.65), lineWidth: 1.2))
                    .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth: 1.2))
            .help(model.localized("打开文件"))
            .accessibilityLabel(model.localized("打开文件"))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
