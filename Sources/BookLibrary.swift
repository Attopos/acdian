import CryptoKit
import ImageIO
import SwiftUI
#if os(macOS)
import AppKit
typealias PlatformBookImage = NSImage
#else
import UIKit
typealias PlatformBookImage = UIImage
#endif
import PDFKit
import UniformTypeIdentifiers

extension Notification.Name {
    static let acdianBookProgressDidChange = Notification.Name("acdianBookProgressDidChange")
}

enum BookIdentity {
    private static let chunkBytes = 256 * 1024
    private static let fullHashThreshold: UInt64 = 768 * 1024

    static func computeBookIDIfLocal(for url: URL) -> String? {
        guard !CloudFiles.isNotDownloaded(url) else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath:url.path,isDirectory:&isDir), !isDir.boolValue else { return nil }
        guard let handle = try? FileHandle(forReadingFrom:url) else { return nil }
        defer { try? handle.close() }
        guard let fileSize = try? handle.seekToEnd() else { return nil }
        var hasher = SHA256()
        var leSize = fileSize.littleEndian
        withUnsafeBytes(of:&leSize) { hasher.update(bufferPointer:$0) }
        if fileSize <= fullHashThreshold {
            if let data = readBytes(from:handle,offset:0,count:Int(fileSize)) {
                hasher.update(data:data)
            }
        } else {
            if let head = readBytes(from:handle,offset:0,count:chunkBytes) {
                hasher.update(data:head)
            }
            let midOffset = fileSize / 2 - UInt64(chunkBytes / 2)
            if let mid = readBytes(from:handle,offset:midOffset,count:chunkBytes) {
                hasher.update(data:mid)
            }
            let tailOffset = fileSize - UInt64(chunkBytes)
            if let tail = readBytes(from:handle,offset:tailOffset,count:chunkBytes) {
                hasher.update(data:tail)
            }
        }
        let digest = hasher.finalize()
        let hex = digest.map { String(format:"%02x",$0) }.joined()
        return "b1:" + String(hex.prefix(32))
    }

    static func computeBookID(for url: URL, relativePath: String? = nil) -> String {
        if let localID = computeBookIDIfLocal(for:url) {
            return localID
        }
        let fallback = relativePath ?? "\(BookStore.folderPath)/\(url.lastPathComponent)"
        return "path:" + fallback
    }

    static func opfIdentifier(at url: URL) -> String? {
        guard !CloudFiles.isNotDownloaded(url),
              let containerData = EPUBParser.extractEntryData(epubURL:url,entryPath:"META-INF/container.xml"),
              let opfPath = parseContainerOPFPath(from:containerData),
              let opfData = EPUBParser.extractEntryData(epubURL:url,entryPath:opfPath) else {
            return nil
        }
        let parser = OPFIdentifierXMLParser()
        let xml = XMLParser(data:opfData)
        xml.delegate = parser
        xml.parse()
        let trimmed = parser.identifier.trimmingCharacters(in:.whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func readBytes(from handle: FileHandle, offset: UInt64, count: Int) -> Data? {
        guard count >= 0 else { return nil }
        if count == 0 { return Data() }
        do {
            try handle.seek(toOffset:offset)
            var buffer = Data()
            buffer.reserveCapacity(count)
            while buffer.count < count {
                guard let chunk = try handle.read(upToCount:count - buffer.count), !chunk.isEmpty else { break }
                buffer.append(chunk)
            }
            return buffer
        } catch {
            return nil
        }
    }

    private static func parseContainerOPFPath(from data: Data) -> String? {
        final class Delegate: NSObject, XMLParserDelegate {
            var opfPath: String?
            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String:String] = [:]) {
                let local = elementName.split(separator:":").last.map(String.init) ?? elementName
                if local == "rootfile", opfPath == nil {
                    opfPath = attributeDict["full-path"]
                }
            }
        }
        let delegate = Delegate()
        let xml = XMLParser(data:data)
        xml.delegate = delegate
        xml.parse()
        return delegate.opfPath
    }

    private final class OPFIdentifierXMLParser: NSObject, XMLParserDelegate {
        var identifier = ""
        private var capturing = false
        private var done = false

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String:String] = [:]) {
            guard !done else { return }
            let local = elementName.split(separator:":").last.map(String.init) ?? elementName
            if local == "identifier" {
                capturing = true
                identifier = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if capturing && !done {
                identifier += string
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let local = elementName.split(separator:":").last.map(String.init) ?? elementName
            if local == "identifier" && capturing {
                capturing = false
                if !identifier.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    done = true
                }
            }
        }
    }
}

struct BookItem: Identifiable, Equatable {
    let bookID: String
    let relativePath: String
    let url: URL
    let ext: String
    let title: String
    let author: String
    let publisher: String
    let descriptionText: String
    let coverEntryPath: String?
    let fileSize: Int64
    let modified: Date
    var id: String { relativePath }
}

struct SemanticAnchor: Codable, Equatable {
    var chapterHref: String
    var chapterIndex: Int
    var cfi: String
    var textOffset: Int
    var quotePrefix: String
    var quoteExact: String
    var chapterFraction: Double

    init(
        chapterHref: String,
        chapterIndex: Int = 0,
        cfi: String = "",
        textOffset: Int = 0,
        quotePrefix: String = "",
        quoteExact: String = "",
        chapterFraction: Double = 0
    ) {
        self.chapterHref = chapterHref
        self.chapterIndex = chapterIndex
        self.cfi = cfi
        self.textOffset = textOffset
        self.quotePrefix = quotePrefix
        self.quoteExact = quoteExact
        self.chapterFraction = chapterFraction.isFinite ? min(1,max(0,chapterFraction)) : 0
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        chapterHref = try c.decodeIfPresent(String.self,forKey:.chapterHref) ?? ""
        chapterIndex = try c.decodeIfPresent(Int.self,forKey:.chapterIndex) ?? 0
        cfi = try c.decodeIfPresent(String.self,forKey:.cfi) ?? ""
        textOffset = try c.decodeIfPresent(Int.self,forKey:.textOffset) ?? 0
        quotePrefix = try c.decodeIfPresent(String.self,forKey:.quotePrefix) ?? ""
        quoteExact = try c.decodeIfPresent(String.self,forKey:.quoteExact) ?? ""
        let rawFrac = try c.decodeIfPresent(Double.self,forKey:.chapterFraction) ?? 0
        chapterFraction = rawFrac.isFinite ? min(1,max(0,rawFrac)) : 0
    }
}

struct BookReadingProgress: Codable, Equatable {
    var bookID: String?
    var chapterIndex: Int
    var scrollFraction: Double
    var chapterCount: Int
    var lastReadAt: Date
    var chapterHref: String?
    var textAnchor: String?
    var semanticAnchor: SemanticAnchor?
    var fractionFallback: Double?

    init(
        bookID: String? = nil,
        chapterIndex: Int,
        scrollFraction: Double,
        chapterCount: Int,
        lastReadAt: Date,
        chapterHref: String? = nil,
        textAnchor: String? = nil,
        semanticAnchor: SemanticAnchor? = nil,
        fractionFallback: Double? = nil
    ) {
        self.bookID = bookID
        self.chapterIndex = chapterIndex
        self.scrollFraction = scrollFraction
        self.chapterCount = chapterCount
        self.lastReadAt = lastReadAt
        self.chapterHref = chapterHref ?? semanticAnchor?.chapterHref
        if let textAnchor {
            self.textAnchor = textAnchor
        } else if let sa = semanticAnchor {
            self.textAnchor = "ch:\(sa.chapterHref)|cfi:\(sa.cfi)|off:\(sa.textOffset)"
        } else {
            self.textAnchor = nil
        }
        self.semanticAnchor = semanticAnchor
        self.fractionFallback = fractionFallback ?? (chapterCount == 1000 ? scrollFraction : nil)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        bookID = try c.decodeIfPresent(String.self,forKey:.bookID)
        chapterIndex = try c.decodeIfPresent(Int.self,forKey:.chapterIndex) ?? 0
        scrollFraction = try c.decodeIfPresent(Double.self,forKey:.scrollFraction) ?? 0
        chapterCount = try c.decodeIfPresent(Int.self,forKey:.chapterCount) ?? 1000
        lastReadAt = try c.decodeIfPresent(Date.self,forKey:.lastReadAt) ?? .distantPast
        chapterHref = try c.decodeIfPresent(String.self,forKey:.chapterHref)
        textAnchor = try c.decodeIfPresent(String.self,forKey:.textAnchor)
        semanticAnchor = try c.decodeIfPresent(SemanticAnchor.self,forKey:.semanticAnchor)
        let decodedFallback = try c.decodeIfPresent(Double.self,forKey:.fractionFallback)
        fractionFallback = decodedFallback ?? (chapterCount == 1000 ? scrollFraction : nil)
    }

    var overallFraction: Double {
        let clamp: (Double) -> Double = { v in
            guard v.isFinite else { return 0 }
            return min(1,max(0,v))
        }
        if chapterCount == 1000 || chapterCount <= 0 {
            return clamp(fractionFallback ?? scrollFraction)
        }
        if let fallback = fractionFallback, fallback.isFinite, fallback >= 0,
           fallback > 0 || (chapterIndex == 0 && scrollFraction == 0) {
            return clamp(fallback)
        }
        let clampedChapter = Double(max(0,min(chapterCount - 1,chapterIndex)))
        let clampedScroll = clamp(scrollFraction)
        return clamp((clampedChapter + clampedScroll) / Double(chapterCount))
    }

    var displayPercent: Int {
        let f = overallFraction
        let rounded = Int((f * 100).rounded())
        if rounded > 0 { return min(100,rounded) }
        let hasStarted = f > 0.0001
            || chapterIndex > 0
            || (semanticAnchor?.textOffset ?? 0) > 0
            || (semanticAnchor?.chapterFraction ?? 0) > 0.0001
        return hasStarted ? 1 : 0
    }
}

