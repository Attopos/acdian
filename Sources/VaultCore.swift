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
    /// Worked out once: views filter the whole vault by it on every redraw,
    /// and reading it from the URL each time costs about 5 ms per 10,000 files.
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

/// A snapshot of a local vault. File links are resolved only against indexed,
/// regular files whose current physical location remains inside the vault.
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
                // A file iCloud has not downloaded is listed under its real name.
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
                // Do not descend through directory aliases: this prevents cycles
                // and duplicate trees while permitting in-vault file symlinks.
                // A file can disappear while another application updates the
                // vault. A broken alias should not prevent opening other notes.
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
        // Canonically equivalent Unicode paths are the same filesystem name on
        // macOS. Keep the exact spelling separately from case-insensitive lookup.
        byPath = Dictionary(files.map { (Self.key($0.relativePath), $0) }, uniquingKeysWith: { first, _ in first })
        byFoldedPath = Dictionary(grouping: files, by: { Self.foldedKey($0.relativePath) })
        byBasename = Dictionary(grouping: files, by: { Self.foldedKey($0.name) })
    }

    private init(root: URL, entries: [VaultEntry], files: [VaultEntry], byPath: [String: VaultEntry],
                 byFoldedPath: [String: [VaultEntry]], byBasename: [String: [VaultEntry]]) {
        self.root = root; self.entries = entries; self.files = files
        self.byPath = byPath; self.byFoldedPath = byFoldedPath; self.byBasename = byBasename
    }

    /// The same index with a new tree, and with the files `gone` matches taken
    /// out and `added` put in. The sorted file list and the lookups are updated
    /// rather than rebuilt: rebuilding them takes about 40 ms per 10,000 files,
    /// which a sidebar drop or rename would otherwise spend on the main thread.
    private func updating(entries: [VaultEntry], removing gone: (VaultEntry) -> Bool = { _ in false }, adding added: [VaultEntry] = []) -> VaultIndex {
        var byPath = self.byPath, byFoldedPath = self.byFoldedPath, byBasename = self.byBasename
        func drop(_ file: VaultEntry, from table: inout [String: [VaultEntry]], key: String) {
            guard var list = table[key] else { return }
            list.removeAll { $0.relativePath == file.relativePath }
            table[key] = list.isEmpty ? nil : list
        }
        // A file added again at a path already listed replaces it. Paths are
        // compared as bytes: hashing or comparing 10,000 of them as Unicode
        // text would cost more than the rest of the update.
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
        // Merged into the sorted list. Files moved together usually sit next to
        // each other in it, so most need one comparison, not a search.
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

    /// The same index with one more top-level file, placed where a rescan would
    /// list it, so a page just created shows without walking the whole folder.
    func addingTopLevelFile(_ file: VaultEntry) -> VaultIndex { addingFile(file) }

    /// The same index with one more file in an existing folder, placed where a rescan would list it.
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

    /// The same index with one more empty folder, placed where a rescan would list it.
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

    /// The same index after moving an item, and everything inside it, from
    /// `old` to `new`, placed where a rescan would place it.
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
    /// The same index after an item was reordered within its folder.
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

    /// The same index after renaming an item in place: it and everything inside
    /// it get their new paths, and its folder is ordered as a rescan would order it.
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

    /// The same index without an item and, for a folder, everything inside it.
    func removing(_ path: String) -> VaultIndex {
        // A rescan spells names as the disk does, which can differ in Unicode
        // form from a name just typed, so the listed spelling is the one matched.
        let relativePath = Self.find(path, in: entries)?.relativePath ?? path
        // Compared as bytes, like the paths in `updating`.
        func gone(_ path: String) -> Bool { path.utf8.starts(with: relativePath.utf8) && (path.utf8.count == relativePath.utf8.count || path.utf8.dropFirst(relativePath.utf8.count).first == UInt8(ascii: "/")) }
        // Only the folders on the way to the item are rebuilt.
        func prune(_ list: [VaultEntry]) -> [VaultEntry] {
            list.filter { !gone($0.relativePath) }.map { entry in
                guard entry.isDirectory, relativePath.hasPrefix(entry.relativePath + "/") else { return entry }
                return VaultEntry(relativePath: entry.relativePath, url: entry.url, name: entry.name, isDirectory: true,
                                  children: prune(entry.children ?? []), modified: entry.modified, size: entry.size)
            }
        }
        return updating(entries: prune(entries), removing: { gone($0.relativePath) })
    }

    /// Resolves Obsidian wiki targets and ordinary local Markdown links.
    /// The containing note's relative path supplies the relative-link base.
    /// Ambiguous bare names deliberately return nil instead of opening a guess.
    func resolve(_ rawTarget: String, from currentPath: String) -> URL? {
        locate(rawTarget, from: currentPath, secureURL)
    }

    /// The listed file a link points to, by the same rules as `resolve` but
    /// without touching the disk, for counting links between known pages.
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
        // Split syntax before decoding, so an encoded # or | in a filename is
        // not mistaken for a heading or wiki display label.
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
        // Schemes, protocol-relative URLs, and external links never become a
        // local basename fallback.
        guard !target.hasPrefix("//"),
              target.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) == nil else { return nil }

        guard let current = Self.normalizedPath(currentPath, base: []) else { return nil }
        let currentDirectory = current.split(separator: "/").dropLast().map(String.init)
        let isRooted = target.hasPrefix("/")
        let usesTraversal = target.split(separator: "/").contains("..")
        let base = isRooted ? [] : currentDirectory
        guard let relative = Self.normalizedPath(target, base: base) else { return nil }
        var paths = [relative]
        // Explicit ../ traversal has exactly one meaning; do not reinterpret it
        // as a vault-root path if its first candidate does not exist.
        if !isRooted && !usesTraversal,
           let rooted = Self.normalizedPath(target, base: []), !paths.contains(rooted) {
            paths.append(rooted)
        }
        for path in paths {
            if let found = lookupWithMarkdownExtension(path, accept) { return found }
        }

        // Bare attachment and note names can live anywhere in an Obsidian vault.
        guard !target.contains("/") else { return nil }
        for name in [target, target + ".md", target + ".markdown"] {
            if let candidates = byBasename[Self.foldedKey(name)] {
                guard candidates.count == 1 else { return nil }
                return accept(candidates[0])
            }
        }
        return nil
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
        // A listing-built index (iOS) names files iCloud may not have downloaded
        // yet, so nothing is on disk to check; its builder admits no links.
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
/// One item the platform lists in the pages folder, downloaded or not.
struct VaultListing {
    let relativePath: String
    let isDirectory: Bool
    let modified: Date?
    let size: Int
}

