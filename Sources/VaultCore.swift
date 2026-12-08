import Foundation
import CryptoKit

struct VaultEntry: Identifiable {
    var id: String { relativePath }
    let relativePath: String
    let url: URL
    let name: String
    let isDirectory: Bool
    let children: [VaultEntry]?
    let modified: Date?
    let size: Int
    let ext: String

    init(relativePath: String, url: URL, name: String, isDirectory: Bool, children: [VaultEntry]?, modified: Date?, size: Int) {
        self.relativePath = relativePath; self.url = url; self.name = name; self.isDirectory = isDirectory
        self.children = children; self.modified = modified; self.size = size
        ext = url.pathExtension.lowercased()
    }
}

enum VaultCoreError: LocalizedError {
    case notDirectory(URL)
    case invalidUTF8(URL)
    case conflict(URL)
    case unsafeLocation(URL)
    case invalidMove(URL)
    case nameTaken(URL)

    var errorDescription: String? {
        switch self {
        case .notDirectory(let url):
            return "无法打开文件夹：\(url.lastPathComponent)"
        case .invalidUTF8(let url):
            return "“\(url.lastPathComponent)”不是 UTF-8 文本，无法安全编辑。"
        case .conflict(let url):
            return "“\(url.lastPathComponent)”已被其他应用修改。请重新载入后再保存，避免覆盖外部修改。"
        case .unsafeLocation(let url):
            return "“\(url.lastPathComponent)”指向页面存储位置以外，已停止读取或保存。"
        case .invalidMove(let url):
            return "无法把“\(url.lastPathComponent)”移动到它自己里面。"
        case .nameTaken(let url):
            return "已经有名为“\(url.lastPathComponent)”的项目，请换一个名称。"
        }
    }
}

struct VaultIndex {
    let root: URL
    let entries: [VaultEntry]
    let files: [VaultEntry]

    private let byPath: [String: VaultEntry]
    private let byFoldedPath: [String: [VaultEntry]]
    private let byBasename: [String: [VaultEntry]]

    init(root: URL) throws {
        let canonicalRoot = root.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard canonicalRoot.isFileURL,
              FileManager.default.fileExists(atPath: canonicalRoot.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw VaultCoreError.notDirectory(root)
        }
        var collected: [VaultEntry] = []
        let order = PageOrganizer.loadOrder(root: canonicalRoot)
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
            .contentModificationDateKey, .fileSizeKey
        ]

