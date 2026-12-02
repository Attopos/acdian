import Foundation

struct WorkspaceLink: Codable, Equatable, Identifiable {
    var title: String
    var page: String
    var icon: String?
    var id: String { title + "|" + page }
}

struct WorkspaceCard: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var role: String?
    var date: String?
    var status: String
    var color: String?
    var summary: String?
    var tags: [String]?
    var page: String?
    var links: [WorkspaceLink]?
}

struct WorkspaceGroup: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var color: String?
    var items: [WorkspaceCard]
}

struct WorkspaceAsset: Codable, Equatable, Identifiable {
    var title: String
    var subtitle: String?
    var icon: String?
    var color: String?
    var badge: String?
    var page: String
    var id: String { title + "|" + page }
}

struct WorkspaceSection: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var items: [WorkspaceAsset]
}

struct WorkspaceDocument: Codable, Equatable {
    static let maxBytes = 512 * 1024
    var component = ComponentKind.workspace.rawValue
    var source: String
    var title: String
    var subtitle: String?
    var groups: [WorkspaceGroup]
    var sections: [WorkspaceSection]

    static func read(_ url: URL) -> WorkspaceDocument? {
        guard let data = try? Data(contentsOf:url), data.count < maxBytes,
              let doc = try? JSONDecoder().decode(WorkspaceDocument.self,from:data),
              doc.component == ComponentKind.workspace.rawValue else { return nil }
        return doc
    }
    static func empty(source: String, title: String) -> WorkspaceDocument {
        WorkspaceDocument(source:source,title:title,subtitle:nil,groups:[],sections:[])
    }
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
