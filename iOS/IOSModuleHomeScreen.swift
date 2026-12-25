import SwiftUI
import UIKit

private func iosStableSeed(_ text: String) -> UInt32 {
    var h: UInt32 = 2166136261
    for byte in text.utf8 {
        h ^= UInt32(byte)
        h = h &* 16777619
    }
    return h
}

struct IOSLauncherView: View {
    private static let resumeCacheKey = "acdian.ios.lastResumeTarget.v1"

    private struct ResumeSnapshot: Codable {
        let kind: String
        let relativePath: String
        let title: String
        let subtitle: String
        let percent: Int
    }

    private enum ResumeTarget: Equatable, Sendable {
        case book(relativePath: String, title: String, percent: Int)
        case page(relativePath: String, title: String, moduleName: String)
    }

    @ObservedObject var model: AppModel
    @Binding var sheet: EditorSheet?
    var searching: Binding<Bool>? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showHidden = false
    @State private var pullTriggered = false
    @State private var resumeTarget: ResumeTarget? = Self.loadCachedResumeTarget()
    @State private var searchNames: [VaultEntry] = []
    @State private var searchHits: [AppModel.SearchHit] = []
    @FocusState private var searchFocused: Bool

    private static func loadCachedResumeTarget() -> ResumeTarget? {
        guard let data = UserDefaults.standard.data(forKey:resumeCacheKey),
              let snap = try? JSONDecoder().decode(ResumeSnapshot.self,from:data),
              !snap.relativePath.isEmpty, !snap.title.isEmpty else { return nil }
        if snap.kind == "book" {
            return .book(relativePath:snap.relativePath,title:snap.title,percent:snap.percent)
        }
        if snap.kind == "page" {
            return .page(relativePath:snap.relativePath,title:snap.title,moduleName:snap.subtitle)
        }
        return nil
    }