        func scan(_ directory: URL, prefix: String) throws -> [VaultEntry] {
            let children = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys), options: []
            )
            var result: [VaultEntry] = []
            for child in children {
                let name = child.lastPathComponent
                if let logical = CloudFiles.logicalName(ofPlaceholder: name), !logical.hasPrefix(".") {
                    let real = directory.appendingPathComponent(logical)
                    guard !FileManager.default.fileExists(atPath: real.path), let info = try? child.resourceValues(forKeys: keys), info.isRegularFile == true else { continue }
                    let entry = VaultEntry(relativePath: prefix.isEmpty ? logical : "\(prefix)/\(logical)", url: real, name: logical,
                                           isDirectory: false, children: nil, modified: info.contentModificationDate, size: 0)
                    result.append(entry); collected.append(entry)
                    continue
                }
                guard !name.hasPrefix(".") else { continue }
                let physical = child.standardizedFileURL.resolvingSymlinksInPath()
                guard Self.contains(physical, in: canonicalRoot) else { continue }
                guard let info = try? child.resourceValues(forKeys: keys),
                      let targetInfo = try? physical.resourceValues(forKeys: keys) else { continue }
                let relativePath = prefix.isEmpty ? name : "\(prefix)/\(name)"
                if targetInfo.isDirectory == true {
                    guard info.isSymbolicLink != true else { continue }
                    let descendants = (try? scan(child, prefix: relativePath)) ?? []
                    result.append(VaultEntry(
                        relativePath: relativePath, url: child, name: name,
                        isDirectory: true, children: descendants,
                        modified: targetInfo.contentModificationDate, size: 0
                    ))
                } else if targetInfo.isRegularFile == true {
                    let entry = VaultEntry(
                        relativePath: relativePath, url: child, name: name,
                        isDirectory: false, children: nil,
                        modified: targetInfo.contentModificationDate, size: targetInfo.fileSize ?? 0
                    )
                    result.append(entry)
                    collected.append(entry)
                }
            }
            return PageOrganizer.arrange(result.sorted(by: PageOrganizer.defaultOrder), names: order[prefix], name: \.name)
        }

        let scanned = try scan(canonicalRoot, prefix: "")
        self.init(canonicalRoot: canonicalRoot, entries: scanned, files: collected)
    }

    private init(canonicalRoot: URL, entries: [VaultEntry], files collected: [VaultEntry]) {
        root = canonicalRoot
        self.entries = entries
        files = collected.sorted {
            $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
        }
        byPath = Dictionary(files.map { (Self.key($0.relativePath), $0) }, uniquingKeysWith: { first, _ in first })
        byFoldedPath = Dictionary(grouping: files, by: { Self.foldedKey($0.relativePath) })
        byBasename = Dictionary(grouping: files, by: { Self.foldedKey($0.name) })
    }

    private init(root: URL, entries: [VaultEntry], files: [VaultEntry], byPath: [String: VaultEntry],
                 byFoldedPath: [String: [VaultEntry]], byBasename: [String: [VaultEntry]]) {
        self.root = root; self.entries = entries; self.files = files
        self.byPath = byPath; self.byFoldedPath = byFoldedPath; self.byBasename = byBasename
    }

    private func updating(entries: [VaultEntry], removing gone: (VaultEntry) -> Bool = { _ in false }, adding added: [VaultEntry] = []) -> VaultIndex {
        var byPath = self.byPath, byFoldedPath = self.byFoldedPath, byBasename = self.byBasename
        func drop(_ file: VaultEntry, from table: inout [String: [VaultEntry]], key: String) {
            guard var list = table[key] else { return }
            list.removeAll { $0.relativePath == file.relativePath }
            table[key] = list.isEmpty ? nil : list
        }
        let replaced = added.compactMap { byPath[Self.key($0.relativePath)]?.relativePath }
        var kept: [VaultEntry] = []
        kept.reserveCapacity(files.count + added.count)
        for file in files {
            guard gone(file) || (!replaced.isEmpty && replaced.contains { $0.utf8.elementsEqual(file.relativePath.utf8) }) else { kept.append(file); continue }
            let key = Self.key(file.relativePath)
            if byPath[key]?.relativePath == file.relativePath { byPath[key] = nil }
            drop(file, from: &byFoldedPath, key: Self.foldedKey(file.relativePath))
            drop(file, from: &byBasename, key: Self.foldedKey(file.name))
        }
        func before(_ a: VaultEntry, _ b: VaultEntry) -> Bool { a.relativePath.localizedStandardCompare(b.relativePath) == .orderedAscending }
        var merged: [VaultEntry] = []
        merged.reserveCapacity(kept.count + added.count)
        var next = 0
        for file in added.sorted(by: before) {
            var low = next, high = kept.count
            if low < high, before(kept[low], file) {
                low += 1
                while low < high { let middle = (low + high) / 2; if before(kept[middle], file) { low = middle + 1 } else { high = middle } }
            }
            merged.append(contentsOf: kept[next..<low]); merged.append(file); next = low
            let key = Self.key(file.relativePath)
            if byPath[key] == nil { byPath[key] = file }
            byFoldedPath[Self.foldedKey(file.relativePath), default: []].append(file)
            byBasename[Self.foldedKey(file.name), default: []].append(file)
        }
        merged.append(contentsOf: kept[next...])
        return VaultIndex(root: root, entries: entries, files: merged, byPath: byPath, byFoldedPath: byFoldedPath, byBasename: byBasename)
    }

    func addingTopLevelFile(_ file: VaultEntry) -> VaultIndex { addingFile(file) }

    func addingFile(_ file: VaultEntry) -> VaultIndex {
        let parentPath = (file.relativePath as NSString).deletingLastPathComponent
        let order = PageOrganizer.loadOrder(root: root)[parentPath]
        func place(_ list: [VaultEntry]) -> [VaultEntry] {
            PageOrganizer.arrange((list.filter { $0.relativePath != file.relativePath } + [file]).sorted(by: PageOrganizer.defaultOrder), names: order, name: \.name)
        }
        func insert(_ list: [VaultEntry]) -> [VaultEntry] {
            list.map { entry in
                guard entry.isDirectory, entry.relativePath == parentPath || parentPath.hasPrefix(entry.relativePath + "/") else { return entry }
                let children = entry.relativePath == parentPath ? place(entry.children ?? []) : insert(entry.children ?? [])
                return VaultEntry(relativePath: entry.relativePath, url: entry.url, name: entry.name, isDirectory: true,
                                  children: children, modified: entry.modified, size: entry.size)
            }
        }
        return updating(entries: parentPath.isEmpty ? place(entries) : insert(entries), adding: [file])
    }

    func addingFolder(_ relativePath: String) -> VaultIndex {
        let parentPath = (relativePath as NSString).deletingLastPathComponent
        let order = PageOrganizer.loadOrder(root: root)[parentPath]
        let folder = VaultEntry(relativePath: relativePath, url: root.appendingPathComponent(relativePath, isDirectory: true),
                                name: (relativePath as NSString).lastPathComponent, isDirectory: true, children: [], modified: Date(), size: 0)
        func place(_ list: [VaultEntry]) -> [VaultEntry] {
            PageOrganizer.arrange((list.filter { $0.relativePath != relativePath } + [folder]).sorted(by: PageOrganizer.defaultOrder), names: order, name: \.name)
        }
        func insert(_ list: [VaultEntry]) -> [VaultEntry] {
            list.map { entry in
                guard entry.isDirectory, entry.relativePath == parentPath || parentPath.hasPrefix(entry.relativePath + "/") else { return entry }
                let children = entry.relativePath == parentPath ? place(entry.children ?? []) : insert(entry.children ?? [])
                return VaultEntry(relativePath: entry.relativePath, url: entry.url, name: entry.name, isDirectory: true,
                                  children: children, modified: entry.modified, size: entry.size)
            }
        }
        return updating(entries: parentPath.isEmpty ? place(entries) : insert(entries))
    }

    func moving(_ old: String, to new: String) -> VaultIndex {
        guard let entry = Self.find(old, in: entries) else { return self }
        if old == new { return reordering(old) }
        func remap(_ item: VaultEntry) -> VaultEntry {
            let path = new + item.relativePath.dropFirst(old.count)
            return VaultEntry(relativePath: path, url: root.appendingPathComponent(path, isDirectory: item.isDirectory),
                              name: (path as NSString).lastPathComponent, isDirectory: item.isDirectory,
                              children: item.children?.map(remap), modified: item.modified, size: item.size)
        }
        let moved = remap(entry)
        var movedFiles: [VaultEntry] = []
        func collect(_ item: VaultEntry) { if item.isDirectory { item.children?.forEach(collect) } else { movedFiles.append(item) } }
        collect(moved)
        let remaining = removing(old)
        let parentPath = (new as NSString).deletingLastPathComponent
        let order = PageOrganizer.loadOrder(root: root)
        func place(_ list: [VaultEntry]) -> [VaultEntry] {
            PageOrganizer.arrange((list.filter { $0.relativePath != new } + [moved]).sorted(by: PageOrganizer.defaultOrder), names: order[parentPath], name: \.name)
        }
        func insert(_ list: [VaultEntry]) -> [VaultEntry] {
            list.map { item in
                guard item.isDirectory, item.relativePath == parentPath || parentPath.hasPrefix(item.relativePath + "/") else { return item }
                let children = item.relativePath == parentPath ? place(item.children ?? []) : insert(item.children ?? [])
                return VaultEntry(relativePath: item.relativePath, url: item.url, name: item.name, isDirectory: true,
                                  children: children, modified: item.modified, size: item.size)
            }
        }
        return remaining.updating(entries: parentPath.isEmpty ? place(remaining.entries) : insert(remaining.entries), adding: movedFiles)
    }
    func reordering(_ path: String) -> VaultIndex {
        let parentPath = (path as NSString).deletingLastPathComponent
        let order = PageOrganizer.loadOrder(root: root)[parentPath]
        func place(_ list: [VaultEntry]) -> [VaultEntry] { PageOrganizer.arrange(list.sorted(by: PageOrganizer.defaultOrder), names: order, name: \.name) }
        func insert(_ list: [VaultEntry]) -> [VaultEntry] {
            list.map { item in
                guard item.isDirectory, item.relativePath == parentPath || parentPath.hasPrefix(item.relativePath + "/") else { return item }
                let children = item.relativePath == parentPath ? place(item.children ?? []) : insert(item.children ?? [])
                return VaultEntry(relativePath: item.relativePath, url: item.url, name: item.name, isDirectory: true,
                                  children: children, modified: item.modified, size: item.size)
            }
        }
        return VaultIndex(root: root, entries: parentPath.isEmpty ? place(entries) : insert(entries), files: files,
                          byPath: byPath, byFoldedPath: byFoldedPath, byBasename: byBasename)
    }
    private static func find(_ path: String, in list: [VaultEntry]) -> VaultEntry? {
        for item in list {
            if item.relativePath == path { return item }
            if item.isDirectory, path.hasPrefix(item.relativePath + "/"), let found = find(path, in: item.children ?? []) { return found }
        }
        return nil
    }

    func renaming(_ old: String, to new: String) -> VaultIndex {
        guard old != new else { return self }
        func moved(_ path: String) -> String? { path == old ? new : path.hasPrefix(old + "/") ? new + path.dropFirst(old.count) : nil }
        func remap(_ entry: VaultEntry) -> VaultEntry {
            let path = moved(entry.relativePath) ?? entry.relativePath
            guard path != entry.relativePath || entry.isDirectory else { return entry }
            let inside = entry.relativePath == old || old.hasPrefix(entry.relativePath + "/") || moved(entry.relativePath) != nil
            return VaultEntry(relativePath: path, url: path == entry.relativePath ? entry.url : root.appendingPathComponent(path, isDirectory: entry.isDirectory),
                              name: (path as NSString).lastPathComponent, isDirectory: entry.isDirectory,
                              children: inside ? arranged(entry.children ?? [], folder: path) : entry.children, modified: entry.modified, size: entry.size)
        }
        let order = PageOrganizer.loadOrder(root: root)
        let parent = (new as NSString).deletingLastPathComponent
        func arranged(_ list: [VaultEntry], folder: String) -> [VaultEntry] {
            let mapped = list.map(remap)
            return folder == parent ? PageOrganizer.arrange(mapped.sorted(by: PageOrganizer.defaultOrder), names: order[folder], name: \.name) : mapped
        }
        let renamedFiles = files.compactMap { file -> VaultEntry? in
            guard let path = moved(file.relativePath) else { return nil }
            return VaultEntry(relativePath: path, url: root.appendingPathComponent(path), name: (path as NSString).lastPathComponent,
                              isDirectory: false, children: nil, modified: file.modified, size: file.size)
        }
        return updating(entries: arranged(entries, folder: ""), removing: { moved($0.relativePath) != nil }, adding: renamedFiles)
    }

    func removing(_ path: String) -> VaultIndex {
        let relativePath = Self.find(path, in: entries)?.relativePath ?? path
        func gone(_ path: String) -> Bool { path.utf8.starts(with: relativePath.utf8) && (path.utf8.count == relativePath.utf8.count || path.utf8.dropFirst(relativePath.utf8.count).first == UInt8(ascii: "/")) }
        func prune(_ list: [VaultEntry]) -> [VaultEntry] {
            list.filter { !gone($0.relativePath) }.map { entry in
                guard entry.isDirectory, relativePath.hasPrefix(entry.relativePath + "/") else { return entry }
                return VaultEntry(relativePath: entry.relativePath, url: entry.url, name: entry.name, isDirectory: true,
                                  children: prune(entry.children ?? []), modified: entry.modified, size: entry.size)
            }
        }
        return updating(entries: prune(entries), removing: { gone($0.relativePath) })
    }

    func resolve(_ rawTarget: String, from currentPath: String) -> URL? {
        locate(rawTarget, from: currentPath, secureURL)
    }

    func resolvedEntry(_ rawTarget: String, from currentPath: String) -> VaultEntry? {
        locate(rawTarget, from: currentPath) { $0 }
    }

    private func locate<T>(_ rawTarget: String, from currentPath: String, _ accept: (VaultEntry) -> T?) -> T? {
        var target = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        if target.hasPrefix("![["), target.hasSuffix("]]") {
            target = String(target.dropFirst(3).dropLast(2))
        } else if target.hasPrefix("[["), target.hasSuffix("]]") {
            target = String(target.dropFirst(2).dropLast(2))
        }
        if target.hasPrefix("<"), target.hasSuffix(">") {
            target = String(target.dropFirst().dropLast())
        }
        target = String(target.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)[0])
        target = String(target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
        let encodedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decoded = encodedTarget.removingPercentEncoding else { return nil }
        target = decoded
        guard !target.contains("\0") else { return nil }

        if target.isEmpty {
            guard let current = Self.normalizedPath(currentPath, base: []) else { return nil }
            return lookup(current, accept)
        }
        if target.lowercased().hasPrefix("file:") {
            guard let url = URL(string: encodedTarget), url.isFileURL,
                  Self.contains(url.standardizedFileURL.resolvingSymlinksInPath(), in: root),
                  let file = files.first(where: {
                      $0.url.standardizedFileURL.resolvingSymlinksInPath() == url.standardizedFileURL.resolvingSymlinksInPath()
                  }) else { return nil }
            return accept(file)
        }
        guard !target.hasPrefix("//"),
              target.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) == nil else { return nil }

        guard let current = Self.normalizedPath(currentPath, base: []) else { return nil }
        let currentDirectory = current.split(separator: "/").dropLast().map(String.init)
        let isRooted = target.hasPrefix("/")
        let usesTraversal = target.split(separator: "/").contains("..")
        let base = isRooted ? [] : currentDirectory
        guard let relative = Self.normalizedPath(target, base: base) else { return nil }
        var paths = [relative]
        if !isRooted && !usesTraversal,
           let rooted = Self.normalizedPath(target, base: []), !paths.contains(rooted) {
            paths.append(rooted)
        }
        for path in paths {
            if let found = lookupWithMarkdownExtension(path, accept) { return found }
        }

        guard !target.contains("/") else { return nil }
        for name in [target, target + ".md", target + ".markdown"] {
            if let candidates = byBasename[Self.foldedKey(name)] {
                guard candidates.count == 1 else { return nil }
                return accept(candidates[0])
            }
        }
        if !rawTarget.contains("#"), let caret = target.firstIndex(of: "^"), caret > target.startIndex {
            return locate(String(target[..<caret]), from: currentPath, accept)
        }
        return nil
    }

    func missingMarkdownPath(for rawTarget: String, from currentPath: String) -> String? {
        guard resolvedEntry(rawTarget, from: currentPath) == nil else { return nil }
        var target = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        if target.hasPrefix("![["), target.hasSuffix("]]") { target = String(target.dropFirst(3).dropLast(2)) }
        else if target.hasPrefix("[["), target.hasSuffix("]]") { target = String(target.dropFirst(2).dropLast(2)) }
        if target.hasPrefix("<"), target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
        target = String(target.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)[0])
        target = String(target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
        if let caret = target.firstIndex(of: "^"), caret > target.startIndex { target = String(target[..<caret]) }
        let encoded = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decoded = encoded.removingPercentEncoding else { return nil }
        target = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, !target.contains("\0"), !target.hasPrefix("//"),
              !target.lowercased().hasPrefix("file:"),
              target.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) == nil else { return nil }
        if !target.contains("/") {
            for name in [target, target + ".md", target + ".markdown"] {
                if (byBasename[Self.foldedKey(name)]?.count ?? 0) > 1 { return nil }
            }
        }
        let ext = (target as NSString).pathExtension.lowercased()
        guard ext.isEmpty || ext == "md" || ext == "markdown" else { return nil }
        let isRooted = target.hasPrefix("/")
        let cleanCurrent = (currentPath as NSString).lastPathComponent.hasPrefix(".") ? "" : currentPath
        let base: [String]
        if isRooted || cleanCurrent.isEmpty {
            base = []
        } else {
            guard let normCurrent = Self.normalizedPath(cleanCurrent, base: []) else { return nil }
            base = normCurrent.split(separator: "/").dropLast().map(String.init)
        }
        guard var normalized = Self.normalizedPath(target, base: base), !normalized.isEmpty else { return nil }
        let parts = normalized.split(separator: "/").map(String.init)
        guard !parts.isEmpty, !parts.contains(where: { $0.hasPrefix(".") || $0.contains(":") || $0.contains("\\") || $0.utf8.count > 240 }) else { return nil }
        if ext.isEmpty { normalized += ".md" }
        guard lookup(normalized, { $0 }) == nil else { return nil }
        return normalized
    }

    private func lookupWithMarkdownExtension<T>(_ path: String, _ accept: (VaultEntry) -> T?) -> T? {
        for candidate in [path, path + ".md", path + ".markdown"] {
            if let found = lookup(candidate, accept) { return found }
        }
        return nil
    }

    private func lookup<T>(_ path: String, _ accept: (VaultEntry) -> T?) -> T? {
        if let exact = byPath[Self.key(path)] { return accept(exact) }
        if let matches = byFoldedPath[Self.foldedKey(path)], matches.count == 1 {
            return accept(matches[0])
        }
        return nil
    }

    private func secureURL(_ entry: VaultEntry) -> URL? {
        #if !os(macOS)
        return entry.url
        #else
        if access(CloudFiles.placeholder(of: entry.url).path, F_OK) == 0, !FileManager.default.fileExists(atPath: entry.url.path) { return entry.url }
        let physical = entry.url.standardizedFileURL.resolvingSymlinksInPath()
        guard Self.contains(physical, in: root),
              (try? physical.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return entry.url
        #endif
    }

    static func contains(_ url: URL, in root: URL) -> Bool {
        let rootParts = root.pathComponents.map(key)
        let fileParts = url.pathComponents.map(key)
        return fileParts.count > rootParts.count && Array(fileParts.prefix(rootParts.count)) == rootParts
    }

    private static func key(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
    }

    private static let posix = Locale(identifier: "en_US_POSIX")
    private static func foldedKey(_ value: String) -> String {
        key(value).folding(options: [.caseInsensitive], locale: posix)
    }

    private static func normalizedPath(_ value: String, base: [String]) -> String? {
        var parts = value.hasPrefix("/") ? [] : base
        for part in value.split(separator: "/", omittingEmptySubsequences: true).map(String.init) {
            if part == "." { continue }
            if part == ".." {
                guard !parts.isEmpty else { return nil }
                parts.removeLast()
            } else {
                parts.append(part)
            }
        }
        return parts.joined(separator: "/")
    }
}