extension VaultIndex {
    /// Builds the index from a listing instead of walking the disk, so a page
    /// still in iCloud appears under its real name. Folders that hold listed
    /// items need no entry of their own; empty ones do.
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

/// A file's modification date and size, read without opening it: a cheap way
/// to tell whether text read earlier may no longer be what is on disk.
struct FileStamp: Equatable {
    let modified: Date?
    let size: Int

    init(modified: Date?, size: Int) {
        self.modified = modified
        self.size = size
    }

    /// The stamp a directory scan recorded for a file.
    init(_ entry: VaultEntry) {
        self.init(modified: entry.modified, size: entry.size)
    }

    /// The file's current stamp. URL resource values are cached per URL
    /// object, so the file system is asked directly.
    init?(of url: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.standardizedFileURL.resolvingSymlinksInPath().path) else { return nil }
        self.init(modified: attributes[.modificationDate] as? Date, size: (attributes[.size] as? NSNumber)?.intValue ?? 0)
    }
}

/// Three-way merging of a page's text. Lines changed on one side only are taken
/// silently; lines changed differently on both sides are both kept, each in a
/// callout naming where it came from, so nothing is lost.
enum PageMerge {
    struct Outcome { let text: String; let clean: Bool }
    static var deviceName: String {
        #if os(macOS)
        return Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        #else
        return ProcessInfo.processInfo.hostName
        #endif
    }
    /// For each line of `old`, its line in `new`, or nil when it did not survive.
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
    /// Neighbouring lines edited on different sides form one region but do not
    /// overlap; with no lines added or removed they can be merged one by one.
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
        // Each stable line, unchanged on both sides, closes the region before it.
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

