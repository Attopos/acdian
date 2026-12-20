import Foundation
import Compression

enum EPUBZipArchive {
    struct Entry {
        let path: String
        let compressionMethod: UInt16
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let localHeaderOffset: UInt32
    }

    private static func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    static func listEntries(in data: Data) -> [Entry] {
        let count = data.count
        guard count >= 22 else { return [] }
        let maxSearch = min(count, 65557)
        var eocdOffset = -1
        var i = count - 22
        let lower = count - maxSearch
        while i >= lower {
            if data[i] == 0x50, data[i + 1] == 0x4b, data[i + 2] == 0x05, data[i + 3] == 0x06,
               i + 22 + Int(readUInt16(data, i + 20)) == count {
                eocdOffset = i
                break
            }
            i -= 1
        }
        guard eocdOffset >= 0 else { return [] }
        let totalEntries = Int(readUInt16(data, eocdOffset + 10))
        let cdOffset = Int(readUInt32(data, eocdOffset + 16))
        guard cdOffset >= 0, cdOffset < count else { return [] }

        var entries: [Entry] = []
        entries.reserveCapacity(totalEntries)
        var cursor = cdOffset
        for _ in 0..<totalEntries {
            guard cursor + 46 <= count,
                  data[cursor] == 0x50, data[cursor + 1] == 0x4b,
                  data[cursor + 2] == 0x01, data[cursor + 3] == 0x02 else { break }
            let method = readUInt16(data, cursor + 10)
            let compSize = readUInt32(data, cursor + 20)
            let uncompSize = readUInt32(data, cursor + 24)
            let nameLen = Int(readUInt16(data, cursor + 28))
            let extraLen = Int(readUInt16(data, cursor + 30))
            let commentLen = Int(readUInt16(data, cursor + 32))
            let localOff = readUInt32(data, cursor + 42)
            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= count else { break }
            let path = String(data:data[nameStart..<nameEnd],encoding:.utf8) ?? String(decoding:data[nameStart..<nameEnd],as:UTF8.self)
            entries.append(Entry(path:path,compressionMethod:method,compressedSize:compSize,uncompressedSize:uncompSize,localHeaderOffset:localOff))
            cursor = nameEnd + extraLen + commentLen
        }
        return entries
    }

    static func extract(_ entry: Entry, from data: Data) -> Data? {
        guard entry.uncompressedSize <= 128 * 1024 * 1024 else { return nil }
        let off = Int(entry.localHeaderOffset)
        guard off >= 0, off + 30 <= data.count,
              data[off] == 0x50, data[off + 1] == 0x4b,
              data[off + 2] == 0x03, data[off + 3] == 0x04 else { return nil }
        let nameLen = Int(readUInt16(data, off + 26))
        let extraLen = Int(readUInt16(data, off + 28))
        let payloadStart = off + 30 + nameLen + extraLen
        let compLen = Int(entry.compressedSize)
        let payloadEnd = payloadStart + compLen
        guard payloadStart >= 0, payloadEnd <= data.count else { return nil }

        if entry.compressionMethod == 0 {
            return data.subdata(in:payloadStart..<payloadEnd)
        }
        guard entry.compressionMethod == 8 else { return nil }
        let expected = Int(entry.uncompressedSize)
        if expected == 0 { return Data() }
        let dstSize = max(expected + 64, 1024)
        var dst = Data(count:dstSize)
        let decodedCount = data.withUnsafeBytes { srcRaw -> Int in
            guard let base = srcRaw.baseAddress else { return 0 }
            let srcPtr = base.advanced(by:payloadStart).assumingMemoryBound(to:UInt8.self)
            return dst.withUnsafeMutableBytes { dstRaw -> Int in
                guard let dstPtr = dstRaw.baseAddress?.assumingMemoryBound(to:UInt8.self) else { return 0 }
                return compression_decode_buffer(dstPtr,dstSize,srcPtr,compLen,nil,COMPRESSION_ZLIB)
            }
        }
        if decodedCount == 0 && expected > 0 { return nil }
        dst.count = decodedCount
        return dst
    }