#if !os(macOS)
struct VaultListing {
    let relativePath: String
    let isDirectory: Bool
    let modified: Date?
    let size: Int
}

extension VaultIndex {
    init(root: URL, listing: [VaultListing]) {
        final class Folder { var folders: [String: Folder] = [:]; var files: [VaultListing] = []; var modified: Date? }
        let canonicalRoot = root.standardizedFileURL.resolvingSymlinksInPath()
        let order = PageOrganizer.loadOrder(root: canonicalRoot)
        let top = Folder()
        func folder(_ parts: ArraySlice<String>) -> Folder {
            parts.reduce(top) { current, name in
                if let existing = current.folders[name] { return existing }
                let made = Folder(); current.folders[name] = made; return made
            }
        }
        for item in listing {
            let parts = item.relativePath.split(separator: "/").map(String.init)
            guard !parts.isEmpty else { continue }
            if item.isDirectory { folder(parts[...]).modified = item.modified }
            else { folder(parts.dropLast()).files.append(item) }
        }
        var collected: [VaultEntry] = []
        func entries(of current: Folder, prefix: String) -> [VaultEntry] {
            var result = current.folders.map { name, child -> VaultEntry in
                let path = prefix.isEmpty ? name : prefix + "/" + name
                return VaultEntry(relativePath: path, url: canonicalRoot.appendingPathComponent(path, isDirectory: true), name: name,
                                  isDirectory: true, children: entries(of: child, prefix: path), modified: child.modified, size: 0)
            }
            for item in current.files {
                let entry = VaultEntry(relativePath: item.relativePath, url: canonicalRoot.appendingPathComponent(item.relativePath),
                                       name: (item.relativePath as NSString).lastPathComponent, isDirectory: false, children: nil,
                                       modified: item.modified, size: item.size)
                result.append(entry); collected.append(entry)
            }
            return PageOrganizer.arrange(result.sorted(by: PageOrganizer.defaultOrder), names: order[prefix], name: \.name)
        }
        let scanned = entries(of: top, prefix: "")
        self.init(canonicalRoot: canonicalRoot, entries: scanned, files: collected)
    }
}
#endif

struct FileStamp: Equatable {
    let modified: Date?
    let size: Int

    init(modified: Date?, size: Int) {
        self.modified = modified
        self.size = size
    }

    init(_ entry: VaultEntry) {
        self.init(modified: entry.modified, size: entry.size)
    }

    init?(of url: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.standardizedFileURL.resolvingSymlinksInPath().path) else { return nil }
        self.init(modified: attributes[.modificationDate] as? Date, size: (attributes[.size] as? NSNumber)?.intValue ?? 0)
    }
}

enum PageMerge {
    struct Outcome { let text: String; let clean: Bool }
    static var deviceName: String {
        #if os(macOS)
        return Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        #else
        return ProcessInfo.processInfo.hostName
        #endif
    }
    private static func survivors(_ old: [String], _ new: [String]) -> [Int?] {
        let changes = new.difference(from: old)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in changes {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var result = [Int?](repeating: nil, count: old.count), next = 0
        for index in old.indices where !removed.contains(index) {
            while inserted.contains(next) { next += 1 }
            result[index] = next; next += 1
        }
        return result
    }
    private static func lineByLine(_ was: [String], _ a: [String], _ c: [String]) -> [String]? {
        guard a.count == was.count, c.count == was.count else { return nil }
        var result: [String] = []
        for index in was.indices {
            if a[index] == was[index] { result.append(c[index]) }
            else if c[index] == was[index] || a[index] == c[index] { result.append(a[index]) }
            else { return nil }
        }
        return result
    }
    static func merge(base: String, local: String, disk: String, localName: String, diskName: String) -> Outcome {
        if local == disk || disk == base { return Outcome(text: local, clean: true) }
        if local == base { return Outcome(text: disk, clean: true) }
        let original = base.components(separatedBy: "\n"), mine = local.components(separatedBy: "\n"), theirs = disk.components(separatedBy: "\n")
        let inMine = survivors(original, mine), inTheirs = survivors(original, theirs)
        var output: [String] = [], clean = true, b = 0, m = 0, t = 0
        func emitConflict(_ a: ArraySlice<String>, _ c: ArraySlice<String>) {
            clean = false
            func block(_ lines: ArraySlice<String>, _ name: String) {
                if let last = output.last, !last.isEmpty { output.append("") }
                output.append("> [!warning] Merge conflict: \(name)")
                output.append(contentsOf: lines.map { $0.isEmpty ? ">" : "> " + $0 })
                output.append("")
            }
            block(a, localName); block(c, diskName)
        }
        var position = 0
        while position <= original.count {
            let atEnd = position == original.count
            if !atEnd, inMine[position] == nil || inTheirs[position] == nil { position += 1; continue }
            let endMine = atEnd ? mine.count : inMine[position]!, endTheirs = atEnd ? theirs.count : inTheirs[position]!
            let was = original[b..<position], a = mine[m..<endMine], c = theirs[t..<endTheirs]
            if Array(a) == Array(was) { output.append(contentsOf: c) }
            else if Array(c) == Array(was) || Array(a) == Array(c) { output.append(contentsOf: a) }
            else if let combined = lineByLine(Array(was), Array(a), Array(c)) { output.append(contentsOf: combined) }
            else { emitConflict(a, c) }
            if !atEnd { output.append(original[position]) }
            b = position + 1; m = endMine + 1; t = endTheirs + 1
            position += 1
        }
        return Outcome(text: output.joined(separator: "\n"), clean: clean)
    }

    @discardableResult static func resolveConflicts(at url: URL, base: String?, allowedRoot: URL?) throws -> Bool {
        guard (try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey]).ubiquitousItemHasUnresolvedConflicts) == true else { return false }
        return try FileCoordination.writing(url, options: .forReplacing) {
            let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
            guard !versions.isEmpty else { return false }
            let original = try VaultFileIO.readMarkdown(at: url, allowedRoot: allowedRoot)
            var current = original
            for version in versions {
                let theirs = try VaultFileIO.readMarkdown(at: version.url)
                current = merge(base: base ?? "", local: current, disk: theirs, localName: deviceName, diskName: version.localizedNameOfSavingComputer ?? "another device").text
            }
            if current != original { try VaultFileIO.overwriteHeld(current, at: url, allowedRoot: allowedRoot, previous: original) }
            for version in versions { version.isResolved = true }
            try NSFileVersion.removeOtherVersionsOfItem(at: url)
            return true
        }
    }
}

enum MetadataMerge {
    typealias Object = [String: Any]
    private static func parse(_ json: String?) -> Object? {
        guard let json, !json.isEmpty, let data = json.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? Object
    }
    private static func items(_ object: Object?, _ key: String) -> [Object] { object?[key] as? [Object] ?? [] }
    private static func id(_ item: Object) -> String { item["id"] as? String ?? "" }
    private static func deletions(_ object: Object?, _ key: String) -> [String: Double] {
        var result: [String: Double] = [:]
        for item in items(object, key) { if let time = item["deleted"] as? Double { result[id(item)] = time } }
        return result
    }

    static func comments(base: String?, local: String?, disk: String?, now: Double) -> String? {
        let was = parse(base), mine = parse(local), theirs = parse(disk)
        var gone = deletions(theirs, "deletedThreads").merging(deletions(mine, "deletedThreads")) { max($0, $1) }
        var goneReplies = deletions(theirs, "deletedReplies").merging(deletions(mine, "deletedReplies")) { max($0, $1) }
        let mineThreads = Dictionary(items(mine, "threads").map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
        let theirThreads = Dictionary(items(theirs, "threads").map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
        for thread in items(was, "threads") {
            guard let kept = mineThreads[id(thread)] else { gone[id(thread)] = gone[id(thread)] ?? now; continue }
            let present = Set(items(kept, "replies").map(id))
            for reply in items(thread, "replies") where !present.contains(id(reply)) { goneReplies[id(reply)] = goneReplies[id(reply)] ?? now }
        }
        let wasThreads = Dictionary(items(was, "threads").map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
        var threads: [Object] = []
        for thread in items(mine, "threads") + items(theirs, "threads").filter({ mineThreads[id($0)] == nil }) where gone[id(thread)] == nil {
            var merged = thread
            let theirThread = theirThreads[id(thread)]
            var seen = Set<String>(), replies: [Object] = []
            for reply in items(thread, "replies") + items(theirThread, "replies") where seen.insert(id(reply)).inserted && goneReplies[id(reply)] == nil { replies.append(reply) }
            guard !replies.isEmpty else { gone[id(thread)] = gone[id(thread)] ?? now; continue }
            merged["replies"] = replies.sorted { ($0["created"] as? Double ?? 0) < ($1["created"] as? Double ?? 0) }
            if let theirThread, mineThreads[id(thread)] != nil, (thread["solved"] as? Bool ?? false) == (wasThreads[id(thread)]?["solved"] as? Bool ?? false) { merged["solved"] = theirThread["solved"] }
            threads.append(merged)
        }
        guard !threads.isEmpty || !gone.isEmpty || !goneReplies.isEmpty else { return nil }
        var result: Object = ["version": 1, "threads": threads]
        func tombstones(_ list: [String: Double]) -> [Object] { list.sorted { $0.key < $1.key }.map { ["id": $0.key, "deleted": $0.value] } }
        if !gone.isEmpty { result["deletedThreads"] = tombstones(gone) }
        if !goneReplies.isEmpty { result["deletedReplies"] = tombstones(goneReplies) }
        guard let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) else { return local }
        return String(data: data, encoding: .utf8)
    }

    static func order(_ current: [String: [String]], _ other: [String: [String]]) -> [String: [String]] {
        current.merging(other) { mine, theirs in mine + theirs.filter { !mine.contains($0) } }
    }
    static func saved(base: [String], local: [String], disk: [String], removed: [String: Double], now: Double) -> (saved: [String], removed: [String: Double]) {
        var tombstones = removed
        for key in base where !local.contains(key) { tombstones[key] = now }
        for key in local where !base.contains(key) { tombstones[key] = nil }
        var result: [String] = []
        for key in disk + local where tombstones[key] == nil && !result.contains(key) { result.append(key) }
        return (result, tombstones)
    }

    static func resolveConflicts(at url: URL, merge: (Data, Data) throws -> Data) throws {
        guard (try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey]).ubiquitousItemHasUnresolvedConflicts) == true else { return }
        try FileCoordination.writing(url, options: .forReplacing) {
            let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
            guard !versions.isEmpty else { return }
            var current = try Data(contentsOf: url)
            for version in versions { current = try merge(current, try Data(contentsOf: version.url)) }
            try current.write(to: url, options: .atomic)
            for version in versions { version.isResolved = true }
            try NSFileVersion.removeOtherVersionsOfItem(at: url)
        }
    }
}

