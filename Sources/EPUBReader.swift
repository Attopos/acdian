import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
import CoreText
#endif
import WebKit
import Metal

struct EPUBQuickMetadata {
    let title: String
    let author: String
    let publisher: String
    let descriptionText: String
    let coverEntryPath: String?
}

struct EPUBChapter: Identifiable, Equatable {
    let index: Int
    let id: String
    let relativePath: String
    let title: String
    let byteSize: Int

    init(index: Int, id: String, relativePath: String, title: String, byteSize: Int = 1) {
        self.index = index
        self.id = id
        self.relativePath = relativePath
        self.title = title
        self.byteSize = max(1, byteSize)
    }
}

struct EPUBTOCItem: Identifiable, Equatable {
    let id: String
    let title: String
    let depth: Int
    let chapterIndex: Int
    let fragment: String?
}

struct EPUBBook: Equatable {
    static let readerEntryPath = "__acdian_reader__.html"

    let bookID: String
    let sourceURL: URL
    let title: String
    let author: String
    let publisher: String
    let language: String
    let extractedRoot: URL
    let opfDirectory: String
    let chapters: [EPUBChapter]
    let toc: [EPUBTOCItem]
    let totalByteWeight: Int
    let spineWeights: [Double]
    let stamp: String

    init(
        bookID: String,
        sourceURL: URL,
        title: String,
        author: String,
        publisher: String,
        language: String = "",
        extractedRoot: URL,
        opfDirectory: String,
        chapters: [EPUBChapter],
        toc: [EPUBTOCItem],
        totalByteWeight: Int,
        spineWeights: [Double],
        stamp: String
    ) {
        self.bookID = bookID
        self.sourceURL = sourceURL
        self.title = title
        self.author = author
        self.publisher = publisher
        self.language = language
        self.extractedRoot = extractedRoot
        self.opfDirectory = opfDirectory
        self.chapters = chapters
        self.toc = toc
        self.totalByteWeight = totalByteWeight
        self.spineWeights = spineWeights
        self.stamp = stamp
    }

    var unifiedHTMLPath: String { Self.readerEntryPath }

    func chapterAndFraction(for overallFraction: Double) -> (chapterIndex: Int, chapterFraction: Double) {
        guard !chapters.isEmpty else { return (0, 0) }
        let f = overallFraction.isFinite ? min(1, max(0, overallFraction)) : 0
        var lo = 0
        var hi = spineWeights.count - 1
        var ans = 0
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if spineWeights[mid] <= f {
                ans = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        let startW = spineWeights[ans]
        let nextW = (ans + 1 < spineWeights.count) ? spineWeights[ans + 1] : 1.0
        let span = max(1e-9, nextW - startW)
        let localFrac = min(1, max(0, (f - startW) / span))
        return (ans, localFrac)
    }

    func chapterIndex(forHref href: String) -> Int? {
        let clean = EPUBParser.splitFragment(href).0.lowercased()
        guard !clean.isEmpty else { return nil }
        return chapters.first(where: { $0.relativePath.lowercased() == clean })?.index
    }

    func tieredSearchInput() -> TieredBookInput {
        let url = sourceURL
        let chapterList = chapters
        let inputs = chapterList.map {
            TieredChapterInput(index: $0.index, href: $0.relativePath, title: $0.title)
        }
        return TieredBookInput(bookID: bookID, stamp: stamp, chapters: inputs) { idx in
            guard idx >= 0, idx < chapterList.count,
                  let archive = try? EPUBArchiveIndex.cached(for: url) else { return nil }
            return archive.data(for: chapterList[idx].relativePath)
        }
    }
}

enum EPUBFontFamily: String, CaseIterable, Codable, Identifiable {
    case songti, mincho, kaiti, pingfang, yuanti
    var id: String { rawValue }
    var label: String {
        switch self {
        case .songti: return "宋体"
        case .mincho: return "明朝"
        case .kaiti: return "楷体"
        case .pingfang: return "黑体"
        case .yuanti: return "圆体"
        }
    }
    var cssStack: String {
        switch self {
        case .songti: return "\"ACSongti\", Georgia, \"Iowan Old Style\", ui-serif, \"Songti SC\", \"STSong\", \"Noto Serif CJK SC\", \"PingFang SC\", serif"
        case .mincho: return "\"ACMincho\", \"Charter\", \"Iowan Old Style\", ui-serif, Georgia, \"Hiragino Mincho ProN\", \"Songti SC\", \"PingFang SC\", serif"
        case .kaiti: return "\"ACKaiti\", \"Palatino\", \"Baskerville\", Georgia, ui-serif, \"Kaiti SC\", \"STKaiti\", \"BiauKai\", \"PingFang SC\", serif"
        case .pingfang: return "-apple-system, \"SF Pro Text\", \"PingFang SC\", \"Hiragino Sans GB\", BlinkMacSystemFont, sans-serif"
        case .yuanti: return "\"ACYuanti\", ui-rounded, -apple-system, \"Yuanti SC\", \"PingFang SC\", sans-serif"
        }
    }
    var latinCssStack: String {
        switch self {
        case .songti: return "Georgia, \"Iowan Old Style\", ui-serif, \"ACSongti\", \"Songti SC\", \"PingFang SC\", serif"
        case .mincho: return "\"Charter\", \"Iowan Old Style\", ui-serif, Georgia, \"ACMincho\", \"Songti SC\", \"PingFang SC\", serif"
        case .kaiti: return "\"Palatino\", \"Baskerville\", Georgia, ui-serif, \"ACKaiti\", \"Kaiti SC\", \"PingFang SC\", serif"
        case .pingfang: return "-apple-system, \"SF Pro Text\", \"PingFang SC\", \"Hiragino Sans GB\", sans-serif"
        case .yuanti: return "ui-rounded, -apple-system, \"ACYuanti\", \"Yuanti SC\", \"PingFang SC\", sans-serif"
        }
    }
    var customFaceName: String? {
        switch self {
        case .songti: return "ACSongti"
        case .mincho: return "ACMincho"
        case .kaiti: return "ACKaiti"
        case .yuanti: return "ACYuanti"
        case .pingfang: return nil
        }
    }
    var iosRegularPostScriptName: String? {
        switch self {
        case .songti: return "STSongti-SC-Regular"
        case .mincho: return "STSongti-SC-Light"
        case .kaiti: return "STKaitiSC-Bold"
        case .yuanti: return "STYuanti-SC-Light"
        case .pingfang: return nil
        }
    }
    var iosBoldPostScriptName: String? {
        switch self {
        case .songti: return "STSongti-SC-Bold"
        case .mincho: return "STSongti-SC-Bold"
        case .kaiti: return "STKaitiSC-Black"
        case .yuanti: return "STYuanti-SC-Regular"
        case .pingfang: return nil
        }
    }
    var iosPostScriptName: String? { iosRegularPostScriptName }

    #if os(macOS)
    func macSwiftUIFont(size: CGFloat, bold: Bool) -> Font {
        let weight: Font.Weight = bold ? .semibold : .regular
        let candidates: [String]
        switch self {
        case .songti:
            candidates = bold ? ["STSongti-SC-Bold", "Songti SC Bold", "STSong"] : ["STSongti-SC-Regular", "Songti SC", "STSong"]
        case .mincho:
            candidates = bold ? ["STSongti-SC-Bold", "Hiragino Mincho ProN W6", "STSongti-SC-Regular"] : ["STSongti-SC-Light", "Hiragino Mincho ProN W3", "STSongti-SC-Regular"]
        case .kaiti:
            candidates = bold ? ["STKaitiSC-Black", "STKaitiSC-Bold", "Kaiti SC Bold"] : ["STKaitiSC-Bold", "STKaitiSC-Regular", "Kaiti SC"]
        case .pingfang:
            return .system(size:size,weight:weight,design:.default)
        case .yuanti:
            candidates = bold ? ["STYuanti-SC-Regular", "STYuanti-SC-Bold", "Yuanti SC"] : ["STYuanti-SC-Light", "STYuanti-SC-Regular", "Yuanti SC"]
        }
        for name in candidates {
            if NSFont(name:name,size:size) != nil {
                return .custom(name,size:size)
            }
        }
        switch self {
        case .pingfang:
            return .system(size:size,weight:weight,design:.default)
        case .yuanti:
            return .system(size:size,weight:weight,design:.rounded)
        case .songti, .mincho, .kaiti:
            return .system(size:size,weight:weight,design:.serif)
        }
    }
    #endif
}

enum TTCFaceExtractor {
    private static let tagTTCF: UInt32 = 0x74746366
    private static let tagName: UInt32 = 0x6E616D65
    private static let tagOS2: UInt32 = 0x4F532F32
    private static let tagHead: UInt32 = 0x68656164

    static func extractStandaloneTTF(from url: URL, postScriptName: String, targetWeightClass: UInt16?) -> Data? {
        let fm = FileManager.default
        let cacheURL = cachedFileURL(for:url,postScriptName:postScriptName,targetWeightClass:targetWeightClass,fileManager:fm)
        if let cacheURL,
           let attrs = try? fm.attributesOfItem(atPath:cacheURL.path),
           let sz = attrs[.size] as? Int, sz > 0,
           let cached = try? Data(contentsOf:cacheURL,options:.mappedIfSafe),
           !cached.isEmpty {
            return cached
        }

        guard let source = try? Data(contentsOf:url,options:.mappedIfSafe), source.count >= 12 else {
            return nil
        }

        let extracted: Data? = source.withUnsafeBytes { buf in
            guard let magic = readU32(buf,0) else { return nil }
            if magic != tagTTCF {
                guard targetWeightClass != nil else { return source }
                return repackFace(from:buf,faceOffset:0,targetWeightClass:targetWeightClass) ?? source
            }
            guard let numFontsU32 = readU32(buf,8) else { return nil }
            let numFonts = Int(numFontsU32)
            guard numFonts > 0, numFonts <= 1024, 12 + numFonts * 4 <= buf.count else { return nil }

            var faceOffsets: [Int] = []
            faceOffsets.reserveCapacity(numFonts)
            for i in 0..<numFonts {
                guard let off = readU32(buf,12 + i * 4) else { return nil }
                faceOffsets.append(Int(off))
            }

            var exactMatchOffset: Int?
            var ciMatchOffset: Int?
            for off in faceOffsets {
                let psNames = postScriptNames(in:buf,faceOffset:off)
                if psNames.contains(postScriptName) {
                    exactMatchOffset = off
                    break
                }
                if ciMatchOffset == nil,
                   psNames.contains(where: { $0.caseInsensitiveCompare(postScriptName) == .orderedSame }) {
                    ciMatchOffset = off
                }
            }

            let chosenOffset = exactMatchOffset ?? ciMatchOffset ?? faceOffsets[0]
            return repackFace(from:buf,faceOffset:chosenOffset,targetWeightClass:targetWeightClass)
        }

        guard let result = extracted, !result.isEmpty else { return nil }
        if let cacheURL {
            let dir = cacheURL.deletingLastPathComponent()
            try? fm.createDirectory(at:dir,withIntermediateDirectories:true)
            try? result.write(to:cacheURL,options:.atomic)
        }
        return result
    }

    private static func cachedFileURL(for url: URL, postScriptName: String, targetWeightClass: UInt16?, fileManager fm: FileManager) -> URL? {
        guard let cachesDir = fm.urls(for:.cachesDirectory,in:.userDomainMask).first else { return nil }
        let dir = cachesDir.appendingPathComponent("acdian-fonts",isDirectory:true)
        let attrs = try? fm.attributesOfItem(atPath:url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = Int64(((attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0).rounded())
        let stamp = "\(size)|\(mtime)"
        let rawKey = "\(postScriptName)_\(targetWeightClass ?? 0)_\(stamp)"
        let safeKey = String(rawKey.map { ch -> Character in
            (ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_")) ? ch : "_"
        })
        return dir.appendingPathComponent("\(safeKey).ttf",isDirectory:false)
    }

    private static func postScriptNames(in buf: UnsafeRawBufferPointer, faceOffset: Int) -> [String] {
        guard let base = buf.baseAddress,
              faceOffset >= 0,
              let numTablesU16 = readU16(buf,faceOffset + 4) else { return [] }
        let numTables = Int(numTablesU16)
        guard faceOffset + 12 + numTables * 16 <= buf.count else { return [] }

        var nameTableOffset = 0
        var nameTableLength = 0
        for i in 0..<numTables {
            let rec = faceOffset + 12 + i * 16
            guard let tag = readU32(buf,rec),
                  let off = readU32(buf,rec + 8),
                  let len = readU32(buf,rec + 12) else { continue }
            if tag == tagName {
                nameTableOffset = Int(off)
                nameTableLength = Int(len)
                break
            }
        }
        guard nameTableLength >= 6,
              nameTableOffset + nameTableLength <= buf.count,
              let countU16 = readU16(buf,nameTableOffset + 2),
              let stringStorageOffU16 = readU16(buf,nameTableOffset + 4) else { return [] }

        let count = Int(countU16)
        let stringStorageBase = nameTableOffset + Int(stringStorageOffU16)
        guard nameTableOffset + 6 + count * 12 <= nameTableOffset + nameTableLength else { return [] }

        var names: [String] = []
        for i in 0..<count {
            let nr = nameTableOffset + 6 + i * 12
            guard let platformID = readU16(buf,nr),
                  let nameID = readU16(buf,nr + 6),
                  let strLen = readU16(buf,nr + 8),
                  let strOff = readU16(buf,nr + 10) else { continue }
            guard nameID == 6, strLen > 0 else { continue }
            let start = stringStorageBase + Int(strOff)
            let end = start + Int(strLen)
            guard start >= nameTableOffset, end <= nameTableOffset + nameTableLength, end <= buf.count else { continue }
            let slice = Data(bytes:base.advanced(by:start),count:Int(strLen))
            if platformID == 3 || platformID == 0 {
                if let s = String(data:slice,encoding:.utf16BigEndian), !s.isEmpty {
                    names.append(s)
                }
            } else if platformID == 1 {
                if let s = String(data:slice,encoding:.macOSRoman), !s.isEmpty {
                    names.append(s)
                }
            }
        }
        return names
    }

    private static func repackFace(from buf: UnsafeRawBufferPointer, faceOffset: Int, targetWeightClass: UInt16?) -> Data? {
        guard let base = buf.baseAddress,
              faceOffset >= 0,
              faceOffset + 12 <= buf.count,
              let numTablesU16 = readU16(buf,faceOffset + 4) else { return nil }
        let numTables = Int(numTablesU16)
        guard numTables > 0, numTables <= 256, faceOffset + 12 + numTables * 16 <= buf.count else { return nil }

        struct TableRec {
            let tag: UInt32
            let checksum: UInt32
            let offset: Int
            let length: Int
        }

        let capLimit = 128 * 1024 * 1024
        let maxOutSize = buf.count >= capLimit / 2 ? capLimit : buf.count * 2
        let dirSize = 12 + numTables * 16
        guard dirSize <= maxOutSize else { return nil }

        var tables: [TableRec] = []
        tables.reserveCapacity(numTables)
        var totalPayload = 0
        for i in 0..<numTables {
            let rec = faceOffset + 12 + i * 16
            guard let tag = readU32(buf,rec),
                  let checksum = readU32(buf,rec + 4),
                  let off = readU32(buf,rec + 8),
                  let len = readU32(buf,rec + 12) else { return nil }
            let offInt = Int(off)
            let lenInt = Int(len)
            guard offInt >= 0, lenInt >= 0, lenInt <= buf.count, offInt <= buf.count - lenInt else { return nil }
            let padded = (lenInt + 3) & ~3
            guard padded >= lenInt, padded <= maxOutSize - dirSize - totalPayload else { return nil }
            tables.append(TableRec(tag:tag,checksum:checksum,offset:offInt,length:lenInt))
            totalPayload += padded
        }

        let outSize = dirSize + totalPayload
        guard outSize <= maxOutSize, outSize <= Int(UInt32.max) else { return nil }
        var out = [UInt8](repeating:0,count:outSize)

        for i in 0..<12 {
            out[i] = buf[faceOffset + i]
        }

        var cursor = dirSize
        var headOutOffset: Int?

        for (idx, tbl) in tables.enumerated() {
            let newOffset = cursor
            guard newOffset >= 0, newOffset <= Int(UInt32.max), tbl.length <= Int(UInt32.max), newOffset + tbl.length <= out.count else { return nil }
            if tbl.length > 0 {
                out.withUnsafeMutableBytes { dst in
                    if let dstBase = dst.baseAddress {
                        dstBase.advanced(by:newOffset).copyMemory(from:base.advanced(by:tbl.offset),byteCount:tbl.length)
                    }
                }
            }

            var finalChecksum = tbl.checksum
            if tbl.tag == tagOS2, let w = targetWeightClass, tbl.length >= 6 {
                writeU16(&out,newOffset + 4,w)
                if tbl.length >= 64 {
                    var fs = (UInt16(out[newOffset + 62]) << 8) | UInt16(out[newOffset + 63])
                    if w >= 600 {
                        fs = (fs | 0x0020) & ~0x0040
                    } else if w == 400 {
                        fs = (fs | 0x0040) & ~0x0020
                    }
                    writeU16(&out,newOffset + 62,fs)
                }
                finalChecksum = sfntChecksum(out,offset:newOffset,length:tbl.length)
            } else if tbl.tag == tagHead, tbl.length >= 12 {
                headOutOffset = newOffset
                writeU32(&out,newOffset + 8,0)
                if let w = targetWeightClass, tbl.length >= 46 {
                    var macStyle = (UInt16(out[newOffset + 44]) << 8) | UInt16(out[newOffset + 45])
                    if w >= 600 {
                        macStyle |= 0x0001
                    } else if w == 400 {
                        macStyle &= ~0x0001
                    }
                    writeU16(&out,newOffset + 44,macStyle)
                }
                finalChecksum = sfntChecksum(out,offset:newOffset,length:tbl.length)
            }

            let recPos = 12 + idx * 16
            writeU32(&out,recPos,tbl.tag)
            writeU32(&out,recPos + 4,finalChecksum)
            writeU32(&out,recPos + 8,UInt32(newOffset))
            writeU32(&out,recPos + 12,UInt32(tbl.length))

            cursor += (tbl.length + 3) & ~3
        }

        if let headOff = headOutOffset {
            let wholeSum = sfntChecksum(out,offset:0,length:out.count)
            let adj: UInt32 = 0xB1B0AFBA &- wholeSum
            writeU32(&out,headOff + 8,adj)
        }

        return Data(out)
    }

    private static func readU16(_ buf: UnsafeRawBufferPointer, _ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= buf.count else { return nil }
        return (UInt16(buf[offset]) << 8) | UInt16(buf[offset + 1])
    }

    private static func readU32(_ buf: UnsafeRawBufferPointer, _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= buf.count else { return nil }
        return (UInt32(buf[offset]) << 24)
            | (UInt32(buf[offset + 1]) << 16)
            | (UInt32(buf[offset + 2]) << 8)
            | UInt32(buf[offset + 3])
    }

    private static func writeU16(_ bytes: inout [UInt8], _ offset: Int, _ value: UInt16) {
        bytes[offset] = UInt8((value >> 8) & 0xFF)
        bytes[offset + 1] = UInt8(value & 0xFF)
    }

    private static func writeU32(_ bytes: inout [UInt8], _ offset: Int, _ value: UInt32) {
        bytes[offset] = UInt8((value >> 24) & 0xFF)
        bytes[offset + 1] = UInt8((value >> 16) & 0xFF)
        bytes[offset + 2] = UInt8((value >> 8) & 0xFF)
        bytes[offset + 3] = UInt8(value & 0xFF)
    }

    private static func sfntChecksum(_ bytes: [UInt8], offset: Int, length: Int) -> UInt32 {
        bytes.withUnsafeBytes { buf -> UInt32 in
            guard let base = buf.baseAddress, offset >= 0, offset + length <= buf.count else { return 0 }
            let ptr = base.assumingMemoryBound(to:UInt8.self).advanced(by:offset)
            var sum: UInt32 = 0
            let fullWords = length & ~3
            var i = 0
            while i < fullWords {
                let w = (UInt32(ptr[i]) << 24)
                    | (UInt32(ptr[i + 1]) << 16)
                    | (UInt32(ptr[i + 2]) << 8)
                    | UInt32(ptr[i + 3])
                sum &+= w
                i += 4
            }
            if i < length {
                var tail: UInt32 = 0
                var shift: UInt32 = 24
                while i < length {
                    tail |= UInt32(ptr[i]) << shift
                    shift &-= 8
                    i += 1
                }
                sum &+= tail
            }
            return sum
        }
    }
}

#if os(iOS)
final class EPUBFontLoader: ObservableObject {
    static let shared = EPUBFontLoader()
    private static let cjkUnicodeRange = "U+2010-2027, U+3000-303F, U+3400-4DBF, U+4E00-9FFF, U+F900-FAFF, U+FE10-FE6F, U+FF00-FFEF"
    @Published var downloading: Set<EPUBFontFamily> = []
    @Published var revision: Int = 0
    private let lock = NSLock()
    private let resolveQueue = DispatchQueue(label:"acdian.epub.fontresolve",qos:.userInitiated)
    private var resolvedURLs: [EPUBFontFamily:URL] = [:]
    private var resolving: Set<EPUBFontFamily> = []
    private var pendingRefresh: Set<EPUBFontFamily> = []
    private var lockedRevision: Int = 0

    private func cachedLocalURL(for family: EPUBFontFamily) -> URL? {
        lock.lock()
        let url = resolvedURLs[family]
        lock.unlock()
        return url
    }

    private func currentRevision() -> Int {
        lock.lock()
        let ver = lockedRevision
        lock.unlock()
        return ver
    }

    private func bumpRevisionOnMain() {
        lock.lock()
        lockedRevision += 1
        let nextRev = lockedRevision
        lock.unlock()
        DispatchQueue.main.async {
            self.revision = nextRev
        }
    }

    private func resolveLocalURLOffMain(for family: EPUBFontFamily) -> URL? {
        if let cached = cachedLocalURL(for:family) {
            return cached
        }
        let candidates = [family.iosRegularPostScriptName, family.iosBoldPostScriptName].compactMap { $0 }
        guard !candidates.isEmpty else { return nil }
        for ps in candidates {
            let attrs: [CFString:Any] = [kCTFontNameAttribute: ps]
            let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
            if let matched = CTFontDescriptorCreateMatchingFontDescriptor(desc, nil),
               let url = CTFontDescriptorCopyAttribute(matched, kCTFontURLAttribute) as? URL {
                lock.lock()
                resolvedURLs[family] = url
                lock.unlock()
                return url
            }
        }
        return nil
    }

    func extractedFontData(for family: EPUBFontFamily, bold: Bool) -> Data? {
        guard let ps = bold ? (family.iosBoldPostScriptName ?? family.iosRegularPostScriptName) : family.iosRegularPostScriptName else {
            return nil
        }
        guard let url = cachedLocalURL(for:family) ?? resolveLocalURLOffMain(for:family) else {
            return nil
        }
        return TTCFaceExtractor.extractStandaloneTTF(from:url,postScriptName:ps,targetWeightClass:bold ? 700 : 400)
    }

    private func warmExtractedFontData(for family: EPUBFontFamily) {
        let regKey = "\(family.rawValue):regular" as NSString
        if EPUBSchemeHandler.fontDataCache.object(forKey:regKey) == nil,
           let regData = extractedFontData(for:family,bold:false) {
            EPUBSchemeHandler.fontDataCache.setObject(regData as NSData,forKey:regKey,cost:regData.count)
        }
        if family.iosBoldPostScriptName != nil {
            let boldKey = "\(family.rawValue):bold" as NSString
            if EPUBSchemeHandler.fontDataCache.object(forKey:boldKey) == nil,
               let boldData = extractedFontData(for:family,bold:true) {
                EPUBSchemeHandler.fontDataCache.setObject(boldData as NSData,forKey:boldKey,cost:boldData.count)
            }
        }
    }

    func fontFileURL(for family: EPUBFontFamily) -> URL? {
        if let cached = cachedLocalURL(for:family) {
            return cached
        }
        if Thread.isMainThread {
            return nil
        }
        return resolveLocalURLOffMain(for:family)
    }

    func warmFontData(for family: EPUBFontFamily) {
        DispatchQueue.global(qos:.utility).async { [weak self] in
            guard let self, self.resolveLocalURLOffMain(for:family) != nil else { return }
            self.warmExtractedFontData(for:family)
        }
    }

    func fontFaceCSS(for activeFamily: EPUBFontFamily? = nil) -> String {
        let targets: [EPUBFontFamily] = activeFamily.map { [$0] } ?? EPUBFontFamily.allCases
        let onMain = Thread.isMainThread
        let ver = currentRevision()
        var seenFaces = Set<String>()
        var rules: [String] = []
        for fam in targets {
            guard let face = fam.customFaceName else { continue }
            guard seenFaces.insert(face).inserted else { continue }
            let url: URL?
            if let active = activeFamily, active == fam {
                if onMain {
                    url = cachedLocalURL(for:fam)
                    if url == nil && fam.iosRegularPostScriptName != nil {
                        lock.lock()
                        pendingRefresh.insert(fam)
                        lock.unlock()
                        ensureFont(fam)
                    }
                } else {
                    url = resolveLocalURLOffMain(for:fam)
                    if url == nil && fam.iosRegularPostScriptName != nil {
                        lock.lock()
                        pendingRefresh.insert(fam)
                        lock.unlock()
                        ensureFont(fam)
                    }
                }
            } else {
                url = onMain ? cachedLocalURL(for:fam) : (cachedLocalURL(for:fam) ?? resolveLocalURLOffMain(for:fam))
            }
            guard url != nil else { continue }
            let ur = Self.cjkUnicodeRange
            rules.append("@font-face { font-family: \"\(face)\"; src: url(\"acdian-epub://book/__acdian_font__/\(fam.rawValue)/regular?v=\(ver)\"); font-weight: 400; font-style: normal; font-display: block; unicode-range: \(ur); }")
            if fam.iosBoldPostScriptName != nil {
                rules.append("@font-face { font-family: \"\(face)\"; src: url(\"acdian-epub://book/__acdian_font__/\(fam.rawValue)/bold?v=\(ver)\"); font-weight: 600; font-style: normal; font-display: block; unicode-range: \(ur); }")
                rules.append("@font-face { font-family: \"\(face)\"; src: url(\"acdian-epub://book/__acdian_font__/\(fam.rawValue)/bold?v=\(ver)\"); font-weight: 700; font-style: normal; font-display: block; unicode-range: \(ur); }")
            }
        }
        return rules.joined(separator:"\n")
    }

    func isInstalled(_ family: EPUBFontFamily) -> Bool {
        guard family.iosRegularPostScriptName != nil else { return true }
        if cachedLocalURL(for:family) != nil { return true }
        if Thread.isMainThread { return false }
        return resolveLocalURLOffMain(for:family) != nil
    }

    func ensureFont(_ family: EPUBFontFamily) {
        guard let ps = family.iosRegularPostScriptName else { return }
        if cachedLocalURL(for:family) != nil {
            warmFontData(for:family)
            return
        }
        lock.lock()
        if resolving.contains(family) {
            lock.unlock()
            return
        }
        resolving.insert(family)
        lock.unlock()

        resolveQueue.async { [weak self] in
            guard let self else { return }
            let url = self.resolveLocalURLOffMain(for:family)
            self.lock.lock()
            self.resolving.remove(family)
            let needsRefresh = self.pendingRefresh.remove(family) != nil
            self.lock.unlock()

            if url != nil {
                self.warmExtractedFontData(for:family)
                if needsRefresh {
                    self.bumpRevisionOnMain()
                }
                return
            }

            DispatchQueue.main.async {
                if self.downloading.contains(family) { return }
                self.downloading.insert(family)
                let attrs: [CFString:Any] = [kCTFontNameAttribute: ps]
                let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
                CTFontDescriptorMatchFontDescriptorsWithProgressHandler([desc] as CFArray, nil) { [weak self] state, _ in
                    if state == .didFinish {
                        self?.resolveQueue.async {
                            guard let self else { return }
                            if self.resolveLocalURLOffMain(for:family) != nil {
                                self.warmExtractedFontData(for:family)
                            }
                            self.lock.lock()
                            self.lockedRevision += 1
                            let nextRev = self.lockedRevision
                            self.lock.unlock()
                            DispatchQueue.main.async {
                                self.downloading.remove(family)
                                self.revision = nextRev
                            }
                        }
                    } else if state == .didFailWithError {
                        DispatchQueue.main.async {
                            self?.downloading.remove(family)
                        }
                    }
                    return true
                }
            }
        }
    }

    func preloadCommonFonts(_ family: EPUBFontFamily? = nil) {
        if let family {
            ensureFont(family)
        }
    }

    func swiftUIFont(for family: EPUBFontFamily, size: CGFloat, bold: Bool) -> Font {
        let weight: Font.Weight = bold ? .semibold : .regular
        if bold, let boldPS = family.iosBoldPostScriptName, UIFont(name:boldPS,size:size) != nil {
            return .custom(boldPS,size:size)
        }
        if let regPS = family.iosRegularPostScriptName, UIFont(name:regPS,size:size) != nil {
            return .custom(regPS,size:size)
        }
        switch family {
        case .pingfang:
            return .system(size:size,weight:weight,design:.default)
        case .yuanti:
            return .system(size:size,weight:weight,design:.rounded)
        case .songti, .mincho, .kaiti:
            return .system(size:size,weight:weight,design:.serif)
        }
    }
}
#endif

enum EPUBLayoutMode: String, CaseIterable, Codable, Identifiable {
    case spread, single, scroll
    var id: String { rawValue }
    var label: String {
        switch self {
        case .spread: return "双页"
        case .single: return "单页"
        case .scroll: return "滚动"
        }
    }
    var icon: String {
        switch self {
        case .spread: return "book"
        case .single: return "doc.plaintext"
        case .scroll: return "scroll"
        }
    }
}

enum EPUBPageAnimation: String, CaseIterable, Codable, Identifiable {
    case curl, slide, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .curl: return "仿真"
        case .slide: return "滑动"
        case .none: return "无"
        }
    }
}

typealias EPUBThemePalette = (bg: String, ink: String, heading: String, muted: String, faint: String, dark: Bool)

enum EPUBThemeMode: String, CaseIterable, Codable, Identifiable {
    case paper, auto, white, night
    var id: String { rawValue }
    var label: String {
        switch self {
        case .paper: return "暖纸"
        case .auto: return "自动"
        case .white: return "纯白"
        case .night: return "静夜"
        }
    }
    var swatchColor: Color {
        switch self {
        case .paper: return Color(red:0.937,green:0.890,blue:0.808)
        case .auto: return Color(red:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2)
        case .white: return .white
        case .night: return Color(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2)
        }
    }
    func palette(systemDark: Bool) -> EPUBThemePalette {
        switch self {
        case .paper:
            return ("#EFE3CE","#362F29","#1F1B17","#8A7B68","rgba(54,47,41,0.12)",false)
        case .auto:
            return systemDark
                ? ("#0E0E0F","#EFE9DC","#EFE9DC","#989389","rgba(239,233,220,0.12)",true)
                : ("#EFE9DC","#111010","#111010","#70695F","rgba(17,16,16,0.11)",false)
        case .white:
            return ("#FFFFFF","#111010","#111010","#6E6D6A","rgba(0,0,0,0.09)",false)
        case .night:
            return ("#0E0E0F","#E2DDD2","#EFE9DC","#86827A","rgba(239,233,220,0.10)",true)
        }
    }
}

enum EPUBMarginSize: String, CaseIterable, Codable, Identifiable {
    case narrow, medium, wide
    var id: String { rawValue }
    var label: String {
        switch self {
        case .narrow: return "窄"
        case .medium: return "适中"
        case .wide: return "宽"
        }
    }
    var horizontalPx: Int {
        switch self {
        case .narrow: return 60
        case .medium: return 96
        case .wide: return 144
        }
    }
}

struct EPUBPreferences: Codable, Equatable {
    var font: EPUBFontFamily = .songti
    var fontSize: Double = 18
    var lineHeight: Double = 1.92
    var letterSpacing: Double = 0.02
    var paragraphSpacing: Double = 1.02
    var margin: EPUBMarginSize = .medium
    var verticalMargin: EPUBMarginSize = .medium
    var layout: EPUBLayoutMode = .spread
    var animation: EPUBPageAnimation = .curl
    var theme: EPUBThemeMode = .auto
    var justify: Bool = true
    var firstLineIndent: Bool = false
    var boldText: Bool = false

