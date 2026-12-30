import Foundation
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let viewModel = ShareViewModel()
    private var hasStarted = false
    private var importTask: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let overlay = ShareOverlayView(model: viewModel) { [weak self] in
            self?.cancelExtension()
        }
        let hostingController = UIHostingController(rootView: overlay)
        hostingController.view.backgroundColor = .clear
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false

        addChild(hostingController)
        view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hostingController.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStarted else { return }
        hasStarted = true

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        importTask = Task { @MainActor [weak self] in
            do {
                try await Self.runWithTimeout(seconds: 25) {
                    try await ShareImporter.importItems(items)
                }
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                    self?.viewModel.phase = .succeeded
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                try? await Task.sleep(nanoseconds: 520_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.18)) {
                    self?.viewModel.dismissing = true
                }
                try? await Task.sleep(nanoseconds: 180_000_000)
                guard !Task.isCancelled else { return }
                self?.extensionContext?.completeRequest(returningItems: nil)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                let message: String
                if let shareError = error as? ShareImportError {
                    message = shareError.conciseMessage
                } else {
                    message = ShareImportError.invalidPayload.conciseMessage
                }
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                    self?.viewModel.errorMessage = message
                    self?.viewModel.phase = .failed
                }
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private final class TimeoutRaceState: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Error>?
        private var finished = false
        private var pendingResult: Result<Void, Error>?
        private var operationTask: Task<Void, Never>?
        private var timeoutWork: DispatchWorkItem?

        func attach(continuation: CheckedContinuation<Void, Error>) {
            lock.lock()
            if let result = pendingResult {
                pendingResult = nil
                finished = true
                lock.unlock()
                continuation.resume(with: result)
                return
            }
            self.continuation = continuation
            lock.unlock()
        }

        func setHandles(task: Task<Void, Never>, timeoutWork: DispatchWorkItem) {
            lock.lock()
            if finished {
                lock.unlock()
                task.cancel()
                timeoutWork.cancel()
                return
            }
            self.operationTask = task
            self.timeoutWork = timeoutWork
            lock.unlock()
        }

        func finish(_ result: Result<Void, Error>) {
            lock.lock()
            guard !finished else {
                lock.unlock()
                return
            }
            finished = true
            let cont = continuation
            continuation = nil
            let task = operationTask
            operationTask = nil
            let work = timeoutWork
            timeoutWork = nil
            if cont == nil {
                pendingResult = result
            }
            lock.unlock()

            work?.cancel()
            if case .failure = result {
                task?.cancel()
            }
            cont?.resume(with: result)
        }
    }

    private static func runWithTimeout(seconds: UInt64, operation: @escaping @Sendable () async throws -> Void) async throws {
        try Task.checkCancellation()
        let state = TimeoutRaceState()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                state.attach(continuation: continuation)
                let task = Task.detached(priority: .userInitiated) {
                    do {
                        try await operation()
                        state.finish(.success(()))
                    } catch {
                        state.finish(.failure(error))
                    }
                }
                let timeoutWork = DispatchWorkItem {
                    state.finish(.failure(ShareImportError.timedOut))
                }
                state.setHandles(task: task, timeoutWork: timeoutWork)
                DispatchQueue.global(qos: .userInitiated).asyncAfter(
                    deadline: .now() + .seconds(Int(seconds)),
                    execute: timeoutWork
                )
            }
        } onCancel: {
            state.finish(.failure(CancellationError()))
        }
    }

    private func cancelExtension() {
        importTask?.cancel()
        importTask = nil
        let error = NSError(domain: "com.acdian.reader.share", code: 1)
        extensionContext?.cancelRequest(withError: error)
    }
}

private final class ShareViewModel: ObservableObject {
    enum Phase: Equatable {
        case processing
        case succeeded
        case failed
    }

    @Published var phase: Phase = .processing
    @Published var errorMessage: String?
    @Published var appeared = false
    @Published var dismissing = false
}

private struct ShareCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.14, y: rect.minY + rect.height * 0.52))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.40, y: rect.minY + rect.height * 0.78))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.86, y: rect.minY + rect.height * 0.24))
        return path
    }
}

private struct ShareCropMark: View {
    let color: Color
    var size: CGFloat = 8
    var opacity: Double = 0.55

    var body: some View {
        Canvas { ctx, s in
            let cx = s.width / 2
            let cy = s.height / 2
            var p = Path()
            p.move(to: CGPoint(x: cx, y: 0))
            p.addLine(to: CGPoint(x: cx, y: s.height))
            p.move(to: CGPoint(x: 0, y: cy))
            p.addLine(to: CGPoint(x: s.width, y: cy))
            ctx.stroke(p, with: .color(color.opacity(opacity)), lineWidth: 1)
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

private enum SharePrintAssets {
    private static let lock = NSLock()
    private static var cache: [String: UIImage] = [:]

    private static func containerBundle() -> Bundle? {
        let appURL = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return Bundle(url: appURL)
    }

    static func birdsFrame(index: Int, dark: Bool) -> UIImage? {
        let clamped = ((index % 4) + 4) % 4 + 1
        let suffix = dark ? "dark" : "light"
        let name = "anim-birds-\(clamped)-\(suffix)"
        lock.lock()
        if let hit = cache[name] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "print")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
            ?? containerBundle()?.url(forResource: name, withExtension: "png", subdirectory: "print")
            ?? containerBundle()?.url(forResource: name, withExtension: "png")
        guard let url, let img = UIImage(contentsOfFile: url.path) else { return nil }
        let decoded: UIImage
        if let cg = img.cgImage {
            decoded = UIImage(cgImage: cg, scale: 2, orientation: .up)
        } else {
            decoded = img
        }
        lock.lock()
        cache[name] = decoded
        lock.unlock()
        return decoded
    }
}

private struct ShareBirdsSpriteView: View {
    let dark: Bool
    let inkColor: Color
    let magenta: Color
    @State private var pulsePhase = false

    private var hasFrames: Bool {
        SharePrintAssets.birdsFrame(index: 0, dark: dark) != nil
    }

    var body: some View {
        if hasFrames {
            TimelineView(.periodic(from: .distantPast, by: 1.0 / 5.5)) { context in
                let idx = Int(floor(context.date.timeIntervalSinceReferenceDate * 5.5)) & 3
                if let img = SharePrintAssets.birdsFrame(index: idx, dark: dark) {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(height: 96)
                }
            }
            .frame(height: 96)
        } else {
            ZStack {
                Circle()
                    .strokeBorder(inkColor.opacity(0.18), lineWidth: 1)
                    .frame(width: 34, height: 34)
                    .scaleEffect(pulsePhase ? 1.10 : 0.90)
                Circle()
                    .fill(magenta)
                    .frame(width: 8, height: 8)
                    .scaleEffect(pulsePhase ? 1.18 : 0.76)
            }
            .frame(width: 40, height: 40)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                    pulsePhase = true
                }
            }
        }
    }
}