struct PageBases {
    let directory: URL
    static var standard: PageBases {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return PageBases(directory: support.appendingPathComponent("acdian/Bases", isDirectory: true))
    }
    private func file(root: URL, path: String, kind: String) -> URL {
        let key = SHA256.hash(data: Data((root.path + "\n" + path + "\n" + kind).utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(key)
    }
    func read(root: URL, path: String, kind: String = "page") -> String? { try? String(contentsOf: file(root: root, path: path, kind: kind), encoding: .utf8) }
    func store(_ text: String, root: URL, path: String, kind: String = "page") {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: file(root: root, path: path, kind: kind), options: .atomic)
    }
}

enum CloudFiles {
    static func logicalName(ofPlaceholder name: String) -> String? {
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 else { return nil }
        return String(name.dropFirst().dropLast(7))
    }
    static func placeholder(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
    }
    static func isNotDownloaded(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return access(placeholder(of: url).path, F_OK) == 0 }
        let dataless: UInt32 = 0x40000000
        return info.st_flags & dataless != 0
    }
    static func isSynced(_ root: URL) -> Bool { root.path.contains("/Library/Mobile Documents/") }
    static func requestDownload(_ url: URL) { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }

    static func isSettled(_ url: URL) -> Bool {
        func settled(_ item: URL) -> Bool {
            if logicalName(ofPlaceholder: item.lastPathComponent) != nil { return false }
            if isNotDownloaded(item) { requestDownload(item); return false }
            guard let values = try? item.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemIsDownloadingKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemHasUnresolvedConflictsKey]) else { return false }
            guard values.isUbiquitousItem == true else { return true }
            return values.ubiquitousItemIsDownloading != true && values.ubiquitousItemIsUploading != true
                && values.ubiquitousItemIsUploaded != false && values.ubiquitousItemHasUnresolvedConflicts != true
        }
        guard settled(url) else { return false }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { return true }
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [], errorHandler: { _, _ in false }) else { return false }
        for case let item as URL in walk where !settled(item) { return false }
        return true
    }

    private final class Outcome<T>: @unchecked Sendable { var value: Result<T, Error>? }
    enum ReadError: LocalizedError { case timedOut }

    static func coordinatedRead<T>(_ url: URL, timeout: TimeInterval, _ body: @escaping (URL) throws -> T) throws -> T {
        if isNotDownloaded(url) { requestDownload(url) }
        let coordinator = NSFileCoordinator(filePresenter: nil), finished = DispatchSemaphore(value: 0), outcome = Outcome<T>()
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: NSError?
            coordinator.coordinate(readingItemAt: url, options: [], error: &failure) { actual in outcome.value = Result { try body(actual) } }
            if let failure { outcome.value = .failure(failure) }
            finished.signal()
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            coordinator.cancel()
            _ = finished.wait(timeout: .now() + 2)
            throw ReadError.timedOut
        }
        guard let value = outcome.value else { throw ReadError.timedOut }
        return try value.get()
    }
}

enum FileCoordination {
    @discardableResult
    static func writing<T>(_ items: [(url: URL, options: NSFileCoordinator.WritingOptions)], _ body: (NSFileCoordinator) throws -> T) throws -> T {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        return try withoutActuallyEscaping(body) { body in
            var outcome: Result<T, Error>?
            var failure: NSError?
            func hold(_ index: Int) {
                guard index < items.count else { outcome = Result { try body(coordinator) }; return }
                var error: NSError?
                coordinator.coordinate(writingItemAt: items[index].url, options: items[index].options, error: &error) { _ in hold(index + 1) }
                if let error, outcome == nil { failure = error }
            }
            if items.count > 1 {
                coordinator.prepare(forReadingItemsAt: [], options: [], writingItemsAt: items.map(\.url), options: [], error: &failure) { done in hold(0); done() }
            } else { hold(0) }
            if let outcome { return try outcome.get() }
            throw failure ?? CocoaError(.fileWriteUnknown)
        }
    }
    @discardableResult
    static func writing<T>(_ url: URL, options: NSFileCoordinator.WritingOptions = [], _ body: () throws -> T) throws -> T {
        try writing([(url, options)]) { _ in try body() }
    }
    static func moving(_ pairs: [(from: URL, to: URL)], _ body: () throws -> Void) throws {
        try writing(pairs.flatMap { [($0.from, NSFileCoordinator.WritingOptions.forMoving), ($0.to, NSFileCoordinator.WritingOptions.forReplacing)] }) { coordinator in
            try body()
            for pair in pairs where FileManager.default.fileExists(atPath: pair.to.path) { coordinator.item(at: pair.from, didMoveTo: pair.to) }
        }
    }
    static func write(_ data: Data, to url: URL, options: Data.WritingOptions = .atomic) throws {
        try writing(url, options: .forReplacing) { try data.write(to: url, options: options) }
    }
}

enum VaultFileIO {
    static func readMarkdown(at url: URL, allowedRoot: URL? = nil) throws -> String {
        let target = try checkedURL(url, allowedRoot: allowedRoot)
        return try decode(Data(contentsOf: target), at: url)
    }

    static func readMarkdownSynced(at url: URL, allowedRoot: URL? = nil, timeout: TimeInterval = 120) throws -> String {
        if !CloudFiles.isNotDownloaded(url), FileManager.default.fileExists(atPath: url.path) {
            return try readMarkdown(at: url, allowedRoot: allowedRoot)
        }
        return try CloudFiles.coordinatedRead(url, timeout: timeout) { try readMarkdown(at: $0, allowedRoot: allowedRoot) }
    }

    static func saveMarkdown(_ text: String, at url: URL, expectedContent: String?, allowedRoot: URL? = nil) throws {
        let target = try checkedURL(url, allowedRoot: allowedRoot)
        try FileCoordination.writing(target, options: .forReplacing) {
            try replaceMarkdown(text, target: target, url: url, expectedContent: expectedContent, allowedRoot: allowedRoot)
        }
    }

    enum SaveOutcome: Equatable { case saved, merged(String) }
    static func saveMerging(_ text: String, at url: URL, base: String, allowedRoot: URL? = nil, otherSide: String = "another device") throws -> SaveOutcome {
        let target = try checkedURL(url, allowedRoot: allowedRoot)
        return try FileCoordination.writing(target, options: .forReplacing) {
            guard FileManager.default.fileExists(atPath: target.path) else { throw VaultCoreError.conflict(url) }
            let disk = try decode(Data(contentsOf: target), at: url)
            if disk == base { try replaceMarkdown(text, target: target, url: url, expectedContent: base, allowedRoot: allowedRoot); return .saved }
            if disk == text { return .saved }
            let merged = PageMerge.merge(base: base, local: text, disk: disk, localName: PageMerge.deviceName, diskName: otherSide).text
            try replaceMarkdown(merged, target: target, url: url, expectedContent: disk, allowedRoot: allowedRoot)
            return .merged(merged)
        }
    }
    static func overwriteHeld(_ text: String, at url: URL, allowedRoot: URL?, previous: String) throws {
        try replaceMarkdown(text, target: try checkedURL(url, allowedRoot: allowedRoot), url: url, expectedContent: previous, allowedRoot: allowedRoot)
    }

    private static func replaceMarkdown(_ text: String, target: URL, url: URL, expectedContent: String?, allowedRoot: URL?) throws {
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: target.path) || fm.fileExists(atPath: CloudFiles.placeholder(of: target).path)
        let originalData: Data?
        if let expectedContent {
            guard exists else { throw VaultCoreError.conflict(url) }
            let existing = try Data(contentsOf: target)
            guard try decode(existing, at: url) == expectedContent else {
                throw VaultCoreError.conflict(url)
            }
            originalData = existing
        } else {
            guard !exists else { throw VaultCoreError.conflict(url) }
            originalData = nil
        }
        var data = Data()
        if originalData?.starts(with: [0xEF, 0xBB, 0xBF]) == true {
            data.append(contentsOf: [0xEF, 0xBB, 0xBF])
        }
        data.append(contentsOf: text.utf8)
        if let originalData {
            let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
            defer { try? fm.removeItem(at: folder) }
            let temporary = folder.appendingPathComponent(UUID().uuidString)
            try data.write(to: temporary, options: .withoutOverwriting)
            guard try checkedURL(url, allowedRoot: allowedRoot) == target,
                  try Data(contentsOf: target) == originalData else {
                throw VaultCoreError.conflict(url)
            }
            _ = try fm.replaceItemAt(target, withItemAt: temporary)
        } else {
            guard try checkedURL(url, allowedRoot: allowedRoot) == target else {
                throw VaultCoreError.conflict(url)
            }
            try data.write(to: target, options: .withoutOverwriting)
        }
    }

    static func checkedWrite(_ data: Data, to url: URL, allowedRoot: URL) throws {
        try FileCoordination.write(data, to: try checkedURL(url, allowedRoot: allowedRoot))
    }

    private static func checkedURL(_ url: URL, allowedRoot: URL?) throws -> URL {
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        guard target.isFileURL else { throw VaultCoreError.unsafeLocation(url) }
        if let allowedRoot {
            let canonicalRoot = allowedRoot.standardizedFileURL.resolvingSymlinksInPath()
            let rootParts = canonicalRoot.pathComponents.map { $0.precomposedStringWithCanonicalMapping }
            let fileParts = target.pathComponents.map { $0.precomposedStringWithCanonicalMapping }
            guard fileParts.count > rootParts.count,
                  Array(fileParts.prefix(rootParts.count)) == rootParts else {
                throw VaultCoreError.unsafeLocation(url)
            }
        }
        return target
    }

    private static func decode(_ data: Data, at url: URL) throws -> String {
        let content = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data[...]
        guard let text = String(data: content, encoding: .utf8) else {
            throw VaultCoreError.invalidUTF8(url)
        }
        return text
    }
}

struct PageDropTarget: Equatable {
    let folder: String
    var anchor: String? = nil
    var after = false
}

struct PageOrganizer {
    static let orderFileName = ".acdian-order.json"
    let root: URL