    static func extractEntry(at zipURL: URL, entryPath: String) -> Data? {
        if let index = try? EPUBArchiveIndex.cached(for:zipURL) {
            return index.data(for:entryPath)
        }
        guard let data = try? Data(contentsOf:zipURL,options:.mappedIfSafe) else { return nil }
        let entries = listEntries(in:data)
        guard let match = entries.first(where: { $0.path == entryPath }) ?? entries.first(where: { $0.path.lowercased() == entryPath.lowercased() }) else { return nil }
        return extract(match,from:data)
    }
}

final class EPUBArchiveIndex: @unchecked Sendable {
    let url: URL
    let stamp: String
    let entries: [EPUBZipArchive.Entry]

    private let mappedData: Data
    private let exactMap: [String:EPUBZipArchive.Entry]
    private let lowerMap: [String:EPUBZipArchive.Entry]
    private let cache = NSCache<NSString, NSData>()
    private let extractLock = NSLock()

    private static let indexLock = NSLock()
    private static let indexCache: NSCache<NSString, EPUBArchiveIndex> = {
        let c = NSCache<NSString, EPUBArchiveIndex>()
        c.countLimit = 8
        return c
    }()

    init(url: URL, stamp: String = "") throws {
        let data = try Data(contentsOf:url,options:.mappedIfSafe)
        let list = EPUBZipArchive.listEntries(in:data)
        guard !list.isEmpty else {
            throw NSError(domain:"acdian.epub",code:1,userInfo:[NSLocalizedDescriptionKey:"无法读取 EPUB 文件。"])
        }
        var exact: [String:EPUBZipArchive.Entry] = [:]
        var lower: [String:EPUBZipArchive.Entry] = [:]
        exact.reserveCapacity(list.count)
        lower.reserveCapacity(list.count)
        for item in list {
            let norm = Self.normalizeEntryKey(item.path)
            if !norm.isEmpty {
                exact[norm] = item
                let low = norm.lowercased()
                if lower[low] == nil {
                    lower[low] = item
                }
            }
        }
        self.url = url
        self.stamp = stamp.isEmpty ? Self.fileStamp(for:url) : stamp
        self.entries = list
        self.mappedData = data
        self.exactMap = exact
        self.lowerMap = lower
        self.cache.totalCostLimit = 48_000_000
    }

    static func fileStamp(for url: URL) -> String {
        var st = stat()
        guard lstat(url.path,&st) == 0 else { return "missing" }
        return "\(st.st_size)|\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)"
    }

    static func cached(for url: URL) throws -> EPUBArchiveIndex {
        let stamp = fileStamp(for:url)
        let key = "\(url.standardizedFileURL.path)|\(stamp)" as NSString
        indexLock.lock()
        if let hit = indexCache.object(forKey:key) {
            indexLock.unlock()
            return hit
        }
        indexLock.unlock()
        let created = try EPUBArchiveIndex(url:url,stamp:stamp)
        indexLock.lock()
        indexCache.setObject(created,forKey:key)
        indexLock.unlock()
        return created
    }

    private static func normalizeEntryKey(_ raw: String) -> String {
        var s = raw
        while s.hasPrefix("/") { s.removeFirst() }
        return s
    }

    func entry(for path: String) -> EPUBZipArchive.Entry? {
        let norm = Self.normalizeEntryKey(path)
        return exactMap[norm] ?? lowerMap[norm.lowercased()]
    }

    func contains(path: String) -> Bool {
        entry(for:path) != nil
    }

    func uncompressedSize(for path: String) -> Int {
        Int(entry(for:path)?.uncompressedSize ?? 0)
    }

    func data(for path: String) -> Data? {
        let norm = Self.normalizeEntryKey(path)
        guard !norm.isEmpty else { return nil }
        let cacheKey = ("entry:" + norm.lowercased()) as NSString
        if let hit = cache.object(forKey:cacheKey) {
            return hit as Data
        }
        guard let item = entry(for:norm) else { return nil }
        extractLock.lock()
        if let hit = cache.object(forKey:cacheKey) {
            extractLock.unlock()
            return hit as Data
        }
        let extracted = EPUBZipArchive.extract(item,from:mappedData)
        if let extracted {
            cache.setObject(extracted as NSData,forKey:cacheKey,cost:extracted.count)
        }
        extractLock.unlock()
        return extracted
    }

    func cachedPayload(forKey key: String) -> Data? {
        cache.object(forKey:key as NSString) as Data?
    }

    func storePayload(_ data: Data, forKey key: String) {
        cache.setObject(data as NSData,forKey:key as NSString,cost:data.count)
    }
}