    /// Folds every unresolved iCloud conflict version of a page into the page,
    /// then marks them resolved and removes them. Returns true if it changed anything.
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

/// Item-by-item merging of the small JSON files that travel with the pages.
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

    /// Merges a page's comments by thread and reply. Something present in
    /// `base` but gone from `local` was deleted here, and leaves a tombstone so
    /// the other device cannot bring it back. Files without tombstones read as before.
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
            // "Solved" changed here wins; otherwise the other device's value does.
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

    /// Two versions of the sidebar order, merged folder by folder: names only
    /// one side has are kept, after the ones both have.
    static func order(_ current: [String: [String]], _ other: [String: [String]]) -> [String: [String]] {
        current.merging(other) { mine, theirs in mine + theirs.filter { !mine.contains($0) } }
    }
    /// Card Index saved cards: a union, except that a card un-saved here stays
    /// un-saved on every device, until someone saves it again.
    static func saved(base: [String], local: [String], disk: [String], removed: [String: Double], now: Double) -> (saved: [String], removed: [String: Double]) {
        var tombstones = removed
        for key in base where !local.contains(key) { tombstones[key] = now }
        for key in local where !base.contains(key) { tombstones[key] = nil }
        var result: [String] = []
        for key in disk + local where tombstones[key] == nil && !result.contains(key) { result.append(key) }
        return (result, tombstones)
    }

    /// Folds iCloud's conflict versions of a data file into it, then removes them.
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

/// The last text of each page known to match the disk, kept outside the synced
/// folder, as the common ancestor when a page's versions have to be merged.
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

/// What the pages folder looks like when iCloud holds a file's content instead
/// of this device: either a hidden `.Name.md.icloud` stub, or a "dataless" file
/// under the real name whose bytes arrive when something reads it.
enum CloudFiles {
    static func logicalName(ofPlaceholder name: String) -> String? {
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 else { return nil }
        return String(name.dropFirst().dropLast(7))
    }
    static func placeholder(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
    }
    /// True when the file's content is not on this device yet. Cheap: it never
    /// opens the file, so asking does not start a download.
    static func isNotDownloaded(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return access(placeholder(of: url).path, F_OK) == 0 }
        let dataless: UInt32 = 0x40000000 // SF_DATALESS
        return info.st_flags & dataless != 0
    }
    /// True for a folder kept in an iCloud container; only those need merging.
    static func isSynced(_ root: URL) -> Bool { root.path.contains("/Library/Mobile Documents/") }
    static func requestDownload(_ url: URL) { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }

    /// True when iCloud has finished with an item and everything inside it: all
    /// of it is here, nothing is moving, nothing is in conflict. Anything it
    /// cannot tell counts as not settled. Missing content is asked for, so a
    /// later check can succeed.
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

    /// Reads through NSFileCoordinator, which waits for iCloud to deliver the
    /// file. Blocks the caller, so never on the main thread; past the timeout
    /// the read is cancelled and throws.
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

/// Writes in the pages folder go through NSFileCoordinator, so the iCloud sync
/// daemon never sees or replaces a file halfway through a change.
enum FileCoordination {
    /// Runs `body` while holding coordinated write access to every item. Several
    /// items are taken together, so no other process gets in between them.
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
    /// Moves items as one coordinated operation; `body` does the renames.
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

    /// Reads a page that iCloud may still be delivering or updating. Off the main thread only.
    static func readMarkdownSynced(at url: URL, allowedRoot: URL? = nil, timeout: TimeInterval = 120) throws -> String {
        try CloudFiles.coordinatedRead(url, timeout: timeout) { try readMarkdown(at: $0, allowedRoot: allowedRoot) }
    }