enum BookStore {
    private struct CachedBookIdentity: Codable {
        var stamp: String
        var bookID: String
        var title: String
    }

    static let folderPath = "Attachments/books"
    static let bookExtensions: Set<String> = ["epub","pdf"]
    private static let progressPrefix = "acdian.bookProgress."
    private static let identityCachePrefix = "acdian.bookIdentityCache.v1:"
    private static let progressFileName = ".acdian-reading-progress.json"
    private static let titlesFileName = ".acdian-book-titles.json"
    private static let metaLock = NSLock()
    private static var metaCache: [String:(stamp: String, item: BookItem)] = [:]
    private static var identityStampCache: [String:(stamp: String, bookID: String)] = [:]
    private static var relativePathToBookID: [String:String] = [:]
    private static var persistedIdentityCache: [String:[String:CachedBookIdentity]] = [:]
    private static var progressRoot: URL?
    private static var pendingWrites: [String:(token: UUID, work: DispatchWorkItem, progress: BookReadingProgress, relativePath: String?, root: URL)] = [:]
    private static let progressIOQueue = DispatchQueue(label:"acdian.book.progress",qos:.utility)
    private static var lastSyncedVaultStamp: (rootPath: String, stamp: String)?
    private static var cachedVaultProgress: (rootPath: String, stamp: String, map: [String:BookReadingProgress])?
    private static var progressPendingDownloadRoots = Set<String>()
    private static var progressDownloadInFlightRoots = Set<String>()

    static func isLibraryBookPath(_ relativePath: String) -> Bool {
        let ext = (relativePath as NSString).pathExtension.lowercased()
        guard bookExtensions.contains(ext) else { return false }
        let prefix = (folderPath + "/").precomposedStringWithCanonicalMapping.lowercased()
        return relativePath.precomposedStringWithCanonicalMapping.lowercased().hasPrefix(prefix)
    }

    static func progressFileStamp(root: URL) -> String {
        let url = progressFileURL(root:root)
        if CloudFiles.isNotDownloaded(url) {
            return "icloud:" + fileStamp(for:CloudFiles.placeholder(of:url))
        }
        return fileStamp(for:url)
    }