    private static func saveCachedResumeTarget(_ target: ResumeTarget?) {
        guard let target else {
            UserDefaults.standard.removeObject(forKey:resumeCacheKey)
            return
        }
        let snap: ResumeSnapshot
        switch target {
        case .book(let path, let title, let percent):
            snap = ResumeSnapshot(kind:"book",relativePath:path,title:title,subtitle:percent > 0 ? "\(percent)%" : "",percent:percent)
        case .page(let path, let title, let moduleName):
            snap = ResumeSnapshot(kind:"page",relativePath:path,title:title,subtitle:moduleName,percent:0)
        }
        if let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data,forKey:resumeCacheKey)
        }
    }

    private var isSearching: Bool {
        searching?.wrappedValue ?? false
    }

    var body: some View {
        let isCompact = sizeClass == .compact
        let columns = [GridItem(.adaptive(minimum:220,maximum:380),spacing:14,alignment:.top)]
        let present = model.presentModules
        let hidden = present.filter(\.hidden)
        let shown = present.filter { !$0.hidden || showHidden }
        let hasQuery = isSearching && !model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        ZStack {
            PaperSurface()
            ScrollView {
                ZStack(alignment:.top) {
                    if searching != nil && !isSearching {
                        GeometryReader { geo in
                            let y = max(0,geo.frame(in:.named("launcherScroll")).minY)
                            let p = min(1,max(0,(y - 6) / 48))
                            let ready = p > 0.9
                            HStack(spacing:8) {
                                ACCropMark(size:8,color:ready ? ACPalette.pureCarbon : Color.ink,opacity:ready ? 0.85 : 0.48)
                                Image(systemName:"magnifyingglass")
                                    .font(.system(size:13,weight:.bold))
                                    .foregroundStyle(ready ? ACPalette.pureCarbon : Color.acPink)
                                Text(model.localized("搜索"))
                                    .font(ACFont.tech(12,weight:.bold))
                                    .tracking(0.8)
                                    .foregroundStyle(ready ? ACPalette.pureCarbon : Color.ink.opacity(0.76))
                                Spacer(minLength:0)
                                Text(ready ? "RELEASE" : "PULL")
                                    .font(ACFont.tech(9,weight:.bold))
                                    .tracking(1.1)
                                    .foregroundStyle(ready ? ACPalette.pureCarbon.opacity(0.78) : Color.ink.opacity(0.42))
                            }
                            .padding(.horizontal,13)
                            .padding(.vertical,10)
                            .background {
                                if ready {
                                    ACTornPaperBackground(fill:Color.acPink,stripStyle:.pink,seed:0x5A3F19C2,animatedTear:false)
                                } else {
                                    ZStack {
                                        Color.canvas
                                        ACWornInkOverlay(seed:0x5A3F19C2,opacity:0.08)
                                    }
                                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.42),lineWidth:1.2))
                                }
                            }
                            .overlay(alignment:.bottom) {
                                ACBrushUnderlineView(height:5.5,animatedDraw:false,seed:0x5A3F19C2)
                                    .scaleEffect(x:max(0.06,p),y:1,anchor:.leading)
                                    .opacity(ready ? 0 : 0.95)
                                    .padding(.horizontal,6)
                                    .padding(.bottom,1)
                            }
                            .clipShape(ACPaperTearClipShape(progress:max(0.06,p),seed:0x5A3F19C2))
                            .padding(.horizontal,isCompact ? 20 : 32)
                            .opacity(Double(min(1,p * 1.4)))
                            .offset(y:-48)
                            .allowsHitTesting(false)
                            .onChange(of:y > 54) { _, crossed in
                                if crossed && !pullTriggered {
                                    pullTriggered = true
                                    UIImpactFeedbackGenerator(style:.medium).impactOccurred()
                                    openSearch()
                                } else if !crossed && y < 10 {
                                    pullTriggered = false
                                }
                            }
                        }
                        .frame(height:0)
                    }

                    VStack(alignment:.leading,spacing:0) {
                        if isSearching {
                            launcherSearchBar
                                .padding(.bottom,14)
                                .transition(.opacity.combined(with:.move(edge:.top)))
                        }

                        VStack(alignment:.leading,spacing:isCompact ? 16 : 24) {
                        if hasQuery {
                            launcherSearchResults
                        } else if isCompact {
                            compactLauncherBody(present:present,hidden:hidden)
                        } else {
                            launcherMasthead(count:shown.count,isCompact:false)

                            LazyVGrid(columns:columns,alignment:.leading,spacing:14) {
                                ForEach(shown) { module in
                                    regularModuleCard(module:module)
                                }

                                Button { sheet = .module(nil) } label: {
                                    HStack(spacing:0) {
                                        Text("++")
                                            .font(ACFont.tech(18,weight:.bold))
                                            .foregroundStyle(Color.ink.opacity(0.42))
                                            .frame(width:52)
                                            .frame(maxHeight:.infinity)
                                        ACPerforation(axis:.vertical,color:Color.ink,opacity:0.26)
                                            .padding(.vertical,8)
                                        VStack(alignment:.leading,spacing:3) {
                                            Text(model.localized("新建模块"))
                                                .font(.editorial(16,weight:.semibold))
                                                .foregroundStyle(Color.ink.opacity(0.66))
                                            Text("NEW VOLUME")
                                                .font(ACFont.tech(9,weight:.medium))
                                                .tracking(1.1)
                                                .foregroundStyle(Color.ink.opacity(0.38))
                                        }
                                        .padding(.horizontal,14)
                                        Spacer(minLength:0)
                                    }
                                    .frame(height:78)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                                    .background(Color.canvas.opacity(0.55))
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(Color.ink.opacity(0.32),style:StrokeStyle(lineWidth:1.2,dash:[4,4]))
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ACStampPressStyle(depth:1.5))
                                .accessibilityIdentifier("newModule")
                            }

                            if !hidden.isEmpty {
                                Button {
                                    withAnimation(.easeInOut(duration:0.16)) { showHidden.toggle() }
                                } label: {
                                    HStack(spacing:5) {
                                        Image(systemName:showHidden ? "eye.slash" : "eye")
                                        Text(model.language.number(hidden.count))
                                    }
                                    .font(ACFont.tech(11,weight:.medium))
                                    .foregroundStyle(Color.ink.opacity(0.55))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal,isCompact ? 20 : 32)
                .padding(.vertical,isCompact ? 12 : 36)
                .frame(maxWidth:820,alignment:.leading)
                .frame(maxWidth:.infinity)
                }
            }
            .coordinateSpace(name:"launcherScroll")
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.spring(response:0.32,dampingFraction:0.88),value:isSearching)
        .task(id:"\(sizeClass == .compact)|\(model.bookLibraryRevision)|\(model.indexGeneration)|\(model.selected?.id ?? "")") {
            guard sizeClass == .compact, model.selected == nil else { return }
            await refreshResumeTarget()
        }
        .task(id:"\(isSearching)|\(model.query)|\(model.indexGeneration)|\(model.searchedPageCount)") {
            let trimmed = model.query.trimmingCharacters(in:.whitespacesAndNewlines)
            guard isSearching, !trimmed.isEmpty else {
                searchNames = []
                searchHits = []
                return
            }
            try? await Task.sleep(for:.milliseconds(80))
            guard !Task.isCancelled else { return }
            let grouped = model.sidebarSearchResults()
            searchNames = grouped.names
            searchHits = grouped.content
        }
        .onChange(of:isSearching) { _, active in
            if active {
                DispatchQueue.main.asyncAfter(deadline:.now() + 0.06) { searchFocused = true }
            } else {
                searchFocused = false
                pullTriggered = false
            }
        }
    }

    private func launcherMasthead(count: Int, isCompact: Bool) -> some View {
        VStack(alignment:.leading,spacing:isCompact ? 9 : 12) {
            HStack(spacing:7) {
                ACCropMark(size:8,opacity:0.55)
                Text("ACDIAN // INDEX")
                    .font(ACFont.tech(10,weight:.semibold))
                    .tracking(1.3)
                    .foregroundStyle(Color.ink.opacity(0.56))
                Spacer(minLength:8)
            }
            Text(model.localized("模块"))
                .font(.editorial(34,weight:.bold))
                .tracking(-0.9)
                .foregroundStyle(Color.ink)
            ACDoubleRule()
        }
    }

    private func regularModuleCard(module: PageModule) -> some View {
        let isActive = model.activeModuleID == module.id
        return Button {
            model.enterModule(module.id)
        } label: {
            HStack(spacing:0) {
                if isActive {
                    Rectangle()
                        .fill(Color.acPink)
                        .frame(width:4)
                }
                Image(systemName:ModuleStyle.symbol(module.icon))
                    .font(.system(size:17,weight:.medium))
                    .foregroundStyle(isActive ? Color.acPink : Color.ink.opacity(0.80))
                    .frame(width:isActive ? 48 : 52)
                    .frame(maxHeight:.infinity)
                Rectangle()
                    .fill(Color.ink.opacity(0.18))
                    .frame(width:1)
                    .padding(.vertical,11)
                VStack(alignment:.leading,spacing:4) {
                    Text(module.name)
                        .font(.editorial(17,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(module.folder.uppercased())
                        .font(ACFont.tech(9.5,weight:.medium))
                        .tracking(0.8)
                        .foregroundStyle(Color.ink.opacity(0.44))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal,14)
                Spacer(minLength:0)
                if isActive {
                    ACCollageCutout(kind:.starburst,height:22,shadow:false)
                        .padding(.trailing,12)
                } else {
                    ACCollageCutout(kind:.arrowScrap,height:15,shadow:false)
                        .opacity(0.75)
                        .padding(.trailing,12)
                }
            }
            .frame(height:78)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.canvas)
            .overlay(Rectangle().strokeBorder(isActive ? Color.ink : Color.ink.opacity(0.32),lineWidth:isActive ? 1.5 : 1.2))
            .overlay(alignment:.bottom) {
                if isActive {
                    ACBrushUnderlineView(height:5.5,animatedDraw:true,seed:iosStableSeed(module.folder))
                        .padding(.horizontal,10)
                        .padding(.bottom,1.5)
                }
            }
            .overlay(alignment:.bottomTrailing) {
                ACDogEarCorner(size:10,curled:isActive,accentFlip:true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2,haptic:.rigid))
        .opacity(module.hidden ? 0.45 : 1)
        .contextMenu { moduleContextMenu(module) }
        .accessibilityIdentifier("module-" + module.folder)
    }

    @ViewBuilder
    private func compactLauncherBody(present: [PageModule], hidden: [PageModule]) -> some View {
        let visible = present.filter { !$0.hidden || showHidden }
        let featured = pickFeatured(from:visible)
        let featuredIDs = Set(featured.map(\.id))
        let remaining = visible.filter { !featuredIDs.contains($0.id) }
        let knowledge = remaining.filter { $0.kind == .pages && !$0.readOnly }
        let utility = remaining.filter { $0.kind != .pages || $0.readOnly }

        VStack(alignment:.leading,spacing:16) {
            launcherMasthead(count:visible.count,isCompact:true)

            if let target = resumeTarget {
                compactResumeStrip(target)
                    .padding(.trailing,3)
                    .padding(.bottom,3)
            }

            if !featured.isEmpty {
                HStack(spacing:10) {
                    ForEach(featured) { module in
                        compactFeaturedCard(module)
                    }
                }
            }

            if !knowledge.isEmpty {
                compactModuleGroup(knowledge)
            }

            if !utility.isEmpty {
                compactModuleGroup(utility)
            }

            if !hidden.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration:0.16)) { showHidden.toggle() }
                } label: {
                    HStack(spacing:5) {
                        Image(systemName:showHidden ? "eye.slash" : "eye")
                        Text(model.language.number(hidden.count))
                    }
                    .font(ACFont.tech(11,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.55))
                    .padding(.leading,2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom,72)
    }

    private func pickFeatured(from visible: [PageModule]) -> [PageModule] {
        var result: [PageModule] = []
        if let inbox = visible.first(where: { $0.folder.lowercased() == "wandering-wondering" })
            ?? visible.first(where: { $0.kind == .pages && !$0.readOnly }) {
            result.append(inbox)
        }
        if let books = visible.first(where: { m in m.kind == .books && !result.contains(where: { $0.id == m.id }) }) {
            result.append(books)
        } else if let second = visible.first(where: { m in m.kind == .pages && !m.readOnly && !result.contains(where: { $0.id == m.id }) }) {
            result.append(second)
        }
        return result
    }

    private func compactResumeStrip(_ target: ResumeTarget) -> some View {
        let iconName: String
        let title: String
        let badge: String?
        switch target {
        case .book(_, let t, let percent):
            iconName = "book.closed.fill"
            title = t
            badge = percent > 0 ? "\(percent)%" : nil
        case .page(_, let t, let moduleName):
            iconName = "doc.text.fill"
            title = t
            badge = moduleName.isEmpty ? nil : moduleName
        }

        return Button {
            switch target {
            case .book(let path, _, _):
                model.openBook(path)
            case .page(let path, _, _):
                if let entry = model.index?.files.first(where: { $0.relativePath == path }) {
                    model.open(entry)
                } else if let root = model.vaultRoot {
                    let url = root.appendingPathComponent(path)
                    if FileManager.default.fileExists(atPath:url.path) {
                        model.open(VaultEntry(relativePath:path,url:url,name:url.lastPathComponent,isDirectory:false,children:nil,modified:nil,size:0))
                    }
                }
            }
        } label: {
            HStack(spacing:0) {
                VStack(alignment:.leading,spacing:2) {
                    HStack(spacing:5) {
                        Image(systemName:iconName)
                            .font(.system(size:9.5,weight:.bold))
                        Text("RESUME // CONTINUE")
                            .font(ACFont.tech(8.5,weight:.bold))
                            .tracking(1.1)
                            .lineLimit(1)
                    }
                    .foregroundStyle(ACPalette.pureCarbon.opacity(0.74))
                    Text(title)
                        .font(.editorial(14.5,weight:.bold))
                        .foregroundStyle(ACPalette.pureCarbon)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.leading,14)
                .padding(.trailing,10)
                Spacer(minLength:4)
                ACPerforation(axis:.vertical,color:ACPalette.pureCarbon,opacity:0.45)
                    .padding(.vertical,7)
                HStack(spacing:5) {
                    if let badge {
                        Text(badge)
                            .font(ACFont.tech(10,weight:.bold))
                            .foregroundStyle(ACPalette.pureCarbon)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth:84,alignment:.trailing)
                    }
                    Image(systemName:"arrow.up.right")
                        .font(.system(size:10.5,weight:.bold))
                        .foregroundStyle(ACPalette.pureCarbon)
                }
                .padding(.horizontal,11)
            }
            .frame(height:52)
            .background {
                ZStack {
                    ACChamferedShape(chamfer:9).fill(Color.acPink)
                    ACWornInkOverlay(seed:0x4D82C911,opacity:0.12)
                        .clipShape(ACChamferedShape(chamfer:9))
                }
            }
            .background {
                ACChamferedShape(chamfer:9)
                    .fill(Color.ink)
                    .offset(x:3,y:3)
            }
            .overlay(alignment:.topLeading) {
                ACCollageCutout(kind:.tape,height:13,shadow:false)
                    .rotationEffect(.degrees(-6))
                    .offset(x:12,y:-7)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2))
    }

    private func compactFeaturedCard(_ module: PageModule) -> some View {
        let isActive = model.activeModuleID == module.id
        return Button {
            model.enterModule(module.id)
        } label: {
            VStack(alignment:.leading,spacing:10) {
                HStack(spacing:6) {
                    Image(systemName:ModuleStyle.symbol(module.icon))
                        .font(.system(size:14,weight:.semibold))
                        .foregroundStyle(isActive ? Color.acPink : Color.ink.opacity(0.78))
                    Spacer(minLength:4)
                    ACCollageCutout(kind:isActive ? .starburst : .arrowScrap,height:isActive ? 22 : 15,shadow:false)
                        .opacity(isActive ? 1 : 0.72)
                }
                VStack(alignment:.leading,spacing:2) {
                    Text(module.name)
                        .font(.editorial(16,weight:.bold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                        .frame(maxWidth:.infinity,alignment:.leading)
                    Text(module.folder.uppercased())
                        .font(ACFont.tech(8.5,weight:.medium))
                        .tracking(0.7)
                        .foregroundStyle(Color.ink.opacity(0.42))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal,12)
            .padding(.vertical,11)
            .frame(maxWidth:.infinity,minHeight:88,maxHeight:88,alignment:.topLeading)
            .background(Color.canvas)
            .overlay(Rectangle().strokeBorder(isActive ? Color.ink : Color.ink.opacity(0.32),lineWidth:isActive ? 1.5 : 1.2))
            .overlay(alignment:.top) {
                Rectangle().fill(isActive ? Color.acPink : Color.ink).frame(height:2)
            }
            .overlay(alignment:.bottom) {
                if isActive {
                    ACBrushUnderlineView(height:5,animatedDraw:true,seed:iosStableSeed(module.folder))
                        .padding(.horizontal,8)
                        .padding(.bottom,1)
                }
            }
            .overlay(alignment:.bottomTrailing) {
                ACDogEarCorner(size:10,curled:isActive,accentFlip:true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2,haptic:.rigid))
        .opacity(module.hidden ? 0.45 : 1)
        .contextMenu { moduleContextMenu(module) }
        .accessibilityIdentifier("module-" + module.folder)
    }

    private func compactModuleGroup(_ modules: [PageModule]) -> some View {
        let gridColumns = [
            GridItem(.flexible(),spacing:10,alignment:.top),
            GridItem(.flexible(),spacing:10,alignment:.top)
        ]
        return LazyVGrid(columns:gridColumns,spacing:10) {
            ForEach(modules) { module in
                Button {
                    model.enterModule(module.id)
                } label: {
                    VStack(alignment:.leading,spacing:6) {
                        HStack(spacing:5) {
                            Image(systemName:ModuleStyle.symbol(module.icon))
                                .font(.system(size:12.5,weight:.medium))
                                .foregroundStyle(Color.ink.opacity(0.68))
                            Spacer(minLength:4)
                        }
                        Text(module.name)
                            .font(.editorial(14.5,weight:.semibold))
                            .foregroundStyle(Color.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.86)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength:0)
                    }
                    .padding(.horizontal,11)
                    .padding(.vertical,9)
                    .frame(maxWidth:.infinity,minHeight:78,maxHeight:78,alignment:.topLeading)
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.32),lineWidth:1.2))
                    .overlay(alignment:.bottomTrailing) {
                        ACDogEarCorner(size:10,curled:false)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .opacity(module.hidden ? 0.45 : 1)
                .contextMenu { moduleContextMenu(module) }
                .accessibilityIdentifier("module-" + module.folder)
            }
        }
    }

    @ViewBuilder
    private func moduleContextMenu(_ module: PageModule) -> some View {
        Button { sheet = .module(module) } label: { Label(model.localized("编辑模块…"),systemImage:"slider.horizontal.3") }
        Button { model.setModuleHidden(module.id,!module.hidden) } label: {
            Label(module.hidden ? model.localized("取消隐藏") : model.localized("隐藏"),systemImage:module.hidden ? "eye" : "eye.slash")
        }
        Button(role:.destructive) { model.removeModule(module.id) } label: {
            Label(model.localized("从模块中移除（保留文件夹）"),systemImage:"minus.circle")
        }
        if module.kind == .pages && !module.readOnly {
            Button(role:.destructive) { model.confirmDeleteModule(module.id) } label: {
                Label(model.localized("删除模块…"),systemImage:"trash")
            }
        }
    }

    private func refreshResumeTarget() async {
        guard let index = model.index else { return }
        let root = index.root
        let files = index.files
        let modules = model.modules
        let homes = model.moduleHomes
        let lastOpened = model.lastOpenedMarkdown
        let activeTabPath = (model.tabs.first(where: { $0.id == model.activeTabID }) ?? model.tabs.last)?.path

        let nextTarget: ResumeTarget? = await Task.detached(priority:.utility) {
            let bookCandidate: (target: ResumeTarget, date: Date)? = {
                guard let latest = BookStore.latestProgressRecord(root:root) else { return nil }
                let pct = Int((latest.progress.overallFraction * 100).rounded())
                return (.book(relativePath:latest.relativePath,title:latest.title,percent:pct),latest.progress.lastReadAt)
            }()

            func moduleName(for path: String) -> String {
                modules.filter { $0.contains(path) }.max { $0.folder.count < $1.folder.count }?.name ?? ""
            }
            func isReadOnlyPath(_ path: String) -> Bool {
                modules.contains { $0.readOnly && ($0.contains(path) || $0.folder == path) }
            }
            func editableName(_ entry: VaultEntry) -> String {
                entry.ext == "md" ? String(entry.name.dropLast(3)) : entry.name
            }

            var pageCandidate: (target: ResumeTarget, date: Date)?
            func considerPage(_ entry: VaultEntry, date: Date) {
                guard entry.ext == "md", date > .distantPast else { return }
                if pageCandidate == nil || date > pageCandidate!.date {
                    pageCandidate = (.page(relativePath:entry.relativePath,title:editableName(entry),moduleName:moduleName(for:entry.relativePath)),date)
                }
            }

            var newest: VaultEntry?
            var newestDate = Date.distantPast
            for entry in files {
                guard entry.ext == "md" else { continue }
                if let opened = lastOpened, entry.relativePath == opened.path {
                    considerPage(entry,date:max(opened.date,entry.modified ?? .distantPast))
                }
                if let tabPath = activeTabPath, entry.relativePath == tabPath {
                    considerPage(entry,date:entry.modified ?? .distantPast)
                }
                if !entry.relativePath.hasPrefix("Attachments/"), !homes.contains(entry.relativePath), !isReadOnlyPath(entry.relativePath) {
                    let mod = entry.modified ?? .distantPast
                    if newest == nil || mod > newestDate {
                        newest = entry
                        newestDate = mod
                    }
                }
            }
            if let newest {
                considerPage(newest,date:newest.modified ?? .distantPast)
            }

            switch (bookCandidate, pageCandidate) {
            case (let b?, let p?):
                return b.date >= p.date ? b.target : p.target
            case (let b?, nil):
                return b.target
            case (nil, let p?):
                return p.target
            case (nil, nil):
                return nil
            }
        }.value

        guard !Task.isCancelled else { return }
        Self.saveCachedResumeTarget(nextTarget)
        if nextTarget != resumeTarget {
            withAnimation(.easeOut(duration:0.18)) {
                resumeTarget = nextTarget
            }
        }
    }

    private var launcherSearchBar: some View {
        HStack(spacing:10) {
            HStack(spacing:8) {
                ACCropMark(size:8,opacity:searchFocused ? 0.85 : 0.45)
                Image(systemName:"magnifyingglass")
                    .font(.system(size:13,weight:.semibold))
                    .foregroundStyle(searchFocused ? Color.acPink : Color.ink.opacity(0.60))
                TextField(model.localized("搜索"),text:$model.query)
                    .font(.editorial(15,weight:.medium))
                    .foregroundStyle(Color.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        Image(systemName:"xmark.circle.fill")
                            .font(.system(size:14))
                            .foregroundStyle(Color.ink.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal,12)
            .padding(.vertical,9)
            .background(Color.canvas)
            .overlay(
                Rectangle()
                    .strokeBorder(searchFocused ? Color.acPink : Color.ink.opacity(0.32),lineWidth:1.2)
            )

            if isSearching {
                Button(model.localized("取消")) { closeSearch() }
                    .font(ACFont.tech(12,weight:.bold))
                    .foregroundStyle(Color.acPink)
                    .buttonStyle(ACStampPressStyle(depth:1.5))
            }
        }
    }

    private var launcherSearchResults: some View {
        VStack(alignment:.leading,spacing:18) {
            if !searchNames.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    HStack(spacing:7) {
                        ACCropMark(size:7,opacity:0.48)
                        Text(model.localized("文件名"))
                            .font(ACFont.tech(10.5,weight:.bold))
                            .tracking(0.8)
                            .foregroundStyle(Color.ink.opacity(0.75))
                        Spacer(minLength:4)
                    }
                    VStack(spacing:0) {
                        ForEach(Array(searchNames.enumerated()),id:\.element.id) { idx, item in
                            let name = AppModel.editableName(item)
                            let parent = (item.relativePath as NSString).deletingLastPathComponent
                            Button {
                                closeSearch()
                                model.open(item)
                            } label: {
                                VStack(alignment:.leading,spacing:2) {
                                    HStack(spacing:7) {
                                        Rectangle()
                                            .fill(Color.acPink)
                                            .frame(width:4,height:4)
                                        Text(name)
                                            .font(.editorial(14.5,weight:.medium))
                                            .foregroundStyle(Color.ink)
                                            .lineLimit(1)
                                        Spacer(minLength:0)
                                    }
                                    if !parent.isEmpty {
                                        Text(parent)
                                            .font(ACFont.tech(10))
                                            .foregroundStyle(Color.ink.opacity(0.46))
                                            .lineLimit(1)
                                            .padding(.leading,11)
                                    }
                                }
                                .padding(.horizontal,12)
                                .padding(.vertical,10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < searchNames.count - 1 {
                                Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.75).padding(.leading,12)
                            }
                        }
                    }
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1))
                }
            }

            if !searchHits.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    HStack(spacing:7) {
                        ACCropMark(size:7,opacity:0.48)
                        Text(model.localized("正文提到"))
                            .font(ACFont.tech(10.5,weight:.bold))
                            .tracking(0.8)
                            .foregroundStyle(Color.ink.opacity(0.75))
                        Spacer(minLength:4)
                    }
                    VStack(spacing:0) {
                        ForEach(Array(searchHits.enumerated()),id:\.element.id) { idx, hit in
                            let name = AppModel.editableName(hit.entry)
                            let topModule = hit.entry.relativePath.split(separator:"/").first.map(String.init) ?? ""
                            let cleanSnippet = hit.snippet
                                .replacingOccurrences(of:"`",with:"")
                                .replacingOccurrences(of:"**",with:"")
                                .replacingOccurrences(of:"|",with:" ")
                                .replacingOccurrences(of:"\n",with:" ")
                            Button {
                                let q = model.query
                                closeSearch()
                                model.openHit(hit.entry,text:q)
                            } label: {
                                VStack(alignment:.leading,spacing:3) {
                                    HStack(spacing:6) {
                                        Text(name)
                                            .font(.editorial(14,weight:.medium))
                                            .foregroundStyle(Color.ink.opacity(0.92))
                                            .lineLimit(1)
                                        Spacer(minLength:4)
                                        if !topModule.isEmpty {
                                            Text(topModule)
                                                .font(ACFont.tech(9.5))
                                                .foregroundStyle(Color.ink.opacity(0.45))
                                                .lineLimit(1)
                                        }
                                    }
                                    if !cleanSnippet.isEmpty {
                                        Text(cleanSnippet)
                                            .font(.caption)
                                            .foregroundStyle(Color.ink.opacity(0.62))
                                            .lineLimit(2)
                                    }
                                }
                                .padding(.horizontal,12)
                                .padding(.vertical,10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < searchHits.count - 1 {
                                Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.75).padding(.leading,12)
                            }
                        }
                    }
                    .background(Color.canvas)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.28),lineWidth:1))
                }
            }

            if searchNames.isEmpty && searchHits.isEmpty {
                VStack(spacing:10) {
                    ACSpotIllustration(kind:.archiveCrane,height:84)
                    HStack(spacing:6) {
                        ACCropMark(size:8,opacity:0.45)
                        Text("NO MATCHING FOLIOS")
                            .font(ACFont.tech(10,weight:.semibold))
                            .tracking(1.0)
                            .foregroundStyle(Color.ink.opacity(0.48))
                    }
                }
                .frame(maxWidth:.infinity)
                .padding(.top,44)
            }
        }
    }

    private func openSearch() {
        searching?.wrappedValue = true
    }

    private func closeSearch() {
        searchFocused = false
        model.query = ""
        searching?.wrappedValue = false
        pullTriggered = false
    }
}