    private static let key = "acdian.epubPreferences.v2"

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        font = try c.decodeIfPresent(EPUBFontFamily.self,forKey:.font) ?? .songti
        fontSize = try c.decodeIfPresent(Double.self,forKey:.fontSize) ?? 18
        lineHeight = try c.decodeIfPresent(Double.self,forKey:.lineHeight) ?? 1.92
        letterSpacing = try c.decodeIfPresent(Double.self,forKey:.letterSpacing) ?? 0.02
        paragraphSpacing = try c.decodeIfPresent(Double.self,forKey:.paragraphSpacing) ?? 1.02
        margin = try c.decodeIfPresent(EPUBMarginSize.self,forKey:.margin) ?? .medium
        verticalMargin = try c.decodeIfPresent(EPUBMarginSize.self,forKey:.verticalMargin) ?? .medium
        layout = try c.decodeIfPresent(EPUBLayoutMode.self,forKey:.layout) ?? .spread
        animation = try c.decodeIfPresent(EPUBPageAnimation.self,forKey:.animation) ?? .curl
        theme = try c.decodeIfPresent(EPUBThemeMode.self,forKey:.theme) ?? .auto
        justify = try c.decodeIfPresent(Bool.self,forKey:.justify) ?? true
        firstLineIndent = try c.decodeIfPresent(Bool.self,forKey:.firstLineIndent) ?? false
        boldText = try c.decodeIfPresent(Bool.self,forKey:.boldText) ?? false
    }

    static func load() -> EPUBPreferences {
        guard let data = UserDefaults.standard.data(forKey:key),
              let decoded = try? JSONDecoder().decode(EPUBPreferences.self,from:data) else {
            return EPUBPreferences()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data,forKey:Self.key)
        }
    }
}

enum EPUBParser {
    private static let bookCacheLock = NSLock()
    private static var bookCache: [String:EPUBBook] = [:]
    private static var bookCacheOrder: [String] = []
    private static let maxBookCacheCount = 8

    static func extractEntryData(epubURL: URL, entryPath: String) -> Data? {
        EPUBZipArchive.extractEntry(at:epubURL,entryPath:entryPath)
    }

    private static func containerOPFPath(from data: Data) -> String? {
        let parser = ContainerXMLParser()
        let xml = XMLParser(data:data)
        xml.delegate = parser
        xml.parse()
        return parser.opfPath
    }

    static func quickMetadata(at url: URL) -> EPUBQuickMetadata? {
        guard let archive = try? EPUBArchiveIndex.cached(for:url),
              let containerData = archive.data(for:"META-INF/container.xml"),
              let opfPath = containerOPFPath(from:containerData),
              let opfData = archive.data(for:opfPath) else { return nil }
        let opfDir = (opfPath as NSString).deletingLastPathComponent
        let parsed = OPFXMLParser.parse(data:opfData)
        let coverHref = resolveCoverHref(parsed:parsed)
        let coverEntry = coverHref.map { normalizePath(joinPath(opfDir,$0)) }
        return EPUBQuickMetadata(
            title:parsed.title,
            author:parsed.author,
            publisher:parsed.publisher,
            descriptionText:parsed.descriptionText,
            coverEntryPath:coverEntry
        )
    }

    static func openBook(at url: URL) throws -> EPUBBook {
        let stamp = EPUBArchiveIndex.fileStamp(for:url)
        let cacheKey = "\(url.standardizedFileURL.path)|\(stamp)"
        if stamp != "missing" {
            bookCacheLock.lock()
            if let hit = bookCache[cacheKey] {
                if let idx = bookCacheOrder.firstIndex(of:cacheKey) {
                    bookCacheOrder.remove(at:idx)
                }
                bookCacheOrder.append(cacheKey)
                bookCacheLock.unlock()
                return hit
            }
            bookCacheLock.unlock()
        }

        let archive = try EPUBArchiveIndex.cached(for:url)
        guard let containerData = archive.data(for:"META-INF/container.xml"),
              let opfPath = containerOPFPath(from:containerData),
              let opfData = archive.data(for:opfPath) else {
            throw NSError(domain:"acdian.epub",code:2,userInfo:[NSLocalizedDescriptionKey:"无效的 EPUB 结构（缺少 OPF 索引）。"])
        }
        let opfDir = (opfPath as NSString).deletingLastPathComponent
        let parsed = OPFXMLParser.parse(data:opfData)

        var chapters: [EPUBChapter] = []
        var pathToIndex: [String:Int] = [:]
        for idref in parsed.spine {
            guard let item = parsed.manifest[idref] else { continue }
            let decodedHref = item.href.removingPercentEncoding ?? item.href
            let rel = normalizePath(joinPath(opfDir,decodedHref))
            guard archive.contains(path:rel) else { continue }
            let idx = chapters.count
            pathToIndex[rel.lowercased()] = idx
            let fallback = ((decodedHref as NSString).lastPathComponent as NSString).deletingPathExtension
            let byteSize = max(1, archive.uncompressedSize(for:rel))
            chapters.append(EPUBChapter(index:idx,id:idref,relativePath:rel,title:fallback,byteSize:byteSize))
        }
        guard !chapters.isEmpty else {
            throw NSError(domain:"acdian.epub",code:3,userInfo:[NSLocalizedDescriptionKey:"无效的 EPUB 结构（未找到可读章节）。"])
        }

        var toc: [EPUBTOCItem] = []
        let ncxItem = parsed.spineTOC.flatMap { parsed.manifest[$0] } ?? parsed.manifest.values.first { $0.mediaType.lowercased().contains("ncx") || $0.href.lowercased().hasSuffix(".ncx") }
        if let ncxItem {
            let ncxHref = ncxItem.href.removingPercentEncoding ?? ncxItem.href
            let ncxRel = normalizePath(joinPath(opfDir,ncxHref))
            let ncxDir = (ncxRel as NSString).deletingLastPathComponent
            if let ncxData = archive.data(for:ncxRel) {
                let rawPoints = NCXXMLParser.parse(data:ncxData)
                for (i, pt) in rawPoints.enumerated() {
                    let (filePart, frag) = splitFragment(pt.src)
                    let decoded = filePart.removingPercentEncoding ?? filePart
                    let full = normalizePath(joinPath(ncxDir,decoded))
                    if let chIdx = pathToIndex[full.lowercased()] {
                        toc.append(EPUBTOCItem(id:"toc-\(i)",title:pt.title,depth:pt.depth,chapterIndex:chIdx,fragment:frag))
                    }
                }
            }
        }
        if toc.isEmpty, let navItem = parsed.manifest.values.first(where: { $0.properties.split(separator:" ").contains("nav") }) {
            let navHref = navItem.href.removingPercentEncoding ?? navItem.href
            let navRel = normalizePath(joinPath(opfDir,navHref))
            let navDir = (navRel as NSString).deletingLastPathComponent
            if let navData = archive.data(for:navRel),
               let navText = String(data:navData,encoding:.utf8) ?? Optional(String(decoding:navData,as:UTF8.self)) {
                let rawLinks = parseHTMLNavLinks(navText)
                for (i, link) in rawLinks.enumerated() {
                    let (filePart, frag) = splitFragment(link.href)
                    let decoded = filePart.removingPercentEncoding ?? filePart
                    let full = normalizePath(joinPath(navDir,decoded))
                    if let chIdx = pathToIndex[full.lowercased()] {
                        toc.append(EPUBTOCItem(id:"nav-\(i)",title:link.title,depth:link.depth,chapterIndex:chIdx,fragment:frag))
                    }
                }
            }
        }

        var titleByChapter: [Int:String] = [:]
        for item in toc where titleByChapter[item.chapterIndex] == nil {
            titleByChapter[item.chapterIndex] = item.title
        }
        let titledChapters = chapters.map { ch in
            EPUBChapter(index:ch.index,id:ch.id,relativePath:ch.relativePath,title:titleByChapter[ch.index] ?? ch.title,byteSize:ch.byteSize)
        }
        if toc.isEmpty {
            toc = titledChapters.map { EPUBTOCItem(id:"ch-\($0.index)",title:$0.title,depth:0,chapterIndex:$0.index,fragment:nil) }
        }

        let totalByteWeight = max(1, titledChapters.reduce(0) { $0 + max(1, $1.byteSize) })
        var spineWeights: [Double] = []
        spineWeights.reserveCapacity(titledChapters.count)
        var accWeight = 0.0
        for ch in titledChapters {
            spineWeights.append(accWeight)
            accWeight += Double(max(1, ch.byteSize)) / Double(totalByteWeight)
        }

        let bookID = BookIdentity.computeBookID(for:url)
        let bookTitle = parsed.title.isEmpty ? BookStore.cleanFilenameTitle(url.deletingPathExtension().lastPathComponent) : parsed.title
        let book = EPUBBook(
            bookID:bookID,
            sourceURL:url,
            title:bookTitle,
            author:parsed.author,
            publisher:parsed.publisher,
            language:parsed.language,
            extractedRoot:url,
            opfDirectory:opfDir,
            chapters:titledChapters,
            toc:toc,
            totalByteWeight:totalByteWeight,
            spineWeights:spineWeights,
            stamp:archive.stamp
        )
        if stamp != "missing" {
            bookCacheLock.lock()
            bookCache[cacheKey] = book
            bookCacheOrder.removeAll { $0 == cacheKey }
            bookCacheOrder.append(cacheKey)
            while bookCacheOrder.count > maxBookCacheCount {
                let oldest = bookCacheOrder.removeFirst()
                bookCache.removeValue(forKey:oldest)
            }
            bookCacheLock.unlock()
        }
        return book
    }

