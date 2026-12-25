import Foundation

enum MediaKinds {
    static let images: Set<String> = ["png","jpg","jpeg","gif","webp","svg","heic","heif","tiff","tif","bmp","avif"]
    static let videos: Set<String> = ["mp4","mov","m4v","webm","mkv","avi"]
    static func isMedia(_ ext: String) -> Bool { images.contains(ext) || videos.contains(ext) }
}

struct PageModule: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case pages, attachments, books }
    var id: String { folder }
    var name: String
    var folder: String
    var icon: String
    var color: String
    var kind: Kind = .pages
    var hidden = false
    var readOnly = false
    var home: String?

    init(name: String, folder: String, icon: String, color: String, kind: Kind = .pages, hidden: Bool = false, readOnly: Bool = false, home: String? = nil) {
        self.name = name; self.folder = folder; self.icon = icon; self.color = color; self.kind = kind; self.hidden = hidden; self.readOnly = readOnly; self.home = home
    }
    private enum CodingKeys: String, CodingKey { case name, folder, icon, color, kind, hidden, readOnly, home }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy:CodingKeys.self)
        folder = try values.decode(String.self,forKey:.folder)
        name = try values.decodeIfPresent(String.self,forKey:.name) ?? folder
        icon = try values.decodeIfPresent(String.self,forKey:.icon) ?? "folder"
        color = try values.decodeIfPresent(String.self,forKey:.color) ?? "pink"
        kind = (try? values.decodeIfPresent(Kind.self,forKey:.kind)) ?? .pages
        hidden = try values.decodeIfPresent(Bool.self,forKey:.hidden) ?? false
        readOnly = try values.decodeIfPresent(Bool.self,forKey:.readOnly) ?? false
        home = (try? values.decodeIfPresent(String.self,forKey:.home)).flatMap { $0 }.flatMap { $0.isEmpty ? nil : $0 }
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy:CodingKeys.self)
        try values.encode(name,forKey:.name); try values.encode(folder,forKey:.folder); try values.encode(icon,forKey:.icon)
        try values.encode(color,forKey:.color); try values.encode(kind,forKey:.kind); try values.encode(hidden,forKey:.hidden)
        if readOnly { try values.encode(readOnly,forKey:.readOnly) }
        try values.encodeIfPresent(home,forKey:.home)
    }
    func contains(_ path: String) -> Bool {
        let folderNorm = folder.precomposedStringWithCanonicalMapping.lowercased()
        let pathNorm = path.precomposedStringWithCanonicalMapping.lowercased()
        guard !folderNorm.isEmpty else { return false }
        let folderParts = folderNorm.split(separator: "/")
        let pathParts = pathNorm.split(separator: "/")
        guard pathParts.count > folderParts.count else { return false }
        return zip(folderParts, pathParts).allSatisfy(==)
    }
}

enum ModuleStore {
    static let fileName = ".acdian-modules.json"
    private struct File: Codable { var modules: [PageModule] }

    static let icons = [
        "point.topleft.down.to.point.bottomright.curvepath", "sparkles", "lightbulb", "brain.head.profile", "brain", "quote.bubble",
        "text.bubble", "pencil.and.outline", "pencil.line", "highlighter", "signature", "book.closed",
        "books.vertical", "text.book.closed", "bookmark", "newspaper", "magazine", "doc.text",
        "note.text", "list.bullet.rectangle", "archivebox", "tray.full", "character.bubble", "character.book.closed",
        "globe", "globe.asia.australia", "graduationcap", "studentdesk", "function", "sum",
        "x.squareroot", "atom", "flask", "testtube.2", "leaf", "tree",
        "mountain.2", "pawprint", "terminal", "chevron.left.forwardslash.chevron.right", "curlybraces", "cpu",
        "memorychip", "server.rack", "network", "externaldrive", "cloud", "antenna.radiowaves.left.and.right",
        "gearshape.2", "wrench.and.screwdriver", "hammer", "cube", "shippingbox", "square.stack.3d.up",
        "point.3.connected.trianglepath.dotted", "lock.shield", "key", "paintpalette", "paintbrush.pointed", "pencil.and.ruler",
        "ruler", "swatchpalette", "square.on.circle", "circle.hexagongrid", "photo.on.rectangle.angled", "camera",
        "film", "music.note", "headphones", "mic", "theatermasks", "gamecontroller",
        "briefcase", "chart.line.uptrend.xyaxis", "chart.pie", "chart.bar.xaxis", "dollarsign.circle", "building.columns",
        "person.2", "figure.run", "dumbbell", "fork.knife", "cup.and.saucer", "heart",
        "star", "flag", "target", "trophy", "checklist", "calendar",
        "clock", "map", "airplane", "car", "house", "gift",
    ]
    static let colors = ["crimson","terracotta","amber","olive","emerald","teal","sky","indigo","plum","pink","rose","graphite","black"]