    private static func notifyProgressDidChange(bookIDs: Set<String>, source: String) {
        guard !bookIDs.isEmpty else { return }
        let payload: [String:Any] = ["bookIDs":bookIDs,"source":source]
        if Thread.isMainThread {
            NotificationCenter.default.post(name:.acdianBookProgressDidChange,object:nil,userInfo:payload)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name:.acdianBookProgressDidChange,object:nil,userInfo:payload)
            }
        }
    }

    private static func withBackgroundWriteProtection(_ body: () -> Void) {
        #if os(iOS)
        var bgTask: UIBackgroundTaskIdentifier = .invalid
        bgTask = UIApplication.shared.beginBackgroundTask(withName:"acdian.bookProgress.write") {
            if bgTask != .invalid {
                UIApplication.shared.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
        }
        defer {
            if bgTask != .invalid {
                UIApplication.shared.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
        }
        body()
        #else
        body()
        #endif
    }

    static func isProgressPendingDownload(root: URL) -> Bool {
        metaLock.lock()
        let pending = progressPendingDownloadRoots.contains(root.path)
        metaLock.unlock()
        return pending
    }

    private static func progressFileURL(root: URL) -> URL {
        root.appendingPathComponent(folderPath,isDirectory:true).appendingPathComponent(progressFileName)
    }

    private static func titlesFileURL(root: URL) -> URL {
        root.appendingPathComponent(folderPath,isDirectory:true).appendingPathComponent(titlesFileName)
    }

    private static func fileStamp(for url: URL) -> String {
        var st = stat()
        guard lstat(url.path,&st) == 0 else { return "missing" }
        return "\(st.st_ino)|\(st.st_size)|\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)"
    }

    private static func loadedPersistedIdentitiesLocked(rootPath: String) -> [String:CachedBookIdentity] {
        if let hit = persistedIdentityCache[rootPath] { return hit }
        var map: [String:CachedBookIdentity] = [:]
        if let data = UserDefaults.standard.data(forKey:identityCachePrefix + rootPath),
           let decoded = try? JSONDecoder().decode([String:CachedBookIdentity].self,from:data) {
            map = decoded
        }
        persistedIdentityCache[rootPath] = map
        return map
    }

    private static func updatePersistedIdentity(relativePath: String, stamp: String, bookID: String, title: String?, rootPath: String) {
        metaLock.lock()
        var map = loadedPersistedIdentitiesLocked(rootPath:rootPath)
        let existingTitle = map[relativePath]?.title ?? ""
        let nextTitle = (title?.isEmpty == false) ? title! : existingTitle
        let entry = CachedBookIdentity(stamp:stamp,bookID:bookID,title:nextTitle)
        let changed = map[relativePath]?.stamp != entry.stamp
            || map[relativePath]?.bookID != entry.bookID
            || map[relativePath]?.title != entry.title
        map[relativePath] = entry
        persistedIdentityCache[rootPath] = map
        let snapshot = changed ? map : nil
        metaLock.unlock()
        if let snapshot, let encoded = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(encoded,forKey:identityCachePrefix + rootPath)
        }
    }

    private static func removePersistedIdentity(relativePath: String, rootPath: String) {
        metaLock.lock()
        var map = loadedPersistedIdentitiesLocked(rootPath:rootPath)
        let removed = map.removeValue(forKey:relativePath) != nil
        persistedIdentityCache[rootPath] = map
        let snapshot = removed ? map : nil
        metaLock.unlock()
        if let snapshot, let encoded = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(encoded,forKey:identityCachePrefix + rootPath)
        }
    }

    private static func stripPathPrefix(_ key: String) -> String? {
        key.hasPrefix("path:") ? String(key.dropFirst(5)) : nil
    }

    static func resolvedBookID(for keyOrRelativePath: String, root: URL? = nil) -> String {
        if keyOrRelativePath.hasPrefix("b1:") { return keyOrRelativePath }
        let lookupRel = stripPathPrefix(keyOrRelativePath) ?? keyOrRelativePath
        metaLock.lock()
        let cachedID = relativePathToBookID[lookupRel]
        let cachedStamp = identityStampCache[lookupRel]
        let baseRoot = root ?? progressRoot
        metaLock.unlock()

        if let baseRoot {
            let fileURL = baseRoot.appendingPathComponent(lookupRel)
            let currentStamp = fileStamp(for:fileURL)
            if currentStamp == "missing" || CloudFiles.isNotDownloaded(fileURL) {
                metaLock.lock()
                relativePathToBookID.removeValue(forKey:lookupRel)
                identityStampCache.removeValue(forKey:lookupRel)
                metaLock.unlock()
                return keyOrRelativePath
            }
            if let cachedID, cachedID.hasPrefix("b1:"),
               let cachedStamp, cachedStamp.bookID == cachedID, cachedStamp.stamp == currentStamp {
                return cachedID
            }
            metaLock.lock()
            let persistedEntry = loadedPersistedIdentitiesLocked(rootPath:baseRoot.path)[lookupRel]
            if let persistedEntry, persistedEntry.stamp == currentStamp, persistedEntry.bookID.hasPrefix("b1:") {
                relativePathToBookID[lookupRel] = persistedEntry.bookID
                identityStampCache[lookupRel] = (currentStamp,persistedEntry.bookID)
                metaLock.unlock()
                return persistedEntry.bookID
            }
            metaLock.unlock()
            if let computed = BookIdentity.computeBookIDIfLocal(for:fileURL) {
                metaLock.lock()
                relativePathToBookID[lookupRel] = computed
                identityStampCache[lookupRel] = (currentStamp,computed)
                metaLock.unlock()
                updatePersistedIdentity(relativePath:lookupRel,stamp:currentStamp,bookID:computed,title:nil,rootPath:baseRoot.path)
                return computed
            }
            metaLock.lock()
            relativePathToBookID.removeValue(forKey:lookupRel)
            identityStampCache.removeValue(forKey:lookupRel)
            metaLock.unlock()
            return keyOrRelativePath
        }

        if let cachedID, cachedID.hasPrefix("b1:") {
            return cachedID
        }
        return keyOrRelativePath
    }

    private static func decodeUserDefaultsProgress(forKey key: String) -> BookReadingProgress? {
        guard let data = UserDefaults.standard.data(forKey:progressPrefix + key) else { return nil }
        return try? JSONDecoder().decode(BookReadingProgress.self,from:data)
    }

    private static func saveUserDefaultsProgress(_ progress: BookReadingProgress, forKey key: String) {
        if let encoded = try? JSONEncoder().encode(progress) {
            UserDefaults.standard.set(encoded,forKey:progressPrefix + key)
        }
    }

    private static func maxProgress(_ a: BookReadingProgress?, _ b: BookReadingProgress?) -> BookReadingProgress? {
        switch (a, b) {
        case (nil, nil): return nil
        case (let x?, nil): return x
        case (nil, let y?): return y
        case (let x?, let y?): return y.lastReadAt > x.lastReadAt ? y : x
        }
    }

    private static func vaultProgressMap(root: URL?) -> [String:BookReadingProgress] {
        metaLock.lock()
        let targetRoot = root ?? progressRoot
        let cached = cachedVaultProgress
        metaLock.unlock()
        guard let targetRoot else { return [:] }
        let url = progressFileURL(root:targetRoot)
        let currentStamp = fileStamp(for:url)
        if let cached, cached.rootPath == targetRoot.path, cached.stamp == currentStamp {
            return cached.map
        }
        if CloudFiles.isNotDownloaded(url) {
            return cached?.rootPath == targetRoot.path ? (cached?.map ?? [:]) : [:]
        }
        var decodedMap: [String:BookReadingProgress] = [:]
        if let data = try? Data(contentsOf:url),
           let decoded = try? JSONDecoder().decode([String:BookReadingProgress].self,from:data) {
            decodedMap = decoded
        }
        metaLock.lock()
        for (key, entry) in pendingWrites where entry.root.path == targetRoot.path {
            if let existing = decodedMap[key], existing.lastReadAt > entry.progress.lastReadAt {
                continue
            }
            decodedMap[key] = entry.progress
        }
        cachedVaultProgress = (targetRoot.path,currentStamp,decodedMap)
        metaLock.unlock()
        return decodedMap
    }

    static func syncProgressFromVault(root: URL, force: Bool = false) {
        metaLock.lock()
        progressRoot = root
        metaLock.unlock()
        let url = progressFileURL(root:root)
        if CloudFiles.isNotDownloaded(url) {
            CloudFiles.requestDownload(url)
            if !Thread.isMainThread {
                _ = try? CloudFiles.coordinatedRead(url,timeout:1.5) { _ in true }
            }
            if CloudFiles.isNotDownloaded(url) {
                metaLock.lock()
                progressPendingDownloadRoots.insert(root.path)
                let shouldRetry = progressDownloadInFlightRoots.insert(root.path).inserted
                metaLock.unlock()
                if shouldRetry {
                    DispatchQueue.global(qos:.utility).async {
                        _ = try? CloudFiles.coordinatedRead(url,timeout:20) { _ in !CloudFiles.isNotDownloaded(url) }
                        metaLock.lock()
                        progressDownloadInFlightRoots.remove(root.path)
                        metaLock.unlock()
                        if !CloudFiles.isNotDownloaded(url) {
                            syncProgressFromVault(root:root,force:true)
                        }
                    }
                }
                return
            }
        }
        metaLock.lock()
        progressPendingDownloadRoots.remove(root.path)
        metaLock.unlock()
        let syncedMap: [String:BookReadingProgress]? = progressIOQueue.sync {
            let currentStamp = fileStamp(for:url)
            if !force, let last = lastSyncedVaultStamp, last.rootPath == root.path, last.stamp == currentStamp {
                return nil
            }
            guard FileManager.default.fileExists(atPath:url.path) else {
                var emptyMap: [String:BookReadingProgress] = [:]
                metaLock.lock()
                for (key, entry) in pendingWrites where entry.root.path == root.path {
                    emptyMap[key] = entry.progress
                }
                cachedVaultProgress = (root.path,"missing",emptyMap)
                metaLock.unlock()
                lastSyncedVaultStamp = (root.path,"missing")
                return emptyMap
            }
            var merged: [String:BookReadingProgress] = [:]
            if let data = try? Data(contentsOf:url),
               let decoded = try? JSONDecoder().decode([String:BookReadingProgress].self,from:data) {
                merged = decoded
            }
            if CloudFiles.isSynced(root),
               let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at:url),
               !conflicts.isEmpty {
                for version in conflicts {
                    if let vData = try? Data(contentsOf:version.url),
                       let vMap = try? JSONDecoder().decode([String:BookReadingProgress].self,from:vData) {
                        for (k, vProg) in vMap {
                            if let cur = merged[k] {
                                if vProg.lastReadAt > cur.lastReadAt { merged[k] = vProg }
                            } else {
                                merged[k] = vProg
                            }
                        }
                    }
                }
                try? FileCoordination.writing(url,options:.forReplacing) {
                    let enc = JSONEncoder()
                    enc.outputFormatting = [.prettyPrinted,.sortedKeys]
                    if let out = try? enc.encode(merged) {
                        try? out.write(to:url,options:.atomic)
                    }
                    for version in conflicts { version.isResolved = true }
                    try? NSFileVersion.removeOtherVersionsOfItem(at:url)
                }
            }
            let finalStamp = fileStamp(for:url)
            var cachedMap = merged
            metaLock.lock()
            for (key, entry) in pendingWrites where entry.root.path == root.path {
                if let existing = cachedMap[key], existing.lastReadAt > entry.progress.lastReadAt {
                    continue
                }
                cachedMap[key] = entry.progress
            }
            cachedVaultProgress = (root.path,finalStamp,cachedMap)
            metaLock.unlock()
            lastSyncedVaultStamp = (root.path,finalStamp)
            return merged
        }
        guard let syncedMap else { return }
        var updatedBookIDs = Set<String>()
        for (key, remote) in syncedMap {
            let resolvedKey = key.hasPrefix("b1:") ? key : resolvedBookID(for:key,root:root)
            var local = decodeUserDefaultsProgress(forKey:resolvedKey)
            if local == nil && resolvedKey != key {
                local = decodeUserDefaultsProgress(forKey:key)
            }
            if local == nil || remote.lastReadAt > local!.lastReadAt {
                var normalized = remote
                if resolvedKey.hasPrefix("b1:") { normalized.bookID = resolvedKey }
                saveUserDefaultsProgress(normalized,forKey:resolvedKey)
                updatedBookIDs.insert(resolvedKey)
            }
        }
        if !updatedBookIDs.isEmpty {
            notifyProgressDidChange(bookIDs:updatedBookIDs,source:"vault")
        }
    }

    static func progress(for bookID: String, legacyRelativePath: String? = nil, root: URL? = nil) -> BookReadingProgress? {
        let strippedInput = stripPathPrefix(bookID)
        let effectiveLegacy: String? = legacyRelativePath ?? (bookID.hasPrefix("b1:") ? nil : (strippedInput ?? bookID))
        let resolvedID: String
        if bookID.hasPrefix("b1:") {
            resolvedID = bookID
        } else {
            resolvedID = resolvedBookID(for:effectiveLegacy ?? bookID,root:root)
        }

        var local = decodeUserDefaultsProgress(forKey:resolvedID)
        var localCameFromLegacy = false
        if local == nil && bookID != resolvedID {
            if let alt = decodeUserDefaultsProgress(forKey:bookID) {
                local = alt
                localCameFromLegacy = true
            }
        }
        if local == nil, let rel = effectiveLegacy, rel != resolvedID, rel != bookID {
            if let alt = decodeUserDefaultsProgress(forKey:rel) {
                local = alt
                localCameFromLegacy = true
            }
        }
        if local == nil, let rel = effectiveLegacy {
            let pathKey = "path:" + rel
            if pathKey != resolvedID && pathKey != bookID, let alt = decodeUserDefaultsProgress(forKey:pathKey) {
                local = alt
                localCameFromLegacy = true
            }
        }

        let map = vaultProgressMap(root:root)
        var remote = map[resolvedID]
        if bookID != resolvedID, let alt = map[bookID] {
            remote = maxProgress(remote,alt)
        }
        if let rel = effectiveLegacy, rel != resolvedID, rel != bookID, let alt = map[rel] {
            remote = maxProgress(remote,alt)
        }
        if let rel = effectiveLegacy {
            let pathKey = "path:" + rel
            if pathKey != resolvedID && pathKey != bookID, let alt = map[pathKey] {
                remote = maxProgress(remote,alt)
            }
        }

        let winner: BookReadingProgress?
        let remoteWon: Bool
        switch (local, remote) {
        case (nil, nil):
            winner = nil
            remoteWon = false
        case (let l?, nil):
            winner = l
            remoteWon = false
        case (nil, let r?):
            winner = r
            remoteWon = true
        case (let l?, let r?):
            if r.lastReadAt > l.lastReadAt {
                winner = r
                remoteWon = true
            } else {
                winner = l
                remoteWon = false
            }
        }

        guard var result = winner else { return nil }
        if (remoteWon || localCameFromLegacy) && resolvedID.hasPrefix("b1:") {
            result.bookID = resolvedID
            saveUserDefaultsProgress(result,forKey:resolvedID)
        }
        return result
    }

    private static func cachedProgressInMemory(for resolvedID: String, bookID: String, legacyRelativePath: String?, root: URL?) -> BookReadingProgress? {
        var best = decodeUserDefaultsProgress(forKey:resolvedID)
        if bookID != resolvedID { best = maxProgress(best,decodeUserDefaultsProgress(forKey:bookID)) }
        if let rel = legacyRelativePath, rel != resolvedID, rel != bookID {
            best = maxProgress(best,decodeUserDefaultsProgress(forKey:rel))
        }
        if let rel = legacyRelativePath {
            let pathKey = "path:" + rel
            if pathKey != resolvedID && pathKey != bookID {
                best = maxProgress(best,decodeUserDefaultsProgress(forKey:pathKey))
            }
        }
        metaLock.lock()
        let targetRoot = root ?? progressRoot
        if let targetRoot, let cached = cachedVaultProgress, cached.rootPath == targetRoot.path {
            best = maxProgress(best,cached.map[resolvedID])
            if bookID != resolvedID { best = maxProgress(best,cached.map[bookID]) }
            if let rel = legacyRelativePath, rel != resolvedID, rel != bookID {
                best = maxProgress(best,cached.map[rel])
            }
            if let rel = legacyRelativePath {
                let pathKey = "path:" + rel
                if pathKey != resolvedID && pathKey != bookID {
                    best = maxProgress(best,cached.map[pathKey])
                }
            }
        }
        if let pending = pendingWrites[resolvedID] {
            best = maxProgress(best,pending.progress)
        }
        metaLock.unlock()
        return best
    }

    static func saveProgress(_ progress: BookReadingProgress, for bookID: String, legacyRelativePath: String? = nil, root: URL? = nil) {
        let strippedInput = stripPathPrefix(bookID)
        let effectiveLegacy: String? = legacyRelativePath ?? (bookID.hasPrefix("b1:") ? nil : (strippedInput ?? bookID))
        let resolvedID: String
        if bookID.hasPrefix("b1:") {
            resolvedID = bookID
        } else {
            let lookupRel = effectiveLegacy ?? bookID
            metaLock.lock()
            let cachedID = relativePathToBookID[lookupRel]
            metaLock.unlock()
            if let cachedID, cachedID.hasPrefix("b1:") {
                resolvedID = cachedID
            } else {
                resolvedID = resolvedBookID(for:lookupRel,root:root)
            }
        }

        metaLock.lock()
        if let root { progressRoot = root }
        let targetRoot = root ?? progressRoot
        if resolvedID.hasPrefix("b1:"), let rel = effectiveLegacy {
            relativePathToBookID[rel] = resolvedID
        }
        metaLock.unlock()

        var incoming = progress
        incoming.bookID = resolvedID

        if let targetRoot {
            metaLock.lock()
            let pendingDownload = progressPendingDownloadRoots.contains(targetRoot.path)
            metaLock.unlock()
            if pendingDownload && incoming.chapterIndex == 0 && incoming.overallFraction <= 0.0001 {
                return
            }
        }

        if let existing = cachedProgressInMemory(for:resolvedID,bookID:bookID,legacyRelativePath:effectiveLegacy,root:targetRoot),
           existing.lastReadAt > incoming.lastReadAt {
            var adopted = existing
            if resolvedID.hasPrefix("b1:") { adopted.bookID = resolvedID }
            saveUserDefaultsProgress(adopted,forKey:resolvedID)
            return
        }

        saveUserDefaultsProgress(incoming,forKey:resolvedID)
        notifyProgressDidChange(bookIDs:[resolvedID],source:"local")

        guard let targetRoot else { return }

        let token = UUID()
        metaLock.lock()
        if var cached = cachedVaultProgress, cached.rootPath == targetRoot.path {
            cached.map[resolvedID] = incoming
            if resolvedID.hasPrefix("b1:"), let rel = effectiveLegacy, rel != resolvedID {
                if let leg = cached.map[rel], leg.lastReadAt <= incoming.lastReadAt {
                    cached.map.removeValue(forKey:rel)
                }
                let pathKey = "path:" + rel
                if let pLeg = cached.map[pathKey], pLeg.lastReadAt <= incoming.lastReadAt {
                    cached.map.removeValue(forKey:pathKey)
                }
            }
            cachedVaultProgress = cached
        }
        pendingWrites[resolvedID]?.work.cancel()
        if resolvedID.hasPrefix("b1:") {
            if bookID != resolvedID, let prev = pendingWrites[bookID], prev.progress.lastReadAt <= incoming.lastReadAt {
                prev.work.cancel()
                pendingWrites.removeValue(forKey:bookID)
            }
            if let rel = effectiveLegacy, rel != resolvedID {
                if let prev = pendingWrites[rel], prev.progress.lastReadAt <= incoming.lastReadAt {
                    prev.work.cancel()
                    pendingWrites.removeValue(forKey:rel)
                }
                let pathKey = "path:" + rel
                if let prev = pendingWrites[pathKey], prev.progress.lastReadAt <= incoming.lastReadAt {
                    prev.work.cancel()
                    pendingWrites.removeValue(forKey:pathKey)
                }
            }
        }

        let work = DispatchWorkItem {
            metaLock.lock()
            guard pendingWrites[resolvedID]?.token == token else {
                metaLock.unlock()
                return
            }
            let entry = pendingWrites.removeValue(forKey:resolvedID)
            metaLock.unlock()
            guard let entry else { return }
            progressIOQueue.async {
                writeProgressBatch([(resolvedID,entry.progress,entry.relativePath)],root:entry.root)
            }
        }
        pendingWrites[resolvedID] = (token,work,incoming,effectiveLegacy,targetRoot)
        metaLock.unlock()
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now() + 0.30,execute:work)
    }

    static func flushPendingProgress(sync: Bool = true) {
        metaLock.lock()
        let snapshot = pendingWrites
        pendingWrites.removeAll()
        for entry in snapshot.values {
            entry.work.cancel()
        }
        metaLock.unlock()
        if snapshot.isEmpty {
            if sync {
                progressIOQueue.sync {}
            }
            return
        }
        var grouped: [String:(root: URL, batch: [(String, BookReadingProgress, String?)])] = [:]
        for (key, entry) in snapshot {
            let rp = entry.root.path
            if grouped[rp] == nil {
                grouped[rp] = (entry.root,[(key,entry.progress,entry.relativePath)])
            } else {
                grouped[rp]?.batch.append((key,entry.progress,entry.relativePath))
            }
        }
        let work = {
            for item in grouped.values {
                writeProgressBatch(item.batch,root:item.root)
            }
        }
        if sync {
            progressIOQueue.sync(execute:work)
        } else {
            progressIOQueue.async(execute:work)
        }
    }

    static func flushPendingProgress(for bookID: String, sync: Bool = false) {
        let stripped = stripPathPrefix(bookID)
        let resolvedID = bookID.hasPrefix("b1:") ? bookID : resolvedBookID(for:stripped ?? bookID,root:nil)
        var batch: [(String, BookReadingProgress, String?)] = []
        var targetRoot: URL?

        metaLock.lock()
        if let entry = pendingWrites.removeValue(forKey:resolvedID) {
            entry.work.cancel()
            targetRoot = entry.root
            batch.append((resolvedID,entry.progress,entry.relativePath))
        }
        if bookID != resolvedID, let entry = pendingWrites.removeValue(forKey:bookID) {
            entry.work.cancel()
            targetRoot = targetRoot ?? entry.root
            batch.append((bookID,entry.progress,entry.relativePath))
        }
        if let stripped, stripped != resolvedID, stripped != bookID, let entry = pendingWrites.removeValue(forKey:stripped) {
            entry.work.cancel()
            targetRoot = targetRoot ?? entry.root
            batch.append((stripped,entry.progress,entry.relativePath))
        }
        metaLock.unlock()

        guard let root = targetRoot, !batch.isEmpty else {
            if sync { progressIOQueue.sync {} }
            return
        }
        let work = {
            writeProgressBatch(batch,root:root)
        }
        if sync {
            progressIOQueue.sync(execute:work)
        } else {
            progressIOQueue.async(execute:work)
        }
    }

    private static func writeProgressBatch(_ batch: [(bookID: String, progress: BookReadingProgress, relativePath: String?)], root: URL) {
        withBackgroundWriteProtection {
            writeProgressBatchBody(batch,root:root)
        }
    }

    private static func writeProgressBatchBody(_ batch: [(bookID: String, progress: BookReadingProgress, relativePath: String?)], root: URL) {
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        let url = progressFileURL(root:root)
        if CloudFiles.isNotDownloaded(url) {
            CloudFiles.requestDownload(url)
            _ = try? CloudFiles.coordinatedRead(url,timeout:1.5) { _ in true }
            if CloudFiles.isNotDownloaded(url) {
                metaLock.lock()
                progressPendingDownloadRoots.insert(root.path)
                metaLock.unlock()
                return
            }
        }
        metaLock.lock()
        progressPendingDownloadRoots.remove(root.path)
        metaLock.unlock()
        try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var writtenMap: [String:BookReadingProgress]?
        var newerLocalUpdates: [(String, BookReadingProgress)] = []
        try? FileCoordination.writing(url,options:.forReplacing) {
            var merged: [String:BookReadingProgress] = [:]
            if FileManager.default.fileExists(atPath:url.path),
               !CloudFiles.isNotDownloaded(url),
               let existingData = try? Data(contentsOf:url),
               let decoded = try? JSONDecoder().decode([String:BookReadingProgress].self,from:existingData) {
                merged = decoded
            }
            if CloudFiles.isSynced(root),
               let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at:url),
               !conflicts.isEmpty {
                for version in conflicts {
                    if let vData = try? Data(contentsOf:version.url),
                       let vMap = try? JSONDecoder().decode([String:BookReadingProgress].self,from:vData) {
                        for (k, vProg) in vMap {
                            if let cur = merged[k] {
                                if vProg.lastReadAt > cur.lastReadAt { merged[k] = vProg }
                            } else {
                                merged[k] = vProg
                            }
                        }
                    }
                    version.isResolved = true
                }
                try? NSFileVersion.removeOtherVersionsOfItem(at:url)
            }
            for (key, incoming, legacyRel) in batch {
                var winner = incoming
                if let existing = merged[key], existing.lastReadAt > winner.lastReadAt {
                    winner = existing
                    newerLocalUpdates.append((key,existing))
                }
                if key.hasPrefix("b1:") {
                    if let rel = legacyRel, rel != key {
                        if let legacyEntry = merged[rel] {
                            if legacyEntry.lastReadAt > winner.lastReadAt {
                                winner = legacyEntry
                                newerLocalUpdates.append((key,legacyEntry))
                            }
                            merged.removeValue(forKey:rel)
                        }
                        let pathKey = "path:" + rel
                        if let pathEntry = merged[pathKey] {
                            if pathEntry.lastReadAt > winner.lastReadAt {
                                winner = pathEntry
                                newerLocalUpdates.append((key,pathEntry))
                            }
                            merged.removeValue(forKey:pathKey)
                        }
                    }
                    winner.bookID = key
                }
                merged[key] = winner
            }
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted,.sortedKeys]
            if let out = try? enc.encode(merged) {
                try out.write(to:url,options:.atomic)
            }
            writtenMap = merged
        }
        if let writtenMap {
            let newStamp = fileStamp(for:url)
            lastSyncedVaultStamp = (root.path,newStamp)
            metaLock.lock()
            var cachedMap = writtenMap
            for (k, pending) in pendingWrites where pending.root.path == root.path {
                if let cur = cachedMap[k], cur.lastReadAt > pending.progress.lastReadAt {
                    continue
                }
                cachedMap[k] = pending.progress
            }
            cachedVaultProgress = (root.path,newStamp,cachedMap)
            metaLock.unlock()
            for (k, _, rel) in batch where k.hasPrefix("b1:") {
                if let rel {
                    let fStamp = fileStamp(for:root.appendingPathComponent(rel))
                    if fStamp != "missing" {
                        updatePersistedIdentity(relativePath:rel,stamp:fStamp,bookID:k,title:nil,rootPath:root.path)
                    }
                }
            }
            var remoteWinningIDs = Set<String>()
            for (k, newer) in newerLocalUpdates {
                var normalized = newer
                if k.hasPrefix("b1:") { normalized.bookID = k }
                saveUserDefaultsProgress(normalized,forKey:k)
                remoteWinningIDs.insert(k)
            }
            if !remoteWinningIDs.isEmpty {
                notifyProgressDidChange(bookIDs:remoteWinningIDs,source:"vault")
            }
        }
    }

    static func customTitles(root: URL) -> [String:String] {
        let url = titlesFileURL(root:root)
        guard !CloudFiles.isNotDownloaded(url),
              let data = try? Data(contentsOf:url),
              let decoded = try? JSONDecoder().decode([String:String].self,from:data) else { return [:] }
        return decoded
    }

    static func customTitle(for key: String, root: URL) -> String? {
        let resolvedID = resolvedBookID(for:key,root:root)
        let map = customTitles(root:root)
        let stripped = stripPathPrefix(key)
        let raw = map[resolvedID] ?? map[key] ?? (stripped.flatMap { map[$0] })
        let t = raw?.trimmingCharacters(in:.whitespacesAndNewlines)
        return (t?.isEmpty == false) ? t : nil
    }

    static func setCustomTitle(_ title: String, for key: String, root: URL) {
        let resolvedID = resolvedBookID(for:key,root:root)
        let stripped = stripPathPrefix(key)
        let trimmed = title.trimmingCharacters(in:.whitespacesAndNewlines)
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        let tURL = titlesFileURL(root:root)
        let fm = FileManager.default
        if CloudFiles.isNotDownloaded(tURL) || (!fm.fileExists(atPath:tURL.path) && fm.fileExists(atPath:CloudFiles.placeholder(of:tURL).path)) {
            CloudFiles.requestDownload(tURL)
            return
        }
        try? fm.createDirectory(at:dir,withIntermediateDirectories:true)
        var didWrite = false
        try? FileCoordination.writing(tURL,options:.forReplacing) {
            let exists = fm.fileExists(atPath:tURL.path) || fm.fileExists(atPath:CloudFiles.placeholder(of:tURL).path) || CloudFiles.isNotDownloaded(tURL)
            var map: [String:String] = [:]
            if exists {
                guard !CloudFiles.isNotDownloaded(tURL),
                      let data = try? Data(contentsOf:tURL),
                      let decoded = try? JSONDecoder().decode([String:String].self,from:data) else {
                    return
                }
                map = decoded
            }
            if trimmed.isEmpty {
                map.removeValue(forKey:resolvedID)
                if resolvedID.hasPrefix("b1:") {
                    if resolvedID != key { map.removeValue(forKey:key) }
                    if let stripped, stripped != resolvedID { map.removeValue(forKey:stripped) }
                }
            } else {
                map[resolvedID] = trimmed
                if resolvedID.hasPrefix("b1:") {
                    if resolvedID != key { map.removeValue(forKey:key) }
                    if let stripped, stripped != resolvedID { map.removeValue(forKey:stripped) }
                }
            }
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted,.sortedKeys]
            if let data = try? enc.encode(map) {
                try data.write(to:tURL,options:.atomic)
                didWrite = true
            }
        }
        guard didWrite else { return }
        metaLock.lock()
        metaCache.removeValue(forKey:key)
        if let stripped { metaCache.removeValue(forKey:stripped) }
        metaCache = metaCache.filter { $0.value.item.bookID != resolvedID }
        metaLock.unlock()
    }

    static func migrateLegacyRecords(books: [BookItem], root: URL) {
        let downloaded = books.filter { $0.bookID.hasPrefix("b1:") }
        guard !downloaded.isEmpty else { return }

        metaLock.lock()
        for book in downloaded {
            relativePathToBookID[book.relativePath] = book.bookID
        }
        metaLock.unlock()

        for book in downloaded {
            let udID = decodeUserDefaultsProgress(forKey:book.bookID)
            let udRel = decodeUserDefaultsProgress(forKey:book.relativePath)
            let udPath = decodeUserDefaultsProgress(forKey:"path:" + book.relativePath)
            if udRel != nil || udPath != nil {
                if var winner = maxProgress(udID,maxProgress(udRel,udPath)) {
                    winner.bookID = book.bookID
                    saveUserDefaultsProgress(winner,forKey:book.bookID)
                }
                UserDefaults.standard.removeObject(forKey:progressPrefix + book.relativePath)
                UserDefaults.standard.removeObject(forKey:progressPrefix + "path:" + book.relativePath)
            }
        }

        let pURL = progressFileURL(root:root)
        if FileManager.default.fileExists(atPath:pURL.path), !CloudFiles.isNotDownloaded(pURL) {
            progressIOQueue.sync {
                var updatedMap: [String:BookReadingProgress]?
                try? FileCoordination.writing(pURL,options:.forReplacing) {
                    guard FileManager.default.fileExists(atPath:pURL.path),
                          !CloudFiles.isNotDownloaded(pURL),
                          let data = try? Data(contentsOf:pURL),
                          var map = try? JSONDecoder().decode([String:BookReadingProgress].self,from:data) else { return }
                    var changed = false
                    for book in downloaded {
                        let relEntry = map[book.relativePath]
                        let pathEntry = map["path:" + book.relativePath]
                        if relEntry != nil || pathEntry != nil {
                            if var winner = maxProgress(map[book.bookID],maxProgress(relEntry,pathEntry)) {
                                winner.bookID = book.bookID
                                map[book.bookID] = winner
                            }
                            map.removeValue(forKey:book.relativePath)
                            map.removeValue(forKey:"path:" + book.relativePath)
                            changed = true
                        }
                    }
                    if changed {
                        let enc = JSONEncoder()
                        enc.outputFormatting = [.prettyPrinted,.sortedKeys]
                        if let out = try? enc.encode(map) {
                            try out.write(to:pURL,options:.atomic)
                        }
                        updatedMap = map
                    }
                }
                if let map = updatedMap {
                    let newStamp = fileStamp(for:pURL)
                    lastSyncedVaultStamp = (root.path,newStamp)
                    metaLock.lock()
                    var cachedMap = map
                    for (k, pending) in pendingWrites where pending.root.path == root.path {
                        if let cur = cachedMap[k], cur.lastReadAt > pending.progress.lastReadAt { continue }
                        cachedMap[k] = pending.progress
                    }
                    cachedVaultProgress = (root.path,newStamp,cachedMap)
                    metaLock.unlock()
                }
            }
        }

        let tURL = titlesFileURL(root:root)
        if FileManager.default.fileExists(atPath:tURL.path), !CloudFiles.isNotDownloaded(tURL) {
            try? FileCoordination.writing(tURL,options:.forReplacing) {
                guard FileManager.default.fileExists(atPath:tURL.path),
                      !CloudFiles.isNotDownloaded(tURL),
                      let data = try? Data(contentsOf:tURL),
                      var titleMap = try? JSONDecoder().decode([String:String].self,from:data) else { return }
                var titleChanged = false
                for book in downloaded {
                    let legacyTitle = titleMap[book.relativePath] ?? titleMap["path:" + book.relativePath]
                    if let legacyTitle {
                        if titleMap[book.bookID] == nil {
                            titleMap[book.bookID] = legacyTitle
                        }
                        titleMap.removeValue(forKey:book.relativePath)
                        titleMap.removeValue(forKey:"path:" + book.relativePath)
                        titleChanged = true
                    }
                }
                if titleChanged {
                    let enc = JSONEncoder()
                    enc.outputFormatting = [.prettyPrinted,.sortedKeys]
                    if let out = try? enc.encode(titleMap) {
                        try out.write(to:tURL,options:.atomic)
                    }
                }
            }
        }

        EPUBHighlightStore.migrateLegacyRecords(books:downloaded,root:root)
    }

    static func libraryBooks(root: URL) -> [BookItem] {
        syncProgressFromVault(root:root)
        let customTitleMap = customTitles(root:root)
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at:dir,
            includingPropertiesForKeys:[.isRegularFileKey,.contentModificationDateKey,.fileSizeKey],
            options:[]
        ) else { return [] }
        let items: [BookItem] = entries.compactMap { entryURL in
            let rawName = entryURL.lastPathComponent
            let logicalName: String
            let url: URL
            let isPlaceholder: Bool
            if let placeholderLogical = CloudFiles.logicalName(ofPlaceholder:rawName) {
                guard !placeholderLogical.hasPrefix(".") else { return nil }
                logicalName = placeholderLogical
                url = dir.appendingPathComponent(placeholderLogical)
                if FileManager.default.fileExists(atPath:url.path) { return nil }
                isPlaceholder = true
            } else {
                guard !rawName.hasPrefix(".") else { return nil }
                logicalName = rawName
                url = entryURL
                isPlaceholder = CloudFiles.isNotDownloaded(entryURL)
            }
            let ext = url.pathExtension.lowercased()
            guard bookExtensions.contains(ext) else { return nil }
            let vals = try? entryURL.resourceValues(forKeys:[.isRegularFileKey,.contentModificationDateKey,.fileSizeKey])
            guard vals?.isRegularFile == true else { return nil }
            let rel = "\(folderPath)/\(logicalName)"
            let mod = vals?.contentModificationDate ?? .distantPast
            let size = Int64(vals?.fileSize ?? 0)
            let stamp = fileStamp(for:entryURL)

            metaLock.lock()
            let cachedMeta = metaCache[rel]
            let cachedIdent = identityStampCache[rel]
            let persistedIdent = loadedPersistedIdentitiesLocked(rootPath:root.path)[rel]
            metaLock.unlock()

            let bookID: String
            if isPlaceholder {
                metaLock.lock()
                identityStampCache.removeValue(forKey:rel)
                relativePathToBookID.removeValue(forKey:rel)
                metaLock.unlock()
                bookID = "path:" + rel
            } else if let cachedIdent, cachedIdent.stamp == stamp, cachedIdent.bookID.hasPrefix("b1:") {
                bookID = cachedIdent.bookID
                metaLock.lock()
                relativePathToBookID[rel] = cachedIdent.bookID
                metaLock.unlock()
            } else if let persistedIdent, persistedIdent.stamp == stamp, persistedIdent.bookID.hasPrefix("b1:") {
                bookID = persistedIdent.bookID
                metaLock.lock()
                identityStampCache[rel] = (stamp,persistedIdent.bookID)
                relativePathToBookID[rel] = persistedIdent.bookID
                metaLock.unlock()
            } else if let localID = BookIdentity.computeBookIDIfLocal(for:url) {
                bookID = localID
                metaLock.lock()
                identityStampCache[rel] = (stamp,localID)
                relativePathToBookID[rel] = localID
                metaLock.unlock()
            } else {
                metaLock.lock()
                identityStampCache.removeValue(forKey:rel)
                relativePathToBookID.removeValue(forKey:rel)
                metaLock.unlock()
                bookID = "path:" + rel
            }

            let overrideTitle = (customTitleMap[bookID] ?? customTitleMap[rel] ?? customTitleMap["path:" + rel])?.trimmingCharacters(in:.whitespacesAndNewlines)

            if let hit = cachedMeta,
               hit.stamp == stamp,
               hit.item.bookID == bookID {
                let effectiveTitle = (overrideTitle?.isEmpty == false) ? overrideTitle! : hit.item.title
                if effectiveTitle == hit.item.title {
                    return hit.item
                }
            }

            let fallbackTitle = cleanFilenameTitle(url.deletingPathExtension().lastPathComponent)
            let item: BookItem
            if !isPlaceholder, ext == "epub", let meta = EPUBParser.quickMetadata(at:url) {
                let rawTitle = meta.title.isEmpty ? fallbackTitle : meta.title
                item = BookItem(
                    bookID:bookID,
                    relativePath:rel,
                    url:url,
                    ext:ext,
                    title:(overrideTitle?.isEmpty == false) ? overrideTitle! : rawTitle,
                    author:meta.author,
                    publisher:meta.publisher,
                    descriptionText:meta.descriptionText,
                    coverEntryPath:meta.coverEntryPath,
                    fileSize:size,
                    modified:mod
                )
            } else {
                item = BookItem(
                    bookID:bookID,
                    relativePath:rel,
                    url:url,
                    ext:ext,
                    title:(overrideTitle?.isEmpty == false) ? overrideTitle! : fallbackTitle,
                    author:"",
                    publisher:"",
                    descriptionText:"",
                    coverEntryPath:nil,
                    fileSize:size,
                    modified:mod
                )
            }
            metaLock.lock()
            if metaCache.count > 256 { metaCache.removeAll() }
            metaCache[rel] = (stamp,item)
            metaLock.unlock()
            if bookID.hasPrefix("b1:") {
                updatePersistedIdentity(relativePath:rel,stamp:stamp,bookID:bookID,title:item.title,rootPath:root.path)
            }
            return item
        }
        migrateLegacyRecords(books:items,root:root)
        let keyed = items.map { item -> (item: BookItem, sortDate: Date) in
            let lastRead = progress(for:item.bookID,legacyRelativePath:item.relativePath,root:root)?.lastReadAt ?? .distantPast
            return (item, max(lastRead, item.modified))
        }
        return keyed.sorted { lhs, rhs in
            if lhs.sortDate != rhs.sortDate { return lhs.sortDate > rhs.sortDate }
            return lhs.item.title.localizedStandardCompare(rhs.item.title) == .orderedAscending
        }.map(\.item)
    }

    static func cleanFilenameTitle(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of:"_",with:" ")
            .replacingOccurrences(of:#"\s*\([^)]*z-lib[^)]*\)"#,with:"",options:[.regularExpression,.caseInsensitive])
            .trimmingCharacters(in:.whitespacesAndNewlines)
        if s.isEmpty { s = raw }
        return s
    }

    static func importBookThrowing(from source: URL, root: URL) throws -> String {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        guard bookExtensions.contains(ext) else {
            throw NSError(domain:"acdian.book",code:1,userInfo:[NSLocalizedDescriptionKey:"Unsupported book format: .\(ext)"])
        }
        let rawBase = source.deletingPathExtension().lastPathComponent
        var cleanBase = String(rawBase.map { "[]|#^/:\\".contains($0) || $0.isNewline ? "-" : $0 }).trimmingCharacters(in:.whitespacesAndNewlines)
        while cleanBase.hasPrefix(".") {
            cleanBase.removeFirst()
        }
        cleanBase = cleanBase.trimmingCharacters(in:.whitespacesAndNewlines)
        if cleanBase.utf8.count > 180 {
            var clamped = ""
            var byteCount = 0
            for ch in cleanBase {
                let len = ch.utf8.count
                if byteCount + len > 180 { break }
                clamped.append(ch)
                byteCount += len
            }
            cleanBase = clamped.trimmingCharacters(in:.whitespacesAndNewlines)
        }
        let stem = cleanBase.isEmpty ? UUID().uuidString.lowercased() : cleanBase
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let existsInDir: (String) -> Bool = { name in
            let itemURL = dir.appendingPathComponent(name)
            let placeholderURL = dir.appendingPathComponent(".\(name).icloud")
            return FileManager.default.fileExists(atPath:itemURL.path)
                || FileManager.default.fileExists(atPath:placeholderURL.path)
        }
        var candidate = "\(stem).\(ext)"
        var n = 2
        while existsInDir(candidate) {
            candidate = "\(stem)-\(n).\(ext)"
            n += 1
        }
        let dest = dir.appendingPathComponent(candidate)
        let coordinator = NSFileCoordinator(filePresenter:nil)
        var coordError: NSError?
        var copyError: Error?
        coordinator.coordinate(readingItemAt:source,options:[],error:&coordError) { readableURL in
            do {
                try FileCoordination.writing(dest,options:.forReplacing) {
                    if FileManager.default.fileExists(atPath:dest.path) {
                        try FileManager.default.removeItem(at:dest)
                    }
                    try FileManager.default.copyItem(at:readableURL,to:dest)
                }
            } catch {
                copyError = error
            }
        }
        if let copyError { throw copyError }
        if let coordError { throw coordError }
        try? FileManager.default.setAttributes([.modificationDate:Date()],ofItemAtPath:dest.path)
        return "\(folderPath)/\(candidate)"
    }

    static func importBook(from source: URL, root: URL) -> String? {
        try? importBookThrowing(from:source,root:root)
    }

    static func importBooks(from sources: [URL], root: URL) -> [String] {
        sources.compactMap { importBook(from:$0,root:root) }
    }

    static func deleteFromLibrary(relativePath: String, root: URL) {
        let resolvedID = resolvedBookID(for:relativePath,root:root)
        let pathKey = "path:" + relativePath
        let url = root.appendingPathComponent(relativePath)
        if (try? FileManager.default.trashItem(at:url,resultingItemURL:nil)) == nil {
            try? FileManager.default.removeItem(at:url)
        }

        let hasRemainingCopy: Bool = {
            guard resolvedID.hasPrefix("b1:") else { return false }
            let dir = root.appendingPathComponent(folderPath,isDirectory:true)
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at:dir,
                includingPropertiesForKeys:[.isRegularFileKey],
                options:[]
            ) else { return false }
            for entryURL in entries {
                let rawName = entryURL.lastPathComponent
                guard !rawName.hasPrefix(".") else { continue }
                let ext = entryURL.pathExtension.lowercased()
                guard bookExtensions.contains(ext) else { continue }
                let rel = "\(folderPath)/\(rawName)"
                if rel == relativePath { continue }
                if resolvedBookID(for:rel,root:root) == resolvedID {
                    return true
                }
            }
            return false
        }()

        let keysToClear = hasRemainingCopy ? [relativePath, pathKey] : [resolvedID, relativePath, pathKey]

        metaLock.lock()
        for key in keysToClear {
            pendingWrites.removeValue(forKey:key)?.work.cancel()
        }
        metaCache.removeValue(forKey:relativePath)
        identityStampCache.removeValue(forKey:relativePath)
        relativePathToBookID.removeValue(forKey:relativePath)
        metaLock.unlock()
        removePersistedIdentity(relativePath:relativePath,rootPath:root.path)

        for key in keysToClear {
            UserDefaults.standard.removeObject(forKey:progressPrefix + key)
        }

        let pURL = progressFileURL(root:root)
        if FileManager.default.fileExists(atPath:pURL.path), !CloudFiles.isNotDownloaded(pURL) {
            progressIOQueue.sync {
                var updatedMap: [String:BookReadingProgress]?
                try? FileCoordination.writing(pURL,options:.forReplacing) {
                    guard FileManager.default.fileExists(atPath:pURL.path),
                          !CloudFiles.isNotDownloaded(pURL),
                          let data = try? Data(contentsOf:pURL),
                          var map = try? JSONDecoder().decode([String:BookReadingProgress].self,from:data) else { return }
                    var changed = false
                    for key in keysToClear {
                        if map.removeValue(forKey:key) != nil { changed = true }
                    }
                    if changed {
                        let enc = JSONEncoder()
                        enc.outputFormatting = [.prettyPrinted,.sortedKeys]
                        if let out = try? enc.encode(map) {
                            try out.write(to:pURL,options:.atomic)
                        }
                        updatedMap = map
                    }
                }
                if let map = updatedMap {
                    let newStamp = fileStamp(for:pURL)
                    lastSyncedVaultStamp = (root.path,newStamp)
                    metaLock.lock()
                    cachedVaultProgress = (root.path,newStamp,map)
                    metaLock.unlock()
                }
            }
        } else {
            metaLock.lock()
            if cachedVaultProgress?.rootPath == root.path {
                for key in keysToClear {
                    cachedVaultProgress?.map.removeValue(forKey:key)
                }
            }
            metaLock.unlock()
        }

        let tURL = titlesFileURL(root:root)
        if FileManager.default.fileExists(atPath:tURL.path), !CloudFiles.isNotDownloaded(tURL) {
            try? FileCoordination.writing(tURL,options:.forReplacing) {
                guard FileManager.default.fileExists(atPath:tURL.path),
                      !CloudFiles.isNotDownloaded(tURL),
                      let data = try? Data(contentsOf:tURL),
                      var titleMap = try? JSONDecoder().decode([String:String].self,from:data) else { return }
                var titleChanged = false
                for key in keysToClear {
                    if titleMap.removeValue(forKey:key) != nil { titleChanged = true }
                }
                if titleChanged {
                    let enc = JSONEncoder()
                    enc.outputFormatting = [.prettyPrinted,.sortedKeys]
                    if let out = try? enc.encode(titleMap) {
                        try out.write(to:tURL,options:.atomic)
                    }
                }
            }
        }

        if !hasRemainingCopy {
            BookCovers.invalidate(for:resolvedID)
        }
        BookCovers.invalidate(for:relativePath)
    }
}

