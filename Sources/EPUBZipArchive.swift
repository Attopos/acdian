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
            if data[i] == 0x50, data[i + 1] == 0x4b, data[i + 2] == 0x05, data[i + 3] == 0x06 {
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
        guard let data = try? Data(contentsOf:zipURL,options:.mappedIfSafe) else { return nil }
        let entries = listEntries(in:data)
        guard let match = entries.first(where: { $0.path == entryPath }) ?? entries.first(where: { $0.path.lowercased() == entryPath.lowercased() }) else { return nil }
        return extract(match,from:data)
    }

    static func extractAll(at zipURL: URL, to destination: URL) throws {
        let data = try Data(contentsOf:zipURL,options:.mappedIfSafe)
        let entries = listEntries(in:data)
        guard !entries.isEmpty else {
            throw NSError(domain:"acdian.epub",code:1,userInfo:[NSLocalizedDescriptionKey:"无法解压 EPUB 文件。"])
        }
        let fm = FileManager.default
        let destStd = destination.standardizedFileURL.path
        for entry in entries {
            if entry.path.hasSuffix("/") { continue }
            let outURL = destination.appendingPathComponent(entry.path).standardizedFileURL
            guard outURL.path.hasPrefix(destStd + "/") else { continue }
            let parent = outURL.deletingLastPathComponent()
            if !fm.fileExists(atPath:parent.path) {
                try fm.createDirectory(at:parent,withIntermediateDirectories:true)
            }
            if let extracted = extract(entry,from:data) {
                try extracted.write(to:outURL,options:.atomic)
            }
        }
    }
}