    /// expectedContent is the original decoded text. nil permits creating a new
    /// file only. Existing UTF-8 BOMs are preserved on save.
    static func saveMarkdown(_ text: String, at url: URL, expectedContent: String?, allowedRoot: URL? = nil) throws {
        // Write to the physical file so atomic replacement preserves an in-vault
        // symbolic link rather than replacing the link itself with a plain file.
        let target = try checkedURL(url, allowedRoot: allowedRoot)
        // The read, compare and replace share one coordinated write, so the
        // compare also holds against the sync daemon.
        try FileCoordination.writing(target, options: .forReplacing) {
            try replaceMarkdown(text, target: target, url: url, expectedContent: expectedContent, allowedRoot: allowedRoot)
        }
    }

    enum SaveOutcome: Equatable { case saved, merged(String) }
    /// Saves `text`, whose common ancestor with the disk is `base`. If the disk
    /// changed meanwhile the two are merged, all inside one coordinated write.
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
    /// For a caller already holding a coordinated write on the file.
    static func overwriteHeld(_ text: String, at url: URL, allowedRoot: URL?, previous: String) throws {
        try replaceMarkdown(text, target: try checkedURL(url, allowedRoot: allowedRoot), url: url, expectedContent: previous, allowedRoot: allowedRoot)
    }

    private static func replaceMarkdown(_ text: String, target: URL, url: URL, expectedContent: String?, allowedRoot: URL?) throws {
        let fm = FileManager.default
        // A name iCloud has not downloaded yet is still taken.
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
            // Prepared outside the pages folder, so sync never picks it up, but
            // on the target's own volume, so the replacement stays atomic.
            let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
            defer { try? fm.removeItem(at: folder) }
            let temporary = folder.appendingPathComponent(UUID().uuidString)
            try data.write(to: temporary, options: .withoutOverwriting)
            // Recheck after preparing the replacement, immediately before the
            // atomic operation. Other editors do not share a compare-and-swap
            // protocol, so callers should still avoid simultaneous editing.
            guard try checkedURL(url, allowedRoot: allowedRoot) == target,
                  try Data(contentsOf: target) == originalData else {
                throw VaultCoreError.conflict(url)
            }
            _ = try fm.replaceItemAt(target, withItemAt: temporary)
        } else {
            // Unlike an existence check followed by an overwrite, this also
            // refuses a file created by another app in the meantime.
            guard try checkedURL(url, allowedRoot: allowedRoot) == target else {
                throw VaultCoreError.conflict(url)
            }
            try data.write(to: target, options: .withoutOverwriting)
        }
    }

    /// Replaces a small data file inside the pages folder in one step.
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

/// Where a dragged page lands: inside `folder` ("" is the vault root), before
/// or after the sibling named `anchor`, or at the end when there is none.
struct PageDropTarget: Equatable {
    let folder: String
    var anchor: String? = nil
    var after = false
}

/// Sidebar order and moves. A custom order per folder is kept in a hidden
/// `.acdian-order.json` at the vault root; names it does not list keep the
/// default order after the listed ones. Moves never overwrite: an occupied
/// name gets a number suffix, as restoring from the trash does.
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
    func saveOrder(_ order: [String: [String]]) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileCoordination.write(encoder.encode(order), to: root.appendingPathComponent(Self.orderFileName))
    }

    /// Reads the order, changes it and writes it back as one coordinated write,
    /// so another device's order is never written over.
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

    /// Moves `path` to `target` and records its place. Returns the new relative path.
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
        // A folder cannot be moved into itself or anything inside it.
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
                // Folder orders inside a moved folder follow it to its new path.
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
    /// Creates a folder inside `folder`, numbering the name if it is taken, and
    /// places it right after `anchor`, or first in the folder without one.
    /// Returns the new relative path.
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
    /// Renames an item where it is and keeps its place in the sidebar.
    /// Returns the new relative path.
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
        // A case-only change on a case-insensitive disk names the same item.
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
    /// The vault root itself, or a real (non-alias) location inside it.
    private func inside(_ url: URL) -> Bool {
        let physical = url.standardizedFileURL.resolvingSymlinksInPath()
        return physical.pathComponents == root.pathComponents || VaultIndex.contains(physical, in: root)
    }
    /// The names in a folder as the sidebar shows them.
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