private struct ShareOverlayView: View {
    @ObservedObject var model: ShareViewModel
    let onDismissError: () -> Void
    @Environment(\.colorScheme) private var scheme

    @State private var checkScale: CGFloat = 0.72
    @State private var checkOpacity: Double = 0
    @State private var checkTrim: CGFloat = 0

    private var paperColor: Color {
        scheme == .dark
            ? Color(red: 0.086, green: 0.078, blue: 0.082)
            : Color(red: 0.980, green: 0.973, blue: 0.957)
    }

    private var cardColor: Color {
        scheme == .dark
            ? Color(red: 0.129, green: 0.118, blue: 0.125)
            : Color(red: 0.953, green: 0.937, blue: 0.914)
    }

    private var inkColor: Color {
        scheme == .dark
            ? Color(red: 0.957, green: 0.937, blue: 0.918)
            : Color(red: 0.106, green: 0.090, blue: 0.094)
    }

    private var magenta: Color {
        scheme == .dark
            ? Color(red: 0.875, green: 0.416, blue: 0.549)
            : Color(red: 0.776, green: 0.286, blue: 0.427)
    }

    var body: some View {
        ZStack {
            paperColor.opacity(model.appeared && !model.dismissing ? 0.86 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    if model.phase == .failed || model.phase == .processing {
                        onDismissError()
                    }
                }

            phaseContent
                .scaleEffect(model.dismissing ? 0.94 : (model.appeared ? 1.0 : 0.90))
                .offset(y: model.dismissing ? -14 : 0)
                .opacity(model.dismissing ? 0 : (model.appeared ? 1 : 0))
        }
        .onAppear {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                model.appeared = true
            }
        }
        .onChange(of: model.phase) { _, next in
            if next == .succeeded {
                triggerCheckAnimation()
            }
        }
    }

    private func triggerCheckAnimation() {
        checkScale = 0.72
        checkOpacity = 0
        checkTrim = 0
        withAnimation(.spring(response: 0.24, dampingFraction: 0.64)) {
            checkScale = 1.0
            checkOpacity = 1
        }
        withAnimation(.easeOut(duration: 0.24).delay(0.05)) {
            checkTrim = 1
        }
    }

    @ViewBuilder
    private var phaseContent: some View {
        switch model.phase {
        case .processing:
            ShareBirdsSpriteView(dark: scheme == .dark, inkColor: inkColor, magenta: magenta)
                .transition(.opacity)
        case .succeeded:
            ShareCheckmarkShape()
                .trim(from: 0, to: checkTrim)
                .stroke(magenta, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 56, height: 56)
                .shadow(color: Color.black.opacity(0.10), radius: 10, x: 0, y: 3)
                .scaleEffect(checkScale)
                .opacity(checkOpacity)
                .transition(.opacity)
        case .failed:
            HStack(spacing: 12) {
                Capsule(style: .continuous)
                    .fill(magenta)
                    .frame(width: 3, height: 22)
                if let msg = model.errorMessage, !msg.isEmpty {
                    Text(msg)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(inkColor)
                        .lineLimit(2)
                        .padding(.vertical, 12)
                }
                Spacer(minLength: 4)
                Button(action: onDismissError) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(inkColor.opacity(0.68))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(inkColor.opacity(0.06)))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(maxWidth: 288)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(cardColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(inkColor.opacity(0.09), lineWidth: 0.85)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 14, x: 0, y: 4)
            .padding(.horizontal, 24)
            .transition(.opacity)
        }
    }
}

private enum ShareImportError: Error {
    case vaultUnavailable
    case nothingToImport
    case invalidPayload
    case timedOut
    case partialFailure

    var conciseMessage: String {
        let lang = Locale.preferredLanguages.first?.lowercased() ?? ""
        if lang.hasPrefix("zh") {
            switch self {
            case .vaultUnavailable: return "iCloud 不可用"
            case .timedOut: return "保存超时"
            case .partialFailure: return "部分内容保存失败"
            case .nothingToImport, .invalidPayload: return "保存失败"
            }
        } else if lang.hasPrefix("es") {
            switch self {
            case .vaultUnavailable: return "iCloud no disponible"
            case .timedOut: return "Tiempo agotado"
            case .partialFailure: return "Guardado parcial"
            case .nothingToImport, .invalidPayload: return "Error al guardar"
            }
        } else {
            switch self {
            case .vaultUnavailable: return "iCloud unavailable"
            case .timedOut: return "Save timed out"
            case .partialFailure: return "Some items failed"
            case .nothingToImport, .invalidPayload: return "Save failed"
            }
        }
    }
}

