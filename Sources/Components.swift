import Foundation

enum ComponentKind: String, CaseIterable, Identifiable, Codable {
    case cardIndex = "card-index"
    case roadmap
    case workspace
    var id: String { rawValue }
    var title: String {
        switch self { case .cardIndex: return "卡片索引"; case .roadmap: return "知识路线图"; case .workspace: return "工作台" }
    }
    var summary: String {
        switch self {
        case .cardIndex: return "把文件夹里的每个页面显示成卡片，带字母栏和搜索，适合单词表和术语表。"
        case .roadmap: return "把文件夹里的页面连成一张知识地图，看清概念之间的依赖、应用和相关。"
        case .workspace: return "以看板卡片和资料底座组织模块首页，直观查看进度与文件关联。"
        }
    }
    var icon: String {
        switch self { case .cardIndex: return "rectangle.grid.2x2"; case .roadmap: return "point.3.connected.trianglepath.dotted"; case .workspace: return "square.grid.2x2" }
    }
    var color: String {
        switch self { case .cardIndex: return "pink"; case .roadmap: return "plum"; case .workspace: return "amber" }
    }
    var hidesSourceByDefault: Bool { self == .cardIndex }
}

struct ComponentInstance: Codable, Equatable {
    var component: ComponentKind
    var source: String
    var hideSource = false
    var columns = ComponentInstance.defaultColumns
    static let defaultColumns = 6, columnRange = 2...10
    var saved: [String] = []
    var unsaved: [String: Double] = [:]

    private enum CodingKeys: String, CodingKey { case component, source, hideSource, columns, saved, unsaved }
    init(component: ComponentKind, source: String, hideSource: Bool = false, columns: Int = ComponentInstance.defaultColumns, saved: [String] = []) {
        self.component = component; self.source = source; self.hideSource = hideSource; self.columns = columns; self.saved = saved
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy:CodingKeys.self)
        component = try values.decode(ComponentKind.self,forKey:.component)
        source = try values.decodeIfPresent(String.self,forKey:.source) ?? ""
        hideSource = try values.decodeIfPresent(Bool.self,forKey:.hideSource) ?? false
        columns = min(max(try values.decodeIfPresent(Int.self,forKey:.columns) ?? Self.defaultColumns,Self.columnRange.lowerBound),Self.columnRange.upperBound)
        saved = try values.decodeIfPresent([String].self,forKey:.saved) ?? []
        unsaved = try values.decodeIfPresent([String:Double].self,forKey:.unsaved) ?? [:]
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy:CodingKeys.self)
        try values.encode(component,forKey:.component); try values.encode(source,forKey:.source)
        try values.encode(hideSource,forKey:.hideSource); try values.encode(columns,forKey:.columns)
        if !saved.isEmpty { try values.encode(saved,forKey:.saved) }
        if !unsaved.isEmpty { try values.encode(unsaved,forKey:.unsaved) }
    }
    static func toggled(_ key: String, in saved: [String]) -> [String] {
        saved.contains(key) ? saved.filter { $0 != key } : saved + [key]
    }
}

enum ComponentStore {
    static let fileExtension = "acdian"
    static func read(_ url: URL) -> ComponentInstance? {
        guard let data = try? Data(contentsOf:url), data.count < RoadmapDocument.maxBytes else { return nil }
        return try? JSONDecoder().decode(ComponentInstance.self,from:data)
    }
    static func encode(_ instance: ComponentInstance) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        return try encoder.encode(instance)
    }
    static func cardNote(_ text: String) -> String {
        var inDefinitions = false, fallback = "", definitions: [String] = []
        for raw in text.split(separator:"\n",omittingEmptySubsequences:true) {
            let line = raw.trimmingCharacters(in:.whitespaces)
            if line.hasPrefix("#") { if inDefinitions && !definitions.isEmpty { break }; inDefinitions = line.lowercased().hasPrefix("## definition"); continue }
            if line.isEmpty || line.hasPrefix("```") || line.hasPrefix("![") { continue }
            let plain = clean(line)
            if inDefinitions, line.hasPrefix("- "), plain.contains(where: { $0.isLetter }) { definitions.append(plain) }
            if fallback.isEmpty, !plain.isEmpty, !line.hasPrefix(">"), !line.hasPrefix("UK /"), !line.hasPrefix("US /") { fallback = plain }
        }
        let note = definitions.isEmpty ? fallback : definitions.joined(separator:"; ")
        return note.count > 400 ? String(note.prefix(397)) + "…" : note
    }
    private static func clean(_ line: String) -> String {
        var text = line
        if text.hasPrefix("- ") { text.removeFirst(2) }
        if text.hasPrefix("*"), let end = text.dropFirst().firstIndex(of:"*") { text = String(text[text.index(after:end)...]) }
        text = text.replacingOccurrences(of:"\\",with:"").replacingOccurrences(of:"**",with:"").replacingOccurrences(of:"==",with:"")
        text = text.trimmingCharacters(in:.whitespaces)
        return text
    }
}