    struct Swatch {
        let light: (Double, Double, Double)
        let dark: (Double, Double, Double)
        func hex(dark isDark: Bool) -> String {
            let (r,g,b) = isDark ? dark : light
            return String(format:"#%02x%02x%02x",Int((r * 255).rounded()),Int((g * 255).rounded()),Int((b * 255).rounded()))
        }
    }

    static func swatch(_ name: String) -> Swatch {
        switch name {
        case "crimson": return Swatch(light:(0.79,0.23,0.29),dark:(0.84,0.43,0.47))
        case "terracotta": return Swatch(light:(0.83,0.40,0.24),dark:(0.87,0.56,0.41))
        case "amber": return Swatch(light:(0.83,0.53,0.09),dark:(0.88,0.68,0.34))
        case "olive": return Swatch(light:(0.42,0.56,0.31),dark:(0.62,0.72,0.50))
        case "emerald": return Swatch(light:(0.18,0.55,0.39),dark:(0.42,0.73,0.58))
        case "teal": return Swatch(light:(0.12,0.62,0.56),dark:(0.38,0.76,0.70))
        case "sky": return Swatch(light:(0.22,0.50,0.92),dark:(0.50,0.69,0.92))
        case "indigo": return Swatch(light:(0.32,0.37,0.77),dark:(0.58,0.62,0.88))
        case "plum": return Swatch(light:(0.52,0.30,0.70),dark:(0.72,0.56,0.85))
        case "rose": return Swatch(light:(0.88,0.42,0.62),dark:(0.89,0.57,0.71))
        case "graphite": return Swatch(light:(0.45,0.45,0.50),dark:(0.64,0.62,0.59))
        default: return Swatch(light:(217.0/255,59.0/255,134.0/255),dark:(0.875,0.435,0.620))
        }
    }

    static func accentHex(_ name: String, dark: Bool = false) -> String {
        swatch(name == "black" ? "pink" : name).hex(dark:dark)
    }

    private static func ensureBooks(_ modules: [PageModule]) -> [PageModule] {
        var list = modules
        if !list.contains(where: { $0.kind == .books }) {
            let books = PageModule(name:"Library",folder:BookStore.folderPath,icon:"books.vertical",color:"amber",kind:.books)
            if let idx = list.firstIndex(where: { $0.kind == .attachments }) { list.insert(books,at:idx) }
            else { list.append(books) }
        }
        return list
    }

    static func loadSafely(root: URL) -> (modules: [PageModule], unreadableExisting: Bool) {
        let file = root.appendingPathComponent(fileName)
        let fm = FileManager.default
        let fileExists = fm.fileExists(atPath:file.path)
        let placeholderExists = fm.fileExists(atPath:CloudFiles.placeholder(of:file).path)
        let notDownloaded = CloudFiles.isNotDownloaded(file)
        if fileExists || placeholderExists || notDownloaded {
            let data: Data?
            if notDownloaded || !fileExists {
                data = try? CloudFiles.coordinatedRead(file,timeout:5) { try Data(contentsOf:$0) }
            } else if let direct = try? Data(contentsOf:file) {
                data = direct
            } else {
                data = try? CloudFiles.coordinatedRead(file,timeout:5) { try Data(contentsOf:$0) }
            }
            if let data, let decoded = try? JSONDecoder().decode(File.self,from:data) {
                return (ensureBooks(decoded.modules),false)
            }
            let fallback = discover(root:root).map { item -> PageModule in
                var locked = item
                locked.readOnly = true
                return locked
            }
            return (ensureBooks(fallback),true)
        }
        return (ensureBooks(discover(root:root)),false)
    }

    static func hasUnreadableConfig(root: URL) -> Bool {
        loadSafely(root:root).unreadableExisting
    }