    private static let bodyExtractRegex = try? NSRegularExpression(pattern:#"<body\b[^>]*>([\s\S]*?)</body>"#,options:[.caseInsensitive])
    private static let headExtractRegex = try? NSRegularExpression(pattern:#"<head\b[^>]*>([\s\S]*?)</head>"#,options:[.caseInsensitive])
    private static let linkTagRegex = try? NSRegularExpression(pattern:#"<link\b([^>]*)/?>"#,options:[.caseInsensitive])
    private static let styleTagRegex = try? NSRegularExpression(pattern:#"<style\b[^>]*>([\s\S]*?)</style>"#,options:[.caseInsensitive])
    private static let dangerousPairedTagRegex = try? NSRegularExpression(pattern:#"<(script|iframe|object)\b[^>]*>[\s\S]*?</\1\s*>"#,options:[.caseInsensitive])
    private static let dangerousSingleTagRegex = try? NSRegularExpression(pattern:#"<(?:script|iframe|object|embed|base)\b[^>]*/?>"#,options:[.caseInsensitive])
    private static let htmlOpeningTagRegex = try? NSRegularExpression(pattern:#"<[a-zA-Z][^>"']*(?:"[^"]*"[^>"']*|'[^']*'[^>"']*)*>"#,options:[])
    private static let inlineEventHandlerRegex = try? NSRegularExpression(pattern:#"\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+)"#,options:[.caseInsensitive])
    private static let dangerousAttrURLRegex = try? NSRegularExpression(pattern:#"\b(href|src|xlink:href|poster|formaction|action)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#,options:[.caseInsensitive])
    private static let selfClosingNonVoidRegex = try? NSRegularExpression(pattern:#"<(a|div|span|p|section|h[1-6]|blockquote)\b([^>]*?)/>"#,options:[.caseInsensitive])
    private static let attrURLRegex = try? NSRegularExpression(pattern:#"\b(src|href|xlink:href|poster)\s*=\s*(["'])([^"']+)\2"#,options:[.caseInsensitive])
    private static let idAttrRegex = try? NSRegularExpression(pattern:#"\b(id|name)\s*=\s*(["'])([^"']+)\2"#,options:[.caseInsensitive])
    private static let imgTagRegex = try? NSRegularExpression(pattern:#"<img\b(?![^>]*\bdecoding\s*=)"#,options:[.caseInsensitive])
    private static let cssCommentRegex = try? NSRegularExpression(pattern:#"/\*[\s\S]*?\*/"#,options:[])
    private static let cssURLRegex = try? NSRegularExpression(pattern:#"url\(\s*(["']?)([^)"']+)\1\s*\)"#,options:[.caseInsensitive])
    private static let cssViewportDeclRegex = try? NSRegularExpression(pattern:#"(?:min-|max-)?(?:width|height)\s*:\s*[^;{}]*\b\d+(?:\.\d+)?\s*v[wh]\b[^;{}]*;?"#,options:[.caseInsensitive])
    private static let hrefAttrRegex = try? NSRegularExpression(pattern:#"\bhref\s*=\s*(["'])([^"']+)\1"#,options:[.caseInsensitive])
    private static let relAttrRegex = try? NSRegularExpression(pattern:#"\brel\s*=\s*(["'])([^"']+)\1"#,options:[.caseInsensitive])

    private static func isDangerousURLScheme(_ raw: String) -> Bool {
        let decoded = decodeHTMLEntities(raw)
        let stripped = String(decoded.unicodeScalars.filter { scalar in
            scalar.value > 0x20 && !CharacterSet.whitespacesAndNewlines.contains(scalar)
        }).lowercased()
        return stripped.hasPrefix("javascript:") || stripped.hasPrefix("vbscript:")
    }

    private static func sanitizeChapterHTML(_ html: String) -> String {
        var out = html
        if let paired = dangerousPairedTagRegex {
            out = paired.stringByReplacingMatches(in:out,range:NSRange(location:0,length:(out as NSString).length),withTemplate:"")
        }
        if let single = dangerousSingleTagRegex {
            out = single.stringByReplacingMatches(in:out,range:NSRange(location:0,length:(out as NSString).length),withTemplate:"")
        }
        guard let tagRegex = htmlOpeningTagRegex else { return out }
        let ns = out as NSString
        let matches = tagRegex.matches(in:out,range:NSRange(location:0,length:ns.length)).reversed()
        let mutable = NSMutableString(string:out)
        for m in matches {
            var tag = ns.substring(with:m.range)
            if let evRegex = inlineEventHandlerRegex {
                tag = evRegex.stringByReplacingMatches(in:tag,range:NSRange(location:0,length:(tag as NSString).length),withTemplate:"")
            }
            if let urlRegex = dangerousAttrURLRegex {
                let nsTag = tag as NSString
                let urlMatches = urlRegex.matches(in:tag,range:NSRange(location:0,length:nsTag.length)).reversed()
                let tagMutable = NSMutableString(string:tag)
                for um in urlMatches {
                    let attrName = nsTag.substring(with:um.range(at:1))
                    let val: String
                    if um.range(at:2).location != NSNotFound {
                        val = nsTag.substring(with:um.range(at:2))
                    } else if um.range(at:3).location != NSNotFound {
                        val = nsTag.substring(with:um.range(at:3))
                    } else if um.range(at:4).location != NSNotFound {
                        val = nsTag.substring(with:um.range(at:4))
                    } else {
                        val = ""
                    }
                    if isDangerousURLScheme(val) {
                        let safeReplacement = attrName.lowercased() == "href" ? "href=\"#\"" : ""
                        tagMutable.replaceCharacters(in:um.range,with:safeReplacement)
                    }
                }
                tag = tagMutable as String
            }
            mutable.replaceCharacters(in:m.range,with:tag)
        }
        return mutable as String
    }

    static func chapterPayloadObject(book: EPUBBook, archive: EPUBArchiveIndex, chapterIndex: Int, pathToIndex: [String:Int]? = nil) -> [String:Any]? {
        guard chapterIndex >= 0, chapterIndex < book.chapters.count else { return nil }
        let ch = book.chapters[chapterIndex]
        guard let rawData = archive.data(for:ch.relativePath) else { return nil }
        let rawHTML = String(data:rawData,encoding:.utf8) ?? String(decoding:rawData,as:UTF8.self)
        let nsRaw = rawHTML as NSString

        var pathLookup = pathToIndex ?? [:]
        if pathLookup.isEmpty {
            pathLookup.reserveCapacity(book.chapters.count)
            for item in book.chapters {
                pathLookup[item.relativePath.lowercased()] = item.index
            }
        }

        let chDir = (ch.relativePath as NSString).deletingLastPathComponent
        var stylesheets: [String] = []
        var rawCSSChunks: [String] = []
        if let headMatch = headExtractRegex?.firstMatch(in:rawHTML,range:NSRange(location:0,length:nsRaw.length)) {
            let headHTML = nsRaw.substring(with:headMatch.range(at:1))
            let nsHead = headHTML as NSString
            if let linkRegex = linkTagRegex {
                for m in linkRegex.matches(in:headHTML,range:NSRange(location:0,length:nsHead.length)) {
                    let attrs = nsHead.substring(with:m.range(at:1))
                    let nsAttrs = attrs as NSString
                    guard let hrefM = hrefAttrRegex?.firstMatch(in:attrs,range:NSRange(location:0,length:nsAttrs.length)) else { continue }
                    let href = nsAttrs.substring(with:hrefM.range(at:2)).trimmingCharacters(in:.whitespacesAndNewlines)
                    let relVal = relAttrRegex?.firstMatch(in:attrs,range:NSRange(location:0,length:nsAttrs.length)).map { nsAttrs.substring(with:$0.range(at:2)).lowercased() } ?? ""
                    guard relVal.contains("stylesheet") || href.lowercased().hasSuffix(".css") else { continue }
                    let decoded = href.removingPercentEncoding ?? href
                    let resolved = normalizePath(joinPath(chDir,decoded))
                    if !resolved.isEmpty {
                        stylesheets.append("acdian-epub://book/\(encodeEntryPath(resolved))")
                        if let cssData = archive.data(for:resolved) {
                            let cssDir = (resolved as NSString).deletingLastPathComponent
                            let cssText = String(data:cssData,encoding:.utf8) ?? String(decoding:cssData,as:UTF8.self)
                            rawCSSChunks.append(rewriteCSSURLs(cssText,baseDir:cssDir))
                        }
                    }
                }
            }
            if let styleRegex = styleTagRegex {
                for m in styleRegex.matches(in:headHTML,range:NSRange(location:0,length:nsHead.length)) {
                    let cssText = nsHead.substring(with:m.range(at:1))
                    rawCSSChunks.append(rewriteCSSURLs(cssText,baseDir:chDir))
                }
            }
        }

        let scopedCSS = scopeChapterCSS(rawCSSChunks.joined(separator:"\n"),chapterIndex:chapterIndex)

        var body: String
        if let match = bodyExtractRegex?.firstMatch(in:rawHTML,range:NSRange(location:0,length:nsRaw.length)) {
            body = nsRaw.substring(with:match.range(at:1))
        } else {
            body = rawHTML
        }
        body = sanitizeChapterHTML(body)
        if let scRegex = selfClosingNonVoidRegex {
            body = scRegex.stringByReplacingMatches(in:body,range:NSRange(location:0,length:(body as NSString).length),withTemplate:"<$1$2></$1>")
        }
        body = rewriteChapterAttributes(body,chapterIndex:chapterIndex,chapterDir:chDir,pathToIndex:pathLookup)
        let isCover = chapterIndex == 0 && (ch.relativePath.lowercased().contains("cover") || ch.title.contains("封面"))
        if let imgRegex = imgTagRegex {
            body = imgRegex.stringByReplacingMatches(in:body,range:NSRange(location:0,length:(body as NSString).length),withTemplate:"<img decoding=\"async\"")
        }

        return [
            "chapterIndex": chapterIndex,
            "href": ch.relativePath,
            "title": ch.title,
            "isCover": isCover,
            "stylesheets": stylesheets,
            "scopedCSS": scopedCSS,
            "html": body
        ]
    }

    static func cachedChapterPayloadObject(book: EPUBBook, archive: EPUBArchiveIndex, chapterIndex: Int, pathToIndex: [String:Int]? = nil) -> [String:Any]? {
        let cacheKey = "chjson:\(book.bookID):\(chapterIndex)"
        if let hit = archive.cachedPayload(forKey:cacheKey),
           let obj = try? JSONSerialization.jsonObject(with:hit) as? [String:Any] {
            return obj
        }
        guard let obj = chapterPayloadObject(book:book,archive:archive,chapterIndex:chapterIndex,pathToIndex:pathToIndex) else {
            return nil
        }
        if let data = try? JSONSerialization.data(withJSONObject:obj) {
            archive.storePayload(data,forKey:cacheKey)
        }
        return obj
    }

    static func chapterPayloadJSONData(book: EPUBBook, archive: EPUBArchiveIndex, chapterIndex: Int) -> Data? {
        let cacheKey = "chjson:\(book.bookID):\(chapterIndex)"
        if let hit = archive.cachedPayload(forKey:cacheKey) {
            return hit
        }
        guard let obj = chapterPayloadObject(book:book,archive:archive,chapterIndex:chapterIndex),
              let data = try? JSONSerialization.data(withJSONObject:obj) else {
            return nil
        }
        archive.storePayload(data,forKey:cacheKey)
        return data
    }

    private static func encodeEntryPath(_ path: String) -> String {
        path.split(separator:"/")
            .map { String($0).addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? String($0) }
            .joined(separator:"/")
    }

    private static func rewriteCSSURLs(_ css: String, baseDir: String) -> String {
        guard let regex = cssURLRegex else { return css }
        let ns = css as NSString
        let matches = regex.matches(in:css,range:NSRange(location:0,length:ns.length)).reversed()
        let mutable = NSMutableString(string:css)
        for m in matches {
            let raw = ns.substring(with:m.range(at:2)).trimmingCharacters(in:.whitespacesAndNewlines)
            if raw.isEmpty || raw.hasPrefix("http://") || raw.hasPrefix("https://") || raw.hasPrefix("data:") || raw.hasPrefix("acdian-epub://") {
                continue
            }
            let (filePart, _) = splitFragment(raw)
            let decoded = filePart.removingPercentEncoding ?? filePart
            let resolved = normalizePath(joinPath(baseDir,decoded))
            let encoded = encodeEntryPath(resolved)
            mutable.replaceCharacters(in:m.range,with:"url(\"acdian-epub://book/\(encoded)\")")
        }
        return mutable as String
    }

    static func scopeChapterCSS(_ rawCSS: String, chapterIndex: Int) -> String {
        guard !rawCSS.isEmpty else { return "" }
        var css = rawCSS
        if let commentRegex = cssCommentRegex {
            css = commentRegex.stringByReplacingMatches(in:css,range:NSRange(location:0,length:(css as NSString).length),withTemplate:"")
        }
        if let vpRegex = cssViewportDeclRegex {
            css = vpRegex.stringByReplacingMatches(in:css,range:NSRange(location:0,length:(css as NSString).length),withTemplate:"")
        }
        let scopePrefix = ".ac-chapter[data-chapter=\"\(chapterIndex)\"]"
        return scopeCSSBlocks(css,scopePrefix:scopePrefix)
    }

    private static func scopeCSSBlocks(_ css: String, scopePrefix: String) -> String {
        var out = ""
        var i = css.startIndex
        let end = css.endIndex
        while i < end {
            while i < end && (css[i].isWhitespace || css[i] == ";") { i = css.index(after:i) }
            if i >= end { break }
            if css[i] == "@" {
                var headerEnd = i
                var foundBrace = false
                while headerEnd < end {
                    let ch = css[headerEnd]
                    if ch == "{" { foundBrace = true; break }
                    if ch == ";" { break }
                    headerEnd = css.index(after:headerEnd)
                }
                let header = String(css[i..<headerEnd]).trimmingCharacters(in:.whitespacesAndNewlines)
                let lowerHeader = header.lowercased()
                if !foundBrace {
                    i = headerEnd < end ? css.index(after:headerEnd) : end
                    if lowerHeader.hasPrefix("@font-face") {
                        out += header + ";\n"
                    }
                    continue
                }
                let blockStart = css.index(after:headerEnd)
                let blockEnd = matchingBrace(in:css,from:blockStart)
                let inner = String(css[blockStart..<blockEnd])
                i = blockEnd < end ? css.index(after:blockEnd) : end
                if lowerHeader.hasPrefix("@page") {
                    continue
                } else if lowerHeader.hasPrefix("@font-face") || lowerHeader.hasPrefix("@keyframes") || lowerHeader.hasPrefix("@-webkit-keyframes") {
                    out += "\(header) {\(inner)}\n"
                } else if lowerHeader.hasPrefix("@media") || lowerHeader.hasPrefix("@supports") {
                    let scopedInner = scopeCSSBlocks(inner,scopePrefix:scopePrefix)
                    if !scopedInner.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                        out += "\(header) {\n\(scopedInner)}\n"
                    }
                }
                continue
            }

            guard let braceIdx = css[i..<end].firstIndex(of:"{") else { break }
            let rawSelector = String(css[i..<braceIdx]).trimmingCharacters(in:.whitespacesAndNewlines)
            let blockStart = css.index(after:braceIdx)
            let blockEnd = matchingBrace(in:css,from:blockStart)
            let body = String(css[blockStart..<blockEnd]).trimmingCharacters(in:.whitespacesAndNewlines)
            i = blockEnd < end ? css.index(after:blockEnd) : end
            guard !rawSelector.isEmpty, !body.isEmpty else { continue }
            let selectors = rawSelector.split(separator:",").compactMap { seg -> String? in
                let cleaned = scopeSingleSelector(String(seg),scopePrefix:scopePrefix)
                return cleaned
            }
            if !selectors.isEmpty {
                out += "\(selectors.joined(separator:", ")) { \(body) }\n"
            }
        }
        return out
    }

    private static func matchingBrace(in s: String, from start: String.Index) -> String.Index {
        var depth = 1
        var idx = start
        var quote: Character? = nil
        while idx < s.endIndex {
            let ch = s[idx]
            if let q = quote {
                if ch == "\\" {
                    let next = s.index(after:idx)
                    if next < s.endIndex {
                        idx = s.index(after:next)
                        continue
                    }
                } else if ch == q {
                    quote = nil
                }
            } else {
                if ch == "\"" || ch == "'" {
                    quote = ch
                } else if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 { return idx }
                }
            }
            idx = s.index(after:idx)
        }
        return s.endIndex
    }

    private static func scopeSingleSelector(_ raw: String, scopePrefix: String) -> String? {
        var sel = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !sel.isEmpty else { return nil }
        let stripped = sel.replacingOccurrences(of:#"^(?:html|body|:root)(?:[\s>+~]+(?:html|body|:root))*\b"#,with:"",options:[.regularExpression,.caseInsensitive])
            .trimmingCharacters(in:.whitespacesAndNewlines)
        let afterComb = stripped.replacingOccurrences(of:#"^[\s>+~]+"#,with:"",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
        if stripped != sel {
            if afterComb.isEmpty {
                return nil
            }
            sel = afterComb
        }
        let lower = sel.lowercased()
        if lower == "html" || lower == "body" || lower == ":root" || lower == "*" {
            if lower == "*" {
                return "\(scopePrefix) *"
            }
            return nil
        }
        return "\(scopePrefix) \(sel)"
    }

    private static func rewriteChapterAttributes(_ html: String, chapterIndex: Int, chapterDir: String, pathToIndex: [String:Int]) -> String {
        guard let tagRegex = htmlOpeningTagRegex else { return html }
        let ns = html as NSString
        let tagMatches = tagRegex.matches(in:html,range:NSRange(location:0,length:ns.length)).reversed()
        let mutable = NSMutableString(string:html)
        for tm in tagMatches {
            var tag = ns.substring(with:tm.range)
            if let idRegex = idAttrRegex {
                let nsTag = tag as NSString
                let matches = idRegex.matches(in:tag,range:NSRange(location:0,length:nsTag.length)).reversed()
                let tagMutable = NSMutableString(string:tag)
                for m in matches {
                    let attr = nsTag.substring(with:m.range(at:1))
                    let quote = nsTag.substring(with:m.range(at:2))
                    let val = nsTag.substring(with:m.range(at:3))
                    tagMutable.replaceCharacters(in:m.range,with:"\(attr)=\(quote)ac-c\(chapterIndex)-\(val)\(quote)")
                }
                tag = tagMutable as String
            }
            if let urlRegex = attrURLRegex {
                let nsTag = tag as NSString
                let matches = urlRegex.matches(in:tag,range:NSRange(location:0,length:nsTag.length)).reversed()
                let tagMutable = NSMutableString(string:tag)
                for m in matches {
                    let attr = nsTag.substring(with:m.range(at:1))
                    let quote = nsTag.substring(with:m.range(at:2))
                    let rawVal = nsTag.substring(with:m.range(at:3)).trimmingCharacters(in:.whitespacesAndNewlines)
                    if rawVal.isEmpty || rawVal.hasPrefix("http://") || rawVal.hasPrefix("https://") || rawVal.hasPrefix("mailto:") || rawVal.hasPrefix("data:") || rawVal.hasPrefix("acdian-epub://") {
                        continue
                    }
                    if attr.lowercased() == "href" {
                        if rawVal.hasPrefix("#") {
                            let frag = String(rawVal.dropFirst())
                            tagMutable.replaceCharacters(in:m.range,with:"href=\(quote)#ac-c\(chapterIndex)-\(frag)\(quote) data-ac-chapter=\(quote)\(chapterIndex)\(quote) data-ac-fragment=\(quote)\(frag)\(quote)")
                        } else {
                            let (filePart, frag) = splitFragment(rawVal)
                            let decoded = filePart.removingPercentEncoding ?? filePart
                            let resolved = normalizePath(joinPath(chapterDir,decoded))
                            if let targetCh = pathToIndex[resolved.lowercased()] {
                                let targetID = frag.map { "ac-c\(targetCh)-\($0)" } ?? "ac-ch-\(targetCh)"
                                let fragAttr = frag.map { " data-ac-fragment=\(quote)\($0)\(quote)" } ?? ""
                                tagMutable.replaceCharacters(in:m.range,with:"href=\(quote)#\(targetID)\(quote) data-ac-chapter=\(quote)\(targetCh)\(quote)\(fragAttr)")
                            } else {
                                let encoded = encodeEntryPath(resolved)
                                tagMutable.replaceCharacters(in:m.range,with:"href=\(quote)acdian-epub://book/\(encoded)\(quote)")
                            }
                        }
                    } else {
                        let (filePart, _) = splitFragment(rawVal)
                        let decoded = filePart.removingPercentEncoding ?? filePart
                        let resolved = normalizePath(joinPath(chapterDir,decoded))
                        let encoded = encodeEntryPath(resolved)
                        tagMutable.replaceCharacters(in:m.range,with:"\(attr)=\(quote)acdian-epub://book/\(encoded)\(quote)")
                    }
                }
                tag = tagMutable as String
            }
            mutable.replaceCharacters(in:tm.range,with:tag)
        }
        return mutable as String
    }

    static func joinPath(_ dir: String, _ href: String) -> String {
        if dir.isEmpty || dir == "." { return href }
        if href.hasPrefix("/") { return String(href.dropFirst()) }
        return dir + "/" + href
    }

    static func normalizePath(_ raw: String) -> String {
        var stack: [String] = []
        for part in raw.split(separator:"/") {
            let s = String(part)
            if s.isEmpty || s == "." { continue }
            if s == ".." { if !stack.isEmpty { stack.removeLast() } }
            else { stack.append(s) }
        }
        return stack.joined(separator:"/")
    }

    static func splitFragment(_ src: String) -> (String, String?) {
        let fileAndQuery: String
        let frag: String?
        if let hash = src.firstIndex(of:"#") {
            fileAndQuery = String(src[..<hash])
            let f = String(src[src.index(after:hash)...])
            frag = f.isEmpty ? nil : f
        } else {
            fileAndQuery = src
            frag = nil
        }
        let file: String
        if let queryIdx = fileAndQuery.firstIndex(of:"?") {
            file = String(fileAndQuery[..<queryIdx])
        } else {
            file = fileAndQuery
        }
        return (file,frag)
    }

    private static func isRasterImage(_ item: OPFManifestItem) -> Bool {
        let mt = item.mediaType.lowercased()
        if mt == "image/svg+xml" || item.href.lowercased().hasSuffix(".svg") { return false }
        return mt.hasPrefix("image/")
    }

    private static func resolveCoverHref(parsed: OPFResult) -> String? {
        if let item = parsed.manifest.values.first(where: { $0.properties.split(separator:" ").contains("cover-image") && isRasterImage($0) }) {
            return item.href.removingPercentEncoding ?? item.href
        }
        if let coverID = parsed.coverMetaID {
            if let item = parsed.manifest[coverID], isRasterImage(item) {
                return item.href.removingPercentEncoding ?? item.href
            }
            if let item = parsed.manifest.values.first(where: { isRasterImage($0) && ($0.id == coverID || $0.href.hasSuffix(coverID)) }) {
                return item.href.removingPercentEncoding ?? item.href
            }
        }
        if let item = parsed.manifest.values.first(where: { isRasterImage($0) && ($0.id.lowercased().contains("cover") || $0.href.lowercased().contains("cover")) }) {
            return item.href.removingPercentEncoding ?? item.href
        }
        return nil
    }

    private static func decodeHTMLEntities(_ raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var s = raw
            .replacingOccurrences(of:"&nbsp;",with:" ")
            .replacingOccurrences(of:"&amp;",with:"&")
            .replacingOccurrences(of:"&lt;",with:"<")
            .replacingOccurrences(of:"&gt;",with:">")
            .replacingOccurrences(of:"&quot;",with:"\"")
            .replacingOccurrences(of:"&apos;",with:"'")
        guard let numRegex = try? NSRegularExpression(pattern:#"&#(?:x([0-9a-fA-F]+)|(\d+));"#,options:[]) else {
            return s
        }
        let ns = s as NSString
        let matches = numRegex.matches(in:s,range:NSRange(location:0,length:ns.length)).reversed()
        let mutable = NSMutableString(string:s)
        for m in matches {
            let codePoint: UInt32?
            if m.range(at:1).location != NSNotFound {
                codePoint = UInt32(ns.substring(with:m.range(at:1)),radix:16)
            } else if m.range(at:2).location != NSNotFound {
                codePoint = UInt32(ns.substring(with:m.range(at:2)),radix:10)
            } else {
                codePoint = nil
            }
            if let cp = codePoint, let scalar = UnicodeScalar(cp) {
                mutable.replaceCharacters(in:m.range,with:String(scalar))
            }
        }
        s = mutable as String
        return s
    }

    private static func parseHTMLNavLinks(_ html: String) -> [(title: String, href: String, depth: Int)] {
        var targetHTML = html
        if let navRegex = try? NSRegularExpression(pattern:#"<nav\b[^>]*epub:type\s*=\s*["'][^"']*\btoc\b[^"']*["'][^>]*>([\s\S]*?)</nav>"#,options:[.caseInsensitive]) {
            let ns = html as NSString
            if let m = navRegex.firstMatch(in:html,range:NSRange(location:0,length:ns.length)) {
                targetHTML = ns.substring(with:m.range(at:1))
            }
        }
        let tokenPattern = #"<(ol)\b[^>]*>|<(/)ol\s*>|<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern:tokenPattern,options:[.caseInsensitive]) else { return [] }
        let ns = targetHTML as NSString
        var out: [(String, String, Int)] = []
        var olDepth = 0
        for match in regex.matches(in:targetHTML,range:NSRange(location:0,length:ns.length)) {
            if match.range(at:1).location != NSNotFound {
                olDepth += 1
            } else if match.range(at:2).location != NSNotFound {
                olDepth = max(0, olDepth - 1)
            } else if match.range(at:3).location != NSNotFound && match.range(at:4).location != NSNotFound {
                let href = decodeHTMLEntities(ns.substring(with:match.range(at:3))).trimmingCharacters(in:.whitespacesAndNewlines)
                let stripped = ns.substring(with:match.range(at:4))
                    .replacingOccurrences(of:#"<[^>]+>"#,with:"",options:.regularExpression)
                let decoded = decodeHTMLEntities(stripped)
                    .replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
                    .trimmingCharacters(in:.whitespacesAndNewlines)
                if !href.isEmpty && !decoded.isEmpty {
                    out.append((decoded,href,max(0,olDepth - 1)))
                }
            }
        }
        return out
    }
}

private final class ContainerXMLParser: NSObject, XMLParserDelegate {
    var opfPath: String?
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let local = elementName.components(separatedBy:":").last ?? elementName
        if local == "rootfile", let path = attributeDict["full-path"], opfPath == nil {
            opfPath = path
        }
    }
}

private struct OPFManifestItem {
    let id: String
    let href: String
    let mediaType: String
    let properties: String
}

private struct OPFResult {
    var title = ""
    var author = ""
    var publisher = ""
    var descriptionText = ""
    var language = ""
    var coverMetaID: String?
    var spineTOC: String?
    var manifest: [String:OPFManifestItem] = [:]
    var spine: [String] = []
}

private final class OPFXMLParser: NSObject, XMLParserDelegate {
    private var result = OPFResult()
    private var currentElement = ""
    private var buffer = ""
    private var inMetadata = false

    static func parse(data: Data) -> OPFResult {
        let delegate = OPFXMLParser()
        let xml = XMLParser(data:data)
        xml.delegate = delegate
        xml.parse()
        return delegate.result
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let local = elementName.components(separatedBy:":").last?.lowercased() ?? elementName.lowercased()
        currentElement = local
        buffer = ""
        if local == "metadata" {
            inMetadata = true
        } else if local == "meta" {
            let name = (attributeDict["name"] ?? "").lowercased()
            let content = attributeDict["content"] ?? ""
            if name == "cover", !content.isEmpty {
                result.coverMetaID = content
            }
        } else if local == "item" {
            if let id = attributeDict["id"], let href = attributeDict["href"] {
                result.manifest[id] = OPFManifestItem(
                    id:id,
                    href:href,
                    mediaType:attributeDict["media-type"] ?? "",
                    properties:attributeDict["properties"] ?? ""
                )
            }
        } else if local == "spine" {
            if let toc = attributeDict["toc"], !toc.isEmpty {
                result.spineTOC = toc
            }
        } else if local == "itemref" {
            if let idref = attributeDict["idref"] {
                let linear = (attributeDict["linear"] ?? "yes").lowercased()
                if linear != "no" {
                    result.spine.append(idref)
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if currentElement == "title" || currentElement == "creator" || currentElement == "publisher" || currentElement == "description" || (inMetadata && currentElement == "language") {
            buffer += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.components(separatedBy:":").last?.lowercased() ?? elementName.lowercased()
        let trimmed = buffer.trimmingCharacters(in:.whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if local == "title", result.title.isEmpty { result.title = trimmed }
            else if local == "creator", result.author.isEmpty { result.author = trimmed }
            else if local == "publisher", result.publisher.isEmpty { result.publisher = trimmed }
            else if local == "description", result.descriptionText.isEmpty { result.descriptionText = trimmed }
            else if local == "language", inMetadata, result.language.isEmpty { result.language = trimmed }
        }
        if local == "metadata" {
            inMetadata = false
        }
        currentElement = ""
        buffer = ""
    }
}

private struct NCXPoint {
    let title: String
    let src: String
    let depth: Int
}

private final class NCXXMLParser: NSObject, XMLParserDelegate {
    private var points: [NCXPoint] = []
    private var stack: [(title: String, src: String, depth: Int, emitted: Bool)] = []
    private var inNavLabel = false
    private var inText = false
    private var textBuffer = ""

    static func parse(data: Data) -> [NCXPoint] {
        let delegate = NCXXMLParser()
        let xml = XMLParser(data:data)
        xml.delegate = delegate
        xml.parse()
        return delegate.points
    }

    private func emitTopIfReady() {
        guard !stack.isEmpty else { return }
        let idx = stack.count - 1
        if !stack[idx].emitted && !stack[idx].title.isEmpty && !stack[idx].src.isEmpty {
            stack[idx].emitted = true
            points.append(NCXPoint(title:stack[idx].title,src:stack[idx].src,depth:stack[idx].depth))
        }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let local = elementName.components(separatedBy:":").last?.lowercased() ?? elementName.lowercased()
        if local == "navpoint" {
            stack.append(("", "", stack.count, false))
        } else if local == "navlabel" {
            inNavLabel = true
        } else if local == "text", inNavLabel {
            inText = true
            textBuffer = ""
        } else if local == "content", !stack.isEmpty {
            if let src = attributeDict["src"], stack[stack.count - 1].src.isEmpty {
                stack[stack.count - 1].src = src
                emitTopIfReady()
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { textBuffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.components(separatedBy:":").last?.lowercased() ?? elementName.lowercased()
        if local == "text", inText {
            inText = false
            if !stack.isEmpty {
                stack[stack.count - 1].title = textBuffer.trimmingCharacters(in:.whitespacesAndNewlines)
                emitTopIfReady()
            }
        } else if local == "navlabel" {
            inNavLabel = false
        } else if local == "navpoint", !stack.isEmpty {
            emitTopIfReady()
            stack.removeLast()
        }
    }
}

final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var target: (any WKScriptMessageHandler)?

    init(_ target: any WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController,didReceive:message)
    }
}

final class EPUBSchemeHandler: NSObject, WKURLSchemeHandler {
    var book: EPUBBook?
    var bookRoot: URL?
    var prefs = EPUBPreferences()
    var systemDark = false
    var accentHex = "#d93b86"
    var bookTitle = ""
    var uiLabels: [String:String] = [:]
    var initialFraction: Double = 0
    var initialAnchor: SemanticAnchor?
    var initialHighlights: [EPUBHighlight] = []
    var initialHighlightID: String? = nil
    var initialSafeTop: Int = 0
    var initialSafeBot: Int = 0
    var initialSafeLeft: Int = 0
    var initialSafeRight: Int = 0
    var initialChromeVisible: Bool = false

    private var cachedFallbackBook: EPUBBook?
    private var activeTasks = Set<ObjectIdentifier>()
    private struct PendingTask: @unchecked Sendable { let task: WKURLSchemeTask }
    static let fontDataCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 160_000_000
        return cache
    }()

    private func resolveBookAndArchive() -> (EPUBBook, EPUBArchiveIndex)? {
        if let book, let archive = try? EPUBArchiveIndex.cached(for:book.sourceURL) {
            return (book, archive)
        }
        guard let root = bookRoot else { return nil }
        if let cached = cachedFallbackBook, cached.sourceURL == root,
           let archive = try? EPUBArchiveIndex.cached(for:root) {
            return (cached, archive)
        }
        if let opened = try? EPUBParser.openBook(at:root),
           let archive = try? EPUBArchiveIndex.cached(for:opened.sourceURL) {
            cachedFallbackBook = opened
            return (opened, archive)
        }
        return nil
    }

    private static func hasPathTraversal(_ url: URL, rawRelative: String) -> Bool {
        if rawRelative.contains("\\") { return true }
        let abs = url.absoluteString
        let decodedAbs = abs.removingPercentEncoding ?? abs
        let checkStr = decodedAbs.split(separator:"?",maxSplits:1).first.map(String.init) ?? decodedAbs
        let components = checkStr.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        if components.contains("..") { return true }
        let relComps = rawRelative.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        if relComps.contains("..") { return true }
        return false
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let reqURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        var rawRel = reqURL.path(percentEncoded:true)
        while rawRel.hasPrefix("/") { rawRel.removeFirst() }
        let rel = rawRel.removingPercentEncoding ?? rawRel

        let taskID = ObjectIdentifier(urlSchemeTask as AnyObject)
        activeTasks.insert(taskID)
        let pending = PendingTask(task:urlSchemeTask)

        #if os(iOS)
        if rel.hasPrefix("__acdian_font__/") {
            let remainder = String(rel.dropFirst("__acdian_font__/".count))
            let parts = remainder.split(separator:"/").map(String.init)
            guard let famKey = parts.first, let fam = EPUBFontFamily(rawValue:famKey) else {
                activeTasks.remove(taskID)
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let weightPart = parts.count > 1 ? parts[1].lowercased() : "regular"
            let isBold = (weightPart == "bold")
            let cacheKey = "\(fam.rawValue):\(isBold ? "bold" : "regular")" as NSString
            DispatchQueue.global(qos:.userInitiated).async {
                let data: Data?
                if let hit = Self.fontDataCache.object(forKey:cacheKey) {
                    data = hit as Data
                } else if let extracted = EPUBFontLoader.shared.extractedFontData(for:fam,bold:isBold) {
                    Self.fontDataCache.setObject(extracted as NSData,forKey:cacheKey,cost:extracted.count)
                    data = extracted
                } else {
                    data = nil
                }
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    guard let fontData = data else { pending.task.didFailWithError(URLError(.fileDoesNotExist)); return }
                    let mime = "font/ttf"
                    let headers = ["Content-Type":mime,"Cache-Control":"public, max-age=3600"]
                    let response: URLResponse = HTTPURLResponse(url:reqURL,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) ?? URLResponse(url:reqURL,mimeType:mime,expectedContentLength:fontData.count,textEncodingName:nil)
                    pending.task.didReceive(response)
                    pending.task.didReceive(fontData)
                    pending.task.didFinish()
                }
            }
            return
        }
        #endif

        if Self.hasPathTraversal(reqURL,rawRelative:rel) {
            activeTasks.remove(taskID)
            urlSchemeTask.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }

        let snapPrefs = prefs
        let snapDark = systemDark
        let snapAccent = accentHex
        let snapTitle = bookTitle
        let snapLabels = uiLabels
        let snapFrac = initialFraction
        let snapAnchor = initialAnchor
        let snapHighlights = initialHighlights
        let snapHighlightID = initialHighlightID
        let snapSafeTop = initialSafeTop
        let snapSafeBot = initialSafeBot
        let snapSafeLeft = initialSafeLeft
        let snapSafeRight = initialSafeRight
        let snapChrome = initialChromeVisible
        let snapBook = book
        let snapRoot = bookRoot

        DispatchQueue.global(qos:.userInitiated).async {
            let resolvedPair: (EPUBBook, EPUBArchiveIndex)?
            if let snapBook, let archive = try? EPUBArchiveIndex.cached(for:snapBook.sourceURL) {
                resolvedPair = (snapBook, archive)
            } else if let snapRoot,
                      let opened = try? EPUBParser.openBook(at:snapRoot),
                      let archive = try? EPUBArchiveIndex.cached(for:opened.sourceURL) {
                resolvedPair = (opened, archive)
            } else {
                resolvedPair = nil
            }

            guard let (resolvedBook, archive) = resolvedPair else {
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    pending.task.didFailWithError(URLError(.fileDoesNotExist))
                }
                return
            }

            if rel == EPUBBook.readerEntryPath || rel.isEmpty {
                let effectiveTitle = snapTitle.isEmpty ? resolvedBook.title : snapTitle
                let html = Self.buildReaderShellHTML(
                    book:resolvedBook,
                    archive:archive,
                    prefs:snapPrefs,
                    systemDark:snapDark,
                    accentHex:snapAccent,
                    bookTitle:effectiveTitle,
                    uiLabels:snapLabels,
                    initialFraction:snapFrac,
                    initialAnchor:snapAnchor,
                    initialSafeTop:snapSafeTop,
                    initialSafeBot:snapSafeBot,
                    initialSafeLeft:snapSafeLeft,
                    initialSafeRight:snapSafeRight,
                    initialChromeVisible:snapChrome,
                    initialHighlights:snapHighlights,
                    initialHighlightID:snapHighlightID
                )
                let payload = Data(html.utf8)
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    let headers = ["Content-Type":"text/html; charset=utf-8","Cache-Control":"no-store"]
                    let response = HTTPURLResponse(url:reqURL,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers)
                        ?? URLResponse(url:reqURL,mimeType:"text/html",expectedContentLength:payload.count,textEncodingName:"utf-8")
                    pending.task.didReceive(response)
                    pending.task.didReceive(payload)
                    pending.task.didFinish()
                }
                return
            }

            if rel.hasPrefix("__acdian_chapter__/") {
                let idxStr = String(rel.dropFirst("__acdian_chapter__/".count))
                guard let chIdx = Int(idxStr),
                      let payload = EPUBParser.chapterPayloadJSONData(book:resolvedBook,archive:archive,chapterIndex:chIdx) else {
                    DispatchQueue.main.async {
                        guard self.activeTasks.remove(taskID) != nil else { return }
                        pending.task.didFailWithError(URLError(.fileDoesNotExist))
                    }
                    return
                }
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    let headers = ["Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store"]
                    let response = HTTPURLResponse(url:reqURL,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers)
                        ?? URLResponse(url:reqURL,mimeType:"application/json",expectedContentLength:payload.count,textEncodingName:"utf-8")
                    pending.task.didReceive(response)
                    pending.task.didReceive(payload)
                    pending.task.didFinish()
                }
                return
            }

            let normalizedRel = EPUBParser.normalizePath(rel)
            guard !normalizedRel.isEmpty,
                  archive.contains(path:normalizedRel),
                  let rawData = archive.data(for:normalizedRel) else {
                DispatchQueue.main.async {
                    guard self.activeTasks.remove(taskID) != nil else { return }
                    pending.task.didFailWithError(URLError(.fileDoesNotExist))
                }
                return
            }

            let ext = (normalizedRel as NSString).pathExtension.lowercased()
            let mime = Self.mimeType(for:ext)
            DispatchQueue.main.async {
                guard self.activeTasks.remove(taskID) != nil else { return }
                let contentType = mime.hasPrefix("text/") ? "\(mime); charset=utf-8" : mime
                let headers = ["Content-Type":contentType,"Cache-Control":"public, max-age=3600"]
                let response = HTTPURLResponse(url:reqURL,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers)
                    ?? URLResponse(url:reqURL,mimeType:mime,expectedContentLength:rawData.count,textEncodingName:mime.hasPrefix("text/") ? "utf-8" : nil)
                pending.task.didReceive(response)
                pending.task.didReceive(rawData)
                pending.task.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        activeTasks.remove(ObjectIdentifier(urlSchemeTask as AnyObject))
    }

    func prefsJSON() -> String {
        let obj = Self.prefsDict(
            prefs:prefs,
            systemDark:systemDark,
            accentHex:accentHex,
            bookTitle:bookTitle,
            bookLang:book?.language ?? "",
            uiLabels:uiLabels,
            initialFraction:initialFraction,
            initialSafeTop:initialSafeTop,
            initialSafeBot:initialSafeBot,
            initialSafeLeft:initialSafeLeft,
            initialSafeRight:initialSafeRight,
            initialChromeVisible:initialChromeVisible
        )
        guard let data = try? JSONSerialization.data(withJSONObject:obj),
              let str = String(data:data,encoding:.utf8) else { return "{}" }
        return str
    }

    private static func prefsDict(
        prefs: EPUBPreferences,
        systemDark: Bool,
        accentHex: String,
        bookTitle: String,
        bookLang: String = "",
        uiLabels: [String:String],
        initialFraction: Double,
        initialSafeTop: Int,
        initialSafeBot: Int,
        initialSafeLeft: Int = 0,
        initialSafeRight: Int = 0,
        initialChromeVisible: Bool
    ) -> [String:Any] {
        let pal = prefs.theme.palette(systemDark:systemDark)
        return [
            "bg": pal.bg,
            "ink": pal.ink,
            "heading": pal.heading,
            "muted": pal.muted,
            "faint": pal.faint,
            "dark": pal.dark,
            "accent": accentHex,
            "font": prefs.font.cssStack,
            "latinFont": prefs.font.latinCssStack,
            "fontKey": prefs.font.rawValue,
            "bookLang": bookLang,
            "fontSize": Int(prefs.fontSize),
            "lineHeight": prefs.lineHeight,
            "letterSpacing": prefs.letterSpacing,
            "paragraphSpacing": prefs.paragraphSpacing,
            "margin": prefs.margin.horizontalPx,
            "verticalMargin": prefs.verticalMargin.horizontalPx,
            "layout": prefs.layout.rawValue,
            "animation": prefs.animation.rawValue,
            "justify": prefs.justify,
            "indent": prefs.firstLineIndent,
            "bold": prefs.boldText,
            "bookTitle": bookTitle,
            "ui": uiLabels,
            "initialFraction": initialFraction,
            "safeTop": initialSafeTop,
            "safeBot": initialSafeBot,
            "safeLeft": initialSafeLeft,
            "safeRight": initialSafeRight,
            "chromeVisible": initialChromeVisible
        ]
    }

    private static let cachedReaderCSS: String = loadReaderAsset("reader",ext:"css")
    private static let cachedReaderJS: String = loadReaderAsset("reader",ext:"js")
    private static func loadReaderAsset(_ name: String, ext: String) -> String {
        guard let url = Bundle.main.url(forResource:name,withExtension:ext,subdirectory:"epub") ?? Bundle.main.url(forResource:name,withExtension:ext),
              let text = try? String(contentsOf:url,encoding:.utf8) else { return "" }
        return text
    }

    private static func buildReaderShellHTML(
        book: EPUBBook,
        archive: EPUBArchiveIndex,
        prefs: EPUBPreferences,
        systemDark: Bool,
        accentHex: String,
        bookTitle: String,
        uiLabels: [String:String],
        initialFraction: Double,
        initialAnchor: SemanticAnchor?,
        initialSafeTop: Int,
        initialSafeBot: Int,
        initialSafeLeft: Int = 0,
        initialSafeRight: Int = 0,
        initialChromeVisible: Bool,
        initialHighlights: [EPUBHighlight] = [],
        initialHighlightID: String? = nil
    ) -> String {
        let pal = prefs.theme.palette(systemDark:systemDark)
        var initialObj = prefsDict(
            prefs:prefs,
            systemDark:systemDark,
            accentHex:accentHex,
            bookTitle:bookTitle,
            bookLang:book.language,
            uiLabels:uiLabels,
            initialFraction:initialFraction,
            initialSafeTop:initialSafeTop,
            initialSafeBot:initialSafeBot,
            initialSafeLeft:initialSafeLeft,
            initialSafeRight:initialSafeRight,
            initialChromeVisible:initialChromeVisible
        )

        let totalW = Double(max(1, book.totalByteWeight))
        let spineArray: [[String:Any]] = book.chapters.enumerated().map { idx, ch in
            let w = Double(max(1, ch.byteSize)) / totalW
            let sw = idx < book.spineWeights.count ? book.spineWeights[idx] : 0
            return [
                "index": ch.index,
                "href": ch.relativePath,
                "title": ch.title,
                "weight": w,
                "startWeight": sw,
                "byteSize": ch.byteSize
            ]
        }

        let centerIndex: Int
        if let hlID = initialHighlightID, !hlID.isEmpty,
           let hl = initialHighlights.first(where: { $0.id == hlID }) {
            if let href = hl.chapterHref, !href.isEmpty, let byHref = book.chapterIndex(forHref:href) {
                centerIndex = byHref
            } else {
                centerIndex = max(0, min(max(0, book.chapters.count - 1), hl.chapterIndex))
            }
        } else if let anchor = initialAnchor {
            if let byHref = book.chapterIndex(forHref:anchor.chapterHref) {
                centerIndex = byHref
            } else {
                centerIndex = max(0, min(max(0, book.chapters.count - 1), anchor.chapterIndex))
            }
        } else if initialFraction > 0 && !book.chapters.isEmpty {
            centerIndex = book.chapterAndFraction(for:initialFraction).chapterIndex
        } else {
            centerIndex = 0
        }

        var pathLookup: [String:Int] = [:]
        pathLookup.reserveCapacity(book.chapters.count)
        for ch in book.chapters {
            pathLookup[ch.relativePath.lowercased()] = ch.index
        }

        var initialChapters: [[String:Any]] = []
        if !book.chapters.isEmpty {
            let winStart = max(0, centerIndex - 1)
            let winEnd = min(book.chapters.count - 1, centerIndex + 1)
            for idx in winStart...winEnd {
                if let payload = EPUBParser.cachedChapterPayloadObject(book:book,archive:archive,chapterIndex:idx,pathToIndex:pathLookup) {
                    initialChapters.append(payload)
                }
            }
        }

        initialObj["bookID"] = book.bookID
        initialObj["spine"] = spineArray
        initialObj["initialWindow"] = [
            "centerIndex": centerIndex,
            "chapters": initialChapters
        ]
        initialObj["initialHighlights"] = initialHighlights.map { h -> [String:Any] in
            [
                "id": h.id,
                "chapterIndex": h.chapterIndex,
                "chapterTitle": h.chapterTitle,
                "chapterHref": h.chapterHref ?? "",
                "textAnchor": h.textAnchor ?? "",
                "pageNumber": h.pageNumber,
                "startOffset": h.startOffset,
                "endOffset": h.endOffset,
                "text": h.text,
                "note": h.note,
                "color": h.color.rawValue
            ]
        }
        if let hlID = initialHighlightID, !hlID.isEmpty {
            initialObj["initialHighlightID"] = hlID
        }
        if let anchor = initialAnchor {
            initialObj["initialAnchor"] = [
                "chapterHref": anchor.chapterHref,
                "chapterIndex": centerIndex,
                "cfi": anchor.cfi,
                "textOffset": anchor.textOffset,
                "quotePrefix": anchor.quotePrefix,
                "quoteExact": anchor.quoteExact,
                "chapterFraction": anchor.chapterFraction
            ]
        }

        let initialJSON: String
        if let data = try? JSONSerialization.data(withJSONObject:initialObj),
           let str = String(data:data,encoding:.utf8) {
            initialJSON = str.replacingOccurrences(of:"</",with:"<\\/")
        } else {
            initialJSON = "{}"
        }

        #if os(iOS)
        let fontFaceRules = EPUBFontLoader.shared.fontFaceCSS(for:prefs.font)
        let htmlClasses = fontFaceRules.isEmpty ? "ac-ios" : "ac-ios ac-font-loading"
        #else
        let fontFaceRules = ""
        let htmlClasses = ""
        #endif

        let htmlClass = htmlClasses.isEmpty ? "" : " class=\"\(htmlClasses)\""
        return """
        <!DOCTYPE html>
        <html\(htmlClass)>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover">
        <title>\(escapeHTMLText(bookTitle))</title>
        <style id="acdian-epub-fonts">\(fontFaceRules)</style>
        <style id="acdian-epub-style">
        :root {
          --ac-bg: \(pal.bg);
          --ac-ink: \(pal.ink);
          --ac-heading: \(pal.heading);
          --ac-muted: \(pal.muted);
          --ac-faint: \(pal.faint);
          --ac-accent: \(accentHex);
          --ac-font: \(prefs.font.cssStack);
          --ac-font-latin: \(prefs.font.latinCssStack);
          --ac-font-size: \(Int(prefs.fontSize))px;
          --ac-line-height: \(prefs.lineHeight);
          --ac-letter-spacing: \(prefs.letterSpacing)em;
          --ac-para-gap: \(prefs.paragraphSpacing)em;
          --ac-margin-x: \(prefs.margin.horizontalPx)px;
          --ac-indent: \(prefs.firstLineIndent ? "2em" : "0");
          --ac-align: \(prefs.justify ? "justify" : "left");
        }
        \(cachedReaderCSS)
        </style>
        </head>
        <body>
        <div id="ac-epub-viewport"><div id="ac-epub-frame"><div id="ac-epub-content" class="ac-flow"></div></div></div>
        <script>window.__ACDIAN_EPUB_INITIAL__ = \(initialJSON);</script>
        <script id="acdian-epub-bridge">
        \(cachedReaderJS)
        </script>
        </body>
        </html>
        """
    }

    private static func escapeHTMLText(_ raw: String) -> String {
        raw.replacingOccurrences(of:"&",with:"&amp;")
            .replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:">",with:"&gt;")
    }

    private static func mimeType(for ext: String) -> String {
        switch ext {
        case "css": return "text/css"
        case "js": return "application/javascript"
        case "json": return "application/json"
        case "html", "xhtml", "htm": return "text/html"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "ttf": return "font/ttf"
        case "ttc": return "font/collection"
        case "otf": return "font/otf"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        default: return "application/octet-stream"
        }
    }
}

struct BookOpeningShimmer: View {
    var palette: EPUBThemePalette? = nil
    var bookTitle: String = ""
    @Environment(\.colorScheme) private var colorScheme
    @State private var breathe = false

    private static func colorFromHex(_ hex: String) -> Color? {
        var s = hex.trimmingCharacters(in:.whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let val = UInt32(s,radix:16) else { return nil }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return Color(red:r,green:g,blue:b)
    }

    var body: some View {
        let bgColor = palette.flatMap { Self.colorFromHex($0.bg) } ?? Color.canvas
        let inkColor = palette.flatMap { Self.colorFromHex($0.ink) } ?? Color.ink
        let isDark = palette?.dark ?? (colorScheme == .dark)
        ZStack {
            bgColor.ignoresSafeArea()
            PaperSurface()
                .opacity(palette == nil ? 1 : (isDark ? 0.34 : 0.42))
            VStack(spacing:16) {
                HStack(spacing:6) {
                    ACCropMark(size:7,color:inkColor,opacity:0.48)
                    Text("EX LIBRIS")
                        .font(ACFont.tech(9.5,weight:.bold))
                        .tracking(1.8)
                        .foregroundStyle(inkColor.opacity(0.54))
                }
                ACCollageCutout(kind:.bookplate,height:120,shadow:true,animateEntry:true)
                if !bookTitle.isEmpty {
                    Text(bookTitle)
                        .font(.editorial(21,weight:.bold))
                        .foregroundStyle(inkColor)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal,8)
                }
                ACBrushUnderlineView(height:6,animatedDraw:true,seed:0x6B29E41F)
                    .frame(width:152)
                HStack(spacing:8) {
                    ZStack {
                        ACCropMark(size:11,color:inkColor,opacity:0.72)
                            .rotationEffect(.degrees(breathe ? 180 : 0))
                        Rectangle()
                            .fill(Color.acPink)
                            .frame(width:3.5,height:3.5)
                            .scaleEffect(breathe ? 1.15 : 0.65)
                    }
                    .frame(width:11,height:11)
                    Text("OPENING FOLIO")
                        .font(ACFont.tech(10,weight:.bold))
                        .tracking(1.6)
                        .foregroundStyle(inkColor.opacity(breathe ? 0.78 : 0.42))
                }
                .padding(.top,2)
            }
            .padding(.horizontal,34)
            .padding(.vertical,30)
            .frame(maxWidth:336)
            .overlay(Rectangle().strokeBorder(inkColor.opacity(0.22),lineWidth:1))
            .overlay(alignment:.topLeading) { ACCropMark(size:10,color:inkColor,opacity:0.55).padding(8) }
            .overlay(alignment:.topTrailing) { ACCropMark(size:10,color:inkColor,opacity:0.55).padding(8) }
            .overlay(alignment:.bottomLeading) { ACCropMark(size:10,color:inkColor,opacity:0.55).padding(8) }
            .overlay(alignment:.bottomTrailing) { ACCropMark(size:10,color:inkColor,opacity:0.55).padding(8) }
            .padding(24)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .environment(\.colorScheme,isDark ? .dark : .light)
        .onAppear {
            withAnimation(.easeInOut(duration:1.1).repeatForever(autoreverses:true)) {
                breathe = true
            }
        }
    }
}

struct EPUBRibbonSwallowtail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = min(2.2, rect.width * 0.25)
        p.move(to:CGPoint(x:rect.minX + r,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.maxX - r,y:rect.minY))
        p.addQuadCurve(to:CGPoint(x:rect.maxX,y:rect.minY + r),control:CGPoint(x:rect.maxX,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.maxX,y:rect.maxY))
        p.addLine(to:CGPoint(x:rect.midX,y:rect.maxY - rect.height * 0.28))
        p.addLine(to:CGPoint(x:rect.minX,y:rect.maxY))
        p.addLine(to:CGPoint(x:rect.minX,y:rect.minY + r))
        p.addQuadCurve(to:CGPoint(x:rect.minX + r,y:rect.minY),control:CGPoint(x:rect.minX,y:rect.minY))
        p.closeSubpath()
        return p
    }
}

struct EPUBBookmarkRibbonScrubber: View {
    @Binding var value: Double
    let pageNumber: Int
    let pageCount: Int
    let accent: Color
    let inkColor: Color
    let isDark: Bool
    var trackWidth: CGFloat = 104
    var showPercentage: Bool = true
    var tooltipAbove: Bool = false
    @State private var dragging = false
    @State private var hovering = false

    var body: some View {
        let clamped = min(1,max(0,value))
        let active = dragging || hovering
        let ticketBg = isDark ? ACPalette.rawCotton : ACPalette.pureCarbon
        let ticketFg = isDark ? ACPalette.pureCarbon : ACPalette.rawCotton
        return HStack(spacing:9) {
            GeometryReader { geo in
                let w = max(1,geo.size.width)
                let thumbW: CGFloat = 9
                let travel = max(1,w - thumbW)
                let x = travel * CGFloat(clamped)
                ZStack(alignment:.leading) {
                    Rectangle()
                        .fill(inkColor.opacity(isDark ? 0.28 : 0.24))
                        .frame(height:1.5)

                    Rectangle()
                        .fill(accent)
                        .frame(width:max(2,x + thumbW * 0.5),height:2)

                    EPUBRibbonSwallowtail()
                        .fill(accent)
                        .overlay(
                            EPUBRibbonSwallowtail()
                                .stroke(ACPalette.pureCarbon.opacity(isDark ? 0.45 : 0.65),lineWidth:0.75)
                        )
                        .frame(width:thumbW,height:active ? 15 : 13)
                        .shadow(color:.black.opacity(active ? 0.36 : 0.20),radius:0,x:1.5,y:1.5)
                        .offset(x:x,y:0)
                        .animation(ACPaperMotion.ticketTug,value:active)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance:0)
                        .onChanged { g in
                            dragging = true
                            let next = min(1,max(0,Double((g.location.x - thumbW * 0.5) / travel)))
                            value = next
                        }
                        .onEnded { _ in
                            dragging = false
                        }
                )
            }
            .frame(width:trackWidth,height:24)
            .onHover { hovering = $0 }
            .overlay(alignment:tooltipAbove ? .top : .bottom) {
                if dragging && pageCount > 1 {
                    Text("\(pageNumber) / \(pageCount)")
                        .font(ACFont.tech(10,weight:.bold))
                        .tracking(0.7)
                        .monospacedDigit()
                        .foregroundStyle(ticketFg)
                        .fixedSize()
                        .padding(.horizontal,7)
                        .padding(.vertical,3.5)
                        .background {
                            ZStack {
                                Rectangle().fill(ticketBg)
                                ACWornInkOverlay(seed:0x91B2C3D4,opacity:0.12)
                            }
                        }
                        .overlay(alignment:.top) {
                            Rectangle().fill(accent).frame(height:1.5)
                        }
                        .background {
                            Rectangle()
                                .fill(accent)
                                .offset(x:2.5,y:2.5)
                        }
                        .offset(y:tooltipAbove ? -30 : 28)
                        .transition(.opacity)
                }
            }

            if showPercentage {
                Text("\(Int((clamped * 100).rounded()))%")
                    .font(ACFont.tech(10.5,weight:.bold))
                    .monospacedDigit()
                    .foregroundStyle(inkColor)
                    .frame(minWidth:32,alignment:.trailing)
            }
        }
    }
}

#if os(macOS)
final class EPUBHostView: NSView {
    let webView: WKWebView
    let curlView: EPUBPageCurlView
    var onKeyTurn: ((Int, Bool) -> Void)?
    var onEscape: (() -> Bool)?
    var onWindowBoundsChange: (() -> Void)?
    private var keyMonitor: Any?
    private var resizeObserver: NSObjectProtocol?

    init(configuration: WKWebViewConfiguration) {
        self.webView = WKWebView(frame:.zero,configuration:configuration)
        self.curlView = EPUBPageCurlView(frame:.zero)
        super.init(frame:.zero)
        webView.setValue(false,forKey:"drawsBackground")
        webView.autoresizingMask = [.width,.height]
        curlView.autoresizingMask = [.width,.height]
        addSubview(webView)
        addSubview(curlView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
            self.resizeObserver = nil
        }
        guard let window else { return }
        resizeObserver = NotificationCenter.default.addObserver(
            forName:NSWindow.willStartLiveResizeNotification,
            object:window,
            queue:.main
        ) { [weak self] _ in
            self?.onWindowBoundsChange?()
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, let win = self.window, win.isKeyWindow, win.attachedSheet == nil else { return event }
            if event.modifierFlags.intersection([.command,.control,.option]).isEmpty == false { return event }
            let code = event.keyCode
            if code == 53 {
                if self.onEscape?() == true { return nil }
                return event
            }
            if win.firstResponder is NSTextView { return event }
            let shift = event.modifierFlags.contains(.shift)
            if code == 124 || code == 121 || (code == 49 && !shift) {
                self.onKeyTurn?(1,event.isARepeat)
                return nil
            }
            if code == 123 || code == 116 || (code == 49 && shift) {
                self.onKeyTurn?(-1,event.isARepeat)
                return nil
            }
            return event
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = abs(newSize.width - frame.size.width) > 1 || abs(newSize.height - frame.size.height) > 1
        super.setFrameSize(newSize)
        if changed {
            onWindowBoundsChange?()
        }
    }

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
    }

    override func layout() {
        super.layout()
        webView.frame = bounds
        curlView.frame = bounds
    }
}

struct EPUBWebView: NSViewRepresentable {
    let book: EPUBBook
    let initialAnchor: SemanticAnchor?
    let initialFraction: Double
    let jumpSignal: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)
    let searchJumpSignal: (id: Int, chapterIndex: Int, matchQuote: String, matchPrefix: String, textOffset: Int)
    let turnSignal: (id: Int, delta: Int)
    let highlightsJSON: String
    let uiLabels: [String:String]
    let titleCenterY: CGFloat
    let prefs: EPUBPreferences
    let systemDark: Bool
    let accentHex: String
    let onMetrics: (Int, Int, Int, Double, SemanticAnchor?, Bool) -> Void
    let onChromeHover: (Bool) -> Void
    let onHighlightAdd: (String?, String, String, Int, Int, Int, String, Int, String, EPUBHighlightColor, String) -> Void
    let onHighlightUpdate: (String, EPUBHighlightColor, String) -> Void
    let onHighlightDelete: (String) -> Void
    let onHighlightCopyLink: (String) -> Void
    let onOpenNotes: () -> Void
    let onEscape: () -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(parent:self) }

    func makeNSView(context: Context) -> EPUBHostView {
        let config = WKWebViewConfiguration()
        let handler = EPUBSchemeHandler()
        handler.book = book
        handler.bookRoot = book.sourceURL
        handler.prefs = prefs
        handler.systemDark = systemDark
        handler.accentHex = accentHex
        handler.bookTitle = book.title
        handler.uiLabels = uiLabels
        handler.initialAnchor = initialAnchor
        handler.initialFraction = initialFraction
        context.coordinator.schemeHandler = handler
        config.setURLSchemeHandler(handler,forURLScheme:"acdian-epub")
        config.userContentController.add(WeakScriptMessageHandler(context.coordinator),name:"acdianEpub")
        let host = EPUBHostView(configuration:config)
        host.webView.navigationDelegate = context.coordinator
        host.onKeyTurn = { [weak coord = context.coordinator] delta, isRepeat in
            coord?.handleKeyTurn(delta:delta,isRepeat:isRepeat)
        }
        host.onEscape = { [weak coord = context.coordinator] in
            coord?.parent.onEscape() ?? false
        }
        host.onWindowBoundsChange = { [weak coord = context.coordinator] in
            coord?.cancelActiveCurl()
        }
        context.coordinator.webView = host.webView
        context.coordinator.curlView = host.curlView
        context.coordinator.loadBookIfNeeded(book:book,initialJump:jumpSignal)
        return host
    }

    func updateNSView(_ host: EPUBHostView, context: Context) {
        let c = context.coordinator
        c.parent = self
        c.schemeHandler?.book = book
        c.schemeHandler?.bookRoot = book.sourceURL
        c.schemeHandler?.prefs = prefs
        c.schemeHandler?.systemDark = systemDark
        c.schemeHandler?.accentHex = accentHex
        c.schemeHandler?.bookTitle = book.title
        c.schemeHandler?.uiLabels = uiLabels
        let loaded = c.loadBookIfNeeded(book:book,initialJump:jumpSignal)
        if !loaded {
            if c.lastPrefs != prefs || c.lastSystemDark != systemDark || c.lastAccent != accentHex || c.lastUILabels != uiLabels {
                c.lastPrefs = prefs
                c.lastSystemDark = systemDark
                c.lastAccent = accentHex
                c.lastUILabels = uiLabels
                c.invalidatePrecache()
                if let json = c.schemeHandler?.prefsJSON() {
                    host.webView.evaluateJavaScript("window.acdianEpubApplyPrefs && window.acdianEpubApplyPrefs(\(json))")
                }
            }
            if c.lastHighlightsJSON != highlightsJSON {
                c.lastHighlightsJSON = highlightsJSON
                c.invalidatePrecache()
                c.pushHighlights(highlightsJSON)
            }
            if abs(c.lastTitleCenterY - titleCenterY) > 0.5 {
                c.lastTitleCenterY = titleCenterY
                c.pushTitleCenterY(titleCenterY)
            }
            if c.lastJumpID != jumpSignal.id {
                c.lastJumpID = jumpSignal.id
                if c.isReady {
                    c.applyJump(jumpSignal)
                } else {
                    c.pendingJumpAfterReady = jumpSignal
                }
            }
            if c.lastSearchJumpID != searchJumpSignal.id {
                c.lastSearchJumpID = searchJumpSignal.id
                if c.isReady {
                    c.applySearchJump(searchJumpSignal)
                } else {
                    c.pendingSearchJumpAfterReady = searchJumpSignal
                }
            }
            if c.lastTurnID != turnSignal.id {
                c.lastTurnID = turnSignal.id
                if turnSignal.delta != 0 {
                    host.webView.evaluateJavaScript("window.acdianEpubTurn && window.acdianEpubTurn(\(turnSignal.delta))")
                }
            }
        }
    }

    static func dismantleNSView(_ host: EPUBHostView, coordinator: Coordinator) {
        coordinator.cancelActiveCurl()
        coordinator.removeObservers()
        host.curlView.hideAndRelease()
        host.webView.configuration.userContentController.removeScriptMessageHandler(forName:"acdianEpub")
        host.webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: EPUBWebView
        weak var webView: WKWebView?
        weak var curlView: EPUBPageCurlView?
        var schemeHandler: EPUBSchemeHandler?
        var loadedBookKey: String?
        var pendingJumpAfterReady: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)?
        var pendingSearchJumpAfterReady: (id: Int, chapterIndex: Int, matchQuote: String, matchPrefix: String, textOffset: Int)?
        var lastPrefs: EPUBPreferences
        var lastSystemDark: Bool
        var lastAccent: String
        var lastUILabels: [String:String]
        var lastHighlightsJSON: String
        var lastTitleCenterY: CGFloat
        var lastJumpID: Int
        var lastSearchJumpID: Int
        var lastTurnID: Int

        var isReady = false
        private var curlSessionID = 0
        private var activeJSSessionId: Int?
        private var lastReportedPage = 0
        private var latestAnchor: SemanticAnchor?
        private var latestFraction: Double?
        private var lastHotCenter = -1
        private var cachedCurTex: (page: Int, size: CGSize, tex: MTLTexture)?
        private var precacheWork: DispatchWorkItem?
        private let precacheQueue = DispatchQueue(label:"acdian.epub.precache",qos:.utility)
        private let hotTierQueue = DispatchQueue(label:"acdian.epub.hottier",qos:.utility)
        private var snapshotWatchdog: DispatchWorkItem?
        private var dragReady = false
        private var dragLatestProgress: Float?
        private var dragLatestAngle: Float = -0.10
        private var dragPendingEnd: (commit: Bool, forward: Bool, origin: Int, target: Int, jsSessionId: Int?)?
        private var resignObserver: NSObjectProtocol?

        init(parent: EPUBWebView) {
            self.parent = parent
            self.lastPrefs = parent.prefs
            self.lastSystemDark = parent.systemDark
            self.lastAccent = parent.accentHex
            self.lastUILabels = parent.uiLabels
            self.lastHighlightsJSON = parent.highlightsJSON
            self.lastTitleCenterY = parent.titleCenterY
            self.lastJumpID = parent.jumpSignal.id
            self.lastSearchJumpID = parent.searchJumpSignal.id
            self.lastTurnID = parent.turnSignal.id
            super.init()
            self.resignObserver = NotificationCenter.default.addObserver(
                forName:NSApplication.willResignActiveNotification,
                object:nil,
                queue:.main
            ) { [weak self] _ in
                self?.cancelActiveCurl()
            }
        }

        deinit {
            removeObservers()
        }

        func removeObservers() {
            if let resignObserver {
                NotificationCenter.default.removeObserver(resignObserver)
                self.resignObserver = nil
            }
        }

        func invalidatePrecache() {
            precacheWork?.cancel()
            precacheWork = nil
            cachedCurTex = nil
        }

        func schedulePrecache(forPage page: Int? = nil) {
            precacheWork?.cancel()
            guard isReady, parent.prefs.animation == .curl, parent.prefs.layout != .scroll else { return }
            let targetPage = page ?? lastReportedPage
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isReady, self.parent.prefs.animation == .curl,
                      self.curlView?.isHidden == true,
                      let webView = self.webView, let curlView = self.curlView, curlView.isReady else { return }
                let snapSize = webView.bounds.size
                guard snapSize.width > 10, snapSize.height > 10 else { return }
                let cfg = WKSnapshotConfiguration()
                cfg.afterScreenUpdates = false
                webView.takeSnapshot(with:cfg) { [weak self, weak curlView] img, _ in
                    guard let self, let curlView, self.lastReportedPage == targetPage,
                          self.curlView?.isHidden == true, let img else { return }
                    self.precacheQueue.async { [weak self, weak curlView] in
                        guard let curlView, let tex = curlView.makeTexture(from:img) else { return }
                        DispatchQueue.main.async { [weak self] in
                            guard let self, self.lastReportedPage == targetPage,
                                  self.curlView?.isHidden == true else { return }
                            self.cachedCurTex = (targetPage, snapSize, tex)
                        }
                    }
                }
            }
            precacheWork = work
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.04,execute:work)
        }

        func cancelActiveCurl() {
            snapshotWatchdog?.cancel()
            snapshotWatchdog = nil
            activeJSSessionId = nil
            curlSessionID += 1
            dragReady = false
            dragPendingEnd = nil
            curlView?.hideAndRelease()
            webView?.evaluateJavaScript("window.acdianEpubCancelFlip && window.acdianEpubCancelFlip()")
        }

        private func armSnapshotWatchdog(sid: Int, finishTarget: Int, jsSessionId: Int?) {
            snapshotWatchdog?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.curlSessionID == sid else { return }
                self.snapshotWatchdog = nil
                self.activeJSSessionId = nil
                self.curlSessionID += 1
                self.dragReady = false
                self.dragPendingEnd = nil
                self.curlView?.hideAndRelease()
                self.finishJS(target:finishTarget,report:true,jsSessionId:jsSessionId)
                self.schedulePrecache()
            }
            snapshotWatchdog = item
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.50,execute:item)
        }

        private func clearSnapshotWatchdog() {
            snapshotWatchdog?.cancel()
            snapshotWatchdog = nil
        }

        private func finishJS(target: Int, report: Bool, jsSessionId: Int?) {
            if let active = activeJSSessionId, jsSessionId == nil || jsSessionId == active {
                activeJSSessionId = nil
            }
            if let jsSessionId {
                webView?.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), \(report ? "true" : "false"), \(jsSessionId))")
            } else {
                webView?.evaluateJavaScript("window.acdianEpubFinishCurl && window.acdianEpubFinishCurl(\(target), \(report ? "true" : "false"))")
            }
        }

        @discardableResult
        func loadBookIfNeeded(book: EPUBBook, initialJump: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)) -> Bool {
            let key = "\(book.bookID)|\(book.sourceURL.path)"
            if loadedBookKey == key { return false }
            loadedBookKey = key
            isReady = false
            lastHotCenter = -1
            latestAnchor = nil
            latestFraction = nil
            invalidatePrecache()
            pendingJumpAfterReady = (initialJump.elementID != nil || initialJump.highlightID != nil) ? initialJump : nil
            pendingSearchJumpAfterReady = nil
            schemeHandler?.initialAnchor = parent.initialAnchor
            schemeHandler?.initialFraction = parent.initialFraction
            lastPrefs = parent.prefs
            lastSystemDark = parent.systemDark
            lastAccent = parent.accentHex
            lastUILabels = parent.uiLabels
            lastHighlightsJSON = parent.highlightsJSON
            lastTitleCenterY = parent.titleCenterY
            lastJumpID = initialJump.id
            lastSearchJumpID = parent.searchJumpSignal.id
            lastTurnID = parent.turnSignal.id
            curlView?.hideAndRelease()
            if let url = URL(string:"acdian-epub://book/\(EPUBBook.readerEntryPath)") {
                webView?.load(URLRequest(url:url))
            }
            return true
        }

        func pushHighlights(_ json: String) {
            webView?.evaluateJavaScript("window.acdianEpubSetHighlights && window.acdianEpubSetHighlights(\(json))")
        }

        func pushTitleCenterY(_ y: CGFloat) {
            webView?.evaluateJavaScript("window.acdianEpubSetTitleCenterY && window.acdianEpubSetTitleCenterY(\(Double(y)))")
        }

        func applyJump(_ jump: (id: Int, elementID: String?, fraction: Double?, highlightID: String?)) {
            if let hlID = jump.highlightID, !hlID.isEmpty {
                let escaped = Self.jsEscape(hlID)
                webView?.evaluateJavaScript("window.acdianEpubJumpHighlight && window.acdianEpubJumpHighlight('\(escaped)')")
            } else if let elID = jump.elementID, !elID.isEmpty {
                let escaped = Self.jsEscape(elID)
                webView?.evaluateJavaScript("window.acdianEpubJumpElement && window.acdianEpubJumpElement('\(escaped)')")
            } else if let frac = jump.fraction {
                webView?.evaluateJavaScript("window.acdianEpubJumpFraction && window.acdianEpubJumpFraction(\(frac))")
            }
        }

        func applySearchJump(_ signal: (id: Int, chapterIndex: Int, matchQuote: String, matchPrefix: String, textOffset: Int)) {
            let quote = Self.jsEscape(signal.matchQuote)
            let prefix = Self.jsEscape(signal.matchPrefix)
            webView?.evaluateJavaScript("window.acdianEpubJumpSearchHit && window.acdianEpubJumpSearchHit(\(signal.chapterIndex), '\(quote)', '\(prefix)', \(signal.textOffset))")
        }

        private static func jsEscape(_ raw: String) -> String {
            raw.replacingOccurrences(of:"\\",with:"\\\\")
                .replacingOccurrences(of:"'",with:"\\'")
                .replacingOccurrences(of:"\n",with:"\\n")
                .replacingOccurrences(of:"\r",with:"\\r")
        }

        private func updateHotChaptersAround(_ centerIndex: Int) {
            guard centerIndex != lastHotCenter else { return }
            lastHotCenter = centerIndex
            let book = parent.book
            guard !book.chapters.isEmpty else { return }
            let start = max(0, centerIndex - 1)
            let end = min(book.chapters.count - 1, centerIndex + 1)
            let keepIndices = Set(start...end)
            hotTierQueue.async {
                guard let archive = try? EPUBArchiveIndex.cached(for:book.sourceURL) else { return }
                for idx in start...end {
                    let ch = book.chapters[idx]
                    if let data = archive.data(for:ch.relativePath) {
                        let plain = HTMLTextExtractor.plainText(from:data)
                        TieredSearchEngine.shared.updateHotChapter(
                            bookID:book.bookID,
                            chapterIndex:idx,
                            chapterHref:ch.relativePath,
                            chapterTitle:ch.title,
                            plainText:plain
                        )
                    }
                }
                TieredSearchEngine.shared.evictHotChapters(bookID:book.bookID,keeping:keepIndices)
            }
        }

        func handleKeyTurn(delta: Int, isRepeat: Bool) {
            let curlActive = !(curlView?.isHidden ?? true)
            let instant = isRepeat || curlActive
            if instant {
                clearSnapshotWatchdog()
                activeJSSessionId = nil
                curlSessionID += 1
                curlView?.hideAndRelease()
            }
            webView?.evaluateJavaScript("window.acdianEpubTurn && window.acdianEpubTurn(\(delta), \(instant ? "true" : "false"))")
        }

        private static func paperRGB(hex: String) -> SIMD3<Float> {
            var s = hex.trimmingCharacters(in:.whitespacesAndNewlines)
            if s.hasPrefix("#") { s.removeFirst() }
            guard s.count == 6, let val = UInt32(s,radix:16) else { return SIMD3<Float>(1, 1, 1) }
            let r = Float((val >> 16) & 0xFF) / 255.0
            let g = Float((val >> 8) & 0xFF) / 255.0
            let b = Float(val & 0xFF) / 255.0
            return SIMD3<Float>(r,g,b)
        }

        private var currentPaperRGB: SIMD3<Float> {
            Self.paperRGB(hex:parent.prefs.theme.palette(systemDark:parent.systemDark).bg)
        }

        private func handleCurlTurn(forward: Bool, target: Int, isSpread: Bool, isDark: Bool, jsSessionId: Int?) {
            guard let webView, let curlView, curlView.isReady, curlView.isHidden else {
                clearSnapshotWatchdog()
                activeJSSessionId = nil
                curlSessionID += 1
                curlView?.hideAndRelease()
                finishJS(target:target,report:true,jsSessionId:jsSessionId)
                schedulePrecache()
                return
            }
            invalidatePrecache()
            activeJSSessionId = jsSessionId
            curlSessionID += 1
            let sid = curlSessionID
            let paperRGB = currentPaperRGB
            armSnapshotWatchdog(sid:sid,finishTarget:target,jsSessionId:jsSessionId)

            let startCurlWithFront: (MTLTexture) -> Void = { [weak self, weak curlView] curTex in
                guard let self, let curlView, self.curlSessionID == sid else { return }
                curlView.prepare(front:curTex,back:curTex,initialProgress:0,angle:0,isSpread:isSpread,isDark:isDark,paperColor:paperRGB)
                webView.evaluateJavaScript("window.acdianEpubPreviewSpread && window.acdianEpubPreviewSpread(\(target))") { [weak self, weak curlView] _, _ in
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.018) { [weak self, weak curlView] in
                        guard let self, let curlView, self.curlSessionID == sid else { return }
                        webView.takeSnapshot(with:nil) { [weak self, weak curlView] destImg, _ in
                            guard let self, let curlView, self.curlSessionID == sid else { return }
                            guard let destImg else {
                                self.clearSnapshotWatchdog()
                                curlView.hideAndRelease()
                                self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                                self.schedulePrecache()
                                return
                            }
                            self.precacheQueue.async { [weak self, weak curlView] in
                                guard let curlView else { return }
                                let destTex = curlView.makeTexture(from:destImg)
                                DispatchQueue.main.async { [weak self, weak curlView] in
                                    guard let self, let curlView, self.curlSessionID == sid else { return }
                                    self.clearSnapshotWatchdog()
                                    guard let destTex else {
                                        curlView.hideAndRelease()
                                        self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                                        self.schedulePrecache()
                                        return
                                    }
                                    let front = forward ? curTex : destTex
                                    let back = forward ? destTex : curTex
                                    let startP: Float = forward ? 0.0 : 1.0
                                    let endP: Float = forward ? 1.0 : 0.0
                                    let angle: Float = forward ? -0.11 : 0.09
                                    curlView.prepare(front:front,back:back,initialProgress:startP,angle:angle,isSpread:isSpread,isDark:isDark,paperColor:paperRGB)
                                    curlView.animate(to:endP,duration:0.42) { [weak self] in
                                        guard let self, self.curlSessionID == sid else { return }
                                        curlView.hideAndRelease()
                                        self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                                        self.schedulePrecache()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if let cached = cachedCurTex,
               cached.page == lastReportedPage,
               abs(cached.size.width - webView.bounds.size.width) < 1,
               abs(cached.size.height - webView.bounds.size.height) < 1 {
                cachedCurTex = nil
                startCurlWithFront(cached.tex)
                return
            }

            webView.takeSnapshot(with:nil) { [weak self, weak curlView] curImg, _ in
                guard let self, let curlView, self.curlSessionID == sid else { return }
                guard let curImg else {
                    self.clearSnapshotWatchdog()
                    curlView.hideAndRelease()
                    self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                    self.schedulePrecache()
                    return
                }
                self.precacheQueue.async { [weak self, weak curlView] in
                    guard let curlView else { return }
                    let curTex = curlView.makeTexture(from:curImg)
                    DispatchQueue.main.async { [weak self, weak curlView] in
                        guard let self, let curlView, self.curlSessionID == sid else { return }
                        guard let curTex else {
                            self.clearSnapshotWatchdog()
                            curlView.hideAndRelease()
                            self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                            self.schedulePrecache()
                            return
                        }
                        startCurlWithFront(curTex)
                    }
                }
            }
        }

        private func handleCurlDragStart(forward: Bool, origin: Int, target: Int, isSpread: Bool, isDark: Bool, jsSessionId: Int?) {
            guard let webView, let curlView, curlView.isReady else {
                finishJS(target:target,report:true,jsSessionId:jsSessionId)
                schedulePrecache()
                return
            }
            if !curlView.isHidden {
                clearSnapshotWatchdog()
                activeJSSessionId = nil
                curlView.hideAndRelease()
                curlSessionID += 1
                finishJS(target:target,report:true,jsSessionId:jsSessionId)
                schedulePrecache()
                return
            }
            activeJSSessionId = jsSessionId
            curlSessionID += 1
            let sid = curlSessionID
            let paperRGB = currentPaperRGB
            dragReady = false
            dragLatestProgress = forward ? 0.0 : 1.0
            dragLatestAngle = forward ? -0.10 : 0.08
            dragPendingEnd = nil
            armSnapshotWatchdog(sid:sid,finishTarget:target,jsSessionId:jsSessionId)

            let startDragWithFront: (MTLTexture) -> Void = { [weak self, weak curlView] curTex in
                guard let self, let curlView, self.curlSessionID == sid else { return }
                curlView.prepare(front:curTex,back:curTex,initialProgress:0,angle:0,isSpread:isSpread,isDark:isDark,paperColor:paperRGB)
                webView.evaluateJavaScript("window.acdianEpubPreviewSpread && window.acdianEpubPreviewSpread(\(target))") { [weak self, weak curlView] _, _ in
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.018) { [weak self, weak curlView] in
                        guard let self, let curlView, self.curlSessionID == sid else { return }
                        webView.takeSnapshot(with:nil) { [weak self, weak curlView] destImg, _ in
                            guard let self, let curlView, self.curlSessionID == sid else { return }
                            guard let destImg else {
                                self.clearSnapshotWatchdog()
                                curlView.hideAndRelease()
                                let fallbackCommit = self.dragPendingEnd?.commit ?? false
                                self.dragPendingEnd = nil
                                self.finishJS(target:fallbackCommit ? target : origin,report:fallbackCommit,jsSessionId:jsSessionId)
                                self.schedulePrecache()
                                return
                            }
                            self.precacheQueue.async { [weak self, weak curlView] in
                                guard let curlView else { return }
                                let destTex = curlView.makeTexture(from:destImg)
                                DispatchQueue.main.async { [weak self, weak curlView] in
                                    guard let self, let curlView, self.curlSessionID == sid else { return }
                                    self.clearSnapshotWatchdog()
                                    guard let destTex else {
                                        curlView.hideAndRelease()
                                        let fallbackCommit = self.dragPendingEnd?.commit ?? false
                                        self.dragPendingEnd = nil
                                        self.finishJS(target:fallbackCommit ? target : origin,report:fallbackCommit,jsSessionId:jsSessionId)
                                        self.schedulePrecache()
                                        return
                                    }
                                    let front = forward ? curTex : destTex
                                    let back = forward ? destTex : curTex
                                    let initP = self.dragLatestProgress ?? (forward ? 0.0 : 1.0)
                                    curlView.prepare(front:front,back:back,initialProgress:initP,angle:self.dragLatestAngle,isSpread:isSpread,isDark:isDark,paperColor:paperRGB)
                                    self.dragReady = true
                                    if let pending = self.dragPendingEnd {
                                        self.dragPendingEnd = nil
                                        self.finishCurlDrag(commit:pending.commit,forward:pending.forward,origin:pending.origin,target:pending.target,sid:sid,jsSessionId:pending.jsSessionId ?? jsSessionId)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if let cached = cachedCurTex,
               cached.page == lastReportedPage,
               abs(cached.size.width - webView.bounds.size.width) < 1,
               abs(cached.size.height - webView.bounds.size.height) < 1 {
                cachedCurTex = nil
                startDragWithFront(cached.tex)
                return
            }

            webView.takeSnapshot(with:nil) { [weak self, weak curlView] curImg, _ in
                guard let self, let curlView, self.curlSessionID == sid else { return }
                guard let curImg else {
                    self.clearSnapshotWatchdog()
                    curlView.hideAndRelease()
                    let fallbackCommit = self.dragPendingEnd?.commit ?? false
                    self.dragPendingEnd = nil
                    self.finishJS(target:fallbackCommit ? target : origin,report:fallbackCommit,jsSessionId:jsSessionId)
                    self.schedulePrecache()
                    return
                }
                self.precacheQueue.async { [weak self, weak curlView] in
                    guard let curlView else { return }
                    let curTex = curlView.makeTexture(from:curImg)
                    DispatchQueue.main.async { [weak self, weak curlView] in
                        guard let self, let curlView, self.curlSessionID == sid else { return }
                        guard let curTex else {
                            self.clearSnapshotWatchdog()
                            curlView.hideAndRelease()
                            let fallbackCommit = self.dragPendingEnd?.commit ?? false
                            self.dragPendingEnd = nil
                            self.finishJS(target:fallbackCommit ? target : origin,report:fallbackCommit,jsSessionId:jsSessionId)
                            self.schedulePrecache()
                            return
                        }
                        startDragWithFront(curTex)
                    }
                }
            }
        }

        private func finishCurlDrag(commit: Bool, forward: Bool, origin: Int, target: Int, sid: Int, jsSessionId: Int?) {
            guard webView != nil, let curlView else { return }
            let endP: Float = commit ? (forward ? 1.0 : 0.0) : (forward ? 0.0 : 1.0)
            let curP = dragLatestProgress ?? (forward ? 0.0 : 1.0)
            let dur = max(0.14, Double(abs(endP - curP)) * 0.40)
            curlView.animate(to:endP,duration:dur) { [weak self] in
                guard let self, self.curlSessionID == sid else { return }
                if commit {
                    curlView.hideAndRelease()
                    self.finishJS(target:target,report:true,jsSessionId:jsSessionId)
                    self.schedulePrecache()
                } else {
                    self.finishJS(target:origin,report:false,jsSessionId:jsSessionId)
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.016) { [weak self] in
                        guard let self, self.curlSessionID == sid else { return }
                        curlView.hideAndRelease()
                        self.schedulePrecache()
                    }
                }
            }
        }

        private static func parseSemanticAnchor(from dict: [String:Any]?) -> SemanticAnchor? {
            guard let dict else { return nil }
            let href = dict["chapterHref"] as? String ?? ""
            let chIdx = dict["chapterIndex"] as? Int ?? 0
            let cfi = dict["cfi"] as? String ?? ""
            let off = dict["textOffset"] as? Int ?? 0
            let qPre = dict["quotePrefix"] as? String ?? ""
            let qExact = dict["quoteExact"] as? String ?? ""
            let chFrac = dict["chapterFraction"] as? Double ?? 0
            return SemanticAnchor(
                chapterHref:href,
                chapterIndex:chIdx,
                cfi:cfi,
                textOffset:off,
                quotePrefix:String(qPre.prefix(24)),
                quoteExact:String(qExact.prefix(32)),
                chapterFraction:chFrac
            )
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            isReady = false
            cancelActiveCurl()
            invalidatePrecache()
            let saved = BookStore.progress(for:parent.book.bookID)
            schemeHandler?.initialAnchor = saved?.semanticAnchor ?? latestAnchor ?? parent.initialAnchor
            schemeHandler?.initialFraction = saved?.overallFraction ?? latestFraction ?? parent.initialFraction
            if let url = URL(string:"acdian-epub://book/\(EPUBBook.readerEntryPath)") {
                webView.load(URLRequest(url:url))
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String:Any], let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                isReady = true
                pushHighlights(lastHighlightsJSON)
                pushTitleCenterY(lastTitleCenterY)
                if let jump = pendingJumpAfterReady {
                    pendingJumpAfterReady = nil
                    applyJump(jump)
                }
                if let searchJump = pendingSearchJumpAfterReady {
                    pendingSearchJumpAfterReady = nil
                    applySearchJump(searchJump)
                }
                schedulePrecache()
            case "metrics":
                let pIdx = body["pageIndex"] as? Int ?? 0
                let pCnt = max(1,body["pageCount"] as? Int ?? 1)
                let chIdx = body["chapterIndex"] as? Int ?? 0
                let frac = body["fraction"] as? Double ?? 0
                let isInitial = body["isInitial"] as? Bool ?? false
                let anchor = Self.parseSemanticAnchor(from:body["semanticAnchor"] as? [String:Any])
                if let anchor { latestAnchor = anchor }
                latestFraction = frac
                if lastReportedPage != pIdx {
                    lastReportedPage = pIdx
                    cachedCurTex = nil
                }
                parent.onMetrics(pIdx,pCnt,chIdx,frac,anchor,isInitial)
                updateHotChaptersAround(chIdx)
                schedulePrecache(forPage:pIdx)
            case "chromeHover":
                if let show = body["show"] as? Bool {
                    parent.onChromeHover(show)
                }
            case "curlCancel":
                let cancelSid = body["sessionId"] as? Int
                if let cancelSid, let active = activeJSSessionId, cancelSid != active {
                    break
                }
                if cancelSid != nil && activeJSSessionId == nil && (curlView?.isHidden ?? true) && snapshotWatchdog == nil {
                    break
                }
                clearSnapshotWatchdog()
                activeJSSessionId = nil
                curlSessionID += 1
                dragReady = false
                dragPendingEnd = nil
                curlView?.hideAndRelease()
            case "curlTurn":
                let forward = body["forward"] as? Bool ?? true
                let target = body["targetSpread"] as? Int ?? 0
                let isSpread = body["isSpread"] as? Bool ?? true
                let isDark = body["isDark"] as? Bool ?? false
                let jsSid = body["sessionId"] as? Int
                handleCurlTurn(forward:forward,target:target,isSpread:isSpread,isDark:isDark,jsSessionId:jsSid)
            case "curlDragStart":
                let forward = body["forward"] as? Bool ?? true
                let origin = body["originSpread"] as? Int ?? 0
                let target = body["targetSpread"] as? Int ?? 0
                let isSpread = body["isSpread"] as? Bool ?? true
                let isDark = body["isDark"] as? Bool ?? false
                let jsSid = body["sessionId"] as? Int
                handleCurlDragStart(forward:forward,origin:origin,target:target,isSpread:isSpread,isDark:isDark,jsSessionId:jsSid)
            case "curlDragMove":
                let p = Float(body["progress"] as? Double ?? 0)
                let angle = Float(body["angle"] as? Double ?? -0.10)
                dragLatestProgress = p
                dragLatestAngle = angle
                if dragReady {
                    curlView?.updateInteractive(progress:p,angle:angle)
                }
            case "curlDragEnd":
                let commit = body["commit"] as? Bool ?? false
                let forward = body["forward"] as? Bool ?? true
                let origin = body["originSpread"] as? Int ?? 0
                let target = body["targetSpread"] as? Int ?? 0
                let jsSid = body["sessionId"] as? Int
                if dragReady {
                    finishCurlDrag(commit:commit,forward:forward,origin:origin,target:target,sid:curlSessionID,jsSessionId:jsSid)
                } else {
                    dragPendingEnd = (commit,forward,origin,target,jsSid)
                }
            case "highlightAdd":
                let customID = body["id"] as? String
                let chIdx = body["chapterIndex"] as? Int ?? 0
                let chHref = body["chapterHref"] as? String ?? ""
                let txtAnchor = body["textAnchor"] as? String ?? ""
                let startOff = body["startOffset"] as? Int ?? 0
                let endOff = body["endOffset"] as? Int ?? 0
                let ctxPrefix = body["contextPrefix"] as? String ?? ""
                let pageNum = body["pageNumber"] as? Int ?? 1
                let text = body["text"] as? String ?? ""
                let colorRaw = body["color"] as? String ?? "pink"
                let color = EPUBHighlightColor(rawValue:colorRaw) ?? .pink
                let note = body["note"] as? String ?? ""
                parent.onHighlightAdd(customID,chHref,txtAnchor,chIdx,startOff,endOff,ctxPrefix,pageNum,text,color,note)
            case "highlightUpdate":
                if let id = body["id"] as? String {
                    let color = EPUBHighlightColor(rawValue:body["color"] as? String ?? "pink") ?? .pink
                    let note = body["note"] as? String ?? ""
                    parent.onHighlightUpdate(id,color,note)
                }
            case "highlightDelete":
                if let id = body["id"] as? String {
                    parent.onHighlightDelete(id)
                }
            case "highlightCopyLink":
                if let id = body["id"] as? String {
                    parent.onHighlightCopyLink(id)
                }
            case "copyText":
                if let text = body["text"] as? String {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text,forType:.string)
                }
            case "openNotes":
                parent.onOpenNotes()
            case "external":
                if let href = body["href"] as? String,
                   let url = URL(string:href),
                   let scheme = url.scheme?.lowercased(),
                   ["http", "https", "mailto"].contains(scheme) {
                    NSWorkspace.shared.open(url)
                }
            default:
                break
            }
        }
    }
}

struct EPUBPane: View {
    let url: URL
    let relativePath: String
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var book: EPUBBook?
    @State private var loadError: String?
    @State private var chapterIndex = 0
    @State private var pageIndex = 0
    @State private var pageCount = 1
    @State private var overallFraction: Double = 0
    @State private var initialAnchor: SemanticAnchor?
    @State private var jumpSignal: (id: Int, elementID: String?, fraction: Double?, highlightID: String?) = (0, nil, nil, nil)
    @State private var searchJumpSignal: (id: Int, chapterIndex: Int, matchQuote: String, matchPrefix: String, textOffset: Int) = (0, 0, "", "", 0)
    @State private var turnSignal: (id: Int, delta: Int) = (0, 0)
    @State private var highlights: [EPUBHighlight] = []
    enum SidePanel { case toc, highlights }
    @State private var activePanel: SidePanel? = nil
    @State private var showAppearance = false
    @State private var showCustomizeTheme = false
    @State private var showSearchBar = false
    @State private var searchQuery = ""
    @State private var searchHits: [EPUBSearchHit] = []
    @State private var activeSearchHitIndex = 0
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var searchFieldFocused: Bool
    @State private var topBarHovered = false
    @State private var webNearTop = false
    @State private var hideChromeTask: DispatchWorkItem?
    @State private var trafficCenterY: CGFloat = 20
    @State private var trafficRightX: CGFloat = 68
    @State private var trafficLeftX: CGFloat = 14
    @State private var tocFilter = ""
    @State private var hoveredTOCItemID: String? = nil
    @State private var prefs = EPUBPreferences.load()
    private static let inkOnPink = Color(red:0.067,green:0.063,blue:0.063)

    private var accentHex: String {
        let ns = NSColor(model.accentColor).usingColorSpace(.sRGB) ?? NSColor(red:0.85,green:0.23,blue:0.53,alpha:1)
        return String(format:"#%02x%02x%02x",Int(ns.redComponent * 255),Int(ns.greenComponent * 255),Int(ns.blueComponent * 255))
    }

    private var readerBackground: Color {
        switch prefs.theme {
        case .paper: return Color(red:0.937,green:0.890,blue:0.808)
        case .auto: return Color.canvas
        case .white: return .white
        case .night: return Color(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2)
        }
    }

    private var currentPalette: EPUBThemePalette {
        prefs.theme.palette(systemDark:scheme == .dark)
    }

    private var openingBookTitle: String {
        if let title = book?.title, !title.isEmpty { return title }
        return BookStore.cleanFilenameTitle(url.deletingPathExtension().lastPathComponent)
    }

    private func stableSeed(_ key: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for byte in key.utf8 {
            h ^= UInt32(byte)
            h = h &* 16777619
        }
        return h
    }

    private func themeFrameSeed(_ mode: EPUBThemeMode) -> UInt32 {
        switch mode {
        case .paper: return 0x41B29C11
        case .auto: return 0x72E4108D
        case .white: return 0x19C8F325
        case .night: return 0x8E3A5571
        }
    }

    private var showTopControls: Bool {
        !model.focusMode && (topBarHovered || webNearTop || activePanel != nil || showAppearance || showCustomizeTheme || showSearchBar)
    }

    private var localeID: String { model.language.rawValue }

    var body: some View {
        ZStack {
            if let book {
                ZStack(alignment:.topLeading) {
                    EPUBWebView(
                        book:book,
                        initialAnchor:initialAnchor,
                        initialFraction:overallFraction,
                        jumpSignal:jumpSignal,
                        searchJumpSignal:searchJumpSignal,
                        turnSignal:turnSignal,
                        highlightsJSON:EPUBHighlightStore.jsonString(for:highlights),
                        uiLabels:[
                            "highlight": model.localized("高亮"),
                            "note": model.localized("批注"),
                            "copy": model.localized("复制"),
                            "copyLink": model.localized("复制链接"),
                            "notes": model.localized("书摘"),
                            "delete": model.localized("删除"),
                            "notePlaceholder": model.localized("添加批注（回车保存）")
                        ],
                        titleCenterY:trafficCenterY,
                        prefs:prefs,
                        systemDark:scheme == .dark,
                        accentHex:accentHex,
                        onMetrics:{ pIdx, pCnt, chIdx, frac, anchor, isInitial in
                            pageIndex = pIdx
                            pageCount = pCnt
                            chapterIndex = chIdx
                            overallFraction = frac
                            if !isInitial {
                                persistProgress(book:book,chapterIndex:chIdx,fraction:frac,anchor:anchor)
                            }
                        },
                        onChromeHover:{ near in
                            hideChromeTask?.cancel()
                            if near {
                                if !webNearTop {
                                    withAnimation(.easeOut(duration:0.20)) { webNearTop = true }
                                }
                            } else {
                                let work = DispatchWorkItem {
                                    withAnimation(.easeOut(duration:0.24)) { webNearTop = false }
                                }
                                hideChromeTask = work
                                DispatchQueue.main.asyncAfter(deadline:.now() + 0.42,execute:work)
                            }
                        },
                        onHighlightAdd:{ customID, chHref, txtAnchor, chIdx, startOff, endOff, ctxPrefix, pageNum, text, color, note in
                            guard let root = model.index?.root else { return }
                            let chTitle = (chIdx >= 0 && chIdx < book.chapters.count) ? book.chapters[chIdx].title : ""
                            let resolvedHref = chHref.isEmpty && chIdx >= 0 && chIdx < book.chapters.count ? book.chapters[chIdx].relativePath : chHref
                            let hlID = customID ?? ("hl_" + String(UUID().uuidString.prefix(8)).lowercased())
                            let item = EPUBHighlight(
                                id:hlID,
                                bookID:book.bookID,
                                bookRelativePath:relativePath,
                                chapterIndex:chIdx,
                                chapterTitle:chTitle,
                                chapterHref:resolvedHref.isEmpty ? nil : resolvedHref,
                                textAnchor:txtAnchor.isEmpty ? nil : txtAnchor,
                                pageNumber:pageNum,
                                startOffset:startOff,
                                endOffset:endOff,
                                contextPrefix:ctxPrefix,
                                text:text,
                                note:note,
                                color:color,
                                createdAt:Date()
                            )
                            if let res = EPUBHighlightStore.upsert(item,bookID:book.bookID,bookTitle:book.title,author:book.author,root:root) {
                                highlights = res.highlights
                                model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                            }
                        },
                        onHighlightUpdate:{ id, color, note in
                            guard let root = model.index?.root, var existing = highlights.first(where: { $0.id == id }) else { return }
                            existing.color = color
                            existing.note = note
                            if let res = EPUBHighlightStore.upsert(existing,bookID:book.bookID,bookTitle:book.title,author:book.author,root:root) {
                                highlights = res.highlights
                                model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                            }
                        },
                        onHighlightDelete:{ id in
                            guard let root = model.index?.root else { return }
                            if let res = EPUBHighlightStore.delete(id:id,bookID:book.bookID,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root) {
                                highlights = res.highlights
                                model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                            }
                        },
                        onHighlightCopyLink:{ id in
                            let label = "《\(book.title)》"
                            let link = EPUBHighlightStore.deepLink(bookRelativePath:relativePath,highlightID:id,label:label)
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(link,forType:.string)
                        },
                        onOpenNotes:{
                            model.openBookNotes(bookTitle:book.title,bookRelativePath:relativePath,author:book.author,bookID:book.bookID)
                        },
                        onEscape:{
                            handleEscape()
                        }
                    )
                    .frame(maxWidth:.infinity,maxHeight:.infinity)

                    topAutoHideBar(book:book)
                        .opacity(showTopControls ? 1 : 0)
                        .allowsHitTesting(showTopControls)
                        .animation(.easeOut(duration:0.18),value:showTopControls)
                        .zIndex(10)

                    if let panel = activePanel {
                        floatingPanel(panel:panel,book:book)
                            .transition(.asymmetric(
                                insertion:.modifier(
                                    active:ACPaperGatefoldModifier(progress:0,edge:.leading,tornMargin:44),
                                    identity:ACPaperGatefoldModifier(progress:1,edge:.leading,tornMargin:44)
                                ),
                                removal:.modifier(
                                    active:ACPaperGatefoldModifier(progress:0,edge:.leading,tornMargin:44),
                                    identity:ACPaperGatefoldModifier(progress:1,edge:.leading,tornMargin:44)
                                )
                            ))
                            .zIndex(5)
                    }

                    if showSearchBar {
                        HStack {
                            Spacer()
                            inBookSearchPanel(book:book)
                                .padding(.trailing,20)
                                .padding(.top,56)
                        }
                        .transition(.opacity.combined(with:.move(edge:.top)))
                        .zIndex(8)
                    }
                }
                .animation(ACPaperMotion.flapUnfold,value:activePanel)
            } else if let loadError {
                VStack(spacing:16) {
                    ACCollageCutout(kind:.bookplate,height:104,animateEntry:true)
                    ACKnockoutStamp(text:"LOAD ERROR",accent:true,size:10.5)
                    Text(loadError)
                        .font(ACFont.tech(11.5))
                        .foregroundStyle(Color.ink.opacity(0.72))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth:360)
                    HStack(spacing:10) {
                        Button { model.openBookLibrary() } label: {
                            Text(model.localized("返回书库"))
                                .font(ACFont.tech(11,weight:.bold))
                                .tracking(0.5)
                                .foregroundStyle(ACPalette.pureCarbon)
                                .padding(.horizontal,14)
                                .padding(.vertical,8)
                                .background {
                                    ZStack {
                                        ACChamferedShape(chamfer:7).fill(Color.acPink)
                                        ACWornInkOverlay(seed:0x13D48B09,opacity:0.11)
                                            .clipShape(ACChamferedShape(chamfer:7))
                                    }
                                }
                                .contentShape(ACChamferedShape(chamfer:7))
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                        Button { NSWorkspace.shared.open(url) } label: {
                            Text(model.localized("在系统默认应用中打开"))
                                .font(ACFont.tech(11,weight:.semibold))
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal,12)
                                .padding(.vertical,8)
                                .background(Color.canvas)
                                .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.2))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                    }
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                BookOpeningShimmer(palette:currentPalette,bookTitle:openingBookTitle)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .background(readerBackground)
        .onExitCommand { _ = handleEscape() }
        .onAppear {
            measureTrafficLights()
            setWindowTrafficLights(visible:showTopControls,animated:false)
            DispatchQueue.main.async { measureTrafficLights() }
        }
        .onDisappear {
            hideChromeTask?.cancel()
            searchTask?.cancel()
            if let book {
                BookStore.flushPendingProgress(for:book.bookID,sync:false)
            }
            setWindowTrafficLights(visible:true,animated:false)
        }
        .onChange(of:model.fullScreen) { _, _ in
            DispatchQueue.main.async { measureTrafficLights() }
        }
        .onChange(of:showTopControls) { _, visible in
            measureTrafficLights()
            setWindowTrafficLights(visible:visible,animated:true)
        }
        .onChange(of:prefs) { _, updated in updated.save() }
        .sheet(isPresented:$showCustomizeTheme) {
            customizeThemeSheet
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("acdianFindInPage"))) { _ in
            guard book != nil else { return }
            withAnimation(.easeOut(duration:0.16)) {
                showSearchBar = true
            }
            DispatchQueue.main.async {
                searchFieldFocused = true
            }
        }
        .onChange(of:searchQuery) { _, next in
            if let book {
                scheduleBookSearch(book:book,query:next)
            }
        }
        .onChange(of:model.anchor) { _, next in
            if next.hasPrefix("hl=") {
                let hlID = String(next.dropFirst(3))
                jumpSignal = (jumpSignal.id + 1, nil, nil, hlID)
                model.anchor = ""
            } else if next.hasPrefix("#hl=") {
                let hlID = String(next.dropFirst(4))
                jumpSignal = (jumpSignal.id + 1, nil, nil, hlID)
                model.anchor = ""
            }
        }
        .task(id:url) {
            loadError = nil
            highlights = []
            do {
                let root = model.index?.root
                let relPath = relativePath
                let (loaded, loadedHighlights, saved) = try await Task.detached(priority:.userInitiated) {
                    let parsed = try EPUBParser.openBook(at:url)
                    var hl: [EPUBHighlight]? = nil
                    if let root {
                        BookStore.syncProgressFromVault(root:root)
                        hl = EPUBHighlightStore.loadIfAvailable(bookID:parsed.bookID,bookRelativePath:relPath,root:root)
                    }
                    let prog = BookStore.progress(for:parsed.bookID,legacyRelativePath:relPath,root:root)
                    return (parsed, hl, prog)
                }.value
                if let loadedHighlights {
                    highlights = loadedHighlights
                }
                let rawAnchor = model.anchor
                let anchorHL: String?
                if rawAnchor.hasPrefix("hl=") {
                    anchorHL = String(rawAnchor.dropFirst(3))
                } else if rawAnchor.hasPrefix("#hl=") {
                    anchorHL = String(rawAnchor.dropFirst(4))
                } else {
                    anchorHL = nil
                }
                if anchorHL != nil { model.anchor = "" }
                let startFrac = saved?.overallFraction ?? 0
                overallFraction = startFrac
                initialAnchor = saved?.semanticAnchor
                if let anchorHL {
                    jumpSignal = (jumpSignal.id + 1, nil, nil, anchorHL)
                } else if startFrac > 0.001 || saved?.semanticAnchor != nil {
                    jumpSignal = (jumpSignal.id + 1, nil, startFrac > 0.001 ? startFrac : nil, nil)
                }
                book = loaded
                let searchInput = loaded.tieredSearchInput()
                DispatchQueue.global(qos:.utility).async {
                    TieredSearchEngine.shared.indexBookIfNeeded(searchInput)
                }
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    private func scheduleBookSearch(book: EPUBBook, query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in:.whitespacesAndNewlines)
        if trimmed.isEmpty {
            isSearching = false
            searchHits = []
            activeSearchHitIndex = 0
            return
        }
        isSearching = true
        let input = book.tieredSearchInput()
        searchTask = Task {
            try? await Task.sleep(nanoseconds:160_000_000)
            if Task.isCancelled { return }
            let hits = await TieredSearchEngine.shared.searchBook(input,query:trimmed,limit:80)
            if Task.isCancelled { return }
            await MainActor.run {
                searchHits = hits
                activeSearchHitIndex = 0
                isSearching = false
                if let first = hits.first {
                    jumpToSearchHit(first)
                }
            }
        }
    }

    private func jumpToSearchHit(_ hit: EPUBSearchHit) {
        chapterIndex = hit.chapterIndex
        searchJumpSignal = (searchJumpSignal.id + 1, hit.chapterIndex, hit.matchQuote, hit.matchPrefix, hit.textOffset)
    }

    private func stepSearchHit(delta: Int) {
        guard !searchHits.isEmpty else { return }
        let count = searchHits.count
        activeSearchHitIndex = (activeSearchHitIndex + delta + count) % count
        jumpToSearchHit(searchHits[activeSearchHitIndex])
    }

    private func inBookSearchPanel(book: EPUBBook) -> some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass")
                    .font(.system(size:11.5,weight:.bold))
                    .foregroundStyle(Color.ink.opacity(0.65))
                TextField(model.localized("书内搜索…"),text:$searchQuery)
                    .textFieldStyle(.plain)
                    .font(ACFont.tech(12))
                    .foregroundStyle(Color.ink)
                    .focused($searchFieldFocused)
                    .onSubmit {
                        if !searchHits.isEmpty {
                            stepSearchHit(delta:1)
                        } else {
                            scheduleBookSearch(book:book,query:searchQuery)
                        }
                    }
                    .onExitCommand {
                        withAnimation(.easeOut(duration:0.15)) {
                            showSearchBar = false
                        }
                    }

                if isSearching {
                    ACPressSpinner(label:"SEARCHING",size:12)
                } else if !searchHits.isEmpty {
                    Text("\(activeSearchHitIndex + 1)/\(searchHits.count)")
                        .font(ACFont.tech(10.5,weight:.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.ink.opacity(0.68))
                }

                Button { stepSearchHit(delta:-1) } label: {
                    Image(systemName:"chevron.up")
                        .font(.system(size:10.5,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width:22,height:22)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.25),lineWidth:1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.2))
                .disabled(searchHits.isEmpty)
                .opacity(searchHits.isEmpty ? 0.35 : 1)

                Button { stepSearchHit(delta:1) } label: {
                    Image(systemName:"chevron.down")
                        .font(.system(size:10.5,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width:22,height:22)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.25),lineWidth:1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.2))
                .disabled(searchHits.isEmpty)
                .opacity(searchHits.isEmpty ? 0.35 : 1)

                Button {
                    withAnimation(.easeOut(duration:0.15)) {
                        showSearchBar = false
                    }
                } label: {
                    Image(systemName:"xmark")
                        .font(.system(size:10,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width:22,height:22)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.25),lineWidth:1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.2))
            }
            .padding(.horizontal,12)
            .padding(.vertical,9)

            if !searchQuery.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                Rectangle().fill(Color.ink.opacity(0.28)).frame(height:1)
                if searchHits.isEmpty && !isSearching {
                    VStack(spacing:10) {
                        ACCollageCutout(kind:.loupe,height:76,animateEntry:true)
                        Text(model.localized("未找到匹配内容"))
                            .font(ACFont.tech(11,weight:.medium))
                            .tracking(0.6)
                            .foregroundStyle(Color.ink.opacity(0.55))
                    }
                    .padding(.vertical,20)
                    .frame(maxWidth:.infinity)
                } else if !searchHits.isEmpty {
                    BookScrollView(accent:Color.acPink,inset:6,trailing:4) {
                        LazyVStack(alignment:.leading,spacing:0) {
                            ForEach(Array(searchHits.enumerated()),id:\.element.id) { idx, hit in
                                let active = idx == activeSearchHitIndex
                                Button {
                                    activeSearchHitIndex = idx
                                    jumpToSearchHit(hit)
                                } label: {
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(hit.chapterTitle.isEmpty ? "CH \(String(format:"%02d",hit.chapterIndex + 1))" : hit.chapterTitle)
                                            .font(ACFont.tech(10,weight:.bold))
                                            .foregroundStyle(active ? Self.inkOnPink : Color.ink.opacity(0.55))
                                            .lineLimit(1)
                                        Text(hit.snippet)
                                            .font(.editorial(12.5,weight:active ? .semibold : .regular))
                                            .foregroundStyle(active ? Self.inkOnPink : Color.ink)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth:.infinity,alignment:.leading)
                                    .padding(.horizontal,12)
                                    .padding(.vertical,8.5)
                                    .background {
                                        if active {
                                            ZStack {
                                                Color.acPink
                                                ACWornInkOverlay(seed:0x71D34E05,opacity:0.10)
                                            }
                                        }
                                    }
                                    .overlay(alignment:.bottom) {
                                        if !active {
                                            Rectangle().fill(Color.faint).frame(height:0.75)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight:280)
                }
            }
        }
        .frame(width:348)
        .background(PaperSurface())
        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
        .overlay(alignment:.top) {
            Rectangle().fill(Color.acPink).frame(height:2)
        }
        .shadow(color:.black.opacity(scheme == .dark ? 0.52 : 0.22),radius:0,x:4,y:4)
    }

    private func measureTrafficLights() {
        guard !model.fullScreen,
              let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }),
              let contentView = window.contentView,
              let close = window.standardWindowButton(.closeButton),
              let zoom = window.standardWindowButton(.zoomButton) else {
            trafficCenterY = 22
            trafficLeftX = 16
            trafficRightX = 68
            return
        }
        let closeRect = close.convert(close.bounds,to:contentView)
        let zoomRect = zoom.convert(zoom.bounds,to:contentView)
        let topDist = contentView.isFlipped ? closeRect.midY : (contentView.bounds.height - closeRect.midY)
        if topDist > 6 && topDist < 48 {
            trafficCenterY = topDist.rounded()
        }
        if closeRect.minX > 2 && closeRect.minX < 40 {
            trafficLeftX = closeRect.minX.rounded()
        }
        if zoomRect.maxX > 40 && zoomRect.maxX < 120 {
            trafficRightX = zoomRect.maxX.rounded()
        }
    }

    private func handleEscape() -> Bool {
        if model.activeOverlay != nil { return false }
        if showSearchBar {
            withAnimation(.easeOut(duration:0.16)) { showSearchBar = false }
            searchFieldFocused = false
            return true
        }
        if showCustomizeTheme {
            showCustomizeTheme = false
            return true
        }
        if showAppearance {
            showAppearance = false
            return true
        }
        if activePanel != nil {
            withAnimation(ACPaperMotion.flapUnfold) { activePanel = nil }
            return true
        }
        model.openBookLibrary()
        return true
    }

    private func setWindowTrafficLights(visible: Bool, animated: Bool) {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
        let alpha: CGFloat = visible ? 1 : 0
        let types: [NSWindow.ButtonType] = [.closeButton,.miniaturizeButton,.zoomButton]
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                for t in types { window.standardWindowButton(t)?.animator().alphaValue = alpha }
            }
        } else {
            for t in types { window.standardWindowButton(t)?.alphaValue = alpha }
        }
    }

    private func topAutoHideBar(book: EPUBBook) -> some View {
        let barHeight: CGFloat = 30
        let topPad = max(4, trafficCenterY - barHeight / 2)
        let leftPad = model.fullScreen ? max(16, trafficLeftX) : (trafficRightX + 16)
        let rightPad = max(16, trafficLeftX + 2)
        let barShape = RoundedRectangle(cornerRadius:ACRadius.sharp)
        let barShadow = Color.black.opacity(scheme == .dark ? 0.50 : 0.20)
        let pct = Int((min(1,max(0,overallFraction)) * 100).rounded())

        return HStack(spacing:10) {
            HStack(spacing:0) {
                Button {
                    model.openBookLibrary()
                } label: {
                    Image(systemName:"chevron.left")
                        .font(.system(size:11.5,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width:32,height:barHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .help(model.localized("书库"))

                Rectangle().fill(Color.ink.opacity(0.20)).frame(width:1,height:16)

                Button {
                    withAnimation(ACPaperMotion.flapUnfold) {
                        activePanel = activePanel == .toc ? nil : .toc
                    }
                } label: {
                    let on = activePanel == .toc
                    Image(systemName:"list.bullet")
                        .font(.system(size:12,weight:on ? .bold : .semibold))
                        .foregroundStyle(on ? ACPalette.pureCarbon : Color.ink)
                        .frame(width:32,height:barHeight)
                        .background(on ? Color.acPink : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .help(model.localized("目录"))

                Rectangle().fill(Color.ink.opacity(0.20)).frame(width:1,height:16)

                Button {
                    withAnimation(ACPaperMotion.flapUnfold) {
                        activePanel = activePanel == .highlights ? nil : .highlights
                    }
                } label: {
                    let on = activePanel == .highlights
                    Image(systemName:"text.badge.star")
                        .font(.system(size:12,weight:on ? .bold : .semibold))
                        .foregroundStyle(on ? ACPalette.pureCarbon : Color.ink)
                        .frame(width:32,height:barHeight)
                        .background(on ? Color.acPink : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .help(model.localized("高亮与笔记"))

                Rectangle().fill(Color.ink.opacity(0.20)).frame(width:1,height:16)

                Button {
                    withAnimation(.easeOut(duration:0.16)) {
                        showSearchBar.toggle()
                    }
                    if showSearchBar {
                        DispatchQueue.main.async { searchFieldFocused = true }
                    }
                } label: {
                    let on = showSearchBar
                    Image(systemName:"magnifyingglass")
                        .font(.system(size:11.5,weight:on ? .bold : .semibold))
                        .foregroundStyle(on ? ACPalette.pureCarbon : Color.ink)
                        .frame(width:32,height:barHeight)
                        .background(on ? Color.acPink : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .help(model.localized("搜索"))
            }
            .frame(height:barHeight)
            .background(Color.canvas,in:barShape)
            .overlay(barShape.strokeBorder(Color.ink,lineWidth:1.5))
            .shadow(color:barShadow,radius:0,x:3,y:3)

            Spacer()

            HStack(spacing:0) {
                if pageCount > 1 {
                    HStack(spacing:9) {
                        EPUBBookmarkRibbonScrubber(
                            value:Binding(
                                get:{ overallFraction },
                                set:{ next in
                                    overallFraction = next
                                    jumpSignal = (jumpSignal.id + 1, nil, next, nil)
                                }
                            ),
                            pageNumber:pageIndex + 1,
                            pageCount:pageCount,
                            accent:Color.acPink,
                            inkColor:Color.ink,
                            isDark:scheme == .dark,
                            trackWidth:96,
                            showPercentage:false
                        )
                        Text("\(pageIndex + 1)/\(pageCount) · \(pct)%")
                            .font(ACFont.tech(10.5,weight:.bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.ink.opacity(0.78))
                    }
                    .padding(.horizontal,11)

                    Rectangle().fill(Color.ink.opacity(0.22)).frame(width:1,height:16)
                }

                Button { showAppearance.toggle() } label: {
                    let on = showAppearance
                    Text("Aa")
                        .font(.editorial(13,weight:.bold))
                        .foregroundStyle(on ? ACPalette.pureCarbon : Color.ink)
                        .frame(width:36,height:barHeight)
                        .background(on ? Color.acPink : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .help(model.localized("字体与排版"))
                .popover(isPresented:$showAppearance,arrowEdge:.bottom) {
                    appearancePopover
                }
            }
            .frame(height:barHeight)
            .background(Color.canvas,in:barShape)
            .overlay(barShape.strokeBorder(Color.ink,lineWidth:1.5))
            .shadow(color:barShadow,radius:0,x:3,y:3)
        }
        .padding(.leading,leftPad)
        .padding(.trailing,rightPad)
        .padding(.top,topPad)
        .padding(.bottom,8)
        .onHover { inside in
            hideChromeTask?.cancel()
            topBarHovered = inside
        }
    }

    private func themeCardColors(_ mode: EPUBThemeMode) -> (bg: Color, fg: Color) {
        switch mode {
        case .paper: return (Color(red:0.937,green:0.890,blue:0.808),Color(red:0.21,green:0.18,blue:0.16))
        case .auto: return scheme == .dark ? (Color(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2),ACPalette.rawCotton) : (Color(red:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2),ACPalette.pureCarbon)
        case .white: return (.white,ACPalette.pureCarbon)
        case .night: return (Color(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2),ACPalette.rawCotton)
        }
    }

    private var appearancePopover: some View {
        VStack(spacing:12) {
            VStack(spacing:0) {
                HStack(spacing:8) {
                    VStack(alignment:.leading,spacing:1) {
                        Text("TYPOGRAPHY")
                            .font(ACFont.tech(10.5,weight:.bold))
                            .tracking(1.4)
                            .foregroundStyle(Color.canvas)
                        Text(model.localized("主题与设置"))
                            .font(.editorial(11.5,weight:.medium))
                            .foregroundStyle(Color.canvas.opacity(0.75))
                    }
                    Spacer()
                    ACKnockoutStamp(text:"\(Int(prefs.fontSize))PT",accent:true,size:10)
                }
                .padding(.horizontal,11)
                .padding(.vertical,9)
                .background {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x29A4C713,opacity:0.12)
                    }
                }
                ACBrushUnderlineView(height:5,animatedDraw:true,seed:0x29A4C713)
                    .padding(.top,2)
            }

            HStack(spacing:8) {
                HStack(spacing:0) {
                    Button { prefs.fontSize = max(13,prefs.fontSize - 1) } label: {
                        Text("A−")
                            .font(ACFont.tech(12,weight:.bold))
                            .foregroundStyle(Color.ink)
                            .frame(maxWidth:.infinity,minHeight:32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2))

                    Rectangle().fill(Color.ink.opacity(0.24)).frame(width:1,height:16)

                    Button { prefs.fontSize = min(28,prefs.fontSize + 1) } label: {
                        Text("A+")
                            .font(ACFont.tech(13.5,weight:.bold))
                            .foregroundStyle(Color.ink)
                            .frame(maxWidth:.infinity,minHeight:32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.2))
                }
                .background(Color.canvas)
                .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.2))

                Button {
                    let all = EPUBLayoutMode.allCases
                    if let idx = all.firstIndex(of:prefs.layout) {
                        prefs.layout = all[(idx + 1) % all.count]
                    }
                } label: {
                    Image(systemName:prefs.layout.icon)
                        .font(.system(size:13,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width:44,height:32)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.2))
                .help(model.localized(prefs.layout.label))
            }

            LazyVGrid(columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible(),spacing:10)],spacing:10) {
                ForEach(EPUBThemeMode.allCases) { mode in
                    let on = prefs.theme == mode
                    let pal = themeCardColors(mode)
                    Button { prefs.theme = mode } label: {
                        VStack(spacing:3) {
                            HStack(alignment:.firstTextBaseline,spacing:1) {
                                Text(model.localized("大")).font(.system(size:19,weight:prefs.boldText ? .semibold : .medium,design:.serif))
                                Text(model.localized("小")).font(.system(size:12,weight:prefs.boldText ? .semibold : .regular,design:.serif))
                            }
                            .foregroundStyle(pal.fg)
                            Text(model.localized(mode.label))
                                .font(ACFont.tech(10,weight:on ? .bold : .medium))
                                .foregroundStyle(pal.fg.opacity(0.80))
                        }
                        .frame(maxWidth:.infinity)
                        .frame(height:60)
                        .background(pal.bg)
                        .overlay(alignment:.topTrailing) {
                            if on {
                                Rectangle()
                                    .fill(Color.acPink)
                                    .frame(width:7,height:7)
                                    .padding(4)
                            }
                        }
                        .overlay {
                            if on {
                                ACWildChalkFrame(color:Color.acPink,seed:themeFrameSeed(mode),lineWidth:1.6,overshoot:4.5)
                            } else {
                                Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                }
            }

            Button {
                showAppearance = false
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.08) {
                    showCustomizeTheme = true
                }
            } label: {
                HStack(spacing:6) {
                    Image(systemName:"slider.horizontal.3").font(.system(size:11.5,weight:.bold))
                    Text(model.localized("自定义")).font(ACFont.tech(11,weight:.bold)).tracking(0.6)
                }
                .foregroundStyle(Color.canvas)
                .frame(maxWidth:.infinity)
                .frame(height:32)
                .background {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x68E1042B,opacity:0.12)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ACStampPressStyle(depth:1.5))
        }
        .padding(14)
        .frame(width:268)
        .background(Color.canvas)
    }

    private var customizeThemeSheet: some View {
        let accent = model.accentColor
        let pal = themeCardColors(prefs.theme)

        return VStack(spacing:0) {
            ZStack(alignment:.top) {
                pal.bg
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Button { showCustomizeTheme = false } label: {
                            Image(systemName:"xmark")
                                .font(.system(size:11,weight:.bold))
                                .foregroundStyle(pal.fg)
                                .frame(width:26,height:26)
                                .overlay(Rectangle().strokeBorder(pal.fg.opacity(0.45),lineWidth:1.2))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Text(model.localized("自定义主题").uppercased())
                            .font(ACFont.tech(11,weight:.bold))
                            .tracking(1.2)
                            .foregroundStyle(pal.fg)

                        Spacer()

                        Button { showCustomizeTheme = false } label: {
                            Image(systemName:"checkmark")
                                .font(.system(size:11,weight:.bold))
                                .foregroundStyle(Self.inkOnPink)
                                .frame(width:26,height:26)
                                .background(Color.acPink)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(alignment:.firstTextBaseline,spacing:2) {
                        Text(model.localized("大")).font(prefs.font.macSwiftUIFont(size:26,bold:prefs.boldText))
                        Text(model.localized("小")).font(prefs.font.macSwiftUIFont(size:14,bold:prefs.boldText))
                    }
                    .foregroundStyle(pal.fg)
                    .padding(.top,4)

                    Text("历史总是表现为细节的，而对历史细节的考证，也为我们理解更宏大的时代脉络提供了坚实的基础。")
                        .font(prefs.font.macSwiftUIFont(size:min(22,max(14,prefs.fontSize * 0.92)),bold:prefs.boldText))
                        .tracking(prefs.letterSpacing * 10)
                        .lineSpacing(max(2,(prefs.lineHeight - 1.2) * 10))
                        .foregroundStyle(pal.fg)
                        .lineLimit(3)
                        .mask(
                            LinearGradient(
                                stops:[.init(color:.black,location:0),.init(color:.black,location:0.65),.init(color:.black.opacity(0.35),location:1)],
                                startPoint:.top,
                                endPoint:.bottom
                            )
                        )
                }
                .padding(.horizontal,20)
                .padding(.vertical,16)
            }
            .frame(height:186)

            ACDoubleRule()

            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    VStack(alignment:.leading,spacing:7) {
                        HStack(spacing:6) {
                            Rectangle().fill(Color.acPink).frame(width:5,height:5)
                            Text(model.localized("文字").uppercased())
                                .font(ACFont.tech(10.5,weight:.bold))
                                .tracking(1.2)
                                .foregroundStyle(Color.ink.opacity(0.65))
                        }

                        VStack(spacing:0) {
                            HStack {
                                Label(model.localized("字体"),systemImage:"textformat")
                                    .font(.editorial(13,weight:.medium))
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                Picker("",selection:$prefs.font) {
                                    ForEach(EPUBFontFamily.allCases) { fam in
                                        Text(model.localized(fam.label)).tag(fam)
                                    }
                                }
                                .labelsHidden()
                                .frame(width:120)
                            }
                            .padding(.horizontal,13)
                            .padding(.vertical,10)

                            Rectangle().fill(Color.ink.opacity(0.18)).frame(height:1)

                            Toggle(isOn:$prefs.boldText) {
                                Label(model.localized("粗体文字"),systemImage:"bold")
                                    .font(.editorial(13,weight:.medium))
                                    .foregroundStyle(Color.ink)
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(accent)
                            .padding(.horizontal,13)
                            .padding(.vertical,10)
                        }
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
                    }

                    VStack(alignment:.leading,spacing:7) {
                        HStack(spacing:6) {
                            Rectangle().fill(Color.acPink).frame(width:5,height:5)
                            Text(model.localized("排版与间距").uppercased())
                                .font(ACFont.tech(10.5,weight:.bold))
                                .tracking(1.2)
                                .foregroundStyle(Color.ink.opacity(0.65))
                        }

                        VStack(spacing:12) {
                            customizeSliderRow(title:"行距",icon:"arrow.up.and.down.text.horizontal",value:$prefs.lineHeight,range:1.20...2.40,step:0.05,display:String(format:"%.2f",prefs.lineHeight),accent:accent)
                            customizeSliderRow(title:"字距",icon:"character.textbox",value:$prefs.letterSpacing,range:0.0...0.12,step:0.01,display:"\(Int((prefs.letterSpacing * 100).rounded()))%",accent:accent)
                            customizeSliderRow(title:"段距",icon:"paragraphsign",value:$prefs.paragraphSpacing,range:0.35...1.6,step:0.05,display:String(format:"%.2f",prefs.paragraphSpacing),accent:accent)

                            Rectangle().fill(Color.ink.opacity(0.18)).frame(height:1)

                            HStack {
                                Text(model.localized("页边距"))
                                    .font(.editorial(13,weight:.medium))
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                SettingsSegments(
                                    options:EPUBMarginSize.allCases,
                                    selection:prefs.margin,
                                    title:{ model.localized($0.label) },
                                    choose:{ prefs.margin = $0 },
                                    accent:accent
                                )
                                .frame(width:186)
                            }
                        }
                        .padding(14)
                        .background(Color.canvas)
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
                    }

                    VStack(spacing:0) {
                        HStack {
                            Text(model.localized("渲染模式"))
                                .font(.editorial(13,weight:.medium))
                                .foregroundStyle(Color.ink)
                            Spacer()
                            Picker("",selection:$prefs.layout) {
                                ForEach(EPUBLayoutMode.allCases) { mode in
                                    Text(model.localized(mode.label)).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .frame(width:120)
                        }
                        .padding(.horizontal,13)
                        .padding(.vertical,10)

                        if prefs.layout != .scroll {
                            Rectangle().fill(Color.ink.opacity(0.18)).frame(height:1)
                            HStack {
                                Text(model.localized("翻页动画"))
                                    .font(.editorial(13,weight:.medium))
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                Picker("",selection:Binding(get:{ prefs.animation },set:{ prefs.animation = $0 })) {
                                    ForEach(EPUBPageAnimation.allCases) { anim in
                                        Text(model.localized(anim.label)).tag(anim)
                                    }
                                }
                                .labelsHidden()
                                .frame(width:120)
                            }
                            .padding(.horizontal,13)
                            .padding(.vertical,10)
                        }

                        Rectangle().fill(Color.ink.opacity(0.18)).frame(height:1)

                        Toggle(model.localized("首行缩进"),isOn:$prefs.firstLineIndent)
                            .font(.editorial(13,weight:.medium))
                            .foregroundStyle(Color.ink)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(accent)
                            .padding(.horizontal,13)
                            .padding(.vertical,10)

                        Rectangle().fill(Color.ink.opacity(0.18)).frame(height:1)

                        Toggle(model.localized("两端对齐"),isOn:$prefs.justify)
                            .font(.editorial(13,weight:.medium))
                            .foregroundStyle(Color.ink)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(accent)
                            .padding(.horizontal,13)
                            .padding(.vertical,10)
                    }
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))

                    Button {
                        prefs = EPUBPreferences()
                    } label: {
                        Text(model.localized("重置主题"))
                            .font(ACFont.tech(11,weight:.bold))
                            .tracking(0.8)
                            .foregroundStyle(Color.acPink)
                            .frame(maxWidth:.infinity)
                            .padding(.vertical,10)
                            .background(Color.canvas)
                            .overlay(Rectangle().strokeBorder(Color.acPink,lineWidth:1.2))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(18)
            }
            .background(PaperSurface())
        }
        .frame(width:440,height:620)
    }

    private func customizeSliderRow(title: String, icon: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, display: String, accent: Color) -> some View {
        let snapped = Binding<Double>(
            get:{ value.wrappedValue },
            set:{ raw in
                let q = (raw / step).rounded() * step
                value.wrappedValue = min(range.upperBound,max(range.lowerBound,q))
            }
        )
        return VStack(alignment:.leading,spacing:5) {
            Text(model.localized(title).uppercased())
                .font(ACFont.tech(10,weight:.bold))
                .tracking(0.8)
                .foregroundStyle(Color.ink.opacity(0.60))
            HStack(spacing:10) {
                Image(systemName:icon)
                    .font(.system(size:11.5,weight:.semibold))
                    .foregroundStyle(Color.ink.opacity(0.65))
                    .frame(width:18)
                Slider(value:snapped,in:range)
                    .tint(accent)
                    .controlSize(.small)
                Text(display)
                    .font(ACFont.tech(11,weight:.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.ink.opacity(0.75))
                    .frame(width:42,alignment:.trailing)
            }
        }
    }

    private func floatingPanel(panel: SidePanel, book: EPUBBook) -> some View {
        let panelW: CGFloat = 324
        let dark = scheme == .dark
        return ZStack(alignment:.trailing) {
            ACTornVerticalEdgeView(flippedHorizontal:false,invertedY:true,castShadow:true)
                .frame(width:56)
                .opacity(0.60)
                .offset(x:6)
                .ignoresSafeArea()

            ZStack(alignment:.trailing) {
                HStack(spacing:0) {
                    PaperSurface()
                        .frame(width:panelW - 14)
                    Color.clear
                        .frame(width:44)
                }
                ACTornVerticalEdgeView(flippedHorizontal:false,invertedY:false,castShadow:false)
                    .frame(width:56)
            }
            .compositingGroup()
            .shadow(color:.black.opacity(dark ? 0.65 : 0.24),radius:14,x:6,y:0)
            .ignoresSafeArea()

            Group {
                switch panel {
                case .toc:
                    tocSidebar(book:book)
                case .highlights:
                    highlightsPanel(book:book,isDarkTheme:dark)
                }
            }
            .padding(.top,max(44,trafficCenterY + 22))
            .frame(width:panelW - 14,alignment:.leading)
            .frame(maxHeight:.infinity,alignment:.topLeading)
            .padding(.trailing,44)
        }
        .frame(width:panelW + 30)
        .frame(maxHeight:.infinity,alignment:.leading)
    }

    private func highlightsPanel(book: EPUBBook, isDarkTheme: Bool) -> some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text("NOTES")
                            .font(ACFont.tech(12,weight:.bold))
                            .tracking(1.6)
                            .foregroundStyle(Color.canvas)
                        Text(model.localized("高亮与笔记"))
                            .font(.editorial(12,weight:.medium))
                            .foregroundStyle(Color.canvas.opacity(0.74))
                    }
                    Spacer()
                    Button {
                        model.openBookNotes(bookTitle:book.title,bookRelativePath:relativePath,author:book.author,bookID:book.bookID)
                    } label: {
                        Image(systemName:"doc.text")
                            .font(.system(size:11.5,weight:.bold))
                            .foregroundStyle(Color.canvas)
                            .frame(width:24,height:24)
                            .overlay(Rectangle().strokeBorder(Color.canvas.opacity(0.35),lineWidth:1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .help(model.localized("打开书摘笔记"))
                }
                .padding(.horizontal,14)
                .padding(.vertical,13)
                .background {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x57B209E3,opacity:0.12)
                    }
                }
                ACBrushUnderlineView(height:6,animatedDraw:true,seed:0x57B209E3)
                    .padding(.top,2)
            }
            .padding(.leading,16)
            .padding(.trailing,12)
            .padding(.top,10)
            .padding(.bottom,10)

            if highlights.isEmpty {
                VStack(spacing:14) {
                    ACCollageCutout(kind:.stampPad,height:92,animateEntry:true)
                    ACKnockoutStamp(text:"NO ANNOTATIONS YET",accent:false,size:9.5)
                    Text(model.localized("暂无高亮"))
                        .font(.editorial(12.5,weight:.regular))
                        .foregroundStyle(Color.ink.opacity(0.55))
                }
                .padding(.horizontal,16)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                BookScrollView(accent:Color.acPink,inset:8,trailing:8) {
                    LazyVStack(alignment:.leading,spacing:0) {
                        ForEach(highlights) { item in
                            Button {
                                jumpSignal = (jumpSignal.id + 1, nil, nil, item.id)
                            } label: {
                                EPUBHighlightRow(item:item,isDark:isDarkTheme,localeIdentifier:localeID)
                                    .padding(.leading,16)
                                    .padding(.trailing,12)
                            }
                            .buttonStyle(ACStampPressStyle(depth:1.2))
                            .contextMenu {
                                Button {
                                    model.openBookNotes(bookTitle:book.title,bookRelativePath:relativePath,author:book.author,bookID:book.bookID)
                                } label: {
                                    Label(model.localized("打开书摘笔记"),systemImage:"doc.text")
                                }
                                Button(role:.destructive) {
                                    guard let root = model.index?.root else { return }
                                    if let res = EPUBHighlightStore.delete(id:item.id,bookID:book.bookID,bookRelativePath:relativePath,bookTitle:book.title,author:book.author,root:root) {
                                        highlights = res.highlights
                                        model.registerBookNotes(relativePath:res.notesPath,content:res.markdown)
                                    }
                                } label: {
                                    Label(model.localized("删除"),systemImage:"trash")
                                }
                            }
                            Rectangle()
                                .fill(Color.faint)
                                .frame(height:0.75)
                                .padding(.leading,16)
                                .padding(.trailing,12)
                        }
                    }
                    .padding(.vertical,4)
                }
            }

            HStack {
                ACCropMark(size:8,opacity:0.50)
                Spacer()
                Text("EPUB // NOTES")
                    .font(ACFont.tech(9.5,weight:.medium))
                    .tracking(0.8)
                    .foregroundStyle(Color.ink.opacity(0.42))
            }
            .padding(.leading,16)
            .padding(.trailing,12)
            .padding(.vertical,10)
            .overlay(alignment:.top) {
                Rectangle().fill(Color.ink.opacity(0.22)).frame(height:1).padding(.leading,16).padding(.trailing,12)
            }
        }
    }

    private func tocSidebar(book: EPUBBook) -> some View {
        let needle = tocFilter.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        let filtered = needle.isEmpty ? book.toc : book.toc.filter { $0.title.lowercased().contains(needle) }
        return VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.center,spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text("CONTENTS")
                            .font(ACFont.tech(12,weight:.bold))
                            .tracking(1.6)
                            .foregroundStyle(Color.canvas)
                        Text(book.title)
                            .font(.editorial(12,weight:.medium))
                            .foregroundStyle(Color.canvas.opacity(0.76))
                            .lineLimit(1)
                    }
                    Spacer(minLength:8)
                }
                .padding(.horizontal,14)
                .padding(.vertical,13)
                .background {
                    ZStack {
                        Color.ink
                        ACWornInkOverlay(seed:0x42F911C7,opacity:0.12)
                    }
                }
                ACBrushUnderlineView(height:6,animatedDraw:true,seed:0x42F911C7)
                    .padding(.top,2)
            }
            .padding(.leading,16)
            .padding(.trailing,12)
            .padding(.top,10)

            VStack(alignment:.leading,spacing:8) {
                if !book.author.isEmpty {
                    HStack(spacing:6) {
                        ACCropMark(size:7,opacity:0.45)
                        Text(book.author)
                            .font(ACFont.tech(10,weight:.medium))
                            .tracking(0.4)
                            .foregroundStyle(Color.ink.opacity(0.55))
                            .lineLimit(1)
                    }
                }
                HStack(spacing:6) {
                    Image(systemName:"magnifyingglass")
                        .font(.system(size:10.5,weight:.bold))
                        .foregroundStyle(Color.ink.opacity(0.52))
                    TextField(model.localized("筛选目录…"),text:$tocFilter)
                        .textFieldStyle(.plain)
                        .font(ACFont.tech(11.5))
                        .foregroundStyle(Color.ink)
                    if !tocFilter.isEmpty {
                        Button { tocFilter = "" } label: {
                            Image(systemName:"xmark")
                                .font(.system(size:9.5,weight:.bold))
                                .foregroundStyle(Color.ink.opacity(0.65))
                                .frame(width:16,height:16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1))
                    }
                }
                .padding(.horizontal,9)
                .padding(.vertical,6.5)
                .background(Color.canvas)
                .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.35),lineWidth:1.2))
            }
            .padding(.leading,16)
            .padding(.trailing,12)
            .padding(.top,10)
            .padding(.bottom,10)

            Rectangle()
                .fill(Color.ink.opacity(0.22))
                .frame(height:1)
                .padding(.leading,16)
                .padding(.trailing,12)

            BookScrollView(accent:Color.acPink,inset:10,trailing:8) {
                LazyVStack(alignment:.leading,spacing:2) {
                    ForEach(filtered) { item in
                        let isCurrent = item.chapterIndex == chapterIndex
                        let isHover = hoveredTOCItemID == item.id && !isCurrent
                        Button {
                            let targetID = item.fragment.map { "ac-c\(item.chapterIndex)-\($0)" } ?? "ac-ch-\(item.chapterIndex)"
                            chapterIndex = item.chapterIndex
                            jumpSignal = (jumpSignal.id + 1, targetID, nil, nil)
                        } label: {
                            HStack(alignment:.center,spacing:8) {
                                if isCurrent {
                                    Text("■")
                                        .font(ACFont.tech(8))
                                        .foregroundStyle(ACPalette.pureCarbon)
                                } else {
                                    Rectangle()
                                        .fill(isHover ? Color.acPink : Color.ink.opacity(0.32))
                                        .frame(width:item.depth == 0 ? 8 : 5,height:1.2)
                                }
                                Text(item.title)
                                    .font(item.depth == 0 ? .editorial(13.5,weight:isCurrent ? .bold : .medium) : .editorial(12.5,weight:isCurrent ? .bold : .regular))
                                    .foregroundStyle(isCurrent ? ACPalette.pureCarbon : (isHover ? Color.canvas : Color.ink.opacity(item.depth == 0 ? 0.90 : 0.74)))
                                    .lineSpacing(3)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength:4)
                            }
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .padding(.leading,10 + CGFloat(min(3,item.depth)) * 12)
                            .padding(.trailing,10)
                            .padding(.vertical,8)
                            .background {
                                if isCurrent {
                                    ACTornPaperBackground(
                                        fill:Color.acPink,
                                        stripStyle:.pink,
                                        seed:stableSeed(item.id),
                                        animatedTear:true
                                    )
                                } else if isHover {
                                    Color.ink
                                }
                            }
                            .overlay(alignment:.bottom) {
                                if !isCurrent && !isHover {
                                    Rectangle().fill(Color.faint).frame(height:0.75)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ACStampPressStyle(depth:1.2))
                        .zIndex(isCurrent ? 2 : 0)
                        .onHover { hoveredTOCItemID = $0 ? item.id : (hoveredTOCItemID == item.id ? nil : hoveredTOCItemID) }
                    }
                }
                .padding(.leading,16)
                .padding(.trailing,24)
                .padding(.top,12)
                .padding(.bottom,16)
            }

            HStack {
                ACCropMark(size:8,opacity:0.50)
                Spacer()
                Text("EPUB // TOC")
                    .font(ACFont.tech(9.5,weight:.medium))
                    .tracking(0.8)
                    .foregroundStyle(Color.ink.opacity(0.42))
            }
            .padding(.leading,16)
            .padding(.trailing,12)
            .padding(.vertical,10)
            .overlay(alignment:.top) {
                Rectangle().fill(Color.ink.opacity(0.22)).frame(height:1).padding(.leading,16).padding(.trailing,12)
            }
        }
    }

    private func persistProgress(book: EPUBBook, chapterIndex: Int, fraction: Double, anchor: SemanticAnchor?) {
        let chHref = (chapterIndex >= 0 && chapterIndex < book.chapters.count) ? book.chapters[chapterIndex].relativePath : (anchor?.chapterHref ?? "")
        let resolvedAnchor = anchor ?? SemanticAnchor(chapterHref:chHref,chapterIndex:chapterIndex,chapterFraction:0)
        let progress = BookReadingProgress(
            bookID:book.bookID,
            chapterIndex:chapterIndex,
            scrollFraction:resolvedAnchor.chapterFraction,
            chapterCount:max(1, book.chapters.count),
            lastReadAt:Date(),
            chapterHref:chHref,
            semanticAnchor:resolvedAnchor,
            fractionFallback:fraction
        )
        BookStore.saveProgress(
            progress,
            for:book.bookID,
            legacyRelativePath:relativePath,
            root:model.index?.root
        )
    }
}

#endif