private enum DataImportOutcome {
    case savedFile
    case embeddedImage(String)
    case ignored
}

private struct ShareTaskRecord: Codable {
    let id: String
    let relativePath: String
    let urlString: String
    let createdAt: Date
}

private final class ShareBGDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    static let shared = ShareBGDownloadDelegate()

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let taskID = downloadTask.taskDescription,
              !taskID.isEmpty,
              !taskID.contains("/"),
              !taskID.contains("..") else {
            return
        }
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200..<400).contains(http.statusCode) {
            return
        }
        guard let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ShareImporter.appGroupIdentifier) else {
            return
        }
        let fm = FileManager.default
        let stagedDir = containerURL.appendingPathComponent(ShareImporter.stagedHTMLDirectoryName, isDirectory: true)
        try? fm.createDirectory(at: stagedDir, withIntermediateDirectories: true)
        let tempURL = stagedDir.appendingPathComponent(".\(taskID)-\(UUID().uuidString).tmp")
        let destURL = stagedDir.appendingPathComponent("\(taskID).html")
        do {
            try fm.copyItem(at: location, to: tempURL)
            var coordErr: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destURL, options: .forReplacing, error: &coordErr) { target in
                try? fm.removeItem(at: target)
                try? fm.moveItem(at: tempURL, to: target)
            }
            if fm.fileExists(atPath: tempURL.path) {
                try? fm.removeItem(at: tempURL)
            }
        } catch {
            try? fm.removeItem(at: tempURL)
        }
    }
}