    static func load(root: URL) -> [PageModule] {
        loadSafely(root:root).modules
    }
    static func save(_ modules: [PageModule], root: URL, base: [PageModule]? = nil) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        let file = root.appendingPathComponent(fileName)
        let fm = FileManager.default
        if CloudFiles.isNotDownloaded(file) || (!fm.fileExists(atPath:file.path) && fm.fileExists(atPath:CloudFiles.placeholder(of:file).path)) {
            _ = try? CloudFiles.coordinatedRead(file,timeout:5) { _ in true }
        }
        if let base, CloudFiles.isSynced(root) {
            try FileCoordination.writing(file,options:.forReplacing) {
                let exists = fm.fileExists(atPath:file.path) || fm.fileExists(atPath:CloudFiles.placeholder(of:file).path) || CloudFiles.isNotDownloaded(file)
                let disk: [PageModule]
                if exists {
                    guard !CloudFiles.isNotDownloaded(file),
                          let data = try? Data(contentsOf:file),
                          let decoded = try? JSONDecoder().decode(File.self,from:data) else {
                        throw VaultCoreError.conflict(file)
                    }
                    disk = decoded.modules
                } else {
                    disk = base
                }
                try encoder.encode(File(modules:MetadataMerge.modules(base:base,local:modules,disk:disk))).write(to:file,options:.atomic)
            }
            return
        }
        try FileCoordination.writing(file,options:.forReplacing) {
            let exists = fm.fileExists(atPath:file.path) || fm.fileExists(atPath:CloudFiles.placeholder(of:file).path) || CloudFiles.isNotDownloaded(file)
            if exists {
                guard !CloudFiles.isNotDownloaded(file),
                      let data = try? Data(contentsOf:file),
                      (try? JSONDecoder().decode(File.self,from:data)) != nil else {
                    throw VaultCoreError.conflict(file)
                }
            }
            try encoder.encode(File(modules:modules)).write(to:file,options:.atomic)
        }
    }
    static func mergedData(_ current: Data, _ other: Data) -> Data? {
        guard let mine = try? JSONDecoder().decode(File.self,from:current), let theirs = try? JSONDecoder().decode(File.self,from:other) else { return nil }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        return try? encoder.encode(File(modules:MetadataMerge.modules(base:[],local:mine.modules,disk:theirs.modules)))
    }
    static func discover(root: URL) -> [PageModule] {
        let folders = PageOrganizer(root:root).currentOrder(of:"",order:PageOrganizer.loadOrder(root:root)).filter { name in
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath:root.appendingPathComponent(name).path,isDirectory:&directory) && directory.boolValue
        }
        return folders.enumerated().map { suggested(for:$1,position:$0) }
    }
    static func suggested(for folder: String, position: Int = 0) -> PageModule {
        let name = folder.lowercased()
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        if has("attachment","assets","附件","media") { return PageModule(name:folder,folder:folder,icon:"photo.on.rectangle.angled",color:"plum",kind:.attachments) }
        if has("language","语言","lingua") { return PageModule(name:folder,folder:folder,icon:"character.bubble",color:"black") }
        if has("teach","教学","课","lesson","class") { return PageModule(name:folder,folder:folder,icon:"graduationcap",color:"rose") }
        if has("wander","wonder","mind","随笔","journal","essay") { return PageModule(name:folder,folder:folder,icon:"point.topleft.down.to.point.bottomright.curvepath",color:"pink") }
        if has("work","project","工作","项目") { return PageModule(name:folder,folder:folder,icon:"briefcase",color:"teal") }
        return PageModule(name:folder,folder:folder,icon:"folder",color:colors[position % colors.count])
    }
}