    static func defaultOrder(_ a: VaultEntry, _ b: VaultEntry) -> Bool {
        if a.isDirectory != b.isDirectory { return a.isDirectory }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
    static func arrange<T>(_ items: [T], names: [String]?, name: (T) -> String) -> [T] {
        guard let names, !names.isEmpty else { return items }
        let rank = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let listed = items.filter { rank[name($0)] != nil }.sorted { rank[name($0)]! < rank[name($1)]! }
        return listed + items.filter { rank[name($0)] == nil }
    }
    static func loadOrder(root: URL) -> [String: [String]] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(orderFileName)),
              let order = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return order
    }

    func updateOrder(_ change: (inout [String: [String]]) throws -> Void) throws {
        let file = root.appendingPathComponent(Self.orderFileName)
        try FileCoordination.writing(file, options: .forReplacing) {
            var order = Self.loadOrder(root: root)
            let before = order
            try change(&order)
            guard order != before else { return }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(order).write(to: file, options: .atomic)
        }
    }

    @discardableResult func move(_ path: String, to target: PageDropTarget) throws -> String {
        let components = try Self.components(path)
        let folderComponents = target.folder.isEmpty ? [] : try Self.components(target.folder)
        let source = root.appendingPathComponent(path)
        let destination = folderComponents.isEmpty ? root : root.appendingPathComponent(target.folder, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory) else { throw VaultCoreError.unsafeLocation(source) }
        var destinationIsDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: destination.path, isDirectory: &destinationIsDirectory), destinationIsDirectory.boolValue,
              inside(destination), inside(source.deletingLastPathComponent()) else {
            throw VaultCoreError.unsafeLocation(destination)
        }
        if isDirectory.boolValue, folderComponents.count >= components.count, Array(folderComponents.prefix(components.count)) == components {
            throw VaultCoreError.invalidMove(source)
        }
        let sourceFolder = components.dropLast().joined(separator: "/")
        var name = components.last!
        if sourceFolder != target.folder {
            var number = 1
            while true {
                name = Self.numberedName(components.last!, isDirectory: isDirectory.boolValue, number: number)
                let candidate = destination.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: candidate.path) {
                    do {
                        try PageComments.movingPage(from: source, to: candidate, isDirectory: isDirectory.boolValue) {
                            try FileManager.default.moveItem(at: source, to: candidate)
                        }
                        break
                    }
                    catch let error as CocoaError where error.code == .fileWriteFileExists { }
                }
                number += 1
            }
        }
        let newPath = target.folder.isEmpty ? name : target.folder + "/" + name
        try updateOrder { order in
            if sourceFolder != target.folder {
                order[sourceFolder]?.removeAll { $0 == components.last! }
                for key in order.keys where key == path || key.hasPrefix(path + "/") {
                    order[newPath + key.dropFirst(path.count)] = order.removeValue(forKey: key)
                }
            }
            var names = currentOrder(of: target.folder, order: order).filter { $0 != name }
            if let anchor = target.anchor, let index = names.firstIndex(of: anchor) { names.insert(name, at: target.after ? index + 1 : index) }
            else { names.append(name) }
            order[target.folder] = names
        }
        return newPath
    }
    @discardableResult func createFolder(_ name: String, in folder: String, after anchor: String? = nil) throws -> String {
        if !folder.isEmpty { _ = try Self.components(folder) }
        let parent = folder.isEmpty ? root : root.appendingPathComponent(folder, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory), isDirectory.boolValue, inside(parent) else {
            throw VaultCoreError.unsafeLocation(parent)
        }
        var number = 1
        while true {
            let candidate = Self.numberedName(name, isDirectory: true, number: number)
            do {
                let folderURL = parent.appendingPathComponent(candidate)
                try FileCoordination.writing(folderURL) { try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: false) }
                try updateOrder { order in
                    var names = currentOrder(of: folder, order: order).filter { $0 != candidate }
                    if let anchor, let index = names.firstIndex(of: anchor) { names.insert(candidate, at: index + 1) }
                    else { names.insert(candidate, at: 0) }
                    order[folder] = names
                }
                return folder.isEmpty ? candidate : folder + "/" + candidate
            } catch let error as CocoaError where error.code == .fileWriteFileExists { number += 1 }
        }
    }
    @discardableResult func rename(_ path: String, to name: String) throws -> String {
        let components = try Self.components(path)
        let folder = components.dropLast().joined(separator: "/")
        let source = root.appendingPathComponent(path)
        guard !name.isEmpty, !name.contains("/"), name != ".", name != "..",
              FileManager.default.fileExists(atPath: source.path), inside(source.deletingLastPathComponent()) else {
            throw VaultCoreError.unsafeLocation(source)
        }
        let newPath = folder.isEmpty ? name : folder + "/" + name
        guard newPath != path else { return path }
        let destination = source.deletingLastPathComponent().appendingPathComponent(name)
        func inode(_ url: URL) -> Int? { (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? Int }
        let sameItem = inode(destination) != nil && inode(destination) == inode(source)
        var isDirectory: ObjCBool = false
        _ = FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory)
        try PageComments.movingPage(from: source, to: destination, isDirectory: isDirectory.boolValue) {
            let result = sameItem ? Darwin.rename(source.path, destination.path) : renamex_np(source.path, destination.path, UInt32(RENAME_EXCL))
            if result != 0 {
                if errno == EEXIST { throw VaultCoreError.nameTaken(destination) }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: source.path])
            }
        }
        try updateOrder { order in
            if let index = order[folder]?.firstIndex(of: components.last!) { order[folder]![index] = name }
            for key in order.keys where key == path || key.hasPrefix(path + "/") {
                order[newPath + key.dropFirst(path.count)] = order.removeValue(forKey: key)
            }
        }
        return newPath
    }
    private func inside(_ url: URL) -> Bool {
        let physical = url.standardizedFileURL.resolvingSymlinksInPath()
        return physical.pathComponents == root.pathComponents || VaultIndex.contains(physical, in: root)
    }
    func currentOrder(of folder: String, order: [String: [String]]) -> [String] {
        let url = folder.isEmpty ? root : root.appendingPathComponent(folder, isDirectory: true)
        let children = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
        var names = Set<String>()
        var entries: [VaultEntry] = []
        for child in children {
            let name = CloudFiles.logicalName(ofPlaceholder: child.lastPathComponent) ?? child.lastPathComponent
            guard !name.hasPrefix("."), names.insert(name).inserted else { continue }
            entries.append(VaultEntry(relativePath: name, url: child, name: name,
                                      isDirectory: (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true, children: nil, modified: nil, size: 0))
        }
        return Self.arrange(entries.sorted(by: Self.defaultOrder), names: order[folder], name: \.name).map(\.name)
    }
    private static func components(_ path: String) throws -> [String] {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { throw VaultCoreError.unsafeLocation(URL(fileURLWithPath: path)) }
        return parts
    }
    static func numberedName(_ name: String, isDirectory: Bool, number: Int) -> String {
        guard number > 1 else { return name }
        let ext = isDirectory ? "" : (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        return stem + " \(number)" + (ext.isEmpty ? "" : "." + ext)
    }
}

enum PageComments {
    static let maximumSize = 4_000_000
    static let suffix = ".comments.json"
    static func sidecarName(_ pageName: String) -> String { "." + pageName + suffix }
    static func sidecar(of page: URL) -> URL { page.deletingLastPathComponent().appendingPathComponent(sidecarName(page.lastPathComponent)) }
    static func pageName(ofSidecar name: String) -> String? {
        guard name.hasPrefix("."), name.hasSuffix(suffix), name.count > suffix.count + 1 else { return nil }
        let page = String(name.dropFirst().dropLast(suffix.count))
        guard !page.hasPrefix("."), page.lowercased().hasSuffix(".md") else { return nil }
        return page
    }
    private static func page(_ path: String, root: URL) -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.hasPrefix(".") }),
              parts.last!.lowercased().hasSuffix(".md") else { return nil }
        let url = root.appendingPathComponent(path)
        guard VaultIndex.contains(url.standardizedFileURL, in: root.standardizedFileURL) else { return nil }
        return url
    }
    nonisolated(unsafe) static var baseStore: PageBases?
    nonisolated(unsafe) static var history: CommentHistory?

    static func isValid(_ json: String?) -> Bool {
        guard let json, let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return object["threads"] == nil || object["threads"] is [Any]
    }
    static func read(page path: String, root: URL) -> String? {
        guard let pageURL = page(path, root: root) else { return nil }
        let url = sidecar(of: pageURL)
        prepare(url)
        var text = readFile(url)
        if let damaged = text, !isValid(damaged) {
            history?.keep(damaged, root: root, path: path, force: true)
            text = history?.newestValid(root: root, path: path) ?? damaged
        }
        if CloudFiles.isSynced(root) { baseStore?.store(text ?? "", root: root, path: path, kind: "comments") }
        return text
    }
    private static func readFile(_ url: URL) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              ((attributes[.size] as? NSNumber)?.intValue ?? 0) <= maximumSize,
              let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }
    private static func prepare(_ url: URL) {
        let missing = access(url.path, F_OK) != 0 ? access(CloudFiles.placeholder(of: url).path, F_OK) == 0 : CloudFiles.isNotDownloaded(url)
        if missing { _ = try? CloudFiles.coordinatedRead(url, timeout: 5) { _ in true } }
        try? MetadataMerge.resolveConflicts(at: url) { current, other in
            let mine = String(data: current, encoding: .utf8), theirs = String(data: other, encoding: .utf8)
            if !isValid(theirs) { return current }
            if !isValid(mine) { return other }
            return MetadataMerge.comments(base: nil, local: mine, disk: theirs, now: Date().timeIntervalSince1970 * 1000).map { Data($0.utf8) } ?? current
        }
    }
    static func write(_ json: String?, page path: String, root: URL, merging: Bool? = nil) throws {
        guard let pageURL = page(path, root: root) else { throw VaultCoreError.unsafeLocation(root.appendingPathComponent(path)) }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: pageURL.path, isDirectory: &isDirectory), !isDirectory.boolValue else { return }
        let url = sidecar(of: pageURL)
        if let link = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink, link { throw VaultCoreError.unsafeLocation(url) }
        let local = (json?.isEmpty ?? true) ? nil : json
        if let local, !isValid(local) { throw VaultCoreError.unsafeLocation(url) }
        let merge = merging ?? CloudFiles.isSynced(root)
        prepare(url)
        try FileCoordination.writing(url, options: .forReplacing) {
            let disk = readFile(url)
            var next: String?
            if merge {
                next = MetadataMerge.comments(base: baseStore?.read(root: root, path: path, kind: "comments"), local: local, disk: isValid(disk) ? disk : nil, now: Date().timeIntervalSince1970 * 1000)
            } else { next = local }
            next = next.map { stamped($0, page: pageURL) }
            if let next, next.utf8.count > maximumSize { throw VaultCoreError.unsafeLocation(url) }
            if merge { baseStore?.store(next ?? "", root: root, path: path, kind: "comments") }
            guard next != disk else { return }
            if let disk, !disk.isEmpty { history?.keep(disk, root: root, path: path, force: !isValid(disk) || next == nil) }
            if let next { try Data(next.utf8).write(to: url, options: .atomic) }
            else if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }
    static func stamped(_ json: String, page: URL) -> String {
        guard let data = json.data(using: .utf8), var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return json }
        var info: [String: Any] = ["name": page.lastPathComponent, "device": PageMerge.deviceName]
        if let number = fileNumber(page) { info["file"] = number }
        object["page"] = info
        guard let out = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), let text = String(data: out, encoding: .utf8) else { return json }
        return text
    }
    static func fileNumber(_ url: URL) -> Int? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        return Int(info.st_ino)
    }
    static func movingPage(from old: URL, to new: URL, isDirectory: Bool, _ move: () throws -> Void) throws {
        let pairs: [(from: URL, to: URL)] = isDirectory ? [(old, new)] : [(old, new), (sidecar(of: old), sidecar(of: new))]
        try FileCoordination.moving(pairs) {
            try move()
            if !isDirectory { follow(from: old, to: new) }
        }
    }
    private static func follow(from old: URL, to new: URL) {
        let source = sidecar(of: old), destination = sidecar(of: new)
        guard source.path != destination.path, FileManager.default.fileExists(atPath: source.path) else { return }
        if let waiting = readFile(destination), isValid(waiting), let moving = readFile(source), isValid(moving),
           let both = MetadataMerge.comments(base: nil, local: moving, disk: waiting, now: Date().timeIntervalSince1970 * 1000) {
            try? Data(both.utf8).write(to: source, options: .atomic)
        }
        _ = Darwin.rename(source.path, destination.path)
    }


    static func orphans(root: URL, folders: [String]) -> [String] {
        var found: [String] = []
        for folder in folders {
            let directory = folder.isEmpty ? root : root.appendingPathComponent(folder)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { continue }
            let present = Set(names.map { CloudFiles.logicalName(ofPlaceholder: $0) ?? $0 })
            let folded = Set(present.map { $0.precomposedStringWithCanonicalMapping.lowercased() })
            for name in present {
                guard let page = pageName(ofSidecar: name), !folded.contains(page.precomposedStringWithCanonicalMapping.lowercased()) else { continue }
                found.append(folder.isEmpty ? name : folder + "/" + name)
            }
        }
        return found.sorted()
    }

    @discardableResult static func adoptOrphans(root: URL, orphans: [String], pages: [String]) -> [String] {
        guard !orphans.isEmpty else { return [] }
        var free = Set(pages.filter { $0.lowercased().hasSuffix(".md") })
        for page in pages { if let url = self.page(page, root: root), FileManager.default.fileExists(atPath: sidecar(of: url).path) { free.remove(page) } }
        var adopted: [String] = []
        for orphan in orphans {
            let source = root.appendingPathComponent(orphan)
            prepare(source)
            guard let text = readFile(source), isValid(text), let data = text.data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            guard let target = match(object, orphan: orphan, root: root, candidates: free),
                  let pageURL = page(target, root: root) else { continue }
            let destination = sidecar(of: pageURL)
            do {
                try FileCoordination.moving([(source, destination)]) {
                    guard !FileManager.default.fileExists(atPath: destination.path) else { return }
                    if Darwin.rename(source.path, destination.path) != 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
                }
                free.remove(target); adopted.append(target)
            } catch { continue }
        }
        return adopted
    }
    private static func match(_ object: [String: Any], orphan: String, root: URL, candidates: Set<String>) -> String? {
        guard !candidates.isEmpty else { return nil }
        let folder = (orphan as NSString).deletingLastPathComponent
        let oldName = pageName(ofSidecar: (orphan as NSString).lastPathComponent) ?? ""
        let info = object["page"] as? [String: Any]
        if let number = info?["file"] as? Int, info?["device"] as? String == PageMerge.deviceName {
            let same = candidates.filter { fileNumber(root.appendingPathComponent($0)) == number }
            if same.count == 1 { return same.first }
        }
        let threads = object["threads"] as? [[String: Any]] ?? []
        let quotes = threads.compactMap { $0["quote"] as? String }.filter { $0.count >= 4 }
        let sameName = candidates.filter { ($0 as NSString).lastPathComponent == oldName }
        if quotes.isEmpty {
            return sameName.count == 1 ? sameName.first : nil
        }
        func score(_ path: String) -> Double {
            guard let text = try? VaultFileIO.readMarkdown(at: root.appendingPathComponent(path)) else { return 0 }
            return Double(quotes.filter { text.contains($0) }.count) / Double(quotes.count)
        }
        let near = candidates.filter { ($0 as NSString).deletingLastPathComponent == folder }
        for group in [sameName, near, candidates] {
            let scored = group.map { ($0, score($0)) }.filter { $0.1 >= 0.5 }.sorted { $0.1 > $1.1 }
            if let best = scored.first, scored.count == 1 || scored[1].1 < best.1 { return best.0 }
            if !scored.isEmpty { return nil }
        }
        return nil
    }


    @discardableResult static func restoreEarlier(page path: String, root: URL) throws -> Int {
        guard let history else { return 0 }
        let current = read(page: path, root: root)
        let have = Set(threadIDs(current))
        for version in history.versions(root: root, path: path) {
            let missing = Set(threadIDs(version)).subtracting(have)
            guard !missing.isEmpty else { continue }
            guard let combined = union(current, version) else { continue }
            try write(combined, page: path, root: root, merging: false)
            return missing.count
        }
        return 0
    }
    static func threadIDs(_ json: String?) -> [String] {
        guard let data = json?.data(using: .utf8), let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        return (object["threads"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
    }
    private static func union(_ current: String?, _ earlier: String) -> String? {
        func clean(_ json: String?) -> String? {
            guard let data = json?.data(using: .utf8), var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            object["deletedThreads"] = nil; object["deletedReplies"] = nil
            return (try? JSONSerialization.data(withJSONObject: object)).flatMap { String(data: $0, encoding: .utf8) }
        }
        return MetadataMerge.comments(base: nil, local: clean(current), disk: clean(earlier), now: Date().timeIntervalSince1970 * 1000)
    }
}

struct CommentHistory {
    let directory: URL
    var limit = 60
    var quiet: TimeInterval = 600
    static var standard: CommentHistory {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return CommentHistory(directory: support.appendingPathComponent("acdian/Comment History", isDirectory: true))
    }
    func folder(root: URL, path: String) -> URL {
        let key = SHA256.hash(data: Data((root.path + "\n" + path).utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(String(key.prefix(32)), isDirectory: true)
    }
    static func substance(_ json: String) -> String {
        guard let data = json.data(using: .utf8), let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return json }
        let threads = (object["threads"] as? [[String: Any]] ?? []).map { thread -> [String: Any] in
            var kept: [String: Any] = [:]
            for key in ["id", "solved", "replies", "whole"] { kept[key] = thread[key] }
            return kept
        }
        return (try? JSONSerialization.data(withJSONObject: threads, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? json
    }
    private func files(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
    }
    func keep(_ json: String, root: URL, path: String, force: Bool = false) {
        let folder = folder(root: root, path: path)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data((root.path + "\n" + path + "\n").utf8).write(to: folder.appendingPathComponent("page.txt"), options: .atomic)
        let existing = files(folder)
        if !force, let newest = existing.first, let text = try? String(contentsOf: newest, encoding: .utf8) {
            if text == json { return }
            let age = Date().timeIntervalSince((try? newest.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            if Self.substance(text) == Self.substance(json), age < quiet { return }
        }
        let stamp = String(format: "%015.0f", Date().timeIntervalSince1970 * 1000)
        var name = stamp + ".json", number = 1
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) { number += 1; name = stamp + "-\(number).json" }
        try? Data(json.utf8).write(to: folder.appendingPathComponent(name), options: .atomic)
        for old in files(folder).dropFirst(limit) { try? FileManager.default.removeItem(at: old) }
    }
    func versions(root: URL, path: String) -> [String] {
        files(folder(root: root, path: path)).compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
    func newestValid(root: URL, path: String) -> String? {
        versions(root: root, path: path).first { PageComments.isValid($0) }
    }
}

enum MarkdownKnowledge {
    struct LinkOccurrence {
        let isWiki: Bool
        let isEmbed: Bool
        let target: String
        let fragment: String
        let alias: String?
    }

    static func splitWikiInner(_ inner: String) -> (target: String, fragment: String, alias: String?, usedCaretWithoutHash: Bool) {
        let pipeParts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let beforePipe = String(pipeParts[0])
        let alias = pipeParts.count > 1 ? String(pipeParts[1]) : nil
        if let hash = beforePipe.firstIndex(of: "#") {
            let page = String(beforePipe[..<hash]).trimmingCharacters(in: .whitespaces)
            let frag = String(beforePipe[beforePipe.index(after: hash)...]).trimmingCharacters(in: .whitespaces)
            return (page, frag, alias, false)
        }
        if let caret = beforePipe.firstIndex(of: "^") {
            let page = String(beforePipe[..<caret]).trimmingCharacters(in: .whitespaces)
            let frag = String(beforePipe[caret...]).trimmingCharacters(in: .whitespaces)
            return (page, frag, alias, true)
        }
        return (beforePipe.trimmingCharacters(in: .whitespaces), "", alias, false)
    }

    static func stripFrontmatter(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        guard let first = lines.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\r")), first == "---" else { return text }
        for i in 1..<lines.count {
            let trimmed = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if trimmed == "---" || trimmed == "..." {
                var rest = Array(lines[(i + 1)...])
                while let head = rest.first, head.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { rest.removeFirst() }
                return rest.joined(separator: "\n")
            }
        }
        return text
    }

    private static func fenceMarker(_ line: String) -> Character? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        if trimmed.hasPrefix("```") { return "`" }
        if trimmed.hasPrefix("~~~") { return "~" }
        return nil
    }

    static func headings(in text: String) -> [(level: Int, title: String)] {
        let body = stripFrontmatter(text)
        var fence: Character? = nil
        var result: [(level: Int, title: String)] = []
        for rawLine in body.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if let marker = fenceMarker(line) {
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                continue
            }
            guard fence == nil else { continue }
            let trimmed = line.drop(while: { $0 == " " })
            let level = trimmed.prefix(while: { $0 == "#" }).count
            guard (1...6).contains(level), trimmed.count > level else { continue }
            let after = trimmed[trimmed.index(trimmed.startIndex, offsetBy: level)]
            guard after == " " || after == "\t" else { continue }
            var title = String(trimmed.dropFirst(level + 1)).trimmingCharacters(in: .whitespaces)
            while title.hasSuffix("#") { title.removeLast() }
            title = title.trimmingCharacters(in: .whitespaces)
            if !title.isEmpty { result.append((level, title)) }
        }
        return result
    }

    static func headingSlug(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: #"[*_`~]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return stripped.replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression)
    }

    private static func headingMatches(_ heading: String, _ fragment: String) -> Bool {
        let cleanFrag = (fragment.removingPercentEncoding ?? fragment).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanFrag.isEmpty else { return false }
        if heading.compare(cleanFrag, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { return true }
        let plain = heading.replacingOccurrences(of: #"[*_`~]+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if plain.compare(cleanFrag, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { return true }
        return headingSlug(heading) == headingSlug(cleanFrag)
    }

    static func extractEmbed(from text: String, fragment: String, pageName: String) -> String {
        var body = stripFrontmatter(text)
        let clean = (fragment.removingPercentEncoding ?? fragment).trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            let firstLine = body.prefix { !$0.isNewline }
            if firstLine.hasPrefix("# ") || firstLine.hasPrefix("#\t") {
                let headingTitle = firstLine.dropFirst(2).trimmingCharacters(in: .whitespaces)
                if headingTitle.compare(pageName, options: .caseInsensitive) == .orderedSame {
                    var rest = Substring(body).drop { !$0.isNewline }
                    while rest.first?.isNewline == true { rest = rest.dropFirst() }
                    body = String(rest)
                }
            }
            return body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let lines = body.components(separatedBy: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }
        if clean.hasPrefix("^") {
            let id = String(clean.dropFirst()).trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty else { return "" }
            let suffix = "^" + id
            var fence: Character? = nil
            for i in lines.indices {
                let line = lines[i]
                if let marker = fenceMarker(line) {
                    if fence == nil { fence = marker } else if fence == marker { fence = nil }
                }
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed == suffix, i > 0 {
                    if let closeFence = fenceMarker(lines[i - 1]) {
                        var start = i - 1
                        while start > 0 {
                            start -= 1
                            if fenceMarker(lines[start]) == closeFence { break }
                        }
                        return lines[start..<i].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    var start = i - 1
                    while start > 0 && !lines[start - 1].trimmingCharacters(in: .whitespaces).isEmpty { start -= 1 }
                    return lines[start..<i].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if fence == nil, (trimmed.hasSuffix(" " + suffix) || trimmed.hasSuffix("\t" + suffix)) {
                    var start = i
                    while start > 0 {
                        let prev = lines[start - 1].trimmingCharacters(in: .whitespaces)
                        if prev.isEmpty || prev.hasPrefix("#") || fenceMarker(prev) != nil { break }
                        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") { break }
                        start -= 1
                    }
                    var block = Array(lines[start...i])
                    if let last = block.last, let range = last.range(of: #"\s+\^\#(NSRegularExpression.escapedPattern(for: id))\s*$"#, options: .regularExpression) {
                        block[block.count - 1] = String(last[..<range.lowerBound])
                    }
                    return block.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return ""
        }
        var fence: Character? = nil
        var captureLevel: Int? = nil
        var captured: [String] = []
        for line in lines {
            if let marker = fenceMarker(line) {
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                if captureLevel != nil { captured.append(line) }
                continue
            }
            if fence == nil {
                let trimmed = line.drop(while: { $0 == " " })
                let level = trimmed.prefix(while: { $0 == "#" }).count
                if (1...6).contains(level), trimmed.count > level {
                    let after = trimmed[trimmed.index(trimmed.startIndex, offsetBy: level)]
                    if after == " " || after == "\t" {
                        var title = String(trimmed.dropFirst(level + 1)).trimmingCharacters(in: .whitespaces)
                        while title.hasSuffix("#") { title.removeLast() }
                        title = title.trimmingCharacters(in: .whitespaces)
                        if let active = captureLevel {
                            if level <= active { break }
                        } else if headingMatches(title, clean) {
                            captureLevel = level
                            continue
                        }
                    }
                }
            }
            if captureLevel != nil { captured.append(line) }
        }
        return captured.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let inlineTagRegex = try! NSRegularExpression(pattern: #"(?:^|(?<=[\s(\[>，「『【（：；，。]))#([\p{L}\p{N}_\-/]+)"#)
    private static let pureDigitsRegex = try! NSRegularExpression(pattern: #"^\d+$"#)
    private static let hexColorRegex = try! NSRegularExpression(pattern: #"^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"#)

    private static func isValidTagName(_ raw: String) -> Bool {
        let tag = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !tag.isEmpty, tag.count <= 80 else { return false }
        let range = NSRange(tag.startIndex..., in: tag)
        if pureDigitsRegex.firstMatch(in: tag, range: range) != nil { return false }
        if hexColorRegex.firstMatch(in: tag, range: range) != nil {
            if tag.contains(where: \.isNumber) { return false }
            let lower = tag.lowercased()
            if Set(lower).count == 1 { return false }
        }
        return tag.unicodeScalars.contains { CharacterSet.letters.contains($0) }
    }

    private static func cleanFrontmatterTag(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")) {
            value = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while value.hasPrefix("#") { value.removeFirst() }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return isValidTagName(value) ? value : nil
    }

    static func tags(in text: String) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        func add(_ raw: String) {
            guard let clean = cleanFrontmatterTag(raw) else { return }
            let key = clean.lowercased()
            if seen.insert(key).inserted { ordered.append(clean) }
        }
        let lines = text.components(separatedBy: "\n")
        var bodyStart = 0
        if let first = lines.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\r")), first == "---" {
            var fmEnd: Int? = nil
            for i in 1..<lines.count {
                let t = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if t == "---" || t == "..." { fmEnd = i; break }
            }
            if let fmEnd {
                bodyStart = fmEnd + 1
                var inTagsList = false
                for i in 1..<fmEnd {
                    let line = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty { continue }
                    if inTagsList {
                        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                            add(String(trimmed.dropFirst(2)))
                            continue
                        } else if !line.hasPrefix(" ") && !line.hasPrefix("\t") {
                            inTagsList = false
                        }
                    }
                    let lower = trimmed.lowercased()
                    if lower.hasPrefix("tags:") || lower.hasPrefix("tag:") {
                        let colon = trimmed.firstIndex(of: ":")!
                        var value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        if value.isEmpty {
                            inTagsList = true
                        } else {
                            if value.hasPrefix("[") && value.hasSuffix("]") {
                                value = String(value.dropFirst().dropLast())
                            }
                            for item in value.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
                                add(String(item))
                            }
                        }
                    }
                }
            }
        }
        var fence: Character? = nil
        for i in bodyStart..<lines.count {
            let line = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if let marker = fenceMarker(line) {
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                continue
            }
            guard fence == nil, line.contains("#") else { continue }
            let scrubbed = scrubCodeAndLinks(in: line, scrubWikiLinks: true, scrubMarkdownLinks: true)
            let range = NSRange(scrubbed.startIndex..., in: scrubbed)
            for match in inlineTagRegex.matches(in: scrubbed, range: range) {
                if let r = Range(match.range(at: 1), in: scrubbed) {
                    let candidate = String(scrubbed[r])
                    if isValidTagName(candidate) { add(candidate) }
                }
            }
        }
        return ordered
    }

    private static func scrubCodeAndLinks(in line: String, scrubWikiLinks: Bool, scrubMarkdownLinks: Bool) -> String {
        var chars = Array(line.utf16)
        let n = chars.count
        var i = 0
        func blank(_ from: Int, _ to: Int) {
            for k in from..<min(to, n) { chars[k] = 32 }
        }
        func isSpace(_ c: UInt16) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 }
        while i < n {
            if chars[i] == 96 {
                var ticks = 1
                while i + ticks < n && chars[i + ticks] == 96 { ticks += 1 }
                var j = i + ticks
                var closed = false
                while j < n {
                    if chars[j] == 96 {
                        var closeTicks = 1
                        while j + closeTicks < n && chars[j + closeTicks] == 96 { closeTicks += 1 }
                        if closeTicks == ticks {
                            blank(i, j + closeTicks)
                            i = j + closeTicks
                            closed = true
                            break
                        }
                        j += closeTicks
                    } else { j += 1 }
                }
                if !closed { break }
                continue
            }
            if scrubWikiLinks, i + 1 < n, (chars[i] == 91 && chars[i + 1] == 91) || (chars[i] == 33 && i + 2 < n && chars[i + 1] == 91 && chars[i + 2] == 91) {
                let start = i
                var j = chars[i] == 33 ? i + 3 : i + 2
                var found = false
                while j + 1 < n {
                    if chars[j] == 93 && chars[j + 1] == 93 {
                        blank(start, j + 2)
                        i = j + 2
                        found = true
                        break
                    }
                    j += 1
                }
                if found { continue }
            }
            if scrubMarkdownLinks, (chars[i] == 91 || (chars[i] == 33 && i + 1 < n && chars[i + 1] == 91)) {
                let start = i
                var j = chars[i] == 33 ? i + 2 : i + 1
                while j < n && chars[j] != 93 { j += 1 }
                if j + 1 < n && chars[j] == 93 && chars[j + 1] == 40 {
                    var k = j + 2
                    var depth = 1
                    while k < n && depth > 0 {
                        if chars[k] == 40 { depth += 1 }
                        else if chars[k] == 41 { depth -= 1 }
                        k += 1
                    }
                    if depth == 0 {
                        blank(start, k)
                        i = k
                        continue
                    }
                }
            }
            if i + 7 < n, chars[i] == 104, chars[i + 1] == 116, chars[i + 2] == 116, chars[i + 3] == 112 {
                let isHTTP = chars[i + 4] == 58
                let isHTTPS = chars[i + 4] == 115 && chars[i + 5] == 58
                if isHTTP || isHTTPS {
                    var j = i + (isHTTPS ? 6 : 5)
                    while j < n && !isSpace(chars[j]) && chars[j] != 41 && chars[j] != 93 && chars[j] != 62 { j += 1 }
                    blank(i, j)
                    i = j
                    continue
                }
            }
            i += 1
        }
        return String(decoding: chars, as: UTF16.self)
    }

    static func links(in text: String) -> [LinkOccurrence] {
        guard text.contains("[") else { return [] }
        let body = stripFrontmatter(text)
        var fence: Character? = nil
        var result: [LinkOccurrence] = []
        for rawLine in body.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if let marker = fenceMarker(line) {
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                continue
            }
            guard fence == nil, line.contains("[") else { continue }
            let codeFree = scrubCodeAndLinks(in: line, scrubWikiLinks: false, scrubMarkdownLinks: false)
            let ns = codeFree as NSString
            let len = ns.length
            var idx = 0
            while idx < len {
                let ch = ns.character(at: idx)
                let bang = ch == 33
                if (bang && idx + 2 < len && ns.character(at: idx + 1) == 91 && ns.character(at: idx + 2) == 91) || (!bang && ch == 91 && idx + 1 < len && ns.character(at: idx + 1) == 91) {
                    let openEnd = bang ? idx + 3 : idx + 2
                    let close = ns.range(of: "]]", options: [], range: NSRange(location: openEnd, length: len - openEnd))
                    if close.location != NSNotFound {
                        let inner = ns.substring(with: NSRange(location: openEnd, length: close.location - openEnd))
                        let parsed = splitWikiInner(inner)
                        result.append(LinkOccurrence(isWiki: true, isEmbed: bang, target: parsed.target, fragment: parsed.fragment, alias: parsed.alias))
                        idx = close.location + 2
                        continue
                    }
                }
                if (bang && idx + 1 < len && ns.character(at: idx + 1) == 91) || (!bang && ch == 91) {
                    let labelStart = bang ? idx + 2 : idx + 1
                    var j = labelStart
                    while j < len && ns.character(at: j) != 93 { j += 1 }
                    if j + 1 < len && ns.character(at: j) == 93 && ns.character(at: j + 1) == 40 {
                        var k = j + 2
                        var depth = 1
                        while k < len && depth > 0 {
                            let c = ns.character(at: k)
                            if c == 40 { depth += 1 } else if c == 41 { depth -= 1 }
                            k += 1
                        }
                        if depth == 0 {
                            let label = ns.substring(with: NSRange(location: labelStart, length: j - labelStart))
                            var dest = ns.substring(with: NSRange(location: j + 2, length: (k - 1) - (j + 2))).trimmingCharacters(in: .whitespaces)
                            if dest.hasPrefix("<"), let gt = dest.firstIndex(of: ">") {
                                dest = String(dest[dest.index(after: dest.startIndex)..<gt])
                            } else if let sp = dest.firstIndex(where: \.isWhitespace) {
                                dest = String(dest[..<sp])
                            }
                            let parts = dest.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                            let page = String(parts[0])
                            let frag = parts.count > 1 ? String(parts[1]) : ""
                            result.append(LinkOccurrence(isWiki: false, isEmbed: bang, target: page, fragment: frag, alias: label))
                            idx = k
                            continue
                        }
                    }
                }
                idx += 1
            }
        }
        return result
    }

    static func shortestWikiTarget(to targetPath: String, from sourcePath: String, in index: VaultIndex) -> String {
        let ext = (targetPath as NSString).pathExtension.lowercased()
        let isMarkdown = ext == "md" || ext == "markdown"
        let withoutExt = isMarkdown ? (targetPath as NSString).deletingPathExtension : targetPath
        let stem = (withoutExt as NSString).lastPathComponent
        if index.resolvedEntry(stem, from: sourcePath)?.relativePath == targetPath { return stem }
        let sourceFolder = (sourcePath as NSString).deletingLastPathComponent
        let targetFolder = (targetPath as NSString).deletingLastPathComponent
        if !sourceFolder.isEmpty, sourceFolder == targetFolder {
            let local = isMarkdown ? stem : (targetPath as NSString).lastPathComponent
            if index.resolvedEntry(local, from: sourcePath)?.relativePath == targetPath { return local }
        }
        return withoutExt
    }

    static func relativeMarkdownTarget(to targetPath: String, from sourcePath: String) -> String {
        let sourceParts = sourcePath.split(separator: "/").dropLast().map(String.init)
        let targetParts = targetPath.split(separator: "/").map(String.init)
        var common = 0
        while common < sourceParts.count && common < targetParts.count - 1 && sourceParts[common] == targetParts[common] { common += 1 }
        let ups = Array(repeating: "..", count: sourceParts.count - common)
        let downs = Array(targetParts[common...])
        return (ups + downs).joined(separator: "/")
    }

    static func rewriteLinks(in text: String, oldSourcePath: String, newSourcePath: String, before: VaultIndex, after: VaultIndex, moved: [String: String]) -> String {
        guard (!moved.isEmpty || oldSourcePath != newSourcePath), text.contains("[") else { return text }
        let lines = text.components(separatedBy: "\n")
        var fence: Character? = nil
        var changed = false
        var outLines: [String] = []
        outLines.reserveCapacity(lines.count)

        for rawLine in lines {
            let hasCR = rawLine.hasSuffix("\r")
            let line = hasCR ? String(rawLine.dropLast()) : rawLine
            if let marker = fenceMarker(line) {
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                outLines.append(rawLine)
                continue
            }
            guard fence == nil, line.contains("[") else {
                outLines.append(rawLine)
                continue
            }
            let rewritten = rewriteLine(line, oldSourcePath: oldSourcePath, newSourcePath: newSourcePath, before: before, after: after, moved: moved)
            if rewritten != line { changed = true }
            outLines.append(hasCR ? rewritten + "\r" : rewritten)
        }
        return changed ? outLines.joined(separator: "\n") : text
    }

    private static func rewriteLine(_ line: String, oldSourcePath: String, newSourcePath: String, before: VaultIndex, after: VaultIndex, moved: [String: String]) -> String {
        let ns = line as NSString
        let len = ns.length
        var idx = 0
        var out = ""
        while idx < len {
            let ch = ns.character(at: idx)
            if ch == 96 {
                var ticks = 1
                while idx + ticks < len && ns.character(at: idx + ticks) == 96 { ticks += 1 }
                let marker = String(repeating: "`", count: ticks)
                let searchStart = idx + ticks
                let close = ns.range(of: marker, options: [], range: NSRange(location: searchStart, length: len - searchStart))
                if close.location != NSNotFound {
                    let end = close.location + close.length
                    out += ns.substring(with: NSRange(location: idx, length: end - idx))
                    idx = end
                    continue
                } else {
                    out += ns.substring(from: idx)
                    break
                }
            }
            let bang = ch == 33
            if (bang && idx + 2 < len && ns.character(at: idx + 1) == 91 && ns.character(at: idx + 2) == 91) || (!bang && ch == 91 && idx + 1 < len && ns.character(at: idx + 1) == 91) {
                let openEnd = bang ? idx + 3 : idx + 2
                let close = ns.range(of: "]]", options: [], range: NSRange(location: openEnd, length: len - openEnd))
                if close.location != NSNotFound {
                    let fullRange = NSRange(location: idx, length: close.location + 2 - idx)
                    let inner = ns.substring(with: NSRange(location: openEnd, length: close.location - openEnd))
                    let parsed = splitWikiInner(inner)
                    if !parsed.target.isEmpty, let oldEntry = before.resolvedEntry(parsed.target, from: oldSourcePath) {
                        let desired = moved[oldEntry.relativePath] ?? oldEntry.relativePath
                        let targetMoved = moved[oldEntry.relativePath] != nil
                        let stillValid = !targetMoved && after.resolvedEntry(parsed.target, from: newSourcePath)?.relativePath == desired
                        if !stillValid {
                            let nextTarget = shortestWikiTarget(to: desired, from: newSourcePath, in: after)
                            let fragPart = parsed.fragment.isEmpty ? "" : (parsed.usedCaretWithoutHash ? parsed.fragment : "#" + parsed.fragment)
                            let aliasPart = parsed.alias.map { "|" + $0 } ?? ""
                            out += (bang ? "![[" : "[[") + nextTarget + fragPart + aliasPart + "]]"
                            idx = close.location + 2
                            continue
                        }
                    }
                    out += ns.substring(with: fullRange)
                    idx = close.location + 2
                    continue
                }
            }
            if (bang && idx + 1 < len && ns.character(at: idx + 1) == 91) || (!bang && ch == 91) {
                let labelStart = bang ? idx + 2 : idx + 1
                var j = labelStart
                while j < len && ns.character(at: j) != 93 { j += 1 }
                if j + 1 < len && ns.character(at: j) == 93 && ns.character(at: j + 1) == 40 {
                    var k = j + 2
                    var depth = 1
                    while k < len && depth > 0 {
                        let c = ns.character(at: k)
                        if c == 40 { depth += 1 } else if c == 41 { depth -= 1 }
                        k += 1
                    }
                    if depth == 0 {
                        let fullRange = NSRange(location: idx, length: k - idx)
                        let label = ns.substring(with: NSRange(location: labelStart, length: j - labelStart))
                        let rawDest = ns.substring(with: NSRange(location: j + 2, length: (k - 1) - (j + 2)))
                        let trimmedDest = rawDest.trimmingCharacters(in: .whitespaces)
                        var urlPart = trimmedDest
                        var titleSuffix = ""
                        var angled = false
                        if trimmedDest.hasPrefix("<"), let gt = trimmedDest.firstIndex(of: ">") {
                            angled = true
                            urlPart = String(trimmedDest[trimmedDest.index(after: trimmedDest.startIndex)..<gt])
                            titleSuffix = String(trimmedDest[trimmedDest.index(after: gt)...])
                        } else if let sp = trimmedDest.firstIndex(where: \.isWhitespace) {
                            urlPart = String(trimmedDest[..<sp])
                            titleSuffix = String(trimmedDest[sp...])
                        }
                        if !urlPart.hasPrefix("#"), !urlPart.isEmpty,
                           urlPart.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) == nil {
                            let parts = urlPart.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                            let pathPart = String(parts[0])
                            let fragSuffix = parts.count > 1 ? "#" + String(parts[1]) : ""
                            if !pathPart.isEmpty, let oldEntry = before.resolvedEntry(pathPart, from: oldSourcePath) {
                                let desired = moved[oldEntry.relativePath] ?? oldEntry.relativePath
                                let targetMoved = moved[oldEntry.relativePath] != nil
                                let stillValid = !targetMoved && after.resolvedEntry(pathPart, from: newSourcePath)?.relativePath == desired
                                if !stillValid {
                                    let rel = relativeMarkdownTarget(to: desired, from: newSourcePath)
                                    let formatted: String
                                    if angled || rel.contains(" ") {
                                        formatted = "<" + rel + fragSuffix + ">"
                                    } else {
                                        formatted = rel + fragSuffix
                                    }
                                    out += (bang ? "![" : "[") + label + "](" + formatted + titleSuffix + ")"
                                    idx = k
                                    continue
                                }
                            }
                        }
                        out += ns.substring(with: fullRange)
                        idx = k
                        continue
                    }
                }
            }
            out += ns.substring(with: NSRange(location: idx, length: 1))
            idx += 1
        }
        return out
    }

    private static func isASCIIWordUnit(_ u: unichar) -> Bool {
        (u >= 48 && u <= 57) || (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || u == 95
    }

    static func findUnlinkedMentions(of names: [String], in text: String, limit: Int = 3) -> [(match: String, snippet: String, location: Int, length: Int)] {
        let candidates = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
            .sorted { $0.count > $1.count }
        guard !candidates.isEmpty else { return [] }
        let nsFull = text as NSString
        let lines = text.components(separatedBy: "\n")
        var bodyStartLine = 0
        if let first = lines.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\r")), first == "---" {
            for i in 1..<lines.count {
                let t = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if t == "---" || t == "..." { bodyStartLine = i + 1; break }
            }
        }
        var fence: Character? = nil
        var offset = 0
        var results: [(match: String, snippet: String, location: Int, length: Int)] = []

        for i in lines.indices {
            let rawLine = lines[i]
            let lineLen = (rawLine as NSString).length
            defer { offset += lineLen + 1 }
            guard i >= bodyStartLine else { continue }
            let cleanLine = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if let marker = fenceMarker(cleanLine) {
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                continue
            }
            guard fence == nil else { continue }
            if i == bodyStartLine && (cleanLine.hasPrefix("# ") || cleanLine.hasPrefix("#\t")) { continue }
            let scrubbed = scrubCodeAndLinks(in: rawLine, scrubWikiLinks: true, scrubMarkdownLinks: true)
            let nsLine = scrubbed as NSString
            guard nsLine.length == lineLen else { continue }
            var usedRanges: [NSRange] = []
            for name in candidates {
                var searchRange = NSRange(location: 0, length: lineLen)
                while searchRange.length > 0 && results.count < limit {
                    let hit = nsLine.range(of: name, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
                    guard hit.location != NSNotFound else { break }
                    let nextLoc = hit.location + max(1, hit.length)
                    searchRange = NSRange(location: nextLoc, length: max(0, lineLen - nextLoc))
                    if usedRanges.contains(where: { NSIntersectionRange($0, hit).length > 0 }) { continue }
                    let firstChar = nsLine.character(at: hit.location)
                    let lastChar = nsLine.character(at: hit.location + hit.length - 1)
                    if isASCIIWordUnit(firstChar), hit.location > 0 {
                        let prev = nsLine.character(at: hit.location - 1)
                        if isASCIIWordUnit(prev) || prev == 47 || prev == 46 { continue }
                    }
                    if isASCIIWordUnit(lastChar), hit.location + hit.length < lineLen {
                        let next = nsLine.character(at: hit.location + hit.length)
                        if isASCIIWordUnit(next) || next == 47 || next == 46 { continue }
                    }
                    usedRanges.append(hit)
                    let globalLoc = offset + hit.location
                    guard globalLoc + hit.length <= nsFull.length else { continue }
                    let matched = nsFull.substring(with: NSRange(location: globalLoc, length: hit.length))
                    let snipStart = max(0, hit.location - 26)
                    let snipLen = min(lineLen - snipStart, hit.length + 72)
                    let rawOriginalLine = rawLine as NSString
                    let snip = (snipStart > 0 ? "…" : "") + rawOriginalLine.substring(with: NSRange(location: snipStart, length: snipLen)).trimmingCharacters(in: .whitespacesAndNewlines)
                    results.append((matched, snip, globalLoc, hit.length))
                }
                if results.count >= limit { return results }
            }
        }
        return results
    }

    static func substituteTemplate(_ text: String, title: String, moduleName: String, now: Date = Date()) -> String {
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let dateStr = df.string(from: now)
        df.dateFormat = "HH:mm"
        let timeStr = df.string(from: now)
        let dateTimeStr = "\(dateStr) \(timeStr)"
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "New Page" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = stripLeadingMatchingHeading(text, fallbackTitle: cleanTitle)
        for (token, value) in [
            ("{{date}}", dateStr), ("{{DATE}}", dateStr),
            ("{{time}}", timeStr), ("{{TIME}}", timeStr),
            ("{{datetime}}", dateTimeStr), ("{{DATETIME}}", dateTimeStr),
            ("{{title}}", cleanTitle), ("{{TITLE}}", cleanTitle),
            ("{{module}}", moduleName), ("{{MODULE}}", moduleName)
        ] {
            out = out.replacingOccurrences(of: token, with: value)
        }
        return out
    }

    private static func stripLeadingMatchingHeading(_ text: String, fallbackTitle: String) -> String {
        let firstLine = text.prefix { !$0.isNewline }
        guard firstLine.hasPrefix("# ") || firstLine.hasPrefix("#\t") else { return text }
        let heading = firstLine.dropFirst(2).trimmingCharacters(in: .whitespaces)
        if heading == "{{title}}" || heading == "{{TITLE}}" || heading.compare(fallbackTitle, options: .caseInsensitive) == .orderedSame {
            var rest = Substring(text).drop { !$0.isNewline }
            for _ in 0..<2 where rest.first?.isNewline == true { rest = rest.dropFirst() }
            return String(rest)
        }
        return text
    }
}