enum BookCovers {
    private static let cache: NSCache<NSString,PlatformBookImage> = {
        let c = NSCache<NSString,PlatformBookImage>()
        c.countLimit = 48
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private static func downsampledImage(from data: Data, maxPixelSize: Int = 480) -> PlatformBookImage? {
        let srcOpts: [CFString:Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts as CFDictionary) else {
            return PlatformBookImage(data:data)
        }
        let thumbOpts: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
            return PlatformBookImage(data:data)
        }
        #if os(macOS)
        return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
        #else
        return UIImage(cgImage:cg)
        #endif
    }

    private static func imageByteCost(_ img: PlatformBookImage) -> Int {
        #if os(macOS)
        if let cg = img.cgImage(forProposedRect:nil,context:nil,hints:nil) {
            return max(1, cg.bytesPerRow * cg.height)
        }
        return max(1, Int(img.size.width * img.size.height) * 4)
        #else
        if let cg = img.cgImage {
            return max(1, cg.bytesPerRow * cg.height)
        }
        return max(1, Int(img.size.width * img.scale * img.size.height * img.scale) * 4)
        #endif
    }

    static func cached(for key: String, fallbackRelativePath: String? = nil) -> PlatformBookImage? {
        if let hit = cache.object(forKey:key as NSString) { return hit }
        if let fallbackRelativePath, fallbackRelativePath != key {
            return cache.object(forKey:fallbackRelativePath as NSString)
        }
        return nil
    }

