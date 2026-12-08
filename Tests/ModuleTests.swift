import Foundation
import AppKit

extension AppModel {
    @MainActor func sidebarEntriesOf(_ folder: String) -> [String] { index.flatMap { AppModel.entry(folder,in:$0.entries) }?.children?.map(\.name) ?? [] }
}
@main
struct ModuleTests {
    @MainActor static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("acdian-module-tests-\(UUID().uuidString)",isDirectory:true)
        var suites: [String] = []
        defer {
            try? fm.removeItem(at:base)
            for suite in suites { UserDefaults(suiteName:suite)?.removePersistentDomain(forName:suite) }
        }
        var checks = 0
        func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
            if try !condition() { throw NSError(domain:"ModuleTest",code:1,userInfo:[NSLocalizedDescriptionKey:message]) }
            checks += 1
        }
        func pause(_ interval: TimeInterval) async { try? await Task.sleep(nanoseconds:UInt64(interval * 1_000_000_000)) }
        func eventually(_ message: String, _ condition: () -> Bool) async throws {
            for _ in 0..<300 { if condition() { checks += 1; return }; await pause(0.01) }
            throw NSError(domain:"ModuleTest",code:2,userInfo:[NSLocalizedDescriptionKey:message])
        }
        func vault(_ name: String, _ files: [String:String]) throws -> URL {
            let root = base.appendingPathComponent(name,isDirectory:true)
            for (path,content) in files {
                let url = root.appendingPathComponent(path)
                try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
                if path.hasSuffix("/") { try fm.createDirectory(at:url,withIntermediateDirectories:true) } else { try Data(content.utf8).write(to:url) }
            }
            return root.standardizedFileURL.resolvingSymlinksInPath()
        }
        func model(_ root: URL, suite: String? = nil, delay: TimeInterval = 0) async throws -> AppModel {
            let name = suite ?? "acdian-module-tests-\(UUID().uuidString)"
            if suite == nil { suites.append(name) }
            let model = AppModel(preferences:UserDefaults(suiteName:name)!,pagesRoot:root,autosaveDelay:5,attachmentCleanupDelay:delay)
            try await eventually("The pages folder loads") { model.index != nil && !model.loading }
            return model
        }
        func open(_ model: AppModel, _ path: String) async throws {
            guard let file = model.index?.files.first(where: { $0.relativePath == path }) else { throw NSError(domain:"ModuleTest",code:3,userInfo:[NSLocalizedDescriptionKey:"Missing \(path)"]) }
            model.open(file,skipConfirmation:true,fromDisk:true)
            try await eventually("\(path) opens") { model.currentPagePath == path && !model.loading }
        }
        func cleanup(_ model: AppModel) async {
            var done = false
            model.runAttachmentCleanup { done = true }
            for _ in 0..<300 where !done { await pause(0.01) }
            await pause(0.4)
        }
        let png = String(decoding:Data([0x89,0x50,0x4E,0x47]),as:UTF8.self)

        let root = try vault("Vault",[
            "AGENTS.md":"# Agents\n",
            "Attachments/pic.png":png, "Attachments/shared.png":png, "Attachments/clip.mp4":"video", "Attachments/Old/kept.png":png,
            "Languages/Greek.md":"# Greek\n\nalpha", "Languages/English/GRE/abate.md":"# abate\n\nalpha",
            "Teaching/Lesson.md":"# Lesson\n\n![[pic.png|300]]\n\nalpha", "Teaching/Other.md":"# Other\n\n![[shared.png]]\n",
            "wandering-wondering/Essay.md":"# Essay\n\n![shared](../Attachments/shared.png \"title\")\n",
            ".acdian-order.json":#"{"":["wandering-wondering","Languages","Teaching","Attachments","AGENTS.md"]}"#,
        ])
        let discovered = ModuleStore.discover(root:root)
        try check(discovered.map(\.folder) == ["wandering-wondering","Languages","Teaching","Attachments"],"Top-level folders become modules in sidebar order")
        try check(discovered.first { $0.folder == "Attachments" }?.kind == .attachments && discovered.filter { $0.kind == .attachments }.count == 1,"Only the Attachments folder manages attachments")
        try check(discovered.first { $0.folder == "Teaching" }?.icon == "graduationcap" && discovered.first { $0.folder == "Languages" }?.icon == "character.bubble","Known folders get fitting icons")
        try check(!fm.fileExists(atPath:root.appendingPathComponent(ModuleStore.fileName).path),"Reading modules never writes a file by itself")
        try check(AttachmentReferences.targets(in:"![[a.png|300]] [[Page#Part]] ![x](<b c.png>) [y](d.png \"t\")") == ["a.png|300","Page#Part","b c.png","d.png"],"Wiki and Markdown link targets are read as written")

        let suite = "acdian-module-tests-\(UUID().uuidString)"; suites.append(suite)
        var app = try await model(root,suite:suite)
        try check(app.presentModules.count == 4 && app.activeModule == nil && app.sidebarEntries.count == 5,"Without a module open the sidebar shows every page")

        app.enterModule("Languages")
        try check(app.sidebarEntries.map(\.name) == ["English","Greek.md"],"An open module lists only its own folder")
        app.query = "alpha"
        try check(app.matches.contains { $0.relativePath == "Teaching/Lesson.md" } && app.matches.contains { $0.relativePath == "Languages/Greek.md" },"Search finds matches across all folders even when a module is open")
        app.query = "greek"
        let grouped = app.sidebarSearchResults()
        try check(grouped.names.map(\.relativePath) == ["Languages/Greek.md"] && grouped.content.isEmpty,"Filename matches appear in the names group first")
        app.query = "alpha"
        let contentGrouped = app.sidebarSearchResults()
        try check(contentGrouped.names.isEmpty && contentGrouped.content.contains { $0.entry.relativePath == "Teaching/Lesson.md" && $0.snippet.localizedCaseInsensitiveContains("alpha") },"Body matches appear in the content group with snippets")
        app.enterModule(nil)
        try check(app.query.isEmpty,"Changing module clears the search")

        app.setModuleHidden("Attachments",true)
        try check(!app.sidebarEntries.contains { $0.name == "Attachments" } && fm.fileExists(atPath:root.appendingPathComponent(ModuleStore.fileName).path),"A hidden module leaves the sidebar and the choice is saved")
        app.query = "clip"
        try check(app.matches.isEmpty,"Search skips hidden modules")
        app.query = ""

        app.enterModule("Teaching")
        app.newPageFromEditor()
        try await eventually("A draft starts") { app.isDraft }
        app.draftTitle = "Plan"; app.text = "Body"
        try check(app.save() && fm.fileExists(atPath:root.appendingPathComponent("Teaching/Plan.md").path),"A page started in a module is saved in its folder")
        try check(app.index?.files.contains { $0.relativePath == "Teaching/Plan.md" } == true && app.sidebarEntries.contains { $0.relativePath == "Teaching/Plan.md" },"The new page shows in the module's sidebar at once")

        try check(app.createModule(name:"Projects",icon:"briefcase",color:"teal") && app.activeModuleID == "Projects","Creating a module opens it")
        var isFolder: ObjCBool = false
        try check(fm.fileExists(atPath:root.appendingPathComponent("Projects").path,isDirectory:&isFolder) && isFolder.boolValue,"A new module makes its folder")
        try check(!app.createModule(name:"projects",icon:"star",color:"pink") && app.error != nil,"A second module with the same folder is refused")
        app.error = nil
        let reopened = try await model(root,suite:suite)
        try check(reopened.modules.map(\.folder) == ["wandering-wondering","Languages","Teaching","Attachments","Projects"] && reopened.modules.first { $0.folder == "Attachments" }?.hidden == true,"Modules and their settings survive a relaunch")
        try check(reopened.currentPagePath == "Teaching/Plan.md" && reopened.activeModuleID == "Teaching","After a relaunch the sidebar shows the module of the restored front page")
        app.updateModule("Projects",name:"Work",icon:"hammer",color:"amber")
        try check(app.modules.last?.name == "Work" && app.modules.last?.folder == "Projects","Editing a module changes its name but not its folder")
        app.removeModule("Projects")
        try check(app.activeModuleID == nil && fm.fileExists(atPath:root.appendingPathComponent("Projects").path),"Removing a module keeps its folder")

        try check(app.createModule(name:"Scratch",icon:"star",color:"sky"),"A module to delete is created")
        try Data("# Note\n".utf8).write(to:root.appendingPathComponent("Scratch/Note.md"))
        var deleted: Bool?
        app.deleteModule("Scratch") { deleted = $0 }
        try await eventually("The module is deleted") { deleted != nil }
        try check(deleted == true && app.activeModuleID == nil && !fm.fileExists(atPath:root.appendingPathComponent("Scratch").path),"Deleting a module moves its folder away and leaves the module")
        try check(!app.presentModules.contains { $0.folder == "Scratch" } && app.trashEntries.contains { $0.originalRelativePath == "Scratch" },"The deleted module leaves the launcher and its folder is in the trash")
        if let entry = app.trashEntries.first(where: { $0.originalRelativePath == "Scratch" }) { try check(app.restoreFromTrash(entry),"The folder is restored") }
        try await eventually("The restored module returns") { app.presentModules.contains { $0.folder == "Scratch" && $0.icon == "star" } }
        try check(fm.fileExists(atPath:root.appendingPathComponent("Scratch/Note.md").path),"Restoring brings back the module's pages")
        var refused: Bool?
        app.deleteModule("Attachments") { refused = $0 }
        try check(refused == false && fm.fileExists(atPath:root.appendingPathComponent("Attachments").path),"The Attachments module cannot be deleted")

        app.enterModule("Languages")
        try await open(app,"Teaching/Lesson.md")
        try check(app.activeModuleID == "Teaching","Opening a page from another module switches the sidebar to it")
        app.enterModule(nil)
        try await open(app,"wandering-wondering/Essay.md")
        try check(app.activeModuleID == nil,"Without a module open, opening a page keeps the full sidebar")

        try await open(app,"Teaching/Lesson.md")
        app.text = "# Lesson\n\nalpha"
        try check(app.save(),"The page without its image saves")
        await cleanup(app)
        try check(!fm.fileExists(atPath:root.appendingPathComponent("Attachments/pic.png").path) && app.trashEntries.contains { $0.originalRelativePath == "Attachments/pic.png" },"An image no page links to goes to the trash")
        try check(app.index?.files.contains { $0.relativePath == "Attachments/pic.png" } == false,"The trashed image leaves the index")

        app.text = "# Lesson\n\n![[pic.png|300]]\n\nalpha"
        try check(app.save(),"The page with the image again saves")
        try check(fm.fileExists(atPath:root.appendingPathComponent("Attachments/pic.png").path) && !app.trashEntries.contains { $0.originalRelativePath == "Attachments/pic.png" },"Linking a trashed image again restores it")
        try check(app.index?.resolve("pic.png",from:"Teaching/Lesson.md") != nil,"The restored image resolves at once")

        try await open(app,"Teaching/Other.md")
        app.text = "# Other\n"
        try check(app.save(),"Removing a shared image saves")
        await cleanup(app)
        try check(fm.fileExists(atPath:root.appendingPathComponent("Attachments/shared.png").path),"An image still linked from another page (Markdown link, relative path) stays")

        try await open(app,"Teaching/Lesson.md")
        app.text = "# Lesson\n\n![[pic.png|500]]\n\nalpha"
        try check(app.save(),"Resizing an image saves")
        await cleanup(app)
        try check(fm.fileExists(atPath:root.appendingPathComponent("Attachments/pic.png").path),"Changing an embed's size keeps the image")

        let slow = try await model(root,suite:suite,delay:60)
        try await open(slow,"Teaching/Lesson.md")
        slow.text = "# Lesson\n\nalpha"
        try check(slow.save(),"Cutting an image saves")
        slow.text = "# Lesson\n\nalpha\n\n![[pic.png]]"
        try check(slow.save(),"Pasting it back saves")
        await cleanup(slow)
        try check(fm.fileExists(atPath:root.appendingPathComponent("Attachments/pic.png").path),"An image linked again within the delay stays")

        try await open(app,"Teaching/Lesson.md")
        app.text = "# Lesson\n\nalpha"
        try check(app.save(),"Removing the image saves")
        app.text = "# Lesson\n\nalpha ![[pic.png]]"
        await cleanup(app)
        try check(fm.fileExists(atPath:root.appendingPathComponent("Attachments/pic.png").path),"An image linked in unsaved editor text stays")

        try Data(png.utf8).write(to:root.appendingPathComponent("Teaching/local.png"))
        app.refresh()
        try await eventually("A local image appears in the index") { app.index?.files.contains { $0.relativePath == "Teaching/local.png" } == true && !app.loading }
        try await open(app,"Teaching/Lesson.md")
        app.text = "# Lesson\n\nalpha\n\n<img src=\"local.png\">\n"
        try check(app.save(),"Linking a local image outside Attachments saves")
        app.text = "# Lesson\n\nalpha\n"
        try check(app.save(),"Removing the local image saves")
        await cleanup(app)
        try check(!fm.fileExists(atPath:root.appendingPathComponent("Teaching/local.png").path) && app.trashEntries.contains { $0.originalRelativePath == "Teaching/local.png" },"An unreferenced image outside Attachments also goes to the trash")
        app.text = "# Lesson\n\nalpha\n\n![local](local.png)\n"
        try check(app.save(),"Re-linking a trashed local image saves")
        try check(fm.fileExists(atPath:root.appendingPathComponent("Teaching/local.png").path) && !app.trashEntries.contains { $0.originalRelativePath == "Teaching/local.png" },"Re-linking restores a trashed local image")

        app.enterModule("Languages")
        app.renamingPath = "Languages"
        app.finishRenaming("Languages",to:"Lenguas")
        try await eventually("The folder is renamed") { app.modules.contains { $0.folder == "Lenguas" } }
        try check(app.activeModuleID == "Lenguas" && app.modules.first { $0.folder == "Lenguas" }?.name == "Lenguas","Renaming a module's folder carries the module and its open state")

        app = try await model(root,suite:suite)
        try check(app.modules.contains { $0.folder == "Lenguas" },"The renamed module folder is saved")

        try check(ComponentStore.cardNote("UK /x/\n\n## Definitions\n\n- *verb* to become less strong\n- *verb* make less intense\n\n## Examples\n\n> It abated.") == "to become less strong; make less intense","A card note joins the definitions, without parts of speech or examples")
        try check(ComponentStore.cardNote("Just a line of text.\n\nMore.") == "Just a line of text.","A page without definitions uses its first line")
        app.enterModule("Lenguas")
        try check(app.createComponent(.cardIndex,name:"Words",in:"Lenguas",source:"Lenguas/English/GRE",hideSource:true),"A component can be added to a module")
        try check(fm.fileExists(atPath:root.appendingPathComponent("Lenguas/Words.acdian").path) && app.currentPagePath == "Lenguas/Words.acdian","The component is saved as a small file and opens")
        try check(ComponentStore.read(root.appendingPathComponent("Lenguas/Words.acdian")) == ComponentInstance(component:.cardIndex,source:"Lenguas/English/GRE",hideSource:true),"The component file records its kind and folder")
        try check(app.componentInstances.count == 1 && app.componentHiddenFolders == ["Lenguas/English/GRE"],"The app lists the component and the folder it hides")
        try check(ComponentInstance.toggled("b",in:ComponentInstance.toggled("a",in:[])) == ["a","b"] && ComponentInstance.toggled("a",in:["a","b"]) == ["b"],"Saved cards are kept in the order they were starred")
        guard let words = app.index?.files.first(where: { $0.relativePath == "Lenguas/Words.acdian" }) else { throw NSError(domain:"ModuleTest",code:4,userInfo:[NSLocalizedDescriptionKey:"Missing the component file"]) }
        app.updateComponent(words,ComponentInstance(component:.cardIndex,source:"Lenguas/English/GRE",hideSource:true,saved:["abate","lucid"]))
        try check(ComponentStore.read(root.appendingPathComponent("Lenguas/Words.acdian"))?.saved == ["abate","lucid"],"The saved cards are written to the component file")
        try check(!app.createComponent(.cardIndex,name:"a/b",in:"",source:"Teaching",hideSource:false),"Names with / are refused")
        app.error = nil
        try check(app.createComponent(.cardIndex,name:"Words",in:"Lenguas",source:"Teaching",hideSource:false) && fm.fileExists(atPath:root.appendingPathComponent("Lenguas/Words 2.acdian").path),"A taken name gets a number")
        app.renamingPath = "Lenguas/English"
        app.finishRenaming("Lenguas/English",to:"Inglés")
        try await eventually("The component follows its renamed folder") { ComponentStore.read(root.appendingPathComponent("Lenguas/Words.acdian"))?.source == "Lenguas/Inglés/GRE" }
        app.movePage("Teaching/Other.md",to:PageDropTarget(folder:"wandering-wondering"))
        try await eventually("The page moves") { app.index?.files.contains { $0.relativePath == "wandering-wondering/Other.md" } == true }
        let rescanned = try VaultIndex(root:root)
        try check(Set(app.index!.files.map(\.relativePath)) == Set(rescanned.files.map(\.relativePath)) && AppModel.entry("wandering-wondering",in:app.index!.entries)?.children?.map(\.name) == AppModel.entry("wandering-wondering",in:rescanned.entries)?.children?.map(\.name),"The moved index equals a fresh scan")
        app.movePage("wandering-wondering/Other.md",to:PageDropTarget(folder:"Teaching"))
        try await eventually("The page moves back") { app.index?.files.contains { $0.relativePath == "Teaching/Other.md" } == true }
        app.movePage("Lenguas/Inglés",to:PageDropTarget(folder:"Teaching"))
        try await eventually("A folder moves with its pages") { app.index?.files.contains { $0.relativePath == "Teaching/Inglés/GRE/abate.md" } == true && !app.index!.files.contains { $0.relativePath.hasPrefix("Lenguas/Inglés/") } }
        app.movePage("Teaching/Inglés",to:PageDropTarget(folder:"Lenguas"))
        try await eventually("The folder moves back") { app.index?.files.contains { $0.relativePath == "Lenguas/Inglés/GRE/abate.md" } == true }
        try await open(app,"Teaching/Lesson.md")
        let tabCount = app.tabs.count
        app.navigate("Other")
        try await eventually("The link opens") { app.currentPagePath == "Teaching/Other.md" }
        try check(app.tabs.count == tabCount && app.tabs.first { $0.id == app.activeTabID }?.path == "Teaching/Other.md","Following a link replaces the current tab's page")
        let outside = base.appendingPathComponent("Outside",isDirectory:true)
        try fm.createDirectory(at:outside.appendingPathComponent("Pack"),withIntermediateDirectories:true)
        try Data("# Notes".utf8).write(to:outside.appendingPathComponent("Lesson.md"))
        try Data("x".utf8).write(to:outside.appendingPathComponent("Pack/inner.txt"))
        app.importFiles([outside.appendingPathComponent("Lesson.md"),outside.appendingPathComponent("Pack")],to:PageDropTarget(folder:"Teaching",anchor:"Other.md",after:false))
        try await eventually("Dropped files are copied in") { app.index?.files.contains { $0.relativePath == "Teaching/Pack/inner.txt" } == true }
        try check(fm.fileExists(atPath:root.appendingPathComponent("Teaching/Lesson 2.md").path) && (try? String(contentsOf:root.appendingPathComponent("Teaching/Lesson.md"),encoding:.utf8))?.contains("alpha") == true,"A dropped file with a taken name gets a number and leaves the existing page alone")
        try check(fm.fileExists(atPath:outside.appendingPathComponent("Lesson.md").path),"The original file stays where it was")
        let teaching = PageOrganizer.loadOrder(root:root)["Teaching"] ?? []
        try check(teaching.firstIndex(of:"Lesson 2.md").map { $0 + 2 == teaching.firstIndex(of:"Other.md") } == true,"Dropped items land where they were dropped")
        app.importFiles([root.appendingPathComponent("Teaching")],to:PageDropTarget(folder:"Teaching/Pack"))
        await pause(0.5)
        try check(!fm.fileExists(atPath:root.appendingPathComponent("Teaching/Pack/Teaching").path),"A folder is never copied into itself")
        app.showMarket()
        try await eventually("The component market opens") { app.showingMarket && !app.showingTrash && app.selected == nil }
        app.showTrash()
        try await eventually("The trash replaces the market") { app.showingTrash && !app.showingMarket }
        let atlasRoot = try vault("ReadOnly",[
            "Atlas/acdian/STATE.md":"# State\n\nsynced",
            "Atlas/zeta/STATE.md":"# State",
            "Notes/Page.md":"# Page",
            ".acdian-modules.json":#"{"modules":[{"folder":"Atlas","name":"Atlas","icon":"map","color":"teal","kind":"pages","readOnly":true},{"folder":"Notes","name":"Notes","icon":"folder","color":"pink","kind":"pages"}]}"#,
        ])
        let atlas = try await model(atlasRoot)
        try check(atlas.modules.first { $0.folder == "Atlas" }?.readOnly == true && atlas.modules.first { $0.folder == "Notes" }?.readOnly == false,"readOnly is read from the module list, and defaults to false")
        let encoded = String(decoding:try JSONEncoder().encode(atlas.modules.first { $0.folder == "Notes" }!),as:UTF8.self)
        try check(!encoded.contains("readOnly"),"A writable module is saved without a readOnly key")
        try await open(atlas,"Atlas/acdian/STATE.md")
        try check(atlas.selectedIsReadOnly,"A page inside a read-only module is read-only")
        atlas.text = "# State\n\nedited"
        _ = atlas.save()
        try check((try? String(contentsOf:atlasRoot.appendingPathComponent("Atlas/acdian/STATE.md"),encoding:.utf8)) == "# State\n\nsynced","Saving never writes a read-only page")
        if let entry = atlas.index?.files.first(where: { $0.relativePath == "Atlas/acdian/STATE.md" }) { atlas.delete(entry) }
        await pause(0.3)
        try check(fm.fileExists(atPath:atlasRoot.appendingPathComponent("Atlas/acdian/STATE.md").path),"A read-only page cannot be deleted")
        atlas.movePage("Notes/Page.md",to:PageDropTarget(folder:"Atlas"))
        await pause(0.3)
        try check(fm.fileExists(atPath:atlasRoot.appendingPathComponent("Notes/Page.md").path),"Pages cannot be moved into a read-only module")
        try check(atlas.newFolder(in:"Atlas") == nil,"No folder is created inside a read-only module")
        atlas.movePage("Atlas/zeta",to:PageDropTarget(folder:"Atlas",anchor:"acdian",after:false))
        try await eventually("Items in a read-only module can be reordered") { PageOrganizer.loadOrder(root:atlasRoot)["Atlas"] == ["zeta","acdian"] && atlas.sidebarEntriesOf("Atlas") == ["zeta","acdian"] }
        atlas.movePage("Atlas/acdian/STATE.md",to:PageDropTarget(folder:"Atlas",anchor:"zeta",after:true))
        await pause(0.3)
        try check(fm.fileExists(atPath:atlasRoot.appendingPathComponent("Atlas/acdian/STATE.md").path),"Pages cannot be moved between folders of a read-only module")
        let homeRoot = try vault("Home",[
            "CS/Map.acdian":#"{"component":"roadmap","source":"CS","version":1,"title":"Map","domains":[{"id":"general","title":"Map","color":"graphite","order":0}],"nodes":[],"edges":[]}"#,
            "CS/Net.md":"# Net\n", "Notes/Map notes.md":"# Notes\n",
            ".acdian-modules.json":#"{"modules":[{"color":"sky","folder":"CS","hidden":false,"home":"CS/Map.acdian","icon":"terminal","kind":"pages","name":"CS"},{"color":"pink","folder":"Notes","hidden":false,"icon":"doc","kind":"pages","name":"Notes"}]}"#,
        ])
        let homes = try await model(homeRoot)
        try check(homes.moduleHomes == ["CS/Map.acdian"],"A module's component home is known")
        homes.enterModule("CS")
        try check(!homes.scopedFiles.contains { $0.relativePath == "CS/Map.acdian" } && homes.scopedFiles.contains { $0.relativePath == "CS/Net.md" },"A module's home is not listed as a page")
        try check(!homes.jumpResults("Map",everywhere:true).titles.contains { $0.relativePath == "CS/Map.acdian" },"Jump to page leaves the module home out")
        try await open(homes,"CS/Net.md")
        homes.enterModule("CS")
        try await eventually("Entering a module with a home shows the home in place of the open page") { homes.selected == nil && homes.activeModuleID == "CS" }
        homes.enterModule("Notes")
        try await open(homes,"Notes/Map notes.md")
        if let map = homes.index?.files.first(where: { $0.relativePath == "CS/Map.acdian" }) { homes.open(map) }
        try await eventually("Opening a module home file shows that module's home") { homes.selected == nil && homes.activeModuleID == "CS" }
        try check(!homes.tabs.contains { $0.path == "CS/Map.acdian" },"A module home never gets a tab")
        homes.toggleModule("CS")
        try check(homes.activeModuleID == nil,"Clicking the module while its home shows leaves the module")
        try await open(homes,"Notes/Map notes.md")
        homes.toggleModule("CS")
        try await eventually("Clicking a module with a home opens it on the home") { homes.selected == nil && homes.activeModuleID == "CS" }

        let knowRoot = try vault("Knowledge",[
            "Notes/Alpha.md":"---\ntags: [架构]\n---\n# Alpha\n\n关联 [[Beta#设计|Beta设计]]，还有 #双链 标签。\n",
            "Notes/Beta.md":"# Beta\n\n这里直接提到了 Alpha 但尚未加括号。\n",
            "Templates/复盘模板.md":"# {{title}}\n\n模块：{{module}} 日期：{{date}}\n"
        ])
        let know = try await model(knowRoot)
        try await eventually("Search cache indexes knowledge vault") { know.allPagesSearched && know.searchedPageCount >= 3 }
        try check(Set(know.scopedTags) == Set(["架构","双链"]),"Scoped tags include YAML frontmatter and inline #tags")
        know.filterByTag("#双链")
        try check(know.filteredFiles.map(\.relativePath) == ["Notes/Alpha.md"],"Filtering by inline tag narrows sidebar files")
        know.clearFacets()
        let betaBL = know.backlinks(for:"Notes/Beta.md")
        try check(betaBL.linked.map(\.entry.relativePath) == ["Notes/Alpha.md"],"Linked backlinks resolve section+alias wikilinks")
        let alphaBL = know.backlinks(for:"Notes/Alpha.md")
        try check(alphaBL.linked.isEmpty && alphaBL.unlinked.map(\.entry.relativePath) == ["Notes/Beta.md"],"Unlinked mentions detect plain-text page title mentions")
        know.linkUnlinkedMention(alphaBL.unlinked[0],to:"Notes/Alpha.md")
        let alphaBLAfter = know.backlinks(for:"Notes/Alpha.md")
        try check(alphaBLAfter.linked.map(\.entry.relativePath) == ["Notes/Beta.md"] && alphaBLAfter.unlinked.isEmpty,"Linking an unlinked mention turns it into a real backlink on disk")
        try await open(know,"Notes/Alpha.md")
        know.navigate("Gamma")
        try await eventually("Clicking a missing wikilink creates and opens the new Markdown page") { know.currentPagePath == "Notes/Gamma.md" && fm.fileExists(atPath:knowRoot.appendingPathComponent("Notes/Gamma.md").path) }
        know.renamingPath = "Notes/Beta.md"
        know.finishRenaming("Notes/Beta.md",to:"BetaRenamed")
        try await eventually("Renaming a page rewrites incoming wikilinks across the vault") {
            (try? String(contentsOf:knowRoot.appendingPathComponent("Notes/Alpha.md"),encoding:.utf8))?.contains("[[BetaRenamed#设计|Beta设计]]") == true
        }
        try check(know.templateFiles.map(\.relativePath) == ["Templates/复盘模板.md"],"Templates folder is discovered automatically")
        know.newPageFromEditor()
        try await eventually("Draft opens for template test") { know.isDraft }
        know.draftTitle = "Q4复盘"
        know.applyTemplate(know.templateFiles[0])
        try check(know.text.contains("模块：") && !know.text.contains("{{date}}"),"Applying a template populates draft body with substituted variables")

        print("Modules: \(checks) checks passed")
    }
}
