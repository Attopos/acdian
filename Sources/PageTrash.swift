import Foundation
import Darwin

final class PageTrash {
    static let retentionInterval: TimeInterval = 15 * 24 * 60 * 60

    struct Entry: Codable, Identifiable, Equatable {
        let id: UUID
        let originalRelativePath: String
        let name: String
        let isDirectory: Bool
        let deletedAt: Date
        let expiresAt: Date
    }

    enum TrashError: LocalizedError {
        case unsafeStorage, invalidEntry, missingEntry, expiredEntry, recoveryRequired

        var errorDescription: String? {
            switch self {
            case .unsafeStorage: return "无法安全访问垃圾桶。"
            case .invalidEntry: return "垃圾桶项目无效或已损坏。"
            case .missingEntry: return "找不到垃圾桶项目。"
            case .expiredEntry: return "此项目已超过 15 天保留期限，无法恢复。"
            case .recoveryRequired: return "删除尚未完成，文件已保留在垃圾桶中。"
            }
        }
    }

    private struct Pending: Codable {
        let id: UUID
        let originalRelativePath: String
        let name: String
        let isDirectory: Bool
    }

    private final class Directory {
        let fd: Int32
        init(_ fd: Int32) { self.fd = fd }
        deinit { Darwin.close(fd) }
    }

    private let root: URL
    private let rootDirectory: Directory
    private let nowDate: () -> Date
    private let isSettled: (URL) -> Bool
    private let lock = NSRecursiveLock()
    static let drawingName = "drawing.data"
    private let storageName = ".acdian-trash"
    private let metadataName = "metadata.json"
    private let pendingName = "pending.json"
    private let payloadName = "payload"
    private let commentsName = "comments.json"

    private static func drawingSidecarName(_ name: String) -> String {
        "." + name + ".drawing"
    }

    private static func drawingSidecar(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(drawingSidecarName(url.lastPathComponent))
    }

    init(root: URL, nowDate: @escaping () -> Date = Date.init, isSettled: @escaping (URL) -> Bool = CloudFiles.isSettled) throws {
        guard root.isFileURL else { throw VaultCoreError.notDirectory(root) }
        let canonical = root.standardizedFileURL.resolvingSymlinksInPath()
        let descriptor = Darwin.open(canonical.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw Self.systemError(path: canonical.path) }
        self.root = canonical
        self.rootDirectory = Directory(descriptor)
        self.nowDate = nowDate
        self.isSettled = isSettled
    }

    private var storageURL: URL { root.appendingPathComponent(storageName, isDirectory: true) }

    @discardableResult func moveToTrash(relativePath: String) throws -> Entry {
        lock.lock(); defer { lock.unlock() }
        _ = try checkedComponents(relativePath)
        let source = root.appendingPathComponent(relativePath)
        if !FileManager.default.fileExists(atPath: source.path), CloudFiles.isNotDownloaded(source) {
            CloudFiles.requestDownload(source)
            throw CloudFiles.ReadError.timedOut
        }
        return try FileCoordination.writing([(source, .forMoving), (PageComments.sidecar(of: source), .forMoving), (Self.drawingSidecar(of: source), .forMoving), (storageURL, .forMerging)]) { _ in
            try coordinatedMoveToTrash(relativePath: relativePath)
        }
    }

