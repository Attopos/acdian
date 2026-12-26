import BackgroundTasks
import SwiftUI
import UIKit

extension Color {
    static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor:UIColor { $0.userInterfaceStyle == .light ? light : dark })
    }
    static let acPink = adaptive(
        dark:UIColor(red:ACPalette.magentaDark.0,green:ACPalette.magentaDark.1,blue:ACPalette.magentaDark.2,alpha:1),
        light:UIColor(red:ACPalette.magentaLight.0,green:ACPalette.magentaLight.1,blue:ACPalette.magentaLight.2,alpha:1)
    )
    static let canvas = adaptive(
        dark:UIColor(red:ACPalette.canvasDark.0,green:ACPalette.canvasDark.1,blue:ACPalette.canvasDark.2,alpha:1),
        light:UIColor(red:ACPalette.canvasLight.0,green:ACPalette.canvasLight.1,blue:ACPalette.canvasLight.2,alpha:1)
    )
    static let rail = adaptive(
        dark:UIColor(red:ACPalette.railDark.0,green:ACPalette.railDark.1,blue:ACPalette.railDark.2,alpha:1),
        light:UIColor(red:ACPalette.railLight.0,green:ACPalette.railLight.1,blue:ACPalette.railLight.2,alpha:1)
    )
    static let faint = adaptive(
        dark:UIColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:0.14),
        light:UIColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:0.16)
    )
    static let ink = adaptive(
        dark:UIColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:1),
        light:UIColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:1)
    )
    static let wash = adaptive(
        dark:UIColor(red:ACPalette.inkDark.0,green:ACPalette.inkDark.1,blue:ACPalette.inkDark.2,alpha:0.075),
        light:UIColor(red:ACPalette.inkLight.0,green:ACPalette.inkLight.1,blue:ACPalette.inkLight.2,alpha:0.065)
    )
}

private struct IOSEditorialFontKey: Hashable {
    let size: Int
    let weight: Int
}

extension Font {
    private static var editorialCache: [IOSEditorialFontKey:Font] = [:]
    static func editorial(_ size: CGFloat, weight: UIFont.Weight = .regular) -> Font {
        let key = IOSEditorialFontKey(size:Int((size * 10).rounded()),weight:Int((weight.rawValue * 1000).rounded()))
        if let cached = editorialCache[key] { return cached }
        let base = UIFont.systemFont(ofSize:size,weight:weight)
        let preferredCJK = weight.rawValue >= UIFont.Weight.semibold.rawValue ? "STSongti-SC-Bold" : "STSongti-SC-Regular"
        let resolvedCJK: String?
        if UIFont(name:preferredCJK,size:size) != nil {
            resolvedCJK = preferredCJK
        } else if preferredCJK != "STSongti-SC-Regular", UIFont(name:"STSongti-SC-Regular",size:size) != nil {
            resolvedCJK = "STSongti-SC-Regular"
        } else {
            resolvedCJK = nil
        }
        let font: Font
        if let cjkName = resolvedCJK, let serifDesc = base.fontDescriptor.withDesign(.serif) {
            let desc = serifDesc.addingAttributes([
                UIFontDescriptor.AttributeName.cascadeList: [
                    UIFontDescriptor(name:cjkName,size:size)
                ]
            ])
            font = Font(UIFont(descriptor:desc,size:size))
        } else {
            font = Font(base)
        }
        editorialCache[key] = font
        return font
    }
}

enum ACMotion {
    static let silk = Animation.timingCurve(0.22,1,0.36,1,duration:0.32)
    static let gentle = Animation.timingCurve(0.25,0.1,0.25,1,duration:0.26)
}

