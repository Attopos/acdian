import Foundation
import Compression

enum EPUBZipArchive {
    private static let maxUncompressedBytes = 128 * 1024 * 1024

    struct Entry {
        let path: String
        let compressionMethod: UInt16
        let compressedSize: UInt64
        let uncompressedSize: UInt64
        let localHeaderOffset: UInt64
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

    private static func readUInt64(_ data: Data, _ offset: Int) -> UInt64 {
        UInt64(readUInt32(data, offset)) | (UInt64(readUInt32(data, offset + 4)) << 32)
    }

    private static func parseZip64Extra(
        in data: Data,
        extraStart: Int,
        extraEnd: Int,
        rawUncomp: UInt32,
        rawComp: UInt32,
        rawLocalOff: UInt32
    ) -> (uncomp: UInt64, comp: UInt64, localOff: UInt64) {
        var uncomp = UInt64(rawUncomp)
        var comp = UInt64(rawComp)
        var localOff = UInt64(rawLocalOff)
        let needUncomp = rawUncomp == 0xFFFFFFFF
        let needComp = rawComp == 0xFFFFFFFF
        let needLocal = rawLocalOff == 0xFFFFFFFF
        guard needUncomp || needComp || needLocal else { return (uncomp, comp, localOff) }
        var pos = extraStart
        while pos + 4 <= extraEnd {
            let headerID = readUInt16(data, pos)
            let fieldSize = Int(readUInt16(data, pos + 2))
            let fieldStart = pos + 4
            let fieldEnd = fieldStart + fieldSize
            guard fieldEnd <= extraEnd else { break }
            if headerID == 0x0001 {
                var fPos = fieldStart
                if needUncomp, fPos + 8 <= fieldEnd {
                    uncomp = readUInt64(data, fPos)
                    fPos += 8
                }
                if needComp, fPos + 8 <= fieldEnd {
                    comp = readUInt64(data, fPos)
                    fPos += 8
                }
                if needLocal, fPos + 8 <= fieldEnd {
                    localOff = readUInt64(data, fPos)
                }
                break
            }
            pos = fieldEnd
        }
        return (uncomp, comp, localOff)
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
        var totalEntries = Int(readUInt16(data, eocdOffset + 10))
        var cdOffset = Int(readUInt32(data, eocdOffset + 16))

        if (totalEntries == 0xFFFF || cdOffset == Int(UInt32.max)) && eocdOffset >= 20 {
            let locOff = eocdOffset - 20
            if data[locOff] == 0x50, data[locOff + 1] == 0x4b, data[locOff + 2] == 0x06, data[locOff + 3] == 0x07 {
                let z64OffU64 = readUInt64(data, locOff + 8)
                if z64OffU64 <= UInt64(count), Int(z64OffU64) + 56 <= count {
                    let z64Off = Int(z64OffU64)
                    if data[z64Off] == 0x50, data[z64Off + 1] == 0x4b, data[z64Off + 2] == 0x06, data[z64Off + 3] == 0x06 {
                        let z64Entries = readUInt64(data, z64Off + 32)
                        let z64CdOff = readUInt64(data, z64Off + 48)
                        if z64Entries <= UInt64(Int.max), z64CdOff <= UInt64(count) {
                            totalEntries = Int(z64Entries)
                            cdOffset = Int(z64CdOff)
                        }
                    }
                }
            }
        }
        guard cdOffset >= 0, cdOffset < count else { return [] }

        var entries: [Entry] = []
        entries.reserveCapacity(min(totalEntries, 65536))
        var cursor = cdOffset
        for _ in 0..<totalEntries {
            guard cursor + 46 <= count,
                  data[cursor] == 0x50, data[cursor + 1] == 0x4b,
                  data[cursor + 2] == 0x01, data[cursor + 3] == 0x02 else { break }
            let method = readUInt16(data, cursor + 10)
            let rawCompSize = readUInt32(data, cursor + 20)
            let rawUncompSize = readUInt32(data, cursor + 24)
            let nameLen = Int(readUInt16(data, cursor + 28))
            let extraLen = Int(readUInt16(data, cursor + 30))
            let commentLen = Int(readUInt16(data, cursor + 32))
            let rawLocalOff = readUInt32(data, cursor + 42)
            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            let extraEnd = nameEnd + extraLen
            guard extraEnd <= count else { break }
            let resolved = parseZip64Extra(
                in:data,
                extraStart:nameEnd,
                extraEnd:extraEnd,
                rawUncomp:rawUncompSize,
                rawComp:rawCompSize,
                rawLocalOff:rawLocalOff
            )
            let path = String(data:data[nameStart..<nameEnd],encoding:.utf8) ?? String(decoding:data[nameStart..<nameEnd],as:UTF8.self)
            entries.append(Entry(
                path:path,
                compressionMethod:method,
                compressedSize:resolved.comp,
                uncompressedSize:resolved.uncomp,
                localHeaderOffset:resolved.localOff
            ))
            cursor = extraEnd + commentLen
        }
        return entries
    }