    private func coordinatedMoveToTrash(relativePath: String) throws -> Entry {
        let components = try checkedComponents(relativePath)
        let parent = try sourceParent(components, create: false)
        let name = components.last!
        guard let source = try node(parent.fd, name), Self.isDirectory(source) || Self.isRegular(source) else {
            throw VaultCoreError.unsafeLocation(root.appendingPathComponent(relativePath))
        }
        let storage = try trashDirectory(create: true)!
        let id = UUID(), directoryName = id.uuidString
        guard mkdirat(storage.fd, directoryName, 0o700) == 0 else { throw Self.systemError() }
        let directory = try openDirectory(storage.fd, directoryName)
        let pending = Pending(id: id, originalRelativePath: relativePath, name: name, isDirectory: Self.isDirectory(source))
        do {
            try writeJSON(pending, to: pendingName, in: directory.fd)
            try move(parent.fd, name, directory.fd, payloadName)
        } catch {
            removeRecords(in: directory.fd)
            _ = unlinkat(storage.fd, directoryName, AT_REMOVEDIR)
            throw error
        }

        let deletedAt = nowDate()
        let entry = Entry(id: id, originalRelativePath: relativePath, name: name,
                          isDirectory: pending.isDirectory, deletedAt: deletedAt,
                          expiresAt: deletedAt.addingTimeInterval(Self.retentionInterval))
        do {
            guard valid(entry), let stored = try node(directory.fd, payloadName),
                  stored.st_dev == source.st_dev, stored.st_ino == source.st_ino,
                  try validPayload(directory.fd, isDirectory: entry.isDirectory) else { throw TrashError.invalidEntry }
            try writeJSON(entry, to: metadataName, in: directory.fd)
            _ = unlinkat(directory.fd, pendingName, 0)
            if !entry.isDirectory {
                _ = renameatx_np(parent.fd, PageComments.sidecarName(name), directory.fd, commentsName, UInt32(RENAME_EXCL))
                _ = renameatx_np(parent.fd, Self.drawingSidecarName(name), directory.fd, Self.drawingName, UInt32(RENAME_EXCL))
            }
            _ = fsync(parent.fd)
            _ = fsync(storage.fd)
            return entry
        } catch {
            do {
                try move(directory.fd, payloadName, parent.fd, name)
                removeRecords(in: directory.fd)
                _ = unlinkat(storage.fd, directoryName, AT_REMOVEDIR)
            } catch { throw TrashError.recoveryRequired }
            throw error
        }
    }

