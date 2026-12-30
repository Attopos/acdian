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
        let rootLower = root.lowercased()
        let prefix = root + "/"
        var registered = Set<String>()
        var folderToGroup: [String:Int] = [:]
        var folderToSection: [String:Int] = [:]
        var groupDirCounts: [String:[Int:Int]] = [:]
        var sectionDirCounts: [String:[Int:Int]] = [:]
        var ownedPrefixes = Set<String>()

        func topSubfolder(of path: String) -> String? {
            guard path.hasPrefix(prefix) else { return nil }
            let rest = String(path.dropFirst(prefix.count))
            guard let slash = rest.firstIndex(of:"/") else { return nil }
            return (prefix + rest[..<slash]).lowercased()
        }

        for (gi,group) in groups.enumerated() {
            let byTitle = (prefix + group.title).lowercased()
            if folderToGroup[byTitle] == nil { folderToGroup[byTitle] = gi }
            for card in group.items {
                if let page = card.page, !page.isEmpty {
                    registered.insert(page)
                    let dir = (page as NSString).deletingLastPathComponent.lowercased()
                    if !dir.isEmpty && dir != rootLower {
                        groupDirCounts[dir,default:[:]][gi,default:0] += 1
                        if let top = topSubfolder(of:page), folderToGroup[top] == nil {
                            ownedPrefixes.insert(top)
                        }
                    }
                }
                for link in card.links ?? [] where !link.page.isEmpty {
                    registered.insert(link.page)
                }
            }
        }
        for (dir,counts) in groupDirCounts where folderToGroup[dir] == nil {
            if let best = counts.max(by: { $0.value < $1.value }), best.value >= 2 {
                folderToGroup[dir] = best.key
                ownedPrefixes.remove(dir)
            }
        }
        for (si,section) in sections.enumerated() {
            let byTitle = (prefix + section.title).lowercased()
            if folderToSection[byTitle] == nil { folderToSection[byTitle] = si }
            for asset in section.items where !asset.page.isEmpty {
                registered.insert(asset.page)
                let dir = (asset.page as NSString).deletingLastPathComponent.lowercased()
                if !dir.isEmpty && dir != rootLower {
                    sectionDirCounts[dir,default:[:]][si,default:0] += 1
                    ownedPrefixes.insert(dir)
                    if let top = topSubfolder(of:asset.page), folderToGroup[top] == nil && folderToSection[top] == nil {
                        ownedPrefixes.insert(top)
                    }
                }
            }
        }
        for (dir,counts) in sectionDirCounts where folderToGroup[dir] == nil && folderToSection[dir] == nil {
            if let best = counts.max(by: { $0.value < $1.value }), best.value >= 2 {
                folderToSection[dir] = best.key
            }
        }

        let skipAuxFolders: Set<String> = ["refs","assets","build","templates","shots","files"]
        let unlisted = files.filter { file in
            guard file.ext == "md",
                  !file.name.hasPrefix("."),
                  file.relativePath.hasPrefix(prefix),
                  !registered.contains(file.relativePath) else { return false }
            let dir = (file.relativePath as NSString).deletingLastPathComponent.lowercased()
            if folderToGroup[dir] != nil || folderToSection[dir] != nil { return true }
            if dir == rootLower { return true }
            for owned in ownedPrefixes {
                if dir == owned || dir.hasPrefix(owned + "/") { return false }
            }
            let relParts = file.relativePath.dropFirst(prefix.count).split(separator:"/").dropLast().map { $0.lowercased() }
            if relParts.contains(where: { skipAuxFolders.contains($0) }) { return false }
            return true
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

struct WorkspaceEntryItem: Identifiable {
    let id: String
    let title: String
    let domain: String
    let role: String?
    let status: String
    let summary: String?
    let links: [WorkspaceLink]
    let page: String?
    let date: String
    let groupOrder: Int
    let order: Int
    let haystack: String
}

extension WorkspaceDocument {
    @MainActor func unifiedItems(for file: VaultEntry, model: AppModel, needle: String) -> [WorkspaceEntryItem] {
        let base: [WorkspaceEntryItem] = model.memo("wsItems:\(file.relativePath):\(file.modified?.timeIntervalSince1970 ?? 0)") {
            var list: [WorkspaceEntryItem] = []
            var order = 0
            var groupOrder = 0
            for group in groups {
                groupOrder += 1
                for card in group.items {
                    order += 1
                    let parts = [card.title, group.title, card.role ?? "", card.status, card.summary ?? ""] + (card.tags ?? []) + (card.links ?? []).map(\.title)
                    list.append(WorkspaceEntryItem(
                        id: "g:\(group.id):\(card.id)",
                        title: card.title,
                        domain: group.title,
                        role: card.role?.trimmingCharacters(in: .whitespacesAndNewlines),
                        status: card.status.trimmingCharacters(in: .whitespacesAndNewlines),
                        summary: card.summary?.trimmingCharacters(in: .whitespacesAndNewlines),
                        links: card.links ?? [],
                        page: card.page,
                        date: card.date ?? "",
                        groupOrder: groupOrder,
                        order: order,
                        haystack: AppModel.searchFold(parts.joined(separator: "\n"))
                    ))
                }
            }
            for section in sections {
                groupOrder += 1
                for asset in section.items {
                    order += 1
                    let parts = [asset.title, section.title, asset.subtitle ?? "", asset.badge ?? ""]
                    list.append(WorkspaceEntryItem(
                        id: "s:\(section.id):\(asset.id)",
                        title: asset.title,
                        domain: section.title,
                        role: asset.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                        status: (asset.badge ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        summary: nil,
                        links: [],
                        page: asset.page,
                        date: "",
                        groupOrder: groupOrder,
                        order: order,
                        haystack: AppModel.searchFold(parts.joined(separator: "\n"))
                    ))
                }
            }
            return list
        }
        return needle.isEmpty ? base : base.filter { $0.haystack.contains(needle) }
    }

    func resolveEntry(_ raw: String, in files: [VaultEntry]?) -> VaultEntry? {
        Self.resolveEntry(raw,in:files,source:source)
    }

    static func resolveEntry(_ raw: String, in files: [VaultEntry]?, source: String? = nil) -> VaultEntry? {
        guard let files else { return nil }
        if let exact = files.first(where: { $0.relativePath == raw }) { return exact }
        if let source {
            let cleanSource = source.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
            if !cleanSource.isEmpty {
                let rel = cleanSource + "/" + raw
                if let exactRel = files.first(where: { $0.relativePath == rel }) { return exactRel }
                if !raw.lowercased().hasSuffix(".md") {
                    let relMd = rel + ".md"
                    if let exactRelMd = files.first(where: { $0.relativePath == relMd }) { return exactRelMd }
                }
                let stem = (raw as NSString).lastPathComponent
                let prefix = cleanSource + "/"
                if let inSource = files.first(where: {
                    $0.relativePath.hasPrefix(prefix) && ($0.name == stem || ($0.name as NSString).deletingPathExtension == stem)
                }) {
                    return inSource
                }
            }
        }
        let stem = (raw as NSString).lastPathComponent
        return files.first(where: { $0.name == stem || ($0.name as NSString).deletingPathExtension == stem })
    }
}