    static func invalidate(for key: String) {
        cache.removeObject(forKey:key as NSString)
    }

    static func invalidate(relativePath: String) {
        invalidate(for:relativePath)
    }

    static func loadAsync(for book: BookItem) async -> PlatformBookImage? {
        if let hit = cached(for:book.bookID,fallbackRelativePath:book.relativePath) { return hit }
        guard !CloudFiles.isNotDownloaded(book.url) else { return nil }
        let img = await Task.detached(priority:.userInitiated) { () -> PlatformBookImage? in
            if book.ext == "epub" {
                let coverEntry: String?
                if let existing = book.coverEntryPath {
                    coverEntry = existing
                } else if !CloudFiles.isNotDownloaded(book.url),
                          FileManager.default.fileExists(atPath:book.url.path) {
                    coverEntry = EPUBParser.quickMetadata(at:book.url)?.coverEntryPath
                } else {
                    coverEntry = nil
                }
                guard let coverEntry,
                      !coverEntry.lowercased().hasSuffix(".svg"),
                      let data = EPUBParser.extractEntryData(epubURL:book.url,entryPath:coverEntry),
                      let image = downsampledImage(from:data,maxPixelSize:480) else { return nil }
                return image
            } else if book.ext == "pdf" {
                guard let doc = PDFDocument(url:book.url), let page = doc.page(at:0) else { return nil }
                return page.thumbnail(of:CGSize(width:320,height:480),for:.mediaBox)
            }
            return nil
        }.value
        if let img {
            cache.setObject(img,forKey:book.bookID as NSString,cost:imageByteCost(img))
        }
        return img
    }
}