    func entries() throws -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        guard let storage = try trashDirectory(create: false) else { return [] }
        var result: [Entry] = []
        for name in try names(in: storage.fd) {
            guard let id = UUID(uuidString: name), name == id.uuidString,
                  let directory = try? openDirectory(storage.fd, name),
                  let entry = try? validatedEntry(id, in: directory.fd) else { continue }
            result.append(entry)
        }
        return result.sorted {
            if $0.deletedAt != $1.deletedAt { return $0.deletedAt > $1.deletedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    @discardableResult func restore(_ id: UUID) throws -> URL {
        lock.lock(); defer { lock.unlock() }
        let entryDir = storageURL.appendingPathComponent(id.uuidString, isDirectory: true)
        let payloadURL = entryDir.appendingPathComponent(payloadName)
        if !FileManager.default.fileExists(atPath: payloadURL.path), CloudFiles.isNotDownloaded(payloadURL) {
            CloudFiles.requestDownload(payloadURL)
            throw CloudFiles.ReadError.timedOut
        }
        var items: [(url: URL, options: NSFileCoordinator.WritingOptions)] = [(entryDir, .forMoving)]
        if let storage = try? trashDirectory(create: false), let directory = try? openDirectory(storage.fd, id.uuidString), let entry = try? validatedEntry(id, in: directory.fd) {
            items.append((root.appendingPathComponent(entry.originalRelativePath).deletingLastPathComponent(), .forMerging))
        }
        return try FileCoordination.writing(items) { _ in try coordinatedRestore(id) }
    }

    private func coordinatedRestore(_ id: UUID) throws -> URL {
        guard let storage = try trashDirectory(create: false) else { throw TrashError.missingEntry }
        guard let item = try node(storage.fd, id.uuidString) else { throw TrashError.missingEntry }
        guard Self.isDirectory(item) else { throw TrashError.invalidEntry }
        let directory = try openDirectory(storage.fd, id.uuidString)
        let entry = try validatedEntry(id, in: directory.fd)
        guard entry.expiresAt > nowDate() else { throw TrashError.expiredEntry }
        let components = try checkedComponents(entry.originalRelativePath)
        let parent = try sourceParent(components, create: true)
        var number = 1
        while true {
            let name = restoredName(entry.name, isDirectory: entry.isDirectory, number: number)
            if (try? node(parent.fd, "." + name + ".icloud")) != nil {
                number += 1
                continue
            }
            do {
                try move(directory.fd, payloadName, parent.fd, name)
                var keepCommentsRecord = false
                var keepDrawingRecord = false
                if !entry.isDirectory {
                    let sidecar = PageComments.sidecarName(name)
                    let restoredRelativePath = (components.dropLast() + [name]).joined(separator: "/")
                    let waiting = PageComments.sidecar(of: root.appendingPathComponent(restoredRelativePath))
                    if (try? node(parent.fd, "." + sidecar + ".icloud")) != nil {
                        keepCommentsRecord = true
                    } else if renameatx_np(directory.fd, commentsName, parent.fd, sidecar, UInt32(RENAME_EXCL)) != 0 {
                        if errno == EEXIST {
                            let kept = storageURL.appendingPathComponent(id.uuidString).appendingPathComponent(commentsName)
                            let read = { (url: URL) in (try? Data(contentsOf: url)).flatMap { String(data: $0, encoding: .utf8) } }
                            if let merged = MetadataMerge.comments(base: nil, local: read(kept), disk: read(waiting), now: nowDate().timeIntervalSince1970 * 1000) {
                                if let old = read(waiting) { PageComments.history?.keep(old, root: root, path: restoredRelativePath, force: true) }
                                do {
                                    try Data(merged.utf8).write(to: waiting, options: .atomic)
                                } catch {
                                    keepCommentsRecord = true
                                }
                            } else if read(kept) != nil {
                                keepCommentsRecord = true
                            }
                        } else if errno != ENOENT {
                            keepCommentsRecord = true
                        }
                    }

                    let drawingSidecar = Self.drawingSidecarName(name)
                    let hasDrawing = (try? node(directory.fd, Self.drawingName)) != nil
                    let hasDrawingPlaceholder = (try? node(directory.fd, "." + Self.drawingName + ".icloud")) != nil
                    if hasDrawing || hasDrawingPlaceholder {
                        if (try? node(parent.fd, "." + drawingSidecar + ".icloud")) != nil {
                            keepDrawingRecord = true
                        } else if hasDrawing {
                            if renameatx_np(directory.fd, Self.drawingName, parent.fd, drawingSidecar, UInt32(RENAME_EXCL)) != 0 {
                                if errno == EEXIST, let existing = try? node(parent.fd, drawingSidecar), Self.isRegular(existing) {
                                    if renameat(directory.fd, Self.drawingName, parent.fd, drawingSidecar) != 0 {
                                        keepDrawingRecord = true
                                    }
                                } else if errno != ENOENT {
                                    keepDrawingRecord = true
                                }
                            }
                        } else {
                            keepDrawingRecord = true
                        }
                    }
                }
                let keepEntryDirectory = keepCommentsRecord || keepDrawingRecord
                removeRecords(in: directory.fd, includeComments: !keepCommentsRecord, includeDrawing: !keepDrawingRecord)
                if !keepEntryDirectory { _ = unlinkat(storage.fd, id.uuidString, AT_REMOVEDIR) }
                _ = fsync(parent.fd)
                _ = fsync(storage.fd)
                let path = (components.dropLast() + [name]).joined(separator: "/")
                return root.appendingPathComponent(path)
            } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EEXIST) {
                number += 1
            }
        }
    }

    @discardableResult func purgeExpired() throws -> [UUID] {
        let now = nowDate()
        return try purge { $0.expiresAt <= now }
    }

    @discardableResult func emptyTrash() throws -> [UUID] {
        try purge { _ in true }
    }

    private func purge(_ shouldRemove: (Entry) -> Bool) throws -> [UUID] {
        lock.lock(); defer { lock.unlock() }
        guard let storage = try trashDirectory(create: false) else { return [] }
        var removed: [UUID] = []
        for name in try names(in: storage.fd) {
            guard let id = UUID(uuidString: name), name == id.uuidString,
                  let directory = try? openDirectory(storage.fd, name),
                  let entry = try? validatedEntry(id, in: directory.fd),
                  shouldRemove(entry) else { continue }
            let entryURL = storageURL.appendingPathComponent(name, isDirectory: true)
            guard isSettled(entryURL) else { continue }
            try FileCoordination.writing(storageURL.appendingPathComponent(name, isDirectory: true), options: .forDeleting) {
                try removeNode(directory.fd, payloadName)
                removeRecords(in: directory.fd)
                _ = unlinkat(storage.fd, name, AT_REMOVEDIR)
            }
            removed.append(id)
        }
        if !removed.isEmpty { _ = fsync(storage.fd) }
        return removed
    }

    private func checkedComponents(_ path: String) throws -> [String] {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !path.isEmpty, !path.contains("\0"),
              !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              parts.first?.precomposedStringWithCanonicalMapping.caseInsensitiveCompare(storageName) != .orderedSame else {
            throw VaultCoreError.unsafeLocation(root.appendingPathComponent(path))
        }
        return parts
    }

    private func sourceParent(_ components: [String], create: Bool) throws -> Directory {
        let copy = dup(rootDirectory.fd)
        guard copy >= 0 else { throw Self.systemError() }
        var current = Directory(copy)
        for component in components.dropLast() {
            if try node(current.fd, component) == nil, create {
                if mkdirat(current.fd, component, 0o755) != 0, errno != EEXIST { throw Self.systemError() }
            }
            do { current = try openDirectory(current.fd, component) }
            catch { throw VaultCoreError.unsafeLocation(root.appendingPathComponent(components.joined(separator: "/"))) }
        }
        return current
    }

    private func trashDirectory(create: Bool) throws -> Directory? {
        if try node(rootDirectory.fd, storageName) == nil {
            guard create else { return nil }
            if mkdirat(rootDirectory.fd, storageName, 0o700) != 0, errno != EEXIST { throw Self.systemError() }
        }
        do { return try openDirectory(rootDirectory.fd, storageName) }
        catch { throw TrashError.unsafeStorage }
    }

    private func validatedEntry(_ id: UUID, in directory: Int32) throws -> Entry {
        let entry: Entry
        if let metaInfo = try node(directory, metadataName) {
            if Self.isDataless(metaInfo) { throw CloudFiles.ReadError.timedOut }
            entry = try readJSON(Entry.self, from: metadataName, in: directory)
        } else if (try node(directory, "." + metadataName + ".icloud")) != nil {
            throw CloudFiles.ReadError.timedOut
        } else {
            if let pendingInfo = try node(directory, pendingName), Self.isDataless(pendingInfo) {
                throw CloudFiles.ReadError.timedOut
            }
            if (try node(directory, "." + pendingName + ".icloud")) != nil {
                throw CloudFiles.ReadError.timedOut
            }
            let pending = try readJSON(Pending.self, from: pendingName, in: directory)
            guard pending.id == id, validPath(pending.originalRelativePath, name: pending.name),
                  try validPayload(directory, isDirectory: pending.isDirectory) else { throw TrashError.invalidEntry }
            let now = nowDate()
            entry = Entry(id: id, originalRelativePath: pending.originalRelativePath, name: pending.name,
                          isDirectory: pending.isDirectory, deletedAt: now,
                          expiresAt: now.addingTimeInterval(Self.retentionInterval))
            guard valid(entry) else { throw TrashError.invalidEntry }
            try writeJSON(entry, to: metadataName, in: directory)
            _ = unlinkat(directory, pendingName, 0)
        }
        guard entry.id == id, valid(entry), try validPayload(directory, isDirectory: entry.isDirectory) else {
            throw TrashError.invalidEntry
        }
        return entry
    }

    private func valid(_ entry: Entry) -> Bool {
        let deleted = entry.deletedAt.timeIntervalSince1970, expires = entry.expiresAt.timeIntervalSince1970
        return deleted.isFinite && expires.isFinite
            && entry.expiresAt > entry.deletedAt
            && validPath(entry.originalRelativePath, name: entry.name)
    }

    private func validPath(_ path: String, name: String) -> Bool {
        guard let components = try? checkedComponents(path) else { return false }
        return components.last == name
    }

    private func validPayload(_ directory: Int32, isDirectory: Bool) throws -> Bool {
        if let info = try node(directory, payloadName) {
            return isDirectory ? Self.isDirectory(info) : Self.isRegular(info)
        }
        if !isDirectory, let placeholder = try node(directory, "." + payloadName + ".icloud") {
            return Self.isRegular(placeholder)
        }
        return false
    }

    private func restoredName(_ name: String, isDirectory: Bool, number: Int) -> String {
        guard number > 1 else { return name }
        let original = name as NSString
        let ext = isDirectory ? "" : original.pathExtension
        var stem = ext.isEmpty ? name : original.deletingPathExtension
        var ending = " \(number)" + (ext.isEmpty ? "" : "." + ext)
        if ending.utf8.count >= Int(MAXNAMLEN) {
            stem = name; ending = " \(number)"
        }
        while (stem + ending).utf8.count > Int(MAXNAMLEN), !stem.isEmpty { stem.removeLast() }
        return stem + ending
    }

    private func openDirectory(_ parent: Int32, _ name: String) throws -> Directory {
        let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Self.systemError() }
        return Directory(fd)
    }

