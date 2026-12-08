import Foundation

@main
struct CoreTests {
    static func main() throws {
        let fm = FileManager.default
        let fixture = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("acdian-core-\(UUID().uuidString)")
        let root = fixture.appendingPathComponent("Vault")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: fixture) }

        func put(_ path: String, _ text: String = "fixture") throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
            guard try condition() else { throw TestFailure(message) }
        }
        func relative(_ url: URL?) -> String? {
            guard let url else { return nil }
            return String(url.resolvingSymlinksInPath().path.dropFirst(root.resolvingSymlinksInPath().path.count + 1))
        }

        try put("首页.md", "# 首页")
        try put("Notes/Current.md")
        try put("Notes/Local.md")
        try put("Local.md")
        try put("Notes/picture.png")
        try put("attachment/picture.png")
        try put("attachment/deep/独有 图片.png")
        try put("attachment/Manual.pdf")
        try put("One/Duplicate.md")
        try put("Two/Duplicate.md")
        try put("Spaces/Long note.md")
        try put("Spaces/Café.md")
        try put("attachment/hash#name.png")
        try put("attachment/percent%name.png")
        try put("attachment/ leading space.png")
        try put(".obsidian/config.json")
        try put(".trash/removed.md")
        let outside = fixture.appendingPathComponent("outside.md")
        try Data("private".utf8).write(to: outside)
        try fm.createSymbolicLink(at: root.appendingPathComponent("escape.md"), withDestinationURL: outside)
        try fm.createSymbolicLink(at: root.appendingPathComponent("inside.md"), withDestinationURL: root.appendingPathComponent("首页.md"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("cycle"), withDestinationURL: root)
        try fm.createSymbolicLink(at: root.appendingPathComponent("broken.md"), withDestinationURL: root.appendingPathComponent("missing.md"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("external-folder"), withDestinationURL: fixture)

        let index = try VaultIndex(root: root)
        try check(index.entries.first?.isDirectory == true, "Folders should sort before files")
        try check(!index.files.contains { $0.relativePath.hasPrefix(".") }, "Hidden directories must be excluded")
        try check(!index.files.contains { $0.name == "escape.md" }, "Outside symlinks must be excluded")
        try check(index.files.contains { $0.name == "inside.md" }, "In-vault regular file symlinks should be included")
        try check(relative(index.resolve("[[Local#Heading|Label]]", from: "Notes/Current.md")) == "Notes/Local.md", "Exact relative path must win")
        try check(relative(index.resolve("/Local", from: "Notes/Current.md")) == "Local.md", "Vault-root paths should resolve")
        try check(relative(index.resolve("../Local.md", from: "Notes/Current.md")) == "Local.md", "Contained traversal should resolve")
        try check(index.resolve("../../outside.md", from: "Notes/Current.md") == nil, "Escaping traversal must fail")
        try check(index.resolve("/../outside.md", from: "Current.md") == nil, "Rooted traversal must fail")
        try check(index.resolve("%2E%2E/%2E%2E/outside.md", from: "Notes/Current.md") == nil, "Encoded traversal must fail")
        try check(index.resolve("Duplicate", from: "Notes/Current.md") == nil, "Duplicate basenames must remain ambiguous")
        try check(relative(index.resolve("![[独有%20图片.png|300]]", from: "Notes/Current.md")) == "attachment/deep/独有 图片.png", "Nested attachments and URL decoding should work")
        try check(relative(index.resolve("Spaces/Long%20note", from: "Notes/Current.md")) == "Spaces/Long note.md", "Extensionless vault paths should resolve")
        try check(index.resolve("Spaces/Cafe\u{0301}", from: "Notes/Current.md") != nil, "Canonically equivalent Unicode filenames should resolve")
        try check(relative(index.resolve("hash%23name.png", from: "Notes/Current.md")) == "attachment/hash#name.png", "Encoded fragment characters must stay in filenames")
        try check(relative(index.resolve("percent%25name.png", from: "Notes/Current.md")) == "attachment/percent%name.png", "Encoded percent characters must stay in filenames")
        try check(relative(index.resolve("%20leading%20space.png", from: "Notes/Current.md")) == "attachment/ leading space.png", "Encoded filename whitespace must be preserved")
        try check(relative(index.resolve(root.appendingPathComponent("attachment/hash#name.png").absoluteString, from: "Notes/Current.md")) == "attachment/hash#name.png", "Encoded file URLs must preserve hash characters")
        try check(relative(index.resolve("#^block", from: "首页.md")) == "首页.md", "Heading-only links should resolve to the current note")
        try check(relative(index.resolve("picture.png", from: "Notes/Current.md")) == "Notes/picture.png", "Relative attachment should win before basename search")
        try check(relative(index.resolve("attachment/Manual.pdf#page=2", from: "首页.md")) == "attachment/Manual.pdf", "PDF links should resolve without fragments")
        try check(index.resolve("https://example.com/Local.md", from: "首页.md") == nil, "External links must not fall back to local files")
        try check(index.resolve(outside.absoluteString, from: "首页.md") == nil, "Outside file URLs must not resolve")

        let alias = fixture.appendingPathComponent("Vault alias")
        try fm.createSymbolicLink(at: alias, withDestinationURL: root)
        let aliasedIndex = try VaultIndex(root: alias)
        try check(aliasedIndex.resolve("首页", from: "Notes/Current.md") != nil, "Symlinked vault roots should work")

        try fm.removeItem(at: root.appendingPathComponent("inside.md"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("inside.md"), withDestinationURL: outside)
        try check(index.resolve("inside.md", from: "首页.md") == nil, "Changed symlink targets must not escape the vault")

        let note = root.appendingPathComponent("首页.md")
        try check(try VaultFileIO.readMarkdown(at: note) == "# 首页", "UTF-8 text should decode")
        try VaultFileIO.saveMarkdown("# 已编辑", at: note, expectedContent: "# 首页")
        try check(try VaultFileIO.readMarkdown(at: note) == "# 已编辑", "Atomic edit should persist")
        do {
            try VaultFileIO.saveMarkdown("stale", at: note, expectedContent: "# 首页")
            throw TestFailure("Stale save must fail")
        } catch VaultCoreError.conflict { }
        try check(try VaultFileIO.readMarkdown(at: note) == "# 已编辑", "Conflict must preserve the current file")

        let editableAlias = root.appendingPathComponent("editable-alias.md")
        try fm.createSymbolicLink(at: editableAlias, withDestinationURL: note)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: note.path)
        try VaultFileIO.saveMarkdown("# 别名编辑", at: editableAlias, expectedContent: "# 已编辑", allowedRoot: root)
        try check(try VaultFileIO.readMarkdown(at: note, allowedRoot: root) == "# 别名编辑", "Saving an alias must update its real target")
        try check(try editableAlias.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true, "Atomic save must preserve a symbolic link")
        try check((try fm.attributesOfItem(atPath: note.path)[.posixPermissions] as? NSNumber)?.intValue == 0o600, "Atomic save should preserve existing file permissions")
        do {
            try VaultFileIO.saveMarkdown("overwrite", at: note, expectedContent: nil, allowedRoot: root)
            throw TestFailure("Create-only save must not overwrite an existing file")
        } catch VaultCoreError.conflict { }
        do {
            _ = try VaultFileIO.readMarkdown(at: root.appendingPathComponent("inside.md"), allowedRoot: root)
            throw TestFailure("Reading an alias repointed outside the vault must fail")
        } catch VaultCoreError.unsafeLocation { }
        do {
            try VaultFileIO.saveMarkdown("overwrite", at: root.appendingPathComponent("inside.md"), expectedContent: "private", allowedRoot: root)
            throw TestFailure("Saving an alias repointed outside the vault must fail")
        } catch VaultCoreError.unsafeLocation { }
        try check(try String(contentsOf: outside, encoding: .utf8) == "private", "A rejected unsafe save must preserve outside content")
        let created = root.appendingPathComponent("New.md")
        try VaultFileIO.saveMarkdown("# 新笔记", at: created, expectedContent: nil, allowedRoot: root)
        try check(try VaultFileIO.readMarkdown(at: created, allowedRoot: root) == "# 新笔记", "Create-only save should create new notes")
        try check(!fm.contentsOfDirectory(atPath: root.path).contains { $0.hasPrefix(".acdian-") }, "Save must clean temporary files")
        let bom = root.appendingPathComponent("BOM.md")
        try Data([0xEF, 0xBB, 0xBF] + Array("正文".utf8)).write(to: bom)
        try check(try VaultFileIO.readMarkdown(at: bom) == "正文", "UTF-8 BOM should not appear in text")
        try VaultFileIO.saveMarkdown("修改", at: bom, expectedContent: "正文")
        try check(try Data(contentsOf: bom).starts(with: [0xEF, 0xBB, 0xBF]), "Existing BOM should be preserved")
        try check(try VaultFileIO.readMarkdown(at: bom) == "修改", "BOM save should round-trip")

        let invalid = root.appendingPathComponent("invalid.md")
        try Data([0xFF, 0xFE, 0x00]).write(to: invalid)
        do {
            _ = try VaultFileIO.readMarkdown(at: invalid)
            throw TestFailure("Invalid UTF-8 must be rejected")
        } catch VaultCoreError.invalidUTF8 { }
        let updates = fixture.appendingPathComponent("Updates")
        func write(_ path: String) throws {
            let url = updates.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("page".utf8).write(to: url)
        }
        for path in ["Inbox/Draft.md", "Inbox/Café note.md", "🇺🇸 English/words/abate.md", "🇺🇸 English/words/Zeal.md", "Archive/old.md", "Archive/picture.png", "top.md"] { try write(path) }
        var updated = try VaultIndex(root: updates)
        let organizer = PageOrganizer(root: updated.root)
        func matchesScan(_ what: String) throws {
            let scanned = try VaultIndex(root: updates)
            try check(updated.files.map(\.relativePath) == scanned.files.map(\.relativePath), "\(what): files are listed as a scan lists them")
            func resolved(_ index: VaultIndex, _ target: String) -> String? { index.resolve(target, from: "")?.resolvingSymlinksInPath().path }
            func tree(_ list: [VaultEntry]) -> [String] { list.flatMap { [$0.relativePath] + tree($0.children ?? []) } }
            try check(tree(updated.entries) == tree(scanned.entries), "\(what): the tree matches a scan")
            for file in scanned.files {
                let base = (file.name as NSString).deletingPathExtension
                for target in [file.relativePath, file.name, base, base.uppercased(), file.relativePath.lowercased()] {
                    try check(resolved(updated, target) == resolved(scanned, target), "\(what): \(target) resolves as after a scan")
                }
                try check(file.ext == file.url.pathExtension.lowercased(), "\(what): \(file.name) keeps its extension")
            }
            for gone in ["Draft", "Inbox/Draft.md", "abate", "Archive/old.md", "words/abate"] {
                try check(resolved(updated, gone) == resolved(scanned, gone), "\(what): \(gone) resolves as after a scan")
            }
        }
        var newPath = try organizer.move("Inbox/Draft.md", to: PageDropTarget(folder: "Archive"))
        updated = updated.moving("Inbox/Draft.md", to: newPath); try matchesScan("Moving a page")
        newPath = try organizer.move("🇺🇸 English/words", to: PageDropTarget(folder: "Inbox"))
        updated = updated.moving("🇺🇸 English/words", to: newPath); try matchesScan("Moving a folder")
        newPath = try organizer.move("top.md", to: PageDropTarget(folder: "Archive", anchor: "old.md", after: false))
        updated = updated.moving("top.md", to: newPath); try matchesScan("Moving a page before another")
        newPath = try organizer.move("Archive/top.md", to: PageDropTarget(folder: "Archive", anchor: "picture.png", after: true))
        try check(newPath == "Archive/top.md", "Reordering a page keeps its path")
        updated = updated.moving("Archive/top.md", to: newPath); try matchesScan("Reordering a page within its folder")
        newPath = try organizer.rename("Inbox/words", to: "vocabulary")
        updated = updated.renaming("Inbox/words", to: newPath); try matchesScan("Renaming a folder")
        try fm.removeItem(at: updates.appendingPathComponent("Archive/old.md"))
        updated = updated.removing("Archive/old.md"); try matchesScan("Removing a page")
        try write("Archive/new.md")
        updated = updated.addingFile(try VaultIndex(root: updates).files.first { $0.relativePath == "Archive/new.md" }!); try matchesScan("Adding a page")
        try fm.createDirectory(at: updates.appendingPathComponent("Inbox/Empty"), withIntermediateDirectories: false)
        updated = updated.addingFolder("Inbox/Empty"); try matchesScan("Adding a folder")

        try put("Comments/Page.md", "text")
        try PageComments.write("{\"version\":1}", page: "Comments/Page.md", root: root)
        try check(fm.fileExists(atPath: root.appendingPathComponent("Comments/.Page.md.comments.json").path), "Comments are stored in a hidden file beside the page")
        func version1(_ json: String?) -> Bool { PageComments.isValid(json) && json!.contains("\"version\":1") }
        try check(version1(PageComments.read(page: "Comments/Page.md", root: root)), "Stored comments read back")
        try check(try VaultIndex(root: root).files.allSatisfy { !$0.name.hasSuffix(".comments.json") }, "Comment files never show as pages")
        let commentOrganizer = PageOrganizer(root: root)
        let renamedPage = try commentOrganizer.rename("Comments/Page.md", to: "Renamed.md")
        try check(version1(PageComments.read(page: renamedPage, root: root)) && PageComments.read(page: "Comments/Page.md", root: root) == nil, "Comments follow a renamed page")
        let movedPage = try commentOrganizer.move(renamedPage, to: PageDropTarget(folder: ""))
        try check(version1(PageComments.read(page: movedPage, root: root)), "Comments follow a moved page")
        try PageComments.write("{}", page: "Comments/Gone.md", root: root)
        try check(!fm.fileExists(atPath: root.appendingPathComponent("Comments/.Gone.md.comments.json").path), "No comments are written for a page that is not there")
        try PageComments.write(nil, page: movedPage, root: root)
        try check(PageComments.read(page: movedPage, root: root) == nil, "Removing the last comment removes the file")
        var unsafeRejected = false
        do { try PageComments.write("{}", page: "../Outside.md", root: root) } catch { unsafeRejected = true }
        try check(unsafeRejected, "Comments cannot be written outside the pages folder")

        let knowledgeIndex = try VaultIndex(root: root)
        try check(knowledgeIndex.missingMarkdownPath(for: "BrandNew", from: "Notes/Current.md") == "Notes/BrandNew.md", "Unambiguous missing wiki target resolves to sibling Markdown path")
        try check(knowledgeIndex.missingMarkdownPath(for: "/RootNew", from: "Notes/Current.md") == "RootNew.md", "Rooted missing wiki target resolves at vault root")
        try check(knowledgeIndex.missingMarkdownPath(for: "Duplicate", from: "Notes/Current.md") == nil, "Ambiguous duplicate basename must not auto-create")
        try check(knowledgeIndex.missingMarkdownPath(for: "missing.png", from: "Notes/Current.md") == nil, "Non-Markdown asset must not auto-create")
        try check(knowledgeIndex.missingMarkdownPath(for: "../../escape", from: "Notes/Current.md") == nil, "Traversal escaping vault must not auto-create")

        let sampleNote = """
        ---
        tags: [AI, "策略/运营"]
        ---
        # 示例笔记

        开篇导语 ^intro-block

        ## 核心结论

        第一条结论 #复盘 #ff2d78 `#codeTag`

        ### 子结论

        细节说明

        ## 下一步

        后续动作
        """
        try check(MarkdownKnowledge.extractEmbed(from: sampleNote, fragment: "", pageName: "示例笔记").hasPrefix("开篇导语"), "Whole-note embed strips frontmatter and matching title heading")
        let sectionEmbed = MarkdownKnowledge.extractEmbed(from: sampleNote, fragment: "核心结论", pageName: "示例笔记")
        try check(sectionEmbed.contains("第一条结论") && sectionEmbed.contains("### 子结论") && !sectionEmbed.contains("后续动作"), "Section embed captures nested subheadings and stops at peer heading")
        try check(MarkdownKnowledge.extractEmbed(from: sampleNote, fragment: "^intro-block", pageName: "示例笔记") == "开篇导语", "Block embed extracts paragraph and strips block ID marker")
        try check(MarkdownKnowledge.tags(in: sampleNote) == ["AI", "策略/运营", "复盘"], "Tags combine frontmatter and inline tags while skipping hex colors and code")

        let mentions = MarkdownKnowledge.findUnlinkedMentions(of: ["核心结论", "AI"], in: "这里提到了核心结论，但没有链接 [[核心结论]]，以及 AI agent 与 `AI` 代码。")
        try check(mentions.count == 2 && mentions[0].match == "核心结论" && mentions[1].match == "AI", "Unlinked mentions find prose matches while skipping existing links and inline code")

        let rwRoot = fixture.appendingPathComponent("RewriteVault")
        for (p, body) in [
            "A/Source.md": "Link [[Target#Sec|别名]] and ![[Target^b1]] and [MD](Target.md#Sec) and `[[Target]]`\n```\n[[Target]]\n```",
            "A/Target.md": "# Target\n",
            "B/Other.md": "From B [[A/Target]]"
        ] {
            let u = rwRoot.appendingPathComponent(p)
            try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(body.utf8).write(to: u)
        }
        let beforeRW = try VaultIndex(root: rwRoot)
        let afterRename = beforeRW.renaming("A/Target.md", to: "A/Renamed.md")
        let rewritten = MarkdownKnowledge.rewriteLinks(
            in: try String(contentsOf: rwRoot.appendingPathComponent("A/Source.md"), encoding: .utf8),
            oldSourcePath: "A/Source.md",
            newSourcePath: "A/Source.md",
            before: beforeRW,
            after: afterRename,
            moved: ["A/Target.md": "A/Renamed.md"]
        )
        try check(rewritten.contains("[[Renamed#Sec|别名]]") && rewritten.contains("![[Renamed^b1]]") && rewritten.contains("[MD](Renamed.md#Sec)") && rewritten.contains("`[[Target]]`"), "Link rewriter updates wiki, embed, and markdown links while keeping code spans literal")

        let tplOut = MarkdownKnowledge.substituteTemplate("# {{title}}\n\n日期：{{date}} 模块：{{module}}", title: "周报", moduleName: "Arena")
        try check(!tplOut.hasPrefix("# ") && tplOut.contains("模块：Arena") && !tplOut.contains("{{date}}"), "Template substitution strips duplicate title heading and expands variables")

        print("VaultCore: all index, link, attachment, safety, and save tests passed")
    }
}

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