#if os(macOS)
struct BookLibraryNavButton: View {
    @EnvironmentObject var model: AppModel
    @State private var hovering = false

    var body: some View {
        let active = model.isShowingBookLibrary
        Button {
            model.splitFocused = false
            if active { model.goHome() }
            else { model.openBookLibrary() }
        } label: {
            ACHandIcon(kind:.library,size:15.5,active:active,hovered:hovering)
                .padding(.bottom,4)
                .frame(width:32,height:ChromeTab.height)
                .overlay(alignment:.bottom) {
                    if active {
                        ACBrushUnderlineView(height:6.5,animatedDraw:true,seed:0x4E81B93D)
                            .padding(.horizontal,4)
                            .padding(.bottom,1)
                    } else if hovering {
                        ACBrushUnderlineView(height:5.5,animatedDraw:false,seed:0x4E81B93D)
                            .padding(.horizontal,4)
                            .padding(.bottom,1)
                            .opacity(0.62)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.2))
        .onHover { hovering = $0 }
        .animation(ACPaperMotion.ticketTug,value:active)
        .animation(ACPaperMotion.ticketTug,value:hovering)
        .help(model.localized("书库"))
        .accessibilityLabel(model.localized("书库"))
    }
}

struct BookLibraryPage: View {
    @EnvironmentObject var model: AppModel
    @State private var books: [BookItem] = []
    @State private var progressByBookID: [String:BookReadingProgress] = [:]
    @State private var searchText = ""
    @State private var dropTargeted = false
    @State private var showFindBar = false
    @State private var emptyImportHovered = false
    @FocusState private var findFocused: Bool