struct IOSModuleHomeView: View {
    @ObservedObject var model: AppModel
    let module: PageModule
    @Binding var sheet: EditorSheet?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedTop: String?
    @State private var selectedSub: String?

    private struct SubtagChild: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    private struct SubtagGroup: Identifiable {
        let name: String
        let count: Int
        let children: [SubtagChild]
        var id: String { name }
    }

    private struct PageSection: Identifiable {
        let id: String
        let heading: String?
        let pages: [VaultEntry]
    }

    var body: some View {
        let prefix = module.folder + "/"
        let accent = ModuleStyle.accentColor(module.color)
        let pages: [VaultEntry] = model.memo("ios.pages:" + module.folder) {
            (model.index?.files ?? []).filter { $0.relativePath.hasPrefix(prefix) && $0.ext == "md" }
        }
        let sorted: [VaultEntry] = model.memo("ios.sorted:" + module.folder) {
            Array(pages.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }.prefix(240))
        }
        let groups: [SubtagGroup] = model.memo("ios.subtags:" + module.folder) { buildSubtagGroups(sorted,prefix:prefix) }
        let hasRoot: Bool = model.memo("ios.hasRoot:" + module.folder) { sorted.contains { pageParts($0,prefix:prefix).isEmpty } }
        let hasFilter = groups.count > 1 || (groups.count == 1 && (!groups[0].children.isEmpty || hasRoot))
        let activeTop = selectedTop.flatMap { top in groups.contains { $0.name == top } ? top : nil }
        let activeSub = activeTop.flatMap { top in
            selectedSub.flatMap { sub in groups.first { $0.name == top }?.children.contains { $0.name == sub } == true ? sub : nil }
        }
        let visible = sorted.filter { page in
            guard let activeTop else { return true }
            let parts = pageParts(page,prefix:prefix)
            guard parts.first == activeTop else { return false }
            guard let activeSub else { return true }
            return parts.count > 1 && parts.dropFirst().joined(separator:" / ") == activeSub
        }