struct PaperSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        let dark = colorScheme == .dark
        ZStack {
            Color.canvas
            if let tile = ACPrintAssets.paperTile(dark:dark) {
                Image(uiImage:tile)
                    .resizable(resizingMode:.tile)
                    .opacity(dark ? 0.56 : 0.44)
            }
            if dark {
                RadialGradient(
                    colors:[Color(.sRGB,red:0.94,green:0.91,blue:0.86,opacity:0.032),.clear],
                    center:UnitPoint(x:0.5,y:0.08),
                    startRadius:20,
                    endRadius:680
                )
                RadialGradient(
                    colors:[.clear,Color.black.opacity(0.24)],
                    center:.center,
                    startRadius:180,
                    endRadius:720
                )
            } else {
                RadialGradient(
                    colors:[.clear,Color(.sRGB,red:0.32,green:0.27,blue:0.20,opacity:0.065)],
                    center:.center,
                    startRadius:180,
                    endRadius:760
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

final class ACdianAppDelegate: NSObject, UIApplicationDelegate, URLSessionDownloadDelegate {
    private static let stagedHTMLDirectoryName = "staged-html"
    private let stateLock = NSLock()
    private var backgroundCompletionHandlers: [String: () -> Void] = [:]
    private var activeBGSession: URLSession?
    private var activeBGSessions: [String: URLSession] = [:]
    private var pendingDownloads = 0
    private var finishedSessionEvents: Set<String> = []

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: ShareClipConstants.bgTaskID, using: nil) { [weak self] task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let doneLock = NSLock()
            var completed = false
            func completeOnce(_ success: Bool) {
                doneLock.lock()
                if completed {
                    doneLock.unlock()
                    return
                }
                completed = true
                doneLock.unlock()
                processingTask.setTaskCompleted(success: success)
            }
            let work = Task {
                await self?.consumeStagedHTML()
                if let root = ShareClipQueue.resolveDefaultVaultRoot() {
                    await ShareClipQueue.shared.drainPending(in: root)
                }
                completeOnce(!Task.isCancelled)
            }
            processingTask.expirationHandler = {
                work.cancel()
                completeOnce(false)
            }
        }
        consumeStagedHTMLInBackground()
        return true
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        stateLock.lock()
        backgroundCompletionHandlers[identifier] = completionHandler
        finishedSessionEvents.remove(identifier)
        if activeBGSessions[identifier] == nil {
            let config = URLSessionConfiguration.background(withIdentifier: identifier)
            config.sharedContainerIdentifier = ShareClipConstants.appGroupID
            config.sessionSendsLaunchEvents = true
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            activeBGSessions[identifier] = session
            activeBGSession = session
        }
        pendingDownloads += 1
        stateLock.unlock()
        Task.detached(priority: .utility) { [weak self] in
            defer { self?.finishOneWork(identifier: identifier) }
            await self?.consumeStagedHTML()
        }
    }

    func consumeStagedHTMLInBackground() {
        Task.detached(priority: .utility) { [weak self] in
            await self?.consumeStagedHTML()
        }
    }

    func consumeStagedHTML() async {
        guard let vaultRoot = ShareClipQueue.resolveDefaultVaultRoot() else { return }
        guard let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ShareClipConstants.appGroupID) else {
            return
        }
        let fm = FileManager.default
        let stagedDir = containerURL.appendingPathComponent(Self.stagedHTMLDirectoryName, isDirectory: true)
        guard let entries = try? fm.contentsOfDirectory(
            at: stagedDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for fileURL in entries where fileURL.pathExtension.lowercased() == "html" {
            let taskID = fileURL.deletingPathExtension().lastPathComponent
            guard !taskID.isEmpty else { continue }
            let tempCopy = fm.temporaryDirectory
                .appendingPathComponent("acdian-staged-clip-\(UUID().uuidString).html")
            var claimed = false
            var coordErr: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: fileURL, options: .forMoving, error: &coordErr) { target in
                guard fm.fileExists(atPath: target.path) else { return }
                do {
                    try fm.moveItem(at: target, to: tempCopy)
                    claimed = true
                } catch {
                }
            }
            guard claimed else { continue }
            guard let taskInfo = ShareClipTaskLedger.pop(id: taskID) else {
                try? fm.removeItem(at: tempCopy)
                continue
            }
            if let updated = await ShareClipQueue.shared.processDownloadedHTML(
                stagedHTMLURL: tempCopy,
                response: nil,
                task: taskInfo,
                vaultRoot: vaultRoot
            ) {
                await MainActor.run {
                    NotificationCenter.default.post(
                        name: ShareClipConstants.vaultUpdatedNotification,
                        object: nil,
                        userInfo: ["oldPath": updated.oldPath, "newPath": updated.newPath]
                    )
                }
            }
            try? fm.removeItem(at: tempCopy)
        }
    }

    private func removeStagedHTML(for taskID: String) {
        guard !taskID.isEmpty,
              !taskID.contains("/"),
              !taskID.contains(".."),
              let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ShareClipConstants.appGroupID) else {
            return
        }
        let stagedURL = containerURL
            .appendingPathComponent(Self.stagedHTMLDirectoryName, isDirectory: true)
            .appendingPathComponent("\(taskID).html")
        let fm = FileManager.default
        guard fm.fileExists(atPath: stagedURL.path) else { return }
        var coordErr: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: stagedURL, options: .forDeleting, error: &coordErr) { target in
            try? fm.removeItem(at: target)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let stagedCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("acdian-bg-clip-\(UUID().uuidString).html")
        do {
            try FileManager.default.copyItem(at: location, to: stagedCopy)
        } catch {
            return
        }
        let taskID = downloadTask.taskDescription ?? ""
        let taskInfo = ShareClipTaskLedger.pop(id: taskID)
        guard let taskInfo else {
            try? FileManager.default.removeItem(at: stagedCopy)
            return
        }
        let sessionID = session.configuration.identifier ?? ShareClipConstants.backgroundSessionID
        let response = downloadTask.response
        stateLock.lock()
        pendingDownloads += 1
        stateLock.unlock()
        Task { [weak self] in
            defer { self?.finishOneWork(identifier: sessionID) }
            if let updated = await ShareClipQueue.shared.processDownloadedHTML(
                stagedHTMLURL: stagedCopy,
                response: response,
                task: taskInfo
            ) {
                await MainActor.run {
                    NotificationCenter.default.post(
                        name: ShareClipConstants.vaultUpdatedNotification,
                        object: nil,
                        userInfo: ["oldPath": updated.oldPath, "newPath": updated.newPath]
                    )
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error != nil else { return }
        if let id = task.taskDescription, !id.isEmpty {
            _ = ShareClipTaskLedger.pop(id: id)
            removeStagedHTML(for: id)
        }
        flushReadyCompletionHandlers()
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let sessionID = session.configuration.identifier ?? ShareClipConstants.backgroundSessionID
        stateLock.lock()
        finishedSessionEvents.insert(sessionID)
        stateLock.unlock()
        flushReadyCompletionHandlers()
    }

    private func finishOneWork(identifier: String) {
        stateLock.lock()
        pendingDownloads = max(0, pendingDownloads - 1)
        stateLock.unlock()
        flushReadyCompletionHandlers()
    }

    private func flushReadyCompletionHandlers() {
        stateLock.lock()
        var readyHandlers: [() -> Void] = []
        if pendingDownloads == 0 {
            let readyIDs = Array(finishedSessionEvents)
            for id in readyIDs {
                finishedSessionEvents.remove(id)
                if let handler = backgroundCompletionHandlers.removeValue(forKey: id) {
                    readyHandlers.append(handler)
                }
            }
        }
        stateLock.unlock()
        if !readyHandlers.isEmpty {
            DispatchQueue.main.async {
                for handler in readyHandlers {
                    handler()
                }
            }
        }
    }

    static func scheduleBackgroundClipIfNeeded(vaultRoot: URL?) {
        guard let root = vaultRoot else { return }
        DispatchQueue.global(qos: .utility).async {
            guard ShareClipQueue.hasPendingItems(in: root) else { return }
            let request = BGProcessingTaskRequest(identifier: ShareClipConstants.bgTaskID)
            request.requiresNetworkConnectivity = true
            request.requiresExternalPower = false
            try? BGTaskScheduler.shared.submit(request)
        }
    }
}

@main struct ReaderApp: App {
    @UIApplicationDelegateAdaptor(ACdianAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            EditorRoot()
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        appDelegate.consumeStagedHTMLInBackground()
                    } else if phase == .background {
                        ACdianAppDelegate.scheduleBackgroundClipIfNeeded(
                            vaultRoot: ShareClipQueue.resolveDefaultVaultRoot()
                        )
                    }
                }
        }
    }
}

