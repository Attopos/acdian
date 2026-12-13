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
    func mergingUnlisted(from files: [VaultEntry]) -> WorkspaceDocument {
        let root = source.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        guard !root.isEmpty else { return self }
        let prefix = root + "/"
        var registered = Set<String>()
        var folderToGroup: [String:Int] = [:]
        var folderToSection: [String:Int] = [:]
        for (gi,group) in groups.enumerated() {
            let byTitle = (prefix + group.title).lowercased()
            if folderToGroup[byTitle] == nil { folderToGroup[byTitle] = gi }
            for card in group.items {
                if let page = card.page, !page.isEmpty {
                    registered.insert(page)
                    let dir = (page as NSString).deletingLastPathComponent.lowercased()
                    if !dir.isEmpty && dir != root.lowercased() && folderToGroup[dir] == nil {
                        folderToGroup[dir] = gi
                    }
                }
                for link in card.links ?? [] where !link.page.isEmpty {
                    registered.insert(link.page)
                }
            }
        }
        for (si,section) in sections.enumerated() {
            let byTitle = (prefix + section.title).lowercased()
            if folderToSection[byTitle] == nil { folderToSection[byTitle] = si }
            for asset in section.items where !asset.page.isEmpty {
                registered.insert(asset.page)
                let dir = (asset.page as NSString).deletingLastPathComponent.lowercased()
                if !dir.isEmpty && dir != root.lowercased() && folderToGroup[dir] == nil && folderToSection[dir] == nil {
                    folderToSection[dir] = si
                }
            }
        }
        let unlisted = files.filter { file in
            file.ext == "md"
                && !file.name.hasPrefix(".")
                && file.relativePath.hasPrefix(prefix)
                && !registered.contains(file.relativePath)
        }.sorted { a, b in
            let da = a.modified ?? .distantPast
            let db = b.modified ?? .distantPast
            if da != db { return da > db }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        guard !unlisted.isEmpty else { return self }
        var copy = self
        var groupAdditions: [Int:[WorkspaceCard]] = [:]
        var sectionAdditions: [Int:[WorkspaceAsset]] = [:]
        var unfiled: [WorkspaceCard] = []
        let cal = Calendar.current
        for file in unlisted {
            let title = (file.name as NSString).deletingPathExtension
            let dateStr: String? = file.modified.map {
                let c = cal.dateComponents([.year,.month,.day],from:$0)
                return String(format:"%04d-%02d-%02d",c.year ?? 0,c.month ?? 0,c.day ?? 0)
            }
            let dir = (file.relativePath as NSString).deletingLastPathComponent.lowercased()
            if let gi = folderToGroup[dir] {
                groupAdditions[gi,default:[]].append(WorkspaceCard(
                    id:"auto:" + file.relativePath,
                    title:title,
                    role:nil,
                    date:dateStr,
                    status:"",
                    color:copy.groups[gi].color,
                    summary:nil,
                    tags:nil,
                    page:file.relativePath,
                    links:nil
                ))
            } else if let si = folderToSection[dir] {
                sectionAdditions[si,default:[]].append(WorkspaceAsset(
                    title:title,
                    subtitle:nil,
                    icon:"doc.text",
                    color:nil,
                    badge:nil,
                    page:file.relativePath
                ))
            } else {
                unfiled.append(WorkspaceCard(
                    id:"auto:" + file.relativePath,
                    title:title,
                    role:nil,
                    date:dateStr,
                    status:"",
                    color:nil,
                    summary:nil,
                    tags:nil,
                    page:file.relativePath,
                    links:nil
                ))
            }
        }
        for (gi,cards) in groupAdditions {
            copy.groups[gi].items.insert(contentsOf:cards,at:0)
        }
        for (si,assets) in sectionAdditions {
            copy.sections[si].items.insert(contentsOf:assets,at:0)
        }
        if !unfiled.isEmpty {
            copy.groups.insert(WorkspaceGroup(id:"__unfiled__",title:"",color:nil,items:unfiled),at:0)
        }
        return copy
    }
}