/// Comments on a page live in a hidden file beside it, `.<page name>.comments.json`,
/// so the page's own Markdown is never changed. The editor writes and reads
/// its contents; here it is only stored, and kept with the page when the page
/// is renamed, moved, sent to the trash or restored.
///
/// Nothing here may lose a comment: every change first keeps the previous
/// version in a history outside the pages folder, a damaged file is never
/// overwritten without being kept, iCloud's conflict copies are folded in,
/// and comments left behind by a page moved in another app find it again.
enum PageComments {
    static let maximumSize = 4_000_000
    static let suffix = ".comments.json"
    static func sidecarName(_ pageName: String) -> String { "." + pageName + suffix }
    static func sidecar(of page: URL) -> URL { page.deletingLastPathComponent().appendingPathComponent(sidecarName(page.lastPathComponent)) }
    /// The page name a comments file belongs to, or nil for any other name.
    static func pageName(ofSidecar name: String) -> String? {
        guard name.hasPrefix("."), name.hasSuffix(suffix), name.count > suffix.count + 1 else { return nil }
        let page = String(name.dropFirst().dropLast(suffix.count))
        guard !page.hasPrefix("."), page.lowercased().hasSuffix(".md") else { return nil }
        return page
    }
    /// The page at `path`, or nil when the path is not a Markdown page inside the vault.
    private static func page(_ path: String, root: URL) -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.hasPrefix(".") }),
              parts.last!.lowercased().hasSuffix(".md") else { return nil }
        let url = root.appendingPathComponent(path)
        guard VaultIndex.contains(url.standardizedFileURL, in: root.standardizedFileURL) else { return nil }
        return url
    }
    /// Where the last-seen comments live for merging; off unless the app turns it on.
    nonisolated(unsafe) static var baseStore: PageBases?
    /// Earlier versions of every page's comments; off unless the app turns it on.
    nonisolated(unsafe) static var history: CommentHistory?

    /// True for text that reads as a comments file.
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
            // A damaged file is kept, and the newest good version is shown instead;
            // the next save then replaces the damage with it.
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
    /// Brings a comments file iCloud has not downloaded onto this device, and
    /// folds in any conflict copies iCloud made of it.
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
    /// Stores the comments of the page at `path`; nil or empty removes the file.
    /// Nothing is written for a page that is no longer there, so a late save
    /// for a renamed page cannot leave comments under its old name.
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
        // The read, merge and replace share one coordinated write, so another
        // device or app cannot slip a change in between.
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
    /// Adds which page file the comments belong to, so comments left behind
    /// when another app renames or moves the page can find it again.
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
    /// Runs `move`, which moves a page, and takes the page's comments along,
    /// all in one coordinated operation.
    static func movingPage(from old: URL, to new: URL, isDirectory: Bool, _ move: () throws -> Void) throws {
        let pairs: [(from: URL, to: URL)] = isDirectory ? [(old, new)] : [(old, new), (sidecar(of: old), sidecar(of: new))]
        try FileCoordination.moving(pairs) {
            try move()
            if !isDirectory { follow(from: old, to: new) }
        }
    }
    /// Moves a page's comments after the page itself moved from `old` to `new`.
    /// A comments file already at the new name belongs to no page, as the page
    /// could only move to a free name; it is folded into the moving one.
    private static func follow(from old: URL, to new: URL) {
        let source = sidecar(of: old), destination = sidecar(of: new)
        guard source.path != destination.path, FileManager.default.fileExists(atPath: source.path) else { return }
        if let waiting = readFile(destination), isValid(waiting), let moving = readFile(source), isValid(moving),
           let both = MetadataMerge.comments(base: nil, local: moving, disk: waiting, now: Date().timeIntervalSince1970 * 1000) {
            try? Data(both.utf8).write(to: source, options: .atomic)
        }
        _ = Darwin.rename(source.path, destination.path)
    }

    // MARK: Comments left behind

    /// Comments files in `folders` (paths in the vault, "" for its top) whose page is not there.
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

    /// Comments files whose page is gone are matched to the page that most
    /// likely is the same one, moved or renamed in another app, and moved
    /// beside it. A file with no clear match stays where it is, untouched.
    /// Returns the page paths that received comments.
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
        // The same file on this Mac, under a new name or in a new folder.
        if let number = info?["file"] as? Int, info?["device"] as? String == PageMerge.deviceName {
            let same = candidates.filter { fileNumber(root.appendingPathComponent($0)) == number }
            if same.count == 1 { return same.first }
        }
        let threads = object["threads"] as? [[String: Any]] ?? []
        let quotes = threads.compactMap { $0["quote"] as? String }.filter { $0.count >= 4 }
        let sameName = candidates.filter { ($0 as NSString).lastPathComponent == oldName }
        if quotes.isEmpty {
            // Only page comments: the page name is all there is to go by.
            return sameName.count == 1 ? sameName.first : nil
        }
        func score(_ path: String) -> Double {
            guard let text = try? VaultFileIO.readMarkdown(at: root.appendingPathComponent(path)) else { return 0 }
            return Double(quotes.filter { text.contains($0) }.count) / Double(quotes.count)
        }
        // Nearby pages first; reading the whole vault is the last resort.
        let near = candidates.filter { ($0 as NSString).deletingLastPathComponent == folder }
        for group in [sameName, near, candidates] {
            let scored = group.map { ($0, score($0)) }.filter { $0.1 >= 0.5 }.sorted { $0.1 > $1.1 }
            if let best = scored.first, scored.count == 1 || scored[1].1 < best.1 { return best.0 }
            if !scored.isEmpty { return nil }
        }
        return nil
    }

    // MARK: Recovery

    /// Brings back comments that an earlier version of the page's comments had
    /// and the current one lacks, newest earlier version first. Returns how
    /// many comment threads came back.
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
    /// Both versions' comments together, forgetting deletions, so an earlier
    /// version can bring back what was deleted.
    private static func union(_ current: String?, _ earlier: String) -> String? {
        func clean(_ json: String?) -> String? {
            guard let data = json?.data(using: .utf8), var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            object["deletedThreads"] = nil; object["deletedReplies"] = nil
            return (try? JSONSerialization.data(withJSONObject: object)).flatMap { String(data: $0, encoding: .utf8) }
        }
        return MetadataMerge.comments(base: nil, local: clean(current), disk: clean(earlier), now: Date().timeIntervalSince1970 * 1000)
    }
}

/// Earlier versions of each page's comments, kept outside the pages folder so
/// neither iCloud nor another app can take them away. A version is kept
/// whenever the comments themselves change (not just where they sit in the
/// text), at most every few minutes otherwise, and the newest 60 per page stay.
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
    /// What the comments say, leaving out where they sit, to tell real changes from moves.
    static func substance(_ json: String) -> String {
        guard let data = json.data(using: .utf8), let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return json }
        let threads = (object["threads"] as? [[String: Any]] ?? []).map { thread -> [String: Any] in
            var kept: [String: Any] = [:]
            for key in ["id", "solved", "replies", "whole"] { kept[key] = thread[key] }
            return kept
        }
        return (try? JSONSerialization.data(withJSONObject: threads, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? json
    }
    /// Newest first.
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
    /// Every kept version, newest first.
    func versions(root: URL, path: String) -> [String] {
        files(folder(root: root, path: path)).compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
    func newestValid(root: URL, path: String) -> String? {
        versions(root: root, path: path).first { PageComments.isValid($0) }
    }
}