        return GeometryReader { viewport in
            let vw = viewport.size.width
            let vh = viewport.size.height
            let isCompact = sizeClass == .compact || vw < 680
            let colWidth: CGFloat = isCompact ? max(240,vw - 40) : min(max(340,vw - 88),760)
            let showRail = !isCompact && hasFilter && vw >= 980
            let shift: CGFloat = showRail ? 76 : 0
            let textLeft: CGFloat = isCompact ? 20 : max(36,((vw - colWidth) / 2 + shift).rounded(.down))
            let railWidth = min(176,max(0,textLeft - 48))

            ZStack(alignment:.topLeading) {
                PaperSurface()

                ScrollView {
                    VStack(alignment:.leading,spacing:22) {
                        VStack(alignment:.leading,spacing:11) {
                            HStack(spacing:7) {
                                ACCropMark(size:8,opacity:0.55)
                                Text("MODULE // \(module.folder.uppercased())")
                                    .font(ACFont.tech(10,weight:.semibold))
                                    .tracking(1.3)
                                    .foregroundStyle(Color.ink.opacity(0.56))
                                    .lineLimit(1)
                                Spacer(minLength:8)
                            }
                            Text(activeSub ?? activeTop ?? module.name)
                                .font(.editorial(36,weight:.bold))
                                .foregroundStyle(Color.ink)
                                .tracking(-0.8)
                            ACDoubleRule()
                            if activeTop == nil, let resume = model.lastReadPage(in:module) {
                                let ticketW = min(colWidth,320)
                                let ticketH: CGFloat = 46
                                let splitX = (ticketW * 0.80).rounded()
                                let ticketShape = ACScallopedTicketShape(cornerNotch:4,splitNotch:4,splitRatio:splitX / ticketW)
                                Button {
                                    model.open(resume)
                                } label: {
                                    ZStack(alignment:.leading) {
                                        HStack(spacing:0) {
                                            Color.canvas
                                                .frame(width:splitX,height:ticketH)
                                            ZStack {
                                                Color.acPink
                                                ACWornInkOverlay(seed:0x29A7C15E,opacity:0.13)
                                            }
                                            .frame(width:ticketW - splitX,height:ticketH)
                                        }
                                        .clipShape(ticketShape)
                                        .overlay(ticketShape.stroke(Color.ink,lineWidth:1.2))
                                        .background {
                                            ticketShape
                                                .fill(Color.ink)
                                                .offset(x:2.5,y:2.5)
                                        }

                                        HStack(spacing:0) {
                                            HStack(spacing:8) {
                                                ACHandIcon(kind:.pageDoc,size:15,active:true)
                                                VStack(alignment:.leading,spacing:1) {
                                                    Text(model.localized("继续阅读").uppercased())
                                                        .font(ACFont.tech(8.5,weight:.bold))
                                                        .tracking(0.8)
                                                        .foregroundStyle(Color.ink.opacity(0.55))
                                                    Text(AppModel.editableName(resume))
                                                        .font(.editorial(13,weight:.bold))
                                                        .foregroundStyle(Color.ink)
                                                        .lineLimit(1)
                                                        .truncationMode(.tail)
                                                }
                                            }
                                            .padding(.leading,13)
                                            .padding(.trailing,8)
                                            .frame(width:splitX,height:ticketH,alignment:.leading)

                                            Text("↗")
                                                .font(ACFont.tech(13,weight:.bold))
                                                .foregroundStyle(ACPalette.pureCarbon)
                                                .frame(width:ticketW - splitX,height:ticketH)
                                        }

                                        ACPerforation(axis:.vertical,color:Color.ink,opacity:0.42)
                                            .frame(height:ticketH - 12)
                                            .offset(x:splitX - 1)
                                    }
                                    .frame(width:ticketW,height:ticketH,alignment:.leading)
                                    .overlay(alignment:.topLeading) {
                                        ACCollageCutout(kind:.tape,height:12,shadow:false)
                                            .rotationEffect(.degrees(-6))
                                            .offset(x:10,y:-6)
                                            .allowsHitTesting(false)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ACStampPressStyle(depth:2,haptic:.rigid))
                                .padding(.top,8)
                                .padding(.bottom,4)
                            }
                        }

                        if hasFilter && !showRail {
                            ScrollView(.horizontal,showsIndicators:false) {
                                HStack(spacing:10) {
                                    filterPill(title:model.localized("全部"),count:sorted.count,active:activeTop == nil,accent:accent) {
                                        withAnimation(ACMotion.silk) { selectedTop = nil; selectedSub = nil }
                                    }
                                    ForEach(groups) { grp in
                                        filterPill(title:grp.name,count:grp.count,active:activeTop == grp.name,accent:accent) {
                                            withAnimation(ACMotion.silk) {
                                                if activeTop == grp.name { selectedTop = nil; selectedSub = nil }
                                                else { selectedTop = grp.name; selectedSub = nil }
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal,10)
                                .padding(.vertical,10)
                            }
                            .scrollClipDisabled()
                        }

                        if visible.isEmpty {
                            VStack(spacing:12) {
                                ACSpotIllustration(kind:.emptyPage,height:96)
                                HStack(spacing:6) {
                                    ACCropMark(size:8,opacity:0.45)
                                    Text("EMPTY FOLIO")
                                        .font(ACFont.tech(10,weight:.semibold))
                                        .tracking(1.1)
                                        .foregroundStyle(Color.ink.opacity(0.50))
                                }
                            }
                            .frame(maxWidth:.infinity)
                            .padding(.top,40)
                        } else {
                            let sections = buildSections(visible,prefix:prefix,activeTop:activeTop,activeSub:activeSub)
                            VStack(alignment:.leading,spacing:26) {
                                ForEach(sections) { section in
                                    VStack(alignment:.leading,spacing:4) {
                                        if let heading = section.heading {
                                            if section.id == "__root__" {
                                                sectionHeader(heading:heading,count:section.pages.count)
                                            } else {
                                                Button {
                                                    withAnimation(ACMotion.silk) {
                                                        if activeTop == nil { selectedTop = heading; selectedSub = nil }
                                                        else { selectedSub = heading }
                                                    }
                                                } label: {
                                                    sectionHeader(heading:heading,count:section.pages.count)
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }

                                        let twoCol = !isCompact && colWidth >= 560 && isCompactGrid(section.pages.map { AppModel.editableName($0) })
                                        if twoCol {
                                            LazyVGrid(columns:[GridItem(.flexible(),spacing:28,alignment:.leading),GridItem(.flexible(),spacing:28,alignment:.leading)],alignment:.leading,spacing:0) {
                                                ForEach(section.pages) { page in
                                                    modulePageRow(page,accent:accent)
                                                }
                                            }
                                        } else {
                                            LazyVStack(alignment:.leading,spacing:0) {
                                                ForEach(section.pages) { page in
                                                    modulePageRow(page,accent:accent)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(width:colWidth,alignment:.leading)
                    .padding(.leading,textLeft)
                    .padding(.top,isCompact ? 20 : 38)
                    .padding(.bottom,96)
                    .frame(width:vw,alignment:.topLeading)
                    .frame(minHeight:vh,alignment:.topLeading)
                    .overlay {
                        if !isCompact, let root = model.index?.root {
                            IOSHomepageStickerOverlay(
                                stickers:model.stickerState.stickers.filter { $0.module == module.folder && $0.page == nil },
                                root:root,
                                contentLeft:textLeft,
                                contentWidth:colWidth,
                                leftReserve:showRail ? railWidth + 36 : 0,
                                viewportWidth:vw,
                                viewportHeight:vh
                            )
                        }
                    }
                }

                if showRail {
                    ScrollView(.vertical,showsIndicators:false) {
                        VStack(alignment:.leading,spacing:10) {
                            railButton(title:model.localized("全部"),count:sorted.count,active:activeTop == nil,accent:accent,indent:false) {
                                withAnimation(ACMotion.silk) { selectedTop = nil; selectedSub = nil }
                            }
                            ForEach(groups) { grp in
                                railButton(title:grp.name,count:grp.count,active:activeTop == grp.name && activeSub == nil,accent:accent,indent:false) {
                                    withAnimation(ACMotion.silk) {
                                        if activeTop == grp.name && activeSub == nil { selectedTop = nil }
                                        else { selectedTop = grp.name; selectedSub = nil }
                                    }
                                }
                                if activeTop == grp.name {
                                    ForEach(grp.children) { child in
                                        railButton(title:child.name,count:child.count,active:activeSub == child.name,accent:accent,indent:true) {
                                            withAnimation(ACMotion.silk) {
                                                selectedSub = activeSub == child.name ? nil : child.name
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .frame(width:railWidth,alignment:.leading)
                        .padding(.horizontal,10)
                        .padding(.top,46)
                        .padding(.bottom,48)
                    }
                    .frame(width:railWidth + 20,alignment:.leading)
                    .frame(maxHeight:.infinity,alignment:.top)
                    .padding(.leading,max(10,textLeft - railWidth - 46))
                }
            }
        }
        .onChange(of:module.id) { _, _ in
            selectedTop = nil
            selectedSub = nil
        }
    }

    private func sectionHeader(heading: String, count: Int) -> some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(alignment:.center,spacing:8) {
                ACCropMark(size:7,opacity:0.50)
                Text(heading)
                    .font(.editorial(14.5,weight:.bold))
                    .foregroundStyle(Color.ink)
                Spacer(minLength:6)
            }
            Rectangle().fill(Color.ink.opacity(0.65)).frame(height:1.2)
        }
        .padding(.bottom,2)
    }

    private func filterPill(title: String, count: Int, active: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            HStack(spacing:5) {
                if active {
                    Text("■")
                        .font(ACFont.tech(7))
                        .foregroundStyle(ACPalette.pureCarbon)
                }
                Text(title)
                    .font(.editorial(12.5,weight:active ? .bold : .medium))
            }
            .foregroundStyle(active ? ACPalette.pureCarbon : Color.ink.opacity(0.76))
            .padding(.horizontal,active ? 12 : 10)
            .padding(.vertical,6.5)
            .background {
                if active {
                    ACTornPaperBackground(fill:Color.acPink,stripStyle:.pink,seed:iosStableSeed(title),animatedTear:true)
                        .rotationEffect(.degrees(-0.8))
                } else {
                    Color.canvas
                        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.30),lineWidth:1.1))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:nil))
    }

    private func stableSeed(_ text: String) -> UInt32 {
        iosStableSeed(text)
    }

    private func railButton(title: String, count: Int, active: Bool, accent: Color, indent: Bool, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(alignment:.firstTextBaseline,spacing:5) {
                if active {
                    Text("■")
                        .font(ACFont.tech(7))
                        .foregroundStyle(ACPalette.pureCarbon)
                }
                Text(title)
                    .font(.editorial(indent ? 12 : 13,weight:active ? .bold : .regular))
                    .foregroundStyle(active ? ACPalette.pureCarbon : Color.ink.opacity(0.76))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal,active ? 10 : 2)
            .padding(.vertical,active ? 5.5 : 3)
            .background {
                if active {
                    ACTornPaperBackground(fill:Color.acPink,stripStyle:.pink,seed:stableSeed(title))
                        .rotationEffect(.degrees(-0.8))
                }
            }
            .padding(.leading,indent ? 12 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func modulePageRow(_ page: VaultEntry, accent: Color) -> some View {
        let author: String? = page.ext == "md" ? model.author(for:page.relativePath) : nil
        let readOnly = model.isReadOnly(page.relativePath)
        return IOSEditorialIndexRow(title:AppModel.editableName(page),byline:author,accent:accent) {
            model.open(page)
        }
        .contextMenu {
            if sizeClass != .compact {
                Button { model.openInSplit(page) } label: { Label(model.localized("在分屏中打开"),systemImage:"rectangle.split.2x1") }
            }
            if !readOnly {
                Button { sheet = .rename(page) } label: { Label(model.localized("重命名"),systemImage:"pencil") }
                Button { sheet = .move(page) } label: { Label(model.localized("移动到"),systemImage:"folder") }
                Divider()
                Button(role:.destructive) { model.delete(page) } label: { Label(model.localized("移到垃圾桶"),systemImage:"trash") }
            }
        }
    }

    private func pageParts(_ page: VaultEntry, prefix: String) -> [String] {
        guard page.relativePath.hasPrefix(prefix) else { return [] }
        let tail = String(page.relativePath.dropFirst(prefix.count))
        let comps = tail.split(separator:"/").map(String.init)
        return comps.count > 1 ? Array(comps.dropLast()) : []
    }

    private func buildSubtagGroups(_ pages: [VaultEntry], prefix: String) -> [SubtagGroup] {
        var topOrder: [String] = []
        var topCounts: [String:Int] = [:]
        var subOrders: [String:[String]] = [:]
        var subCounts: [String:[String:Int]] = [:]
        for page in pages {
            let parts = pageParts(page,prefix:prefix)
            guard let top = parts.first else { continue }
            if topCounts[top] == nil { topOrder.append(top) }
            topCounts[top,default:0] += 1
            if parts.count > 1 {
                let sub = parts.dropFirst().joined(separator:" / ")
                if subCounts[top]?[sub] == nil { subOrders[top,default:[]].append(sub) }
                subCounts[top,default:[:]][sub,default:0] += 1
            }
        }
        return topOrder.map { top in
            let children = (subOrders[top] ?? []).map { sub in SubtagChild(name:sub,count:subCounts[top]?[sub] ?? 0) }
            return SubtagGroup(name:top,count:topCounts[top] ?? 0,children:children)
        }
    }

    private func buildSections(_ pages: [VaultEntry], prefix: String, activeTop: String?, activeSub: String?) -> [PageSection] {
        if activeSub != nil {
            return [PageSection(id:"flat",heading:nil,pages:pages)]
        }
        var order: [String] = []
        var buckets: [String:[VaultEntry]] = [:]
        var rootPages: [VaultEntry] = []
        for page in pages {
            let parts = pageParts(page,prefix:prefix)
            let key: String? = activeTop == nil ? parts.first : (parts.count > 1 ? parts.dropFirst().joined(separator:" / ") : nil)
            if let key, !key.isEmpty {
                if buckets[key] == nil { order.append(key) }
                buckets[key,default:[]].append(page)
            } else {
                rootPages.append(page)
            }
        }
        var res: [PageSection] = []
        if !rootPages.isEmpty {
            res.append(PageSection(id:"__root__",heading:order.isEmpty ? nil : model.localized("综合"),pages:rootPages))
        }
        for key in order {
            if let list = buckets[key] {
                res.append(PageSection(id:key,heading:key,pages:list))
            }
        }
        return res
    }

    private func isCompactGrid(_ titles: [String]) -> Bool {
        guard titles.count >= 4 else { return false }
        let maxLen = titles.map(\.count).max() ?? 0
        return maxLen <= 22
    }
}

struct IOSEditorialIndexRow: View {
    let title: String
    var byline: String? = nil
    let accent: Color
    let onOpen: () -> Void

    var body: some View {
        Button(action:onOpen) {
            HStack(spacing:10) {
                ACHandIcon(kind:.pageDoc,size:14)
                Text(title)
                    .font(.editorial(15,weight:.medium))
                    .foregroundStyle(Color.ink.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                if let byline, !byline.isEmpty {
                    Text("· \(byline)")
                        .font(ACFont.tech(10.5))
                        .foregroundStyle(Color.ink.opacity(0.48))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength:0)
            }
            .padding(.vertical,11)
            .frame(maxWidth:.infinity,alignment:.leading)
            .overlay(alignment:.bottom) {
                Rectangle().fill(Color.ink.opacity(0.14)).frame(height:0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
    }
}

struct IOSHomepageStickerOverlay: View {
    let stickers: [HomepageSticker]
    let root: URL
    let contentLeft: CGFloat
    let contentWidth: CGFloat
    let leftReserve: CGFloat
    let viewportWidth: CGFloat
    let viewportHeight: CGFloat

    var body: some View {
        let rightMarginW = max(0,viewportWidth - contentLeft - contentWidth)
        let leftMarginW = max(0,contentLeft - leftReserve)
        if !stickers.isEmpty && (rightMarginW >= 80 || leftMarginW >= 72) {
            GeometryReader { geo in
                ForEach(stickers) { item in
                    let isLeft = item.side == .left
                    let sideW = isLeft ? leftMarginW : rightMarginW
                    if sideW >= 68 {
                        let rawSize: CGFloat = item.size <= 2.5 ? rightMarginW * CGFloat(item.size) : CGFloat(item.size)
                        let size = min(max(42,sideW * 0.62),max(42,rawSize))
                        let half = size / 2
                        let minX: CGFloat = isLeft ? (14 + half) : (geo.size.width - rightMarginW + 10 + half)
                        let maxX: CGFloat = isLeft ? max(minX,leftMarginW - 10 - half) : max(minX,geo.size.width - 14 - half)
                        let cx = minX + CGFloat(min(1,max(0,item.relX))) * (maxX - minX)
                        let cy = min(max(half + 16,CGFloat(item.relY) * max(1,viewportHeight)),max(half + 16,geo.size.height - half - 16))
                        IOSStickerImage(url:root.appendingPathComponent(item.file),size:size,multiply:item.multiply)
                            .rotationEffect(.degrees(item.rotation))
                            .position(x:cx,y:cy)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

private struct IOSStickerImage: View {
    let url: URL
    let size: CGFloat
    let multiply: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                if multiply {
                    if colorScheme == .dark {
                        Image(uiImage:image)
                            .resizable()
                            .scaledToFit()
                            .frame(width:size,height:size)
                            .colorInvert()
                            .blendMode(.screen)
                    } else {
                        Image(uiImage:image)
                            .resizable()
                            .scaledToFit()
                            .frame(width:size,height:size)
                            .blendMode(.multiply)
                    }
                } else {
                    Image(uiImage:image)
                        .resizable()
                        .scaledToFit()
                        .frame(width:size,height:size)
                        .shadow(color:.black.opacity(0.10),radius:4,y:2)
                }
            } else {
                Color.clear.frame(width:size,height:size)
            }
        }
        .task(id:url) {
            guard let data = try? await ReaderFiles.data(url) else { return }
            image = await Task.detached {
                UIImage(data:data)?.preparingThumbnail(of:CGSize(width:320,height:320)) ?? UIImage(data:data)
            }.value
        }
    }
}

struct IOSBacklinksDrawer: View {
    @ObservedObject var model: AppModel
    let path: String
    let close: () -> Void
    @State private var showUnlinked = false

    var body: some View {
        let result = model.backlinks(for:path)
        let accent = model.accentColor
        ZStack {
            PaperSurface()
            VStack(spacing:0) {
                ACPrintSheetHeader(code:"BACKLINKS",title:model.localized("反向链接"),collage:.paperclip,onClose:close)

                if result.linked.isEmpty && result.unlinked.isEmpty {
                    VStack(spacing:12) {
                        Spacer()
                        ACCollageCutout(kind:.handsLink,height:82,animateEntry:true)
                        HStack(spacing:6) {
                            ACCropMark(size:7,opacity:0.48)
                            Text("NO BACKLINKS")
                                .font(ACFont.tech(9.5,weight:.bold))
                                .tracking(1.2)
                                .foregroundStyle(Color.ink.opacity(0.50))
                        }
                        Text(model.localized("暂无其他页面链接到本页"))
                            .font(.editorial(13.5))
                            .foregroundStyle(Color.ink.opacity(0.56))
                        Spacer()
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:18) {
                            if !result.linked.isEmpty {
                                VStack(alignment:.leading,spacing:10) {
                                    VStack(alignment:.leading,spacing:6) {
                                        HStack(spacing:6) {
                                            ACCropMark(size:7,opacity:0.55)
                                            Text(model.localized("已链接提及").uppercased())
                                                .font(ACFont.tech(10,weight:.bold))
                                                .tracking(1.0)
                                                .foregroundStyle(Color.ink.opacity(0.76))
                                            Spacer()
                                        }
                                        Rectangle().fill(Color.ink.opacity(0.55)).frame(height:1)
                                    }
                                    ForEach(result.linked) { item in
                                        backlinkCard(item:item,accent:accent,linkAction:nil)
                                    }
                                }
                            }

                            if !result.linked.isEmpty && !result.unlinked.isEmpty {
                                ACPerforation(axis:.horizontal,color:Color.ink,opacity:0.28)
                            }

                            if !result.unlinked.isEmpty {
                                VStack(alignment:.leading,spacing:10) {
                                    Button {
                                        withAnimation(.easeOut(duration:0.15)) { showUnlinked.toggle() }
                                    } label: {
                                        VStack(alignment:.leading,spacing:6) {
                                            HStack(spacing:6) {
                                                ACCropMark(size:7,opacity:0.55)
                                                Image(systemName:showUnlinked ? "chevron.down" : "chevron.right")
                                                    .font(.system(size:9.5,weight:.bold))
                                                    .foregroundStyle(Color.acPink)
                                                Text(model.localized("未链接提及").uppercased())
                                                    .font(ACFont.tech(10,weight:.bold))
                                                    .tracking(1.0)
                                                    .foregroundStyle(Color.ink.opacity(0.76))
                                                Spacer()
                                            }
                                            Rectangle().fill(Color.ink.opacity(0.40)).frame(height:1)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if showUnlinked {
                                        ForEach(result.unlinked) { item in
                                            backlinkCard(item:item,accent:accent) {
                                                model.linkUnlinkedMention(item,to:path)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(14)
                    }
                }
            }
        }
    }

    private func backlinkCard(item: AppModel.BacklinkItem, accent: Color, linkAction: (() -> Void)?) -> some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Button {
                    model.openHit(item.entry,text:item.matchText)
                } label: {
                    HStack(spacing:7) {
                        Rectangle()
                            .fill(Color.acPink)
                            .frame(width:5,height:5)
                        Text(AppModel.editableName(item.entry))
                            .font(.editorial(13.5,weight:.semibold))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength:4)

                if let linkAction {
                    Button(action:linkAction) {
                        Text(model.localized("链接"))
                            .font(ACFont.tech(10,weight:.bold))
                            .tracking(0.6)
                            .foregroundStyle(ACPalette.pureCarbon)
                            .padding(.horizontal,9)
                            .padding(.vertical,4)
                            .background {
                                ZStack {
                                    Color.acPink
                                    ACWornInkOverlay(seed:0x42A1B97F,opacity:0.12)
                                }
                            }
                            .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1))
                            .background {
                                Rectangle()
                                    .fill(Color.ink)
                                    .offset(x:2,y:2)
                            }
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5,haptic:.light))
                }
            }
            if !item.snippet.isEmpty {
                Button {
                    model.openHit(item.entry,text:item.matchText)
                } label: {
                    Text(item.snippet)
                        .font(.editorial(12))
                        .foregroundStyle(Color.ink.opacity(0.66))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(.leading,12)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(11)
        .background(Color.canvas)
        .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.30),lineWidth:1.1))
    }
}