    private let gridColumns = [
        GridItem(.adaptive(minimum:158,maximum:200),spacing:24,alignment:.top)
    ]

    private var filteredBooks: [BookItem] {
        let needle = searchText.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return books }
        return books.filter { book in
            book.title.lowercased().contains(needle) || book.author.lowercased().contains(needle)
        }
    }

    var body: some View {
        let root = model.index?.root
        let accent = model.accentColor
        BookScrollView(accent:accent,inset:20,trailing:6) {
            VStack(alignment:.leading,spacing:28) {
                masthead

                if let root {
                    if books.isEmpty {
                        emptyLibraryState
                    } else if filteredBooks.isEmpty {
                        emptySearchState
                    } else {
                        LazyVGrid(columns:gridColumns,alignment:.leading,spacing:30) {
                            ForEach(Array(filteredBooks.enumerated()),id:\.element.id) { idx, book in
                                EditorialBookCard(
                                    book:book,
                                    slotIndex:idx,
                                    progress:progressByBookID[book.bookID],
                                    onOpen:{ model.openBook(book.relativePath) },
                                    onReveal:{ model.services.reveal(root.appendingPathComponent(book.relativePath)) },
                                    onDelete:{ model.deleteBookFromLibrary(book.relativePath) },
                                    onRename:{ newTitle in
                                        BookStore.setCustomTitle(newTitle,for:book.bookID,root:root)
                                        model.bookLibraryRevision += 1
                                    }
                                )
                            }
                        }
                    }
                }
            }
            .frame(maxWidth:860,alignment:.leading)
            .padding(.horizontal,44)
            .padding(.vertical,44)
            .frame(maxWidth:.infinity)
        }
        .background(PaperSurface())
        .overlay(alignment:.topTrailing) {
            if showFindBar {
                ACFloatingFindBar(
                    query:$searchText,
                    placeholder:model.localized("搜索书名或作者…"),
                    matchCount:filteredBooks.count,
                    isFocused:$findFocused,
                    onSubmit:{
                        if let first = filteredBooks.first {
                            model.openBook(first.relativePath)
                        }
                    },
                    onClose:{
                        withAnimation(ACMotion.silk) {
                            showFindBar = false
                            searchText = ""
                        }
                        findFocused = false
                    }
                )
                .padding(.top,14)
                .padding(.trailing,24)
                .transition(.move(edge:.top).combined(with:.opacity))
            }
        }
        .overlay {
            if dropTargeted {
                ZStack {
                    Color.canvas.opacity(0.86)
                    ACCutoutArtView(motif:.openSpread,polarity:.whiteOnRose,cornerRadius:18)
                        .frame(width:104,height:104)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .animation(ACPaperMotion.flapUnfold,value:dropTargeted)
        .onDrop(of:[.fileURL],isTargeted:$dropTargeted) { providers in
            handleDrop(providers)
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { note in
            guard (note.userInfo?["split"] as? Bool) != true,
                  model.selected == nil && !model.showingTrash && !model.showingMarket && model.activeModule?.kind == .books else { return }
            withAnimation(ACMotion.silk) { showFindBar = true }
            DispatchQueue.main.async { findFocused = true }
        }
        .onExitCommand {
            guard showFindBar else { return }
            withAnimation(ACMotion.silk) {
                showFindBar = false
                searchText = ""
            }
            findFocused = false
        }
        .task(id:model.bookLibraryRevision) {
            await reloadBooksAndProgress()
        }
        .onReceive(NotificationCenter.default.publisher(for:.acdianBookProgressDidChange)) { _ in
            Task { await reloadBooksAndProgress() }
        }
    }

    private func reloadBooksAndProgress() async {
        guard let root = model.index?.root else {
            books = []
            progressByBookID = [:]
            return
        }
        let (found, progressMap) = await Task.detached(priority:.userInitiated) {
            let list = BookStore.libraryBooks(root:root)
            var map: [String:BookReadingProgress] = [:]
            for item in list {
                if let prog = BookStore.progress(for:item.bookID,legacyRelativePath:item.relativePath,root:root) {
                    map[item.bookID] = prog
                }
            }
            return (list, map)
        }.value
        books = found
        progressByBookID = progressMap
    }

    private var masthead: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(alignment:.bottom,spacing:14) {
                Text(model.localized("书库"))
                    .font(.editorial(35,weight:.regular))
                    .tracking(-0.7)
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)

                Spacer(minLength:12)

                HStack(alignment:.center,spacing:12) {
                    ACCutoutArtView(
                        motif:.openSpread,
                        polarity:.roseOnWhite,
                        frameless:true,
                        zoom:1.34
                    )
                    .frame(width:74,height:58)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    EditorialImportBookButton(helpText:model.localized("放一本书")) {
                        model.pickBooksForLibrary()
                    }
                }
            }

            Rectangle()
                .fill(Color.ink.opacity(0.09))
                .frame(height:0.8)
        }
    }

    private var emptyLibraryState: some View {
        let capsule = Capsule(style:.continuous)
        return VStack(spacing:18) {
            ACCutoutArtView(motif:.openSpread,polarity:.whiteOnRose,cornerRadius:18)
                .frame(width:108,height:108)
            Button {
                model.pickBooksForLibrary()
            } label: {
                HStack(spacing:6) {
                    ACCharcoalIcon(glyph:.plus,size:13,hovered:emptyImportHovered,tint:emptyImportHovered ? .rose : .ink)
                    Text(model.localized("放一本书"))
                        .font(ACFont.tech(12,weight:.semibold))
                }
                .foregroundStyle(emptyImportHovered ? Color.acPink : Color.ink.opacity(0.82))
                .padding(.horizontal,16)
                .padding(.vertical,8)
                .background(capsule.fill(ACPalette.surfaceCard))
                .overlay(
                    capsule.strokeBorder(
                        emptyImportHovered ? Color.acPink.opacity(0.38) : Color.ink.opacity(0.11),
                        lineWidth:0.85
                    )
                )
                .contentShape(capsule)
            }
            .buttonStyle(ACStampPressStyle(depth:1.2))
            .onHover { emptyImportHovered = $0 }
            .animation(ACMotion.gentle,value:emptyImportHovered)
        }
        .frame(maxWidth:.infinity)
        .padding(.vertical,72)
    }

    private var emptySearchState: some View {
        ACCutoutArtView(motif:.specimenLoupe,polarity:.roseOnWhite,cornerRadius:18)
            .frame(width:96,height:96)
            .frame(maxWidth:.infinity)
            .padding(.vertical,72)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let items = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !items.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in items {
            group.enter()
            _ = provider.loadObject(ofClass:URL.self) { url, _ in
                if let url, url.isFileURL {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue:.main) {
            if !urls.isEmpty { model.importBooksToLibrary(urls:urls) }
        }
        return true
    }
}

private struct EditorialImportBookButton: View {
    let helpText: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let btnShape = RoundedRectangle(cornerRadius:9,style:.continuous)
        Button(action:action) {
            ACCharcoalIcon(glyph:.plus,size:15,hovered:hovered,tint:hovered ? .rose : .ink)
                .frame(width:34,height:34)
                .background(btnShape.fill(ACPalette.surfaceCard))
                .overlay(
                    btnShape.strokeBorder(
                        hovered ? Color.acPink.opacity(0.38) : Color.ink.opacity(0.10),
                        lineWidth:0.85
                    )
                )
                .contentShape(btnShape)
        }
        .buttonStyle(ACStampPressStyle(depth:1.2))
        .onHover { hovered = $0 }
        .animation(ACMotion.gentle,value:hovered)
        .help(helpText)
        .accessibilityLabel(helpText)
    }
}

private struct EditorialBookCard: View {
    @EnvironmentObject var model: AppModel
    let book: BookItem
    let slotIndex: Int
    let progress: BookReadingProgress?
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void
    let onRename: (String) -> Void

    @State private var cover: NSImage?
    @State private var hovering = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        let frac = min(1,max(0,progress?.overallFraction ?? 0))
        let pct = progress?.displayPercent ?? 0
        let coverShape = RoundedRectangle(cornerRadius:10,style:.continuous)

        VStack(alignment:.leading,spacing:10) {
            Button(action:onOpen) {
                Color.clear
                    .aspectRatio(0.68,contentMode:.fit)
                    .overlay {
                        GeometryReader { proxy in
                            if let img = cover ?? BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath) {
                                Image(nsImage:img)
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFill()
                                    .frame(width:proxy.size.width,height:proxy.size.height)
                                    .clipped()
                            } else {
                                fallbackCover(size:proxy.size)
                            }
                        }
                    }
                    .clipShape(coverShape)
                    .overlay(
                        coverShape.strokeBorder(
                            Color.ink.opacity(hovering ? 0.18 : 0.09),
                            lineWidth:0.85
                        )
                    )
                    .shadow(
                        color:.black.opacity(hovering ? 0.13 : 0.06),
                        radius:hovering ? 14 : 8,
                        x:0,
                        y:hovering ? 5 : 2
                    )
                    .offset(y:hovering ? -2 : 0)
                    .animation(ACMotion.gentle,value:hovering)
                    .contentShape(coverShape)
            }
            .buttonStyle(ACStampPressStyle(depth:1.2))
            .onHover { hovering = $0 }

            VStack(alignment:.leading,spacing:5) {
                if editing {
                    let editShape = RoundedRectangle(cornerRadius:6,style:.continuous)
                    TextField("",text:$draft)
                        .textFieldStyle(.plain)
                        .font(.editorial(14,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal,6)
                        .padding(.vertical,3)
                        .background(editShape.fill(ACPalette.surfaceCard))
                        .overlay(editShape.strokeBorder(Color.ink.opacity(0.16),lineWidth:0.85))
                        .focused($focused)
                        .onSubmit { commitRename() }
                        .onExitCommand { cancelRename() }
                        .onChange(of:focused) { _, isFocused in
                            if !isFocused && editing { commitRename() }
                        }
                } else {
                    Text(book.title)
                        .font(.editorial(14,weight:.semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(2)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count:2) {
                            draft = book.title
                            editing = true
                            DispatchQueue.main.async { focused = true }
                        }
                }

                if !book.author.isEmpty || pct > 0 {
                    HStack(spacing:6) {
                        if !book.author.isEmpty {
                            Text(book.author)
                                .font(ACFont.tech(10.5))
                                .foregroundStyle(Color.ink.opacity(0.52))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if !book.author.isEmpty && pct > 0 {
                            Spacer(minLength:4)
                        }
                        if pct > 0 {
                            Text("\(pct)%")
                                .font(ACFont.tech(10.5,weight:.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.acPink)
                                .fixedSize()
                        }
                    }
                }

                if pct > 0 {
                    GeometryReader { barGeo in
                        ZStack(alignment:.leading) {
                            Capsule(style:.continuous)
                                .fill(Color.ink.opacity(0.08))
                            Capsule(style:.continuous)
                                .fill(Color.acPink)
                                .frame(width:max(4,barGeo.size.width * CGFloat(frac)))
                        }
                    }
                    .frame(height:2)
                    .padding(.top,1)
                }
            }
        }
        .contextMenu {
            Button(action:onOpen) { Label(model.localized("打开阅读"),systemImage:"book.pages") }
            Button(action:onReveal) { Label(model.localized("在 Finder 中显示"),systemImage:"folder") }
            Divider()
            Button(role:.destructive,action:onDelete) { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
        }
        .task(id:book.id) {
            if let hit = BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath) {
                cover = hit
                return
            }
            cover = nil
            let loaded = await BookCovers.loadAsync(for:book)
            if !Task.isCancelled {
                cover = loaded
            }
        }
    }

    private func fallbackCover(size: CGSize) -> some View {
        let artHeight = (size.height * 0.56).rounded()
        let polarity: ACCutoutPolarity = slotIndex.isMultiple(of:2) ? .whiteOnRose : .roseOnWhite
        return VStack(spacing:0) {
            ACCutoutArtView(motif:.openSpread,polarity:polarity)
                .frame(width:size.width,height:artHeight)
                .clipped()

            Rectangle()
                .fill(Color.ink.opacity(0.08))
                .frame(height:0.75)

            VStack(alignment:.leading,spacing:5) {
                Text(book.ext.uppercased())
                    .font(ACFont.tech(9,weight:.semibold))
                    .tracking(0.6)
                    .foregroundStyle(Color.acPink)
                Text(book.title)
                    .font(.editorial(13.5,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Spacer(minLength:0)
            }
            .padding(.horizontal,11)
            .padding(.vertical,10)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(ACPalette.surfaceCard)
        }
        .frame(width:size.width,height:size.height)
    }

    private func commitRename() {
        editing = false
        let trimmed = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != book.title {
            onRename(trimmed)
        }
    }

    private func cancelRename() {
        editing = false
        draft = book.title
    }
}

#endif