extension View {
    func readerBackground() -> some View { scrollContentBackground(.hidden).background(Color.canvas) }
}

struct ReaderEmptyState: View {
    let icon: String
    let message: String
    var collage: ACCollageKind? = nil
    var body: some View {
        ZStack {
            PaperSurface()
            VStack(spacing:14) {
                if let collage {
                    ACCollageCutout(kind:collage,height:92,animateEntry:true)
                } else {
                    ZStack {
                        Color.canvas
                        ACWornInkOverlay(seed:0x6D4A19C3,opacity:0.09)
                        Image(systemName:icon)
                            .font(.system(size:26,weight:.regular))
                            .foregroundStyle(Color.ink.opacity(0.82))
                    }
                    .frame(width:68,height:68)
                    .overlay(Rectangle().strokeBorder(Color.ink.opacity(0.55),lineWidth:1.3))
                    .overlay(alignment:.topTrailing) {
                        Rectangle()
                            .fill(Color.acPink)
                            .frame(width:8,height:8)
                            .padding(5)
                    }
                    .background {
                        Rectangle()
                            .fill(Color.ink.opacity(0.85))
                            .offset(x:3,y:3)
                    }
                }
                Text(message)
                    .font(.poster(16,weight:.heavy))
                    .tracking(-0.4)
                    .foregroundStyle(Color.ink.opacity(0.78))
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