    private static func inflateStream(from data: Data, payloadStart: Int, compLen: Int) -> Data? {
        guard compLen > 0, payloadStart >= 0, payloadStart + compLen <= data.count else { return Data() }
        return data.withUnsafeBytes { srcRaw -> Data? in
            guard let base = srcRaw.baseAddress else { return nil }
            let srcPtr = base.advanced(by:payloadStart).assumingMemoryBound(to:UInt8.self)
            var stream = compression_stream(
                dst_ptr:UnsafeMutablePointer<UInt8>.allocate(capacity:1),
                dst_size:0,
                src_ptr:srcPtr,
                src_size:compLen,
                state:nil
            )
            let dummyDst = stream.dst_ptr
            defer { dummyDst.deallocate() }
            guard compression_stream_init(&stream,COMPRESSION_STREAM_DECODE,COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                return nil
            }
            defer { compression_stream_destroy(&stream) }
            stream.src_ptr = srcPtr
            stream.src_size = compLen

            let chunkSize = 65536
            var chunk = [UInt8](repeating:0,count:chunkSize)
            var output = Data()
            while true {
                let status: compression_status = chunk.withUnsafeMutableBytes { dstRaw in
                    guard let dstPtr = dstRaw.baseAddress?.assumingMemoryBound(to:UInt8.self) else {
                        return COMPRESSION_STATUS_ERROR
                    }
                    stream.dst_ptr = dstPtr
                    stream.dst_size = chunkSize
                    return compression_stream_process(&stream,Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                }
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if output.count + produced > maxUncompressedBytes { return nil }
                    output.append(contentsOf:chunk[0..<produced])
                }
                if status == COMPRESSION_STATUS_END {
                    return output
                }
                if status == COMPRESSION_STATUS_ERROR {
                    return nil
                }
                if produced == 0 && stream.src_size == 0 {
                    return output.isEmpty ? nil : output
                }
            }
        }
    }

    static func extract(_ entry: Entry, from data: Data) -> Data? {
        guard entry.uncompressedSize <= UInt64(maxUncompressedBytes),
              entry.localHeaderOffset <= UInt64(data.count),
              entry.compressedSize <= UInt64(data.count) else { return nil }
        let off = Int(entry.localHeaderOffset)
        guard off >= 0, off + 30 <= data.count,
              data[off] == 0x50, data[off + 1] == 0x4b,
              data[off + 2] == 0x03, data[off + 3] == 0x04 else { return nil }
        let nameLen = Int(readUInt16(data, off + 26))
        let extraLen = Int(readUInt16(data, off + 28))
        let payloadStart = off + 30 + nameLen + extraLen
        let compLen = Int(entry.compressedSize)
        guard payloadStart >= 0, compLen >= 0, payloadStart <= data.count - compLen else { return nil }
        let payloadEnd = payloadStart + compLen

        if entry.compressionMethod == 0 {
            return data.subdata(in:payloadStart..<payloadEnd)
        }
        guard entry.compressionMethod == 8 else { return nil }
        if compLen == 0 { return Data() }
        let expected = Int(entry.uncompressedSize)
        if expected == 0 {
            return inflateStream(from:data,payloadStart:payloadStart,compLen:compLen)
        }
        let dstSize = min(maxUncompressedBytes, max(expected + 64, 1024))
        var dst = Data(count:dstSize)
        let decodedCount = data.withUnsafeBytes { srcRaw -> Int in
            guard let base = srcRaw.baseAddress else { return 0 }
            let srcPtr = base.advanced(by:payloadStart).assumingMemoryBound(to:UInt8.self)
            return dst.withUnsafeMutableBytes { dstRaw -> Int in
                guard let dstPtr = dstRaw.baseAddress?.assumingMemoryBound(to:UInt8.self) else { return 0 }
                return compression_decode_buffer(dstPtr,dstSize,srcPtr,compLen,nil,COMPRESSION_ZLIB)
            }
        }
        if decodedCount == 0 || decodedCount == dstSize {
            return inflateStream(from:data,payloadStart:payloadStart,compLen:compLen)
        }
        dst.count = decodedCount
        return dst
    }

    static func normalizeEntryPath(_ raw: String) -> String {
        var s = raw
        while true {
            if s.hasPrefix("/") {
                s.removeFirst()
            } else if s.hasPrefix("./") {
                s.removeFirst(2)
            } else {
                break
            }
        }
        return s
    }

    static func extractEntry(at zipURL: URL, entryPath: String) -> Data? {
        if let index = try? EPUBArchiveIndex.cached(for:zipURL) {
            return index.data(for:entryPath)
        }
        guard let data = try? Data(contentsOf:zipURL,options:.mappedIfSafe) else { return nil }
        let entries = listEntries(in:data)
        let normTarget = normalizeEntryPath(entryPath)
        let lowTarget = normTarget.lowercased()
        guard let match = entries.first(where: { normalizeEntryPath($0.path) == normTarget })
                ?? entries.first(where: { normalizeEntryPath($0.path).lowercased() == lowTarget }) else { return nil }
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
        EPUBZipArchive.normalizeEntryPath(raw)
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