private enum ShareImporter {
    private static let containerIdentifier = "iCloud.com.acdian.reader"
    fileprivate static let appGroupIdentifier = "group.com.acdian.reader"
    fileprivate static let stagedHTMLDirectoryName = "staged-html"
    private static let backgroundSessionIdentifier = "com.acdian.reader.share-clip"
    private static let ledgerFileName = "share-clip-tasks.json"
    private static let chromeUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"
    private static let epubTypeIdentifier = "org.idpf.epub-container"
    private static let markdownTypeIdentifier = "net.daringfireball.markdown"
    private static let maxTextBytes = 512 * 1024
    private static let maxImagePixels: CGFloat = 4096
    private static let bookExtensions: Set<String> = ["epub", "pdf"]
    private static let markdownExtensions: Set<String> = ["md", "markdown", "txt"]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "bmp"]
    private static let nonStandardImageExtensions: Set<String> = ["pic_hd", "pic"]
    private static let ledgerLock = NSLock()
    private static let backgroundSession: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: backgroundSessionIdentifier)
        config.sharedContainerIdentifier = appGroupIdentifier
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        return URLSession(configuration: config, delegate: ShareBGDownloadDelegate.shared, delegateQueue: nil)
    }()

    private static func cappedText(_ raw: String) -> String {
        if raw.utf8.count <= maxTextBytes { return raw }
        return clampUTF8(raw, maxBytes: maxTextBytes)
    }

    static func importItems(_ items: [NSExtensionItem]) async throws {
        try Task.checkCancellation()
        guard let containerURL = FileManager.default.url(forUbiquityContainerIdentifier: containerIdentifier) else {
            throw ShareImportError.vaultUnavailable
        }

        let documentsURL = containerURL.appendingPathComponent("Documents", isDirectory: true)
        let booksURL = documentsURL.appendingPathComponent("Attachments/books", isDirectory: true)
        let attachmentsURL = documentsURL.appendingPathComponent("Attachments", isDirectory: true)
        let inboxURL = documentsURL.appendingPathComponent("wandering-wondering", isDirectory: true)

        var savedCount = 0
        var failedCount = 0
        var embeddedImages: [String] = []
        var collectedURLs: [URL] = []
        var collectedTexts: [String] = []
        var preferredTitle: String?
        var lastError: Error?

        for item in items {
            try Task.checkCancellation()
            if let rawTitle = item.attributedTitle?.string.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawTitle.isEmpty,
               preferredTitle == nil,
               !isWebURLString(rawTitle) {
                preferredTitle = cappedText(rawTitle)
            }

            if let rawContent = item.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawContent.isEmpty {
                let bounded = cappedText(rawContent)
                if let url = URL(string: bounded), isWebURL(url) {
                    if !collectedURLs.contains(url) {
                        collectedURLs.append(url)
                    }
                } else if !collectedTexts.contains(bounded) {
                    collectedTexts.append(bounded)
                }
            }

            for provider in item.attachments ?? [] {
                try Task.checkCancellation()
                do {
                    if provider.hasItemConformingToTypeIdentifier(epubTypeIdentifier) {
                        try await copyFileRepresentation(
                            provider: provider,
                            typeIdentifier: epubTypeIdentifier,
                            toDirectory: booksURL,
                            forcedExtension: "epub"
                        )
                        savedCount += 1
                    } else if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
                        try await copyFileRepresentation(
                            provider: provider,
                            typeIdentifier: UTType.pdf.identifier,
                            toDirectory: booksURL,
                            forcedExtension: "pdf"
                        )
                        savedCount += 1
                    } else if provider.hasItemConformingToTypeIdentifier(markdownTypeIdentifier) {
                        try await copyFileRepresentation(
                            provider: provider,
                            typeIdentifier: markdownTypeIdentifier,
                            toDirectory: inboxURL,
                            forcedExtension: "md",
                            tagPendingTLDR: true
                        )
                        savedCount += 1
                    } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                        let fileURL = try await loadURL(provider: provider, typeIdentifier: UTType.fileURL.identifier)
                        try importLocalFile(
                            at: fileURL,
                            booksURL: booksURL,
                            attachmentsURL: attachmentsURL,
                            inboxURL: inboxURL,
                            embeddedImages: &embeddedImages,
                            savedCount: &savedCount
                        )
                    } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                        let imageFilename = try await importImage(provider: provider, toDirectory: attachmentsURL)
                        embeddedImages.append(imageFilename)
                    } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                        let url = try await loadURL(provider: provider, typeIdentifier: UTType.url.identifier)
                        if url.isFileURL {
                            try importLocalFile(
                                at: url,
                                booksURL: booksURL,
                                attachmentsURL: attachmentsURL,
                                inboxURL: inboxURL,
                                embeddedImages: &embeddedImages,
                                savedCount: &savedCount
                            )
                        } else if !collectedURLs.contains(url) {
                            collectedURLs.append(url)
                        }
                    } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                        if let text = try await loadText(provider: provider) {
                            let trimmed = cappedText(text.trimmingCharacters(in: .whitespacesAndNewlines))
                            if !trimmed.isEmpty {
                                if let url = URL(string: trimmed), isWebURL(url) {
                                    if !collectedURLs.contains(url) {
                                        collectedURLs.append(url)
                                    }
                                } else if !collectedTexts.contains(trimmed) {
                                    collectedTexts.append(trimmed)
                                }
                            }
                        }
                    } else if provider.hasItemConformingToTypeIdentifier(UTType.data.identifier) {
                        let outcome = try await importDataFile(
                            provider: provider,
                            booksURL: booksURL,
                            attachmentsURL: attachmentsURL,
                            inboxURL: inboxURL
                        )
                        switch outcome {
                        case .savedFile:
                            savedCount += 1
                        case .embeddedImage(let filename):
                            embeddedImages.append(filename)
                        case .ignored:
                            break
                        }
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    failedCount += 1
                    lastError = error
                }
            }
        }

        if !collectedURLs.isEmpty || !collectedTexts.isEmpty {
            let urlStrings = Set(collectedURLs.map(\.absoluteString))
            var bodyParts: [String] = []
            for image in embeddedImages {
                bodyParts.append("![[\(image)]]")
            }
            for url in collectedURLs {
                bodyParts.append(url.absoluteString)
            }
            for text in collectedTexts where !urlStrings.contains(text) {
                bodyParts.append(text)
            }

            let leadingHeading = Self.leadingHeadingText(bodyParts.joined(separator: "\n\n"))
            let titleSource: String? = (preferredTitle?.isEmpty == false || leadingHeading == nil) ? preferredTitle : leadingHeading
            let noteTitle = deriveTitle(
                preferredTitle: titleSource,
                texts: collectedTexts,
                urls: collectedURLs,
                embeddedImages: embeddedImages
            )

            if let firstWebURL = collectedURLs.first(where: { isWebURL($0) }) {
                let frontmatter = [
                    "---",
                    "source: \(yamlScalar(firstWebURL.absoluteString))",
                    "date: \(todayString())",
                    "clip_status: pending",
                    "tldr_status: pending",
                    "---"
                ].joined(separator: "\n")
                let body = frontmatter + "\n\n" + bodyParts.joined(separator: "\n\n") + "\n"
                guard let data = body.data(using: .utf8) else {
                    throw ShareImportError.invalidPayload
                }
                let destURL = try coordinatedWriteUnique(data: data, toDirectory: inboxURL, stem: noteTitle, ext: "md")
                let relativePath = "wandering-wondering/\(destURL.lastPathComponent)"
                enqueueBackgroundDownload(for: firstWebURL, relativePath: relativePath)
                savedCount += 1
            } else {
                let rawBody = Self.droppingLeadingTitleHeading(bodyParts.joined(separator: "\n\n") + "\n")
                let finalBody = injectPendingTLDRIfEligible(rawBody)
                guard let data = finalBody.data(using: .utf8) else {
                    throw ShareImportError.invalidPayload
                }
                _ = try coordinatedWriteUnique(data: data, toDirectory: inboxURL, stem: noteTitle, ext: "md")
                savedCount += 1
            }
        } else if !embeddedImages.isEmpty {
            savedCount += embeddedImages.count
        }

        if savedCount == 0 {
            throw lastError ?? ShareImportError.nothingToImport
        }
        if failedCount > 0 {
            throw ShareImportError.partialFailure
        }
    }

    private static func stageReadableCopy(from sourceURL: URL) throws -> (stagedURL: URL, resolvedExt: String, detectedImageExt: String?) {
        let fm = FileManager.default
        let fallbackExt = sourceURL.pathExtension.lowercased()
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("acdian-share-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let stagedURL = stagingDir.appendingPathComponent(sourceURL.lastPathComponent.isEmpty ? "payload" : sourceURL.lastPathComponent)

        var readError: NSError?
        var copyError: Error?
        var resolvedExt = fallbackExt
        var detectedExt: String?

        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: sourceURL, options: [], error: &readError) { readableURL in
            do {
                let readableExt = readableURL.pathExtension.lowercased()
                resolvedExt = readableExt.isEmpty ? fallbackExt : readableExt
                detectedExt = detectedImageExtension(from: readableURL, data: nil)
                try fm.copyItem(at: readableURL, to: stagedURL)
            } catch {
                copyError = error
            }
        }
        if let readError {
            try? fm.removeItem(at: stagingDir)
            throw readError
        }
        if let copyError {
            try? fm.removeItem(at: stagingDir)
            throw copyError
        }
        return (stagedURL, resolvedExt, detectedExt)
    }

    private static func importLocalFile(
        at fileURL: URL,
        booksURL: URL,
        attachmentsURL: URL,
        inboxURL: URL,
        embeddedImages: inout [String],
        savedCount: inout Int
    ) throws {
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let stem = fileURL.deletingPathExtension().lastPathComponent
        let staged = try stageReadableCopy(from: fileURL)
        defer {
            try? FileManager.default.removeItem(at: staged.stagedURL.deletingLastPathComponent())
        }

        let resolvedExt = staged.resolvedExt
        if bookExtensions.contains(resolvedExt) {
            _ = try coordinatedCopyUnique(from: staged.stagedURL, toDirectory: booksURL, stem: stem, ext: resolvedExt)
            savedCount += 1
        } else if markdownExtensions.contains(resolvedExt) {
            _ = try importMarkdownFile(from: staged.stagedURL, toDirectory: inboxURL, stem: stem)
            savedCount += 1
        } else if imageExtensions.contains(resolvedExt) || nonStandardImageExtensions.contains(resolvedExt) || staged.detectedImageExt != nil {
            let finalExt = staged.detectedImageExt ?? (imageExtensions.contains(resolvedExt) ? resolvedExt : "jpg")
            let dest = try coordinatedCopyUnique(from: staged.stagedURL, toDirectory: attachmentsURL, stem: stem, ext: finalExt)
            embeddedImages.append(dest.lastPathComponent)
        } else {
            _ = try coordinatedCopyUnique(from: staged.stagedURL, toDirectory: attachmentsURL, stem: stem, ext: resolvedExt)
            savedCount += 1
        }
    }

    private static func copyFileRepresentation(
        provider: NSItemProvider,
        typeIdentifier: String,
        toDirectory directory: URL,
        forcedExtension: String?,
        tagPendingTLDR: Bool = false
    ) async throws {
        let suggestedName = provider.suggestedName
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { tempURL, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let tempURL else {
                    continuation.resume(throwing: ShareImportError.invalidPayload)
                    return
                }
                do {
                    let rawStem = nonEmptyStem(suggested: suggestedName, fallbackURL: tempURL)
                    let ext = forcedExtension ?? tempURL.pathExtension.lowercased()
                    if tagPendingTLDR {
                        _ = try importMarkdownFile(from: tempURL, toDirectory: directory, stem: rawStem)
                    } else {
                        _ = try coordinatedCopyUnique(from: tempURL, toDirectory: directory, stem: rawStem, ext: ext)
                    }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func importDataFile(
        provider: NSItemProvider,
        booksURL: URL,
        attachmentsURL: URL,
        inboxURL: URL
    ) async throws -> DataImportOutcome {
        let suggestedName = provider.suggestedName
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.data.identifier) { tempURL, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let tempURL else {
                    continuation.resume(returning: .ignored)
                    return
                }
                let ext = resolvedExtension(suggested: suggestedName, fallbackURL: tempURL)
                let stem = nonEmptyStem(suggested: suggestedName, fallbackURL: tempURL)
                do {
                    if bookExtensions.contains(ext) {
                        _ = try coordinatedCopyUnique(from: tempURL, toDirectory: booksURL, stem: stem, ext: ext)
                        continuation.resume(returning: .savedFile)
                    } else if markdownExtensions.contains(ext) {
                        _ = try importMarkdownFile(from: tempURL, toDirectory: inboxURL, stem: stem)
                        continuation.resume(returning: .savedFile)
                    } else if imageExtensions.contains(ext) || nonStandardImageExtensions.contains(ext) || detectedImageExtension(from: tempURL, data: nil) != nil {
                        let finalExt = normalizedImageExtension(for: tempURL, data: nil)
                        let dest = try coordinatedCopyUnique(from: tempURL, toDirectory: attachmentsURL, stem: stem, ext: finalExt)
                        continuation.resume(returning: .embeddedImage(dest.lastPathComponent))
                    } else if !ext.isEmpty {
                        _ = try coordinatedCopyUnique(from: tempURL, toDirectory: attachmentsURL, stem: stem, ext: ext)
                        continuation.resume(returning: .savedFile)
                    } else {
                        continuation.resume(returning: .ignored)
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private enum FileRepResult {
        case saved(String)
        case unavailable
        case copyFailed(Error)
    }

    private static func encodeImageToTempFile(_ image: UIImage) throws -> (url: URL, ext: String) {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("acdian-img-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let outURL = tempDir.appendingPathComponent("encoded.jpg")
        let success: Bool = autoreleasepool {
            let targetCG: CGImage?
            if let cg = image.cgImage, image.imageOrientation == .up {
                let w = CGFloat(cg.width), h = CGFloat(cg.height)
                if max(w, h) > maxImagePixels {
                    let scale = maxImagePixels / max(w, h)
                    let newSize = CGSize(width: max(1, floor(w * scale)), height: max(1, floor(h * scale)))
                    let fmt = UIGraphicsImageRendererFormat()
                    fmt.scale = 1
                    fmt.opaque = true
                    let rendered = UIGraphicsImageRenderer(size: newSize, format: fmt).image { _ in
                        image.draw(in: CGRect(origin: .zero, size: newSize))
                    }
                    targetCG = rendered.cgImage
                } else {
                    targetCG = cg
                }
            } else {
                let w = image.size.width * image.scale, h = image.size.height * image.scale
                let scale = max(w, h) > maxImagePixels ? (maxImagePixels / max(w, h)) : 1
                let newSize = CGSize(width: max(1, floor(w * scale)), height: max(1, floor(h * scale)))
                let fmt = UIGraphicsImageRendererFormat()
                fmt.scale = 1
                fmt.opaque = true
                let rendered = UIGraphicsImageRenderer(size: newSize, format: fmt).image { _ in
                    image.draw(in: CGRect(origin: .zero, size: newSize))
                }
                targetCG = rendered.cgImage
            }
            guard let cg = targetCG,
                  let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
                return false
            }
            let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.86]
            CGImageDestinationAddImage(dest, cg, props as CFDictionary)
            return CGImageDestinationFinalize(dest)
        }
        if success {
            return (outURL, "jpg")
        }
        try? fm.removeItem(at: tempDir)
        throw ShareImportError.invalidPayload
    }

    private static func importImage(provider: NSItemProvider, toDirectory directory: URL) async throws -> String {
        let suggestedName = provider.suggestedName
        let fileResult: FileRepResult = await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { tempURL, _ in
                guard let tempURL else {
                    continuation.resume(returning: .unavailable)
                    return
                }
                do {
                    let finalExt = normalizedImageExtension(for: tempURL, data: nil)
                    let stem = nonEmptyStem(suggested: suggestedName, fallbackURL: tempURL, fallbackPrefix: "Image")
                    let dest = try coordinatedCopyUnique(from: tempURL, toDirectory: directory, stem: stem, ext: finalExt)
                    continuation.resume(returning: .saved(dest.lastPathComponent))
                } catch {
                    continuation.resume(returning: .copyFailed(error))
                }
            }
        }
        switch fileResult {
        case .saved(let name):
            return name
        case .copyFailed(let error):
            throw error
        case .unavailable:
            break
        }

        return try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                do {
                    if let url = item as? URL {
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer {
                            if accessed {
                                url.stopAccessingSecurityScopedResource()
                            }
                        }
                        let staged = try stageReadableCopy(from: url)
                        defer {
                            try? FileManager.default.removeItem(at: staged.stagedURL.deletingLastPathComponent())
                        }
                        let ext = staged.detectedImageExt ?? normalizedImageExtension(for: staged.stagedURL, data: nil)
                        let stem = nonEmptyStem(suggested: suggestedName, fallbackURL: url, fallbackPrefix: "Image")
                        let dest = try coordinatedCopyUnique(from: staged.stagedURL, toDirectory: directory, stem: stem, ext: ext)
                        continuation.resume(returning: dest.lastPathComponent)
                    } else if let image = item as? UIImage {
                        let stem = suggestedStem(suggestedName) ?? "Image-\(timestampString())"
                        let encoded = try encodeImageToTempFile(image)
                        defer {
                            try? FileManager.default.removeItem(at: encoded.url.deletingLastPathComponent())
                        }
                        let dest = try coordinatedCopyUnique(from: encoded.url, toDirectory: directory, stem: stem, ext: encoded.ext)
                        continuation.resume(returning: dest.lastPathComponent)
                    } else if let data = item as? Data {
                        let stem = suggestedStem(suggestedName) ?? "Image-\(timestampString())"
                        let ext = normalizedImageExtension(for: nil, data: data)
                        let dest = try coordinatedWriteUnique(data: data, toDirectory: directory, stem: stem, ext: ext)
                        continuation.resume(returning: dest.lastPathComponent)
                    } else {
                        continuation.resume(throwing: ShareImportError.invalidPayload)
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func loadURL(provider: NSItemProvider, typeIdentifier: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data,
                          let text = String(data: data.prefix(maxTextBytes), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          let url = URL(string: text) {
                    continuation.resume(returning: url)
                } else if let text = item as? String,
                          let url = URL(string: cappedText(text).trimmingCharacters(in: .whitespacesAndNewlines)) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: ShareImportError.invalidPayload)
                }
            }
        }
    }

    private static func loadText(provider: NSItemProvider) async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                if let text = item as? String {
                    continuation.resume(returning: cappedText(text))
                } else if let attributed = item as? NSAttributedString {
                    continuation.resume(returning: cappedText(attributed.string))
                } else if let data = item as? Data, let text = String(data: data.prefix(maxTextBytes), encoding: .utf8) {
                    continuation.resume(returning: cappedText(text))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func candidateURL(in directory: URL, baseStem: String, ext: String, attempt: Int) -> (url: URL, name: String) {
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        let name = attempt == 1 ? "\(baseStem)\(suffix)" : "\(baseStem)-\(attempt)\(suffix)"
        return (directory.appendingPathComponent(name), name)
    }

    private static func normalizedBaseStem(_ stem: String) -> String {
        let cleaned = sanitizedFilename(stem)
        let baseStem = cleaned.isEmpty ? "Shared-\(timestampString())" : cleaned
        let clampedStem = clampUTF8(baseStem, maxBytes: 180)
        return clampedStem.isEmpty ? "Shared-\(timestampString())" : clampedStem
    }

    private static func coordinatedCopyUnique(from sourceURL: URL, toDirectory directory: URL, stem: String, ext: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let baseStem = normalizedBaseStem(stem)
        for attempt in 1...500 {
            let (candidate, name) = candidateURL(in: directory, baseStem: baseStem, ext: ext, attempt: attempt)
            let placeholder = directory.appendingPathComponent(".\(name).icloud")
            if fm.fileExists(atPath: candidate.path) || fm.fileExists(atPath: placeholder.path) {
                continue
            }
            var coordinatorError: NSError?
            var copyError: Error?
            var collided = false
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: candidate, options: [], error: &coordinatorError) { targetURL in
                let targetPlaceholder = targetURL.deletingLastPathComponent().appendingPathComponent(".\(targetURL.lastPathComponent).icloud")
                if fm.fileExists(atPath: targetURL.path) || fm.fileExists(atPath: targetPlaceholder.path) {
                    collided = true
                    return
                }
                do {
                    try fm.copyItem(at: sourceURL, to: targetURL)
                } catch let err as NSError where err.domain == NSCocoaErrorDomain && err.code == NSFileWriteFileExistsError {
                    collided = true
                } catch {
                    copyError = error
                }
            }
            if let coordinatorError { throw coordinatorError }
            if let copyError { throw copyError }
            if !collided { return candidate }
        }
        throw ShareImportError.invalidPayload
    }

    private static func coordinatedWriteUnique(data: Data, toDirectory directory: URL, stem: String, ext: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let baseStem = normalizedBaseStem(stem)
        for attempt in 1...500 {
            let (candidate, name) = candidateURL(in: directory, baseStem: baseStem, ext: ext, attempt: attempt)
            let placeholder = directory.appendingPathComponent(".\(name).icloud")
            if fm.fileExists(atPath: candidate.path) || fm.fileExists(atPath: placeholder.path) {
                continue
            }
            var coordinatorError: NSError?
            var writeError: Error?
            var collided = false
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: candidate, options: [], error: &coordinatorError) { targetURL in
                let targetPlaceholder = targetURL.deletingLastPathComponent().appendingPathComponent(".\(targetURL.lastPathComponent).icloud")
                if fm.fileExists(atPath: targetURL.path) || fm.fileExists(atPath: targetPlaceholder.path) {
                    collided = true
                    return
                }
                do {
                    try data.write(to: targetURL, options: .withoutOverwriting)
                } catch let err as NSError where err.domain == NSCocoaErrorDomain && err.code == NSFileWriteFileExistsError {
                    collided = true
                } catch {
                    writeError = error
                }
            }
            if let coordinatorError { throw coordinatorError }
            if let writeError { throw writeError }
            if !collided { return candidate }
        }
        throw ShareImportError.invalidPayload
    }

    private static func deriveTitle(
        preferredTitle: String?,
        texts: [String],
        urls: [URL],
        embeddedImages: [String]
    ) -> String {
        if let preferredTitle {
            let candidate = clampedTitle(preferredTitle)
            if !candidate.isEmpty {
                return candidate
            }
        }
        for text in texts {
            if let firstLine = text.components(separatedBy: .newlines)
                .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
                .first(where: { !$0.isEmpty && !isWebURLString($0) }) {
                let candidate = clampedTitle(firstLine)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        if let url = urls.first {
            let host = (url.host ?? "").replacingOccurrences(of: "www.", with: "")
            if !host.isEmpty {
                let candidate = clampedTitle(host)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        if let firstImage = embeddedImages.first {
            let stem = URL(fileURLWithPath: firstImage).deletingPathExtension().lastPathComponent
            let candidate = clampedTitle(stem)
            if !candidate.isEmpty {
                return candidate
            }
        }
        return "Shared-\(timestampString())"
    }

    private static func clampedTitle(_ raw: String) -> String {
        let cleaned = sanitizedFilename(raw)
        if cleaned.count <= 48 {
            return cleaned
        }
        return String(cleaned.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sanitizedFilename(_ raw: String) -> String {
        let decoded = raw.removingPercentEncoding ?? raw
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|[]#^\t").union(.newlines)
        let parts = decoded.components(separatedBy: forbidden)
        let joined = parts.joined(separator: " ")
        let collapsed = joined
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        let trimmed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
        return clampUTF8(trimmed, maxBytes: 180)
    }

    private static func clampUTF8(_ text: String, maxBytes: Int) -> String {
        if text.utf8.count <= maxBytes {
            return text
        }
        var result = ""
        var byteCount = 0
        for ch in text {
            let chBytes = ch.utf8.count
            if byteCount + chBytes > maxBytes {
                break
            }
            result.append(ch)
            byteCount += chBytes
        }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
    }

    private static func suggestedStem(_ suggested: String?) -> String? {
        guard let suggested = suggested?.trimmingCharacters(in: .whitespacesAndNewlines), !suggested.isEmpty else {
            return nil
        }
        let stem = URL(fileURLWithPath: suggested).deletingPathExtension().lastPathComponent
        let cleaned = sanitizedFilename(stem)
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func nonEmptyStem(suggested: String?, fallbackURL: URL, fallbackPrefix: String = "Shared") -> String {
        if let stem = suggestedStem(suggested) {
            return stem
        }
        let urlStem = sanitizedFilename(fallbackURL.deletingPathExtension().lastPathComponent)
        if !urlStem.isEmpty {
            return urlStem
        }
        return "\(fallbackPrefix)-\(timestampString())"
    }

    private static func readMagicBytes(from url: URL?, data: Data?) -> [UInt8] {
        if let data {
            return Array(data.prefix(16))
        }
        if let url, let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            if let slice = try? handle.read(upToCount: 16) {
                return Array(slice)
            }
        }
        return []
    }

    private static func detectedImageExtension(from url: URL?, data: Data?) -> String? {
        let bytes = readMagicBytes(from: url, data: data)
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return "jpg"
        }
        if bytes.count >= 4, bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            return "png"
        }
        if bytes.count >= 4, bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38 {
            return "gif"
        }
        if bytes.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return "webp"
        }
        if bytes.count >= 12,
           bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70,
           let brand = String(bytes: bytes[8..<12], encoding: .ascii),
           ["heic", "heix", "hevc", "mif1", "msf1"].contains(brand) {
            return "heic"
        }
        if bytes.count >= 2, bytes[0] == 0x42, bytes[1] == 0x4D {
            return "bmp"
        }
        return nil
    }

    private static func normalizedImageExtension(for url: URL?, data: Data?, fallback: String = "jpg") -> String {
        if let detected = detectedImageExtension(from: url, data: data) {
            return detected
        }
        if let ext = url?.pathExtension.lowercased(), imageExtensions.contains(ext) {
            return ext
        }
        return fallback
    }

    private static func resolvedExtension(suggested: String?, fallbackURL: URL) -> String {
        let urlExt = fallbackURL.pathExtension.lowercased()
        if !urlExt.isEmpty {
            return urlExt
        }
        if let suggested {
            let suggestedExt = URL(fileURLWithPath: suggested).pathExtension.lowercased()
            if !suggestedExt.isEmpty {
                return suggestedExt
            }
        }
        return ""
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    private static func isWebURLString(_ text: String) -> Bool {
        guard let url = URL(string: text) else { return false }
        return isWebURL(url)
    }

    private static func enqueueBackgroundDownload(for url: URL, relativePath: String) {
        var request = URLRequest(url: url)
        request.setValue(chromeUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let taskID = UUID().uuidString
        let downloadTask = backgroundSession.downloadTask(with: request)
        downloadTask.taskDescription = taskID
        saveTaskRecord(
            ShareTaskRecord(
                id: taskID,
                relativePath: relativePath,
                urlString: url.absoluteString,
                createdAt: Date()
            )
        )
        downloadTask.resume()
    }

    private static func saveTaskRecord(_ record: ShareTaskRecord) {
        ledgerLock.lock()
        defer { ledgerLock.unlock() }
        guard let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) else {
            return
        }
        let ledgerURL = containerURL.appendingPathComponent(ledgerFileName)
        var coordErr: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: ledgerURL, options: .forMerging, error: &coordErr) { target in
            var map: [String: ShareTaskRecord] = [:]
            if let existingData = try? Data(contentsOf: target),
               let decoded = try? JSONDecoder().decode([String: ShareTaskRecord].self, from: existingData) {
                map = decoded
            }
            map[record.id] = record
            let cutoff = Date().addingTimeInterval(-86400 * 3)
            map = map.filter { $0.value.createdAt >= cutoff }
            if let encoded = try? JSONEncoder().encode(map) {
                try? encoded.write(to: target, options: .atomic)
            }
        }
    }

    private static func importMarkdownFile(from sourceURL: URL, toDirectory directory: URL, stem: String) throws -> URL {
        let size = (try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size <= maxTextBytes,
           let data = try? Data(contentsOf: sourceURL),
           let rawText = String(data: data, encoding: .utf8) {
            let tagged = injectPendingTLDRIfEligible(rawText)
            if let outData = tagged.data(using: .utf8) {
                return try coordinatedWriteUnique(data: outData, toDirectory: directory, stem: stem, ext: "md")
            }
        }
        return try coordinatedCopyUnique(from: sourceURL, toDirectory: directory, stem: stem, ext: "md")
    }

    private static func leadingHeadingText(_ text: String) -> String? {
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            guard trimmed.hasPrefix("# ") || trimmed.hasPrefix("#\t") else { return nil }
            let title = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? nil : title
        }
        return nil
    }

    private static func droppingLeadingTitleHeading(_ text: String) -> String {
        guard leadingHeadingText(text) != nil else { return text }
        var lines = text.components(separatedBy: "\n")
        guard let idx = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return text }
        lines.removeSubrange(0...idx)
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        let joined = lines.joined(separator: "\n")
        return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : joined
    }

    private static func injectPendingTLDRIfEligible(_ rawText: String) -> String {
        let normalized = rawText.replacingOccurrences(of: "\r\n", with: "\n")
        if normalized.hasPrefix("---\n") {
            let lines = normalized.components(separatedBy: "\n")
            var closeIndex: Int?
            for i in 1..<min(lines.count, 60) {
                if lines[i].trimmingCharacters(in: .whitespaces) == "---" {
                    closeIndex = i
                    break
                }
            }
            if let close = closeIndex {
                var headerLines = Array(lines[1..<close])
                let body = lines.dropFirst(close + 1).joined(separator: "\n")
                guard isBodyEligibleForTLDR(body) else { return rawText }
                var hasDate = false
                var tldrIndex: Int?
                for idx in headerLines.indices {
                    let trimmedLine = headerLines[idx]
                    guard !trimmedLine.hasPrefix(" "), !trimmedLine.hasPrefix("\t"),
                          let colon = trimmedLine.firstIndex(of: ":") else { continue }
                    let key = trimmedLine[..<colon].trimmingCharacters(in: .whitespaces)
                    if key == "date" { hasDate = true }
                    if key == "tldr_status" { tldrIndex = idx }
                }
                if !hasDate {
                    headerLines.append("date: \(todayString())")
                }
                if let tldrIndex {
                    headerLines[tldrIndex] = "tldr_status: pending"
                } else {
                    headerLines.append("tldr_status: pending")
                }
                return "---\n" + headerLines.joined(separator: "\n") + "\n---\n" + body
            }
        }
        guard isBodyEligibleForTLDR(normalized) else { return rawText }
        let trimmedBody = normalized.trimmingCharacters(in: .newlines)
        return "---\ndate: \(todayString())\ntldr_status: pending\n---\n\n" + trimmedBody + "\n"
    }

    private static func isBodyEligibleForTLDR(_ body: String) -> Bool {
        if body.lowercased().contains("> [!tldr]") {
            return false
        }
        let stripped = body.replacingOccurrences(of: #"!\[\[[^\]]+\]\]"#, with: "", options: .regularExpression)
        var nonWhitespaceCount = 0
        for scalar in stripped.unicodeScalars {
            if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                nonWhitespaceCount += 1
                if nonWhitespaceCount >= 40 {
                    return true
                }
            }
        }
        return false
    }

    private static func yamlScalar(_ value: String) -> String {
        let singleLine = value.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        if singleLine.contains(": ") || singleLine.hasPrefix("#") || singleLine.hasPrefix("[") || singleLine.hasPrefix("{") || singleLine.contains("\"") {
            let escaped = singleLine.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }
        return singleLine
    }

    private static func todayString() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private static func timestampString() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