    private func node(_ directory: Int32, _ name: String) throws -> stat? {
        var info = stat()
        if fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return info }
        if errno == ENOENT { return nil }
        throw Self.systemError()
    }

    private static func isDirectory(_ info: stat) -> Bool { info.st_mode & S_IFMT == S_IFDIR }
    private static func isRegular(_ info: stat) -> Bool { info.st_mode & S_IFMT == S_IFREG }
    private static func isDataless(_ info: stat) -> Bool {
        let dataless: UInt32 = 0x40000000
        return info.st_flags & dataless != 0
    }

    private func move(_ sourceDirectory: Int32, _ source: String, _ destinationDirectory: Int32, _ destination: String) throws {
        guard renameatx_np(sourceDirectory, source, destinationDirectory, destination, UInt32(RENAME_EXCL)) == 0 else {
            throw Self.systemError()
        }
    }

    private func names(in directory: Int32) throws -> [String] {
        let duplicate = dup(directory)
        guard duplicate >= 0 else { throw Self.systemError() }
        guard let stream = fdopendir(duplicate) else { Darwin.close(duplicate); throw Self.systemError() }
        defer { closedir(stream) }
        var result: [String] = []
        while true {
            errno = 0
            guard let item = readdir(stream) else {
                if errno != 0 { throw Self.systemError() }
                return result
            }
            let name = withUnsafePointer(to: &item.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            if name != ".", name != ".." { result.append(name) }
        }
    }

    private func readJSON<T: Decodable>(_ type: T.Type, from name: String, in directory: Int32) throws -> T {
        var preInfo = stat()
        guard fstatat(directory, name, &preInfo, AT_SYMLINK_NOFOLLOW) == 0, Self.isRegular(preInfo) else {
            throw TrashError.invalidEntry
        }
        if Self.isDataless(preInfo) { throw CloudFiles.ReadError.timedOut }
        let fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw TrashError.invalidEntry }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, Self.isRegular(info), info.st_size > 0, info.st_size <= 65_536 else {
            throw TrashError.invalidEntry
        }
        var data = Data(count: Int(info.st_size))
        try data.withUnsafeMutableBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.read(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw TrashError.invalidEntry }
                offset += count
            }
        }
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw TrashError.invalidEntry }
    }

    private func writeJSON<T: Encodable>(_ value: T, to name: String, in directory: Int32) throws {
        let data = try JSONEncoder().encode(value)
        let temporary = ".record-\(UUID().uuidString).tmp"
        let fd = openat(directory, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Self.systemError() }
        defer { Darwin.close(fd); _ = unlinkat(directory, temporary, 0) }
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw Self.systemError() }
                offset += count
            }
        }
        guard fsync(fd) == 0 else { throw Self.systemError() }
        try move(directory, temporary, directory, name)
        _ = fsync(directory)
    }

    private func removeRecords(in directory: Int32, includeComments: Bool = true, includeDrawing: Bool = true) {
        _ = unlinkat(directory, metadataName, 0)
        _ = unlinkat(directory, pendingName, 0)
        if includeComments { _ = unlinkat(directory, commentsName, 0) }
        if includeDrawing { _ = unlinkat(directory, Self.drawingName, 0) }
    }

    private func removeNode(_ parent: Int32, _ name: String) throws {
        guard let info = try node(parent, name) else { return }
        if Self.isDirectory(info) {
            let directory = try openDirectory(parent, name)
            for child in try names(in: directory.fd) { try removeNode(directory.fd, child) }
            guard unlinkat(parent, name, AT_REMOVEDIR) == 0 else { throw Self.systemError() }
        } else {
            guard unlinkat(parent, name, 0) == 0 else { throw Self.systemError() }
        }
    }

    private static func systemError(path: String? = nil) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: path.map { [NSFilePathErrorKey: $0] })
    }
}
