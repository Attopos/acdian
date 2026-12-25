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
                metaLock.unlock()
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
            }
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
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now() + 0.8,execute:work)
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
            for (k, newer) in newerLocalUpdates {
                var normalized = newer
                if k.hasPrefix("b1:") { normalized.bookID = k }
                saveUserDefaultsProgress(normalized,forKey:k)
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

    static func latestProgressRecord(root: URL) -> (relativePath: String, title: String, progress: BookReadingProgress)? {
        syncProgressFromVault(root:root)
        var combined = vaultProgressMap(root:root)
        for (rawKey, rawValue) in UserDefaults.standard.dictionaryRepresentation() where rawKey.hasPrefix(progressPrefix) {
            guard let data = rawValue as? Data,
                  let decoded = try? JSONDecoder().decode(BookReadingProgress.self,from:data) else { continue }
            let key = String(rawKey.dropFirst(progressPrefix.count))
            if let existing = combined[key], existing.lastReadAt >= decoded.lastReadAt { continue }
            combined[key] = decoded
        }
        guard !combined.isEmpty else { return nil }
        let sorted = combined
            .filter { $0.value.lastReadAt > .distantPast }
            .sorted { $0.value.lastReadAt > $1.value.lastReadAt }
        guard !sorted.isEmpty else { return nil }

        let customTitleMap = customTitles(root:root)
        metaLock.lock()
        let persisted = loadedPersistedIdentitiesLocked(rootPath:root.path)
        var idToRel: [String:String] = [:]
        for (rel, entry) in persisted where entry.bookID.hasPrefix("b1:") {
            idToRel[entry.bookID] = rel
        }
        for (rel, bid) in relativePathToBookID where bid.hasPrefix("b1:") {
            idToRel[bid] = rel
        }
        metaLock.unlock()

        func bookExists(_ rel: String) -> Bool {
            let ext = URL(fileURLWithPath:rel).pathExtension.lowercased()
            guard rel.hasPrefix(folderPath + "/"), bookExtensions.contains(ext) else { return false }
            let url = root.appendingPathComponent(rel)
            if FileManager.default.fileExists(atPath:url.path) { return true }
            let ph = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
            return FileManager.default.fileExists(atPath:ph.path)
        }

        func titleFor(bookID: String, relativePath rel: String) -> String {
            if let custom = (customTitleMap[bookID] ?? customTitleMap[rel] ?? customTitleMap["path:" + rel])?.trimmingCharacters(in:.whitespacesAndNewlines),
               !custom.isEmpty {
                return custom
            }
            metaLock.lock()
            let cachedMetaTitle = metaCache[rel]?.item.title
            let cachedPersistedTitle = persistedIdentityCache[root.path]?[rel]?.title
            metaLock.unlock()
            if let cachedMetaTitle, !cachedMetaTitle.isEmpty { return cachedMetaTitle }
            if let cachedPersistedTitle, !cachedPersistedTitle.isEmpty { return cachedPersistedTitle }
            let url = root.appendingPathComponent(rel)
            let fallback = cleanFilenameTitle(url.deletingPathExtension().lastPathComponent)
            if url.pathExtension.lowercased() == "epub", !CloudFiles.isNotDownloaded(url),
               let meta = EPUBParser.quickMetadata(at:url), !meta.title.isEmpty {
                if bookID.hasPrefix("b1:") {
                    let fStamp = fileStamp(for:url)
                    if fStamp != "missing" {
                        updatePersistedIdentity(relativePath:rel,stamp:fStamp,bookID:bookID,title:meta.title,rootPath:root.path)
                    }
                }
                return meta.title
            }
            return fallback
        }

        func pickBest(using mapping: [String:String]) -> (relativePath: String, title: String, progress: BookReadingProgress)? {
            for (key, prog) in sorted {
                let rel: String?
                if key.hasPrefix("b1:") {
                    rel = mapping[key]
                } else {
                    rel = stripPathPrefix(key) ?? key
                }
                if let rel, bookExists(rel) {
                    return (rel,titleFor(bookID:key,relativePath:rel),prog)
                }
            }
            return nil
        }

        if let hit = pickBest(using:idToRel) {
            return hit
        }

        let neededB1 = Set(sorted.map(\.key).filter { $0.hasPrefix("b1:") && idToRel[$0] == nil })
        guard !neededB1.isEmpty else { return nil }
        let dir = root.appendingPathComponent(folderPath,isDirectory:true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at:dir,
            includingPropertiesForKeys:[.isRegularFileKey,.contentModificationDateKey],
            options:[]
        ) else { return nil }
        let orderedEntries = entries.sorted { lhs, rhs in
            let lMod = (try? lhs.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rMod = (try? rhs.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lMod > rMod
        }
        let targetTopID = sorted.first(where: { neededB1.contains($0.key) })?.key
        for entryURL in orderedEntries {
            let name = entryURL.lastPathComponent
            guard !name.hasPrefix("."), !CloudFiles.isNotDownloaded(entryURL) else { continue }
            let ext = entryURL.pathExtension.lowercased()
            guard bookExtensions.contains(ext) else { continue }
            let rel = "\(folderPath)/\(name)"
            let stamp = fileStamp(for:entryURL)
            if let existing = persisted[rel], existing.stamp == stamp, existing.bookID.hasPrefix("b1:") {
                idToRel[existing.bookID] = rel
                continue
            }
            if let localID = BookIdentity.computeBookIDIfLocal(for:entryURL) {
                metaLock.lock()
                identityStampCache[rel] = (stamp,localID)
                relativePathToBookID[rel] = localID
                metaLock.unlock()
                updatePersistedIdentity(relativePath:rel,stamp:stamp,bookID:localID,title:nil,rootPath:root.path)
                idToRel[localID] = rel
                if localID == targetTopID { break }
            }
        }
        return pickBest(using:idToRel)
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
            HStack(spacing:6) {
                ACHandIcon(kind:.library,size:15.5,active:active,hovered:hovering)
                Text(model.localized("书库"))
                    .font(.editorial(13.5,weight:active ? .bold : .medium))
                    .foregroundStyle(active || hovering ? Color.ink : Color.ink.opacity(0.72))
                    .lineLimit(1)
                    .fixedSize()
            }
            .fixedSize()
            .padding(.horizontal,10)
            .padding(.bottom,4)
            .frame(height:ChromeTab.height)
            .overlay(alignment:.bottom) {
                if active {
                    ACBrushUnderlineView(height:6.5,animatedDraw:true,seed:0x4E81B93D)
                        .padding(.horizontal,6)
                        .padding(.bottom,1)
                } else if hovering {
                    ACBrushUnderlineView(height:5.5,animatedDraw:false,seed:0x4E81B93D)
                        .padding(.horizontal,6)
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
        GeometryReader { geo in
            let horizontalPad: CGFloat = max(36,min(84,geo.size.width * 0.06))
            let contentWidth = min(1040,max(460,geo.size.width - horizontalPad * 2))
            let perRow = max(2,min(5,Int((contentWidth + 32) / 188)))

            BookScrollView(accent:accent,inset:20,trailing:6) {
                VStack(alignment:.leading,spacing:0) {
                    headerBar(accent:accent)
                        .padding(.bottom,30)

                    if let root {
                        if filteredBooks.isEmpty && !books.isEmpty {
                            VStack(spacing:14) {
                                ACCollageCutout(kind:.loupe,height:86,animateEntry:true)
                                ACKnockoutStamp(text:"NO MATCH",accent:false,size:9.5)
                                Text(model.localized("没有匹配的书籍"))
                                    .font(.editorial(14,weight:.medium))
                                    .foregroundStyle(Color.ink.opacity(0.68))
                            }
                            .frame(maxWidth:.infinity)
                            .padding(.vertical,56)
                            .background(Color.canvas)
                            .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
                            .padding(.vertical,32)
                        } else {
                            let rows = shelfRows(from:filteredBooks,perRow:perRow)
                            let needExtraAddRow = searchText.isEmpty && !rows.isEmpty && (rows.last?.count ?? 0) >= perRow
                            let shelfCount = max(1,rows.count + (needExtraAddRow ? 1 : 0))
                            VStack(spacing:48) {
                                ForEach(0..<shelfCount,id:\.self) { rowIndex in
                                    let rowBooks = rowIndex < rows.count ? rows[rowIndex] : []
                                    let showAddSlot = rowIndex == shelfCount - 1 && rowBooks.count < perRow && searchText.isEmpty
                                    BookshelfRow(
                                        books:rowBooks,
                                        progressByBookID:progressByBookID,
                                        perRow:perRow,
                                        showAddSlot:showAddSlot,
                                        accent:accent,
                                        onOpen:{ model.openBook($0.relativePath) },
                                        onAdd:{ model.pickBooksForLibrary() },
                                        onReveal:{ model.services.reveal(root.appendingPathComponent($0.relativePath)) },
                                        onDelete:{ model.deleteBookFromLibrary($0.relativePath) },
                                        onRename:{ book, newTitle in
                                            BookStore.setCustomTitle(newTitle,for:book.bookID,root:root)
                                            model.bookLibraryRevision += 1
                                        }
                                    )
                                }
                            }
                            .padding(.top,8)
                            .padding(.bottom,68)
                        }
                    }
                }
                .frame(width:contentWidth,alignment:.leading)
                .padding(.top,44)
                .frame(maxWidth:.infinity,alignment:.center)
            }
        }
        .background(PaperSurface())
        .overlay {
            if dropTargeted {
                ZStack {
                    Color.canvas.opacity(0.76)
                    Rectangle()
                        .strokeBorder(Color.acPink,style:StrokeStyle(lineWidth:2,dash:[8,6]))
                        .padding(16)
                    VStack(spacing:14) {
                        ACCollageCutout(kind:.bookplate,height:84,animateEntry:true)
                        ACKnockoutStamp(text:"DROP EPUB / PDF // ADD TO STACK",accent:true,size:10.5)
                        Text(model.localized("放一本书"))
                            .font(.editorial(13,weight:.medium))
                            .foregroundStyle(Color.ink.opacity(0.68))
                    }
                    .padding(.horizontal,36)
                    .padding(.vertical,28)
                    .background(PaperSurface().clipped())
                    .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.8))
                    .overlay(alignment:.topLeading) { ACCropMark(size:9,opacity:0.65).padding(8) }
                    .overlay(alignment:.topTrailing) { ACCropMark(size:9,opacity:0.65).padding(8) }
                    .overlay(alignment:.bottomLeading) { ACCropMark(size:9,opacity:0.65).padding(8) }
                    .overlay(alignment:.bottomTrailing) { ACCropMark(size:9,opacity:0.65).padding(8) }
                    .background {
                        Rectangle()
                            .fill(Color.ink)
                            .offset(x:5,y:5)
                    }
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .animation(ACPaperMotion.flapUnfold,value:dropTargeted)
        .onDrop(of:[.fileURL],isTargeted:$dropTargeted) { providers in
            handleDrop(providers)
        }
        .task(id:model.bookLibraryRevision) {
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
    }

    private func headerBar(accent: Color) -> some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:8) {
                ACCropMark(size:9,opacity:0.55)
                Text("LIBRARY // READING STACK")
                    .font(ACFont.tech(10.5,weight:.semibold))
                    .tracking(1.3)
                    .foregroundStyle(Color.ink.opacity(0.54))
                Spacer()
            }
            HStack(alignment:.bottom,spacing:16) {
                Text(model.localized("书库"))
                    .font(.editorial(44,weight:.bold))
                    .tracking(-1.2)
                    .foregroundStyle(Color.ink)
                Spacer(minLength:12)
                AddBookTicketButton(helpText:model.localized("放一本书")) {
                    model.pickBooksForLibrary()
                }
            }
            ACDoubleRule()
        }
    }

    private func shelfRows(from items: [BookItem], perRow: Int) -> [[BookItem]] {
        guard !items.isEmpty else { return [] }
        var result: [[BookItem]] = []
        var i = 0
        while i < items.count {
            let end = min(items.count,i + perRow)
            result.append(Array(items[i..<end]))
            i = end
        }
        return result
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

private struct AddBookTicketButton: View {
    let helpText: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action:action) {
            HStack(spacing:0) {
                Text("+")
                    .font(ACFont.tech(13,weight:.bold))
                    .foregroundStyle(Color(red:0.067,green:0.063,blue:0.063))
                    .padding(.leading,14)
                    .padding(.trailing,8)
                ACPerforation(axis:.vertical,color:Color(red:0.067,green:0.063,blue:0.063),opacity:0.45)
                    .padding(.vertical,5)
                Text("ADD BOOK")
                    .font(ACFont.tech(11,weight:.bold))
                    .tracking(1.1)
                    .foregroundStyle(Color(red:0.067,green:0.063,blue:0.063))
                    .padding(.horizontal,12)
            }
            .frame(height:36)
            .background {
                ZStack {
                    ACChamferedShape(chamfer:9).fill(Color.acPink)
                    ACWornInkOverlay(seed:0x58B2E411,opacity:0.13)
                        .clipShape(ACChamferedShape(chamfer:9))
                }
            }
            .background {
                ACChamferedShape(chamfer:9)
                    .fill(Color.ink)
                    .offset(x:hovered ? 4 : 2.5,y:hovered ? 4 : 2.5)
            }
            .offset(x:hovered ? -1.5 : 0,y:hovered ? -1.5 : 0)
            .animation(ACMotion.gentle,value:hovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2))
        .onHover { hovered = $0 }
        .help(helpText)
    }
}

private struct BookshelfRow: View {
    @EnvironmentObject var model: AppModel
    let books: [BookItem]
    let progressByBookID: [String:BookReadingProgress]
    let perRow: Int
    let showAddSlot: Bool
    let accent: Color
    let onOpen: (BookItem) -> Void
    let onAdd: () -> Void
    let onReveal: (BookItem) -> Void
    let onDelete: (BookItem) -> Void
    let onRename: (BookItem, String) -> Void

    var body: some View {
        VStack(spacing:0) {
            HStack(alignment:.bottom,spacing:0) {
                ForEach(0..<perRow,id:\.self) { idx in
                    if idx > 0 { Spacer(minLength:26) }
                    if idx < books.count {
                        let book = books[idx]
                        BookShelfVolume(
                            book:book,
                            progress:progressByBookID[book.bookID],
                            accent:accent,
                            onOpen:{ onOpen(book) },
                            onReveal:{ onReveal(book) },
                            onDelete:{ onDelete(book) }
                        )
                        .id(book.id)
                    } else if idx == books.count && showAddSlot {
                        AddBookSlot(accent:accent,action:onAdd)
                    } else {
                        Color.clear.frame(width:144,height:1)
                    }
                }
            }
            .padding(.horizontal,32)
            .zIndex(2)

            BookShelfLedge()
                .zIndex(1)

            HStack(alignment:.top,spacing:0) {
                ForEach(0..<perRow,id:\.self) { idx in
                    if idx > 0 { Spacer(minLength:26) }
                    if idx < books.count {
                        let book = books[idx]
                        BookShelfCaption(
                            book:book,
                            progress:progressByBookID[book.bookID],
                            accent:accent,
                            onRename:{ newTitle in onRename(book,newTitle) }
                        )
                    } else {
                        Color.clear.frame(width:144,height:1)
                    }
                }
            }
            .padding(.horizontal,32)
            .padding(.top,14)
        }
    }
}

private struct BookShelfLedge: View {
    var body: some View {
        HStack(alignment:.center,spacing:8) {
            ACCropMark(size:8,opacity:0.48)
            VStack(spacing:0) {
                Rectangle()
                    .fill(Color.ink.opacity(0.92))
                    .frame(height:2.2)
                Rectangle()
                    .fill(Color.rail.opacity(0.92))
                    .frame(height:5)
                    .overlay(alignment:.bottom) {
                        Rectangle()
                            .fill(Color.ink.opacity(0.32))
                            .frame(height:0.8)
                    }
            }
            .shadow(color:.black.opacity(0.20),radius:5,x:0,y:4)
            ACCropMark(size:8,opacity:0.48)
        }
        .allowsHitTesting(false)
    }
}

private struct BookCoverPatinaOverlay: View {
    let seed: UInt32

    var body: some View {
        Canvas { ctx, size in
            var s = seed == 0 ? 0x9E3779B9 : seed
            let paperBone = ACPalette.rawCotton

            for _ in 0..<44 {
                s = s &* 1664525 &+ 1013904223
                let edge = Int((s >> 28) & 0x3)
                s = s &* 1664525 &+ 1013904223
                let t = CGFloat(s & 0xFFFF) / 65535.0
                s = s &* 1664525 &+ 1013904223
                let depth = CGFloat(s & 0xFF) / 255.0 * 3.0
                let w = 0.7 + CGFloat((s >> 8) & 0xFF) / 255.0 * 2.0
                let h = 0.6 + CGFloat((s >> 16) & 0xFF) / 255.0 * 1.2
                let pt: CGPoint
                switch edge {
                case 0: pt = CGPoint(x:t * size.width,y:depth)
                case 1: pt = CGPoint(x:t * size.width,y:size.height - depth - h)
                case 2: pt = CGPoint(x:depth,y:t * size.height)
                default: pt = CGPoint(x:size.width - depth - w,y:t * size.height)
                }
                ctx.fill(Path(CGRect(origin:pt,size:CGSize(width:w,height:h))),with:.color(paperBone.opacity(0.24)))
            }

            for _ in 0..<38 {
                s = s &* 1664525 &+ 1013904223
                let rx = CGFloat(s & 0xFFFF) / 65535.0 * size.width
                s = s &* 1664525 &+ 1013904223
                let ry = CGFloat(s & 0xFFFF) / 65535.0 * size.height
                s = s &* 1664525 &+ 1013904223
                let rw = 0.6 + CGFloat(s & 0xFF) / 255.0 * 1.0
                let lightSpeck = ((s >> 8) & 1) == 0
                ctx.fill(
                    Path(CGRect(x:rx,y:ry,width:rw,height:rw)),
                    with:.color(lightSpeck ? paperBone.opacity(0.14) : Color.black.opacity(0.08))
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct BookSpineGroove: View {
    var width: CGFloat = 9

    var body: some View {
        HStack(spacing:0) {
            LinearGradient(
                colors:[Color.black.opacity(0.24),Color.black.opacity(0.04)],
                startPoint:.leading,
                endPoint:.trailing
            )
            .frame(width:max(4,width - 2.5))
            Rectangle()
                .fill(Color.black.opacity(0.32))
                .frame(width:1.2)
            Rectangle()
                .fill(Color.white.opacity(0.22))
                .frame(width:1.0)
        }
        .frame(width:width)
        .allowsHitTesting(false)
    }
}

private struct BookPageBlockEdge: View {
    var thickness: CGFloat = 6

    var body: some View {
        ZStack(alignment:.leading) {
            Rectangle()
                .fill(ACPalette.rawCotton)
            HStack(spacing:0) {
                LinearGradient(
                    colors:[Color.black.opacity(0.24),Color.clear],
                    startPoint:.leading,
                    endPoint:.trailing
                )
                .frame(width:2.2)
                Spacer(minLength:0)
            }
            Canvas { ctx, size in
                for x in stride(from:2.0,to:size.width - 0.8,by:1.6) {
                    var p = Path()
                    p.move(to:CGPoint(x:x,y:1))
                    p.addLine(to:CGPoint(x:x,y:size.height - 1))
                    ctx.stroke(p,with:.color(ACPalette.pureCarbon.opacity(0.18)),lineWidth:0.5)
                }
            }
        }
        .frame(width:thickness)
        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.65),lineWidth:0.8))
        .allowsHitTesting(false)
    }
}

private struct AddBookSlot: View {
    @EnvironmentObject var model: AppModel
    let accent: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action:action) {
            HStack(alignment:.bottom,spacing:0) {
                ZStack(alignment:.leading) {
                    if hovering {
                        ZStack {
                            Color.ink
                            ACWornInkOverlay(seed:0x41B9E205,opacity:0.12)
                        }
                    } else {
                        Color.canvas.opacity(0.35)
                    }
                    BookSpineGroove(width:8)
                        .opacity(hovering ? 0.55 : 0.35)
                    VStack(spacing:10) {
                        if hovering {
                            ACKnockoutStamp(text:"++",accent:true,size:14)
                        } else {
                            ACSpotIllustration(kind:.emptyLibrary,height:96)
                                .padding(.horizontal,8)
                        }
                        VStack(spacing:3) {
                            Text("ADD VOLUME")
                                .font(ACFont.tech(9.5,weight:.bold))
                                .tracking(1.1)
                                .foregroundStyle(hovering ? Color.canvas : Color.ink.opacity(0.62))
                            Text(model.localized("放一本书"))
                                .font(.editorial(11.5,weight:.medium))
                                .foregroundStyle(hovering ? Color.canvas.opacity(0.72) : Color.ink.opacity(0.42))
                        }
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                .frame(width:138,height:198)
                .overlay {
                    ACWildChalkFrame(color:hovering ? Color.acPink : Color.ink.opacity(0.42),seed:0x41B9E205,lineWidth:hovering ? 1.7 : 1.25,overshoot:hovering ? 5.5 : 3.5)
                }
                Rectangle()
                    .fill(hovering ? Color.acPink.opacity(0.85) : Color.ink.opacity(0.16))
                    .frame(width:5,height:192)
                    .padding(.bottom,2)
            }
            .frame(width:144,height:198,alignment:.bottomLeading)
            .offset(y:hovering ? -4 : 0)
            .animation(ACPaperMotion.sheetTurn,value:hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5))
        .onHover { hovering = $0 }
    }
}

private struct BookShelfCaption: View {
    let book: BookItem
    let progress: BookReadingProgress?
    let accent: Color
    let onRename: (String) -> Void
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        let pct: Int = {
            guard let progress else { return 0 }
            return Int((progress.overallFraction * 100).rounded())
        }()
        return VStack(alignment:.leading,spacing:4) {
            if editing {
                TextField("",text:$draft)
                    .textFieldStyle(.plain)
                    .font(.editorial(13,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal,5)
                    .padding(.vertical,2)
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
                    .focused($focused)
                    .onSubmit { commit() }
                    .onExitCommand { cancel() }
                    .onChange(of:focused) { _, isFocused in
                        if !isFocused && editing { commit() }
                    }
            } else {
                Text(book.title)
                    .font(.editorial(13,weight:.semibold))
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
                            .font(ACFont.tech(10))
                            .foregroundStyle(Color.ink.opacity(0.55))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if pct > 0 {
                        ACKnockoutStamp(text:"\(pct)%",accent:true,size:8.5)
                            .fixedSize()
                    }
                }
            }
        }
        .frame(width:144,alignment:.leading)
    }

    private func commit() {
        editing = false
        let trimmed = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != book.title {
            onRename(trimmed)
        }
    }

    private func cancel() {
        editing = false
        draft = book.title
    }
}

private struct BookShelfVolume: View {
    @EnvironmentObject var model: AppModel
    let book: BookItem
    let progress: BookReadingProgress?
    let accent: Color
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void
    @State private var cover: NSImage?
    @State private var hovering = false

    private var coverWidth: CGFloat { 138 }
    private var coverHeight: CGFloat { 198 }
    private var blockThickness: CGFloat { 6 }

    private var seed: UInt32 {
        var h: UInt32 = 2166136261
        for byte in book.bookID.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    var body: some View {
        let ribbonFrac = progress?.overallFraction ?? 0
        Button(action:onOpen) {
            ZStack(alignment:.bottomTrailing) {
                if ribbonFrac > 0.005 {
                    let ribbonH = 14 + CGFloat(min(1,max(0,ribbonFrac))) * 8
                    ACBookmarkRibbonShape(notchDepth:4.5)
                        .fill(Color.acPink)
                        .overlay(ACBookmarkRibbonShape(notchDepth:4.5).stroke(ACPalette.pureCarbon.opacity(0.75),lineWidth:0.8))
                        .frame(width:7,height:ribbonH)
                        .shadow(color:.black.opacity(0.28),radius:2,x:1,y:2)
                        .offset(x:-16,y:ribbonH - 8)
                        .zIndex(0)
                }

                HStack(alignment:.bottom,spacing:0) {
                    ZStack(alignment:.leading) {
                        Group {
                            if let img = cover ?? BookCovers.cached(for:book.bookID,fallbackRelativePath:book.relativePath) {
                                Image(nsImage:img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width:coverWidth,height:coverHeight)
                                    .clipped()
                                    .saturation(0.92)
                                    .contrast(1.04)
                                    .overlay {
                                        Rectangle()
                                            .fill(ACPalette.rawCotton.opacity(0.08))
                                            .blendMode(.multiply)
                                    }
                            } else {
                                fallbackCover
                            }
                        }
                        BookSpineGroove(width:9)
                        BookCoverPatinaOverlay(seed:seed)
                        LinearGradient(
                            colors:[.clear,Color.black.opacity(0.14)],
                            startPoint:UnitPoint(x:0.5,y:0.82),
                            endPoint:.bottom
                        )
                        .allowsHitTesting(false)
                    }
                    .frame(width:coverWidth,height:coverHeight)
                    .clipShape(Rectangle())
                    .overlay(Rectangle().strokeBorder(hovering ? Color.ink : Color.ink.opacity(0.55),lineWidth:hovering ? 1.5 : 1))
                    .zIndex(2)

                    BookPageBlockEdge(thickness:blockThickness)
                        .frame(height:coverHeight - 5)
                        .padding(.bottom,2)
                        .zIndex(1)
                }
                .background(alignment:.bottomTrailing) {
                    Rectangle()
                        .fill(Color.ink.opacity(0.85))
                        .frame(width:coverWidth + blockThickness,height:coverHeight)
                        .offset(x:1.5,y:0)
                }
                .overlay {
                    if hovering {
                        ACWildChalkFrame(color:Color.acPink,seed:seed,lineWidth:1.6,overshoot:5)
                            .padding(.trailing,blockThickness)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment:.topTrailing) {
                    if hovering {
                        ZStack {
                            ACCollageCutout(kind:.starburst,height:44,shadow:false)
                                .rotationEffect(.degrees(12))
                            Text(book.ext.uppercased())
                                .font(ACFont.tech(7,weight:.bold))
                                .foregroundStyle(ACPalette.pureCarbon)
                        }
                        .offset(x:10,y:-12)
                        .allowsHitTesting(false)
                        .transition(.scale(scale:0.75).combined(with:.opacity))
                    }
                }
                .shadow(
                    color:.black.opacity(hovering ? 0.36 : 0.22),
                    radius:hovering ? 14 : 6,
                    x:hovering ? 4 : 2,
                    y:hovering ? 10 : 4
                )
                .rotation3DEffect(.degrees(hovering ? -6.5 : 0),axis:(x:0,y:1,z:0),anchor:.leading,perspective:0.42)
                .zIndex(2)
            }
            .offset(y:hovering ? -5 : 0)
            .frame(width:coverWidth + blockThickness,height:coverHeight,alignment:.bottomLeading)
            .animation(ACPaperMotion.sheetTurn,value:hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5))
        .onHover { hovering = $0 }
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

    private var fallbackCover: some View {
        ZStack(alignment:.topLeading) {
            Color.rail
            HStack(spacing:0) {
                Rectangle()
                    .fill(Color.ink.opacity(0.88))
                    .frame(width:9)
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Spacer()
                        ACCropMark(size:7,opacity:0.42)
                    }
                    Text(book.title)
                        .font(.editorial(13.5,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(4)
                    if !book.author.isEmpty {
                        Text(book.author)
                            .font(ACFont.tech(9.5))
                            .foregroundStyle(Color.ink.opacity(0.58))
                            .lineLimit(2)
                    }
                    Spacer()
                    Rectangle()
                        .fill(Color.ink.opacity(0.24))
                        .frame(height:1)
                    ACKnockoutStamp(text:book.ext.uppercased(),accent:false,size:8.5)
                }
                .padding(.horizontal,10)
                .padding(.vertical,11)
            }
        }
        .frame(width:coverWidth,height:coverHeight)
    }
}

#endif