enum AttachmentReferences {
    private static let wiki = try! NSRegularExpression(pattern:#"!?\[\[([^\]\n]+)\]\]"#)
    private static let htmlImage = try! NSRegularExpression(pattern:#"<img\b[^>]*\bsrc\s*=\s*["']([^"'\n]+)["']"#,options:.caseInsensitive)

    static func targets(in text: String) -> Set<String> {
        guard text.contains("[") || text.contains("<") else { return [] }
        let range = NSRange(text.startIndex...,in:text)
        var result = Set<String>()
        if text.contains("[") {
            for match in wiki.matches(in:text,range:range) {
                if let r = Range(match.range(at:1),in:text) { result.insert(String(text[r])) }
            }
            let ns = text as NSString
            let len = ns.length
            var idx = 0
            while idx < len {
                let ch = ns.character(at:idx)
                if ch == 10 || ch == 13 { idx += 1; continue }
                let bang = ch == 33
                if (bang && idx + 1 < len && ns.character(at:idx + 1) == 91) || (!bang && ch == 91) {
                    let labelStart = bang ? idx + 2 : idx + 1
                    var j = labelStart
                    var bracketDepth = 1
                    while j < len && bracketDepth > 0 {
                        let cj = ns.character(at:j)
                        if cj == 10 || cj == 13 { break }
                        if cj == 92, j + 1 < len { j += 2; continue }
                        if cj == 91 { bracketDepth += 1 }
                        else if cj == 93 { bracketDepth -= 1; if bracketDepth == 0 { break } }
                        j += 1
                    }
                    if bracketDepth == 0 && j + 1 < len && ns.character(at:j) == 93 && ns.character(at:j + 1) == 40 {
                        var k = j + 2
                        var depth = 1
                        while k < len && depth > 0 {
                            let ck = ns.character(at:k)
                            if ck == 10 || ck == 13 { break }
                            if ck == 40 { depth += 1 }
                            else if ck == 41 { depth -= 1 }
                            k += 1
                        }
                        if depth == 0 {
                            var target = ns.substring(with:NSRange(location:j + 2,length:(k - 1) - (j + 2))).trimmingCharacters(in:.whitespaces)
                            if target.hasPrefix("<"), let end = target.firstIndex(of:">") {
                                target = String(target[target.index(after:target.startIndex)..<end])
                            } else if let space = target.firstIndex(where: \.isWhitespace) {
                                target = String(target[..<space])
                            }
                            if !target.isEmpty { result.insert(target) }
                            idx = k
                            continue
                        }
                    }
                }
                idx += 1
            }
        }
        if text.contains("<") {
            for match in htmlImage.matches(in:text,range:range) {
                if let r = Range(match.range(at:1),in:text) {
                    let target = text[r].trimmingCharacters(in:.whitespaces)
                    if !target.isEmpty { result.insert(target) }
                }
            }
        }
        return result
    }
    static func media(_ target: String, from page: String, index: VaultIndex, folder: String? = nil) -> String? {
        guard let url = index.resolve(target,from:page), let path = relativePath(url,root:index.root),
              folder.map({ path.hasPrefix($0 + "/") }) ?? true,
              MediaKinds.isMedia(url.pathExtension.lowercased()) else { return nil }
        return path
    }
    static func relativePath(_ url: URL, root: URL) -> String? {
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return path.hasPrefix(rootPath) ? String(path.dropFirst(rootPath.count)) : nil
    }
    static func media(in targets: Set<String>, from page: String, index: VaultIndex, folder: String? = nil) -> Set<String> {
        Set(targets.compactMap { media($0,from:page,index:index,folder:folder) })
    }
    static func fileName(_ target: String) -> String {
        var value = target.split(separator:"|",maxSplits:1,omittingEmptySubsequences:false).first.map(String.init) ?? target
        value = value.split(separator:"#",maxSplits:1,omittingEmptySubsequences:false).first.map(String.init) ?? value
        value = value.removingPercentEncoding ?? value
        return (value.trimmingCharacters(in:.whitespaces) as NSString).lastPathComponent
    }
    static func usage(pages: [(path: String, text: String)], index: VaultIndex, folder: String) -> [String:[String]] {
        var result: [String:[String]] = [:]
        for page in pages {
            for media in media(in:targets(in:page.text),from:page.path,index:index,folder:folder) { result[media,default:[]].append(page.path) }
        }
        return result
    }
    static func isReferenced(_ mediaPath: String, pages: [(path: String, text: String)], index: VaultIndex, folder: String? = nil) -> Bool {
        let targetName = ((mediaPath as NSString).lastPathComponent).precomposedStringWithCanonicalMapping.lowercased()
        for page in pages {
            guard page.text.contains("[") || page.text.contains("<") else { continue }
            for target in targets(in:page.text) {
                let withoutAlias = target.split(separator:"|",maxSplits:1,omittingEmptySubsequences:false).first.map(String.init) ?? target
                let rawDecoded = (withoutAlias.removingPercentEncoding ?? withoutAlias).trimmingCharacters(in:.whitespaces)
                let rawName = (rawDecoded as NSString).lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()
                let candidateName = fileName(target).precomposedStringWithCanonicalMapping.lowercased()
                if candidateName == targetName || rawName == targetName {
                    if media(target,from:page.path,index:index,folder:folder) == mediaPath { return true }
                }
            }
        }
        return false
    }
    static func pagesOnDisk(_ index: VaultIndex) -> [(path: String, text: String)]? {
        var pages: [(path: String, text: String)] = []
        for file in index.files where ["md","markdown","canvas"].contains(file.ext) {
            if CloudFiles.isNotDownloaded(file.url) { return nil }
            guard let text = try? VaultFileIO.readMarkdown(at:file.url,allowedRoot:index.root) else { return nil }
            pages.append((file.relativePath,text))
        }
        return pages
    }
}

extension MetadataMerge {
    static func modules(base: [PageModule], local: [PageModule], disk: [PageModule]) -> [PageModule] {
        let before = Dictionary(base.map { ($0.folder, $0) }, uniquingKeysWith: { first, _ in first })
        let onDisk = Dictionary(disk.map { ($0.folder, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [PageModule] = []
        for module in local {
            if let previous = before[module.folder] {
                if let theirs = onDisk[module.folder] {
                    result.append(previous == module ? theirs : module)
                } else if previous != module {
                    result.append(module)
                }
            } else {
                result.append(module)
            }
        }
        let folders = Set(local.map(\.folder))
        result += disk.filter { !folders.contains($0.folder) && before[$0.folder] == nil }
        return result
    }
}
