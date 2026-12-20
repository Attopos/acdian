import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let viewModel = ShareViewModel()
    private var hasStarted = false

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
        Task { @MainActor [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await ShareImporter.importItems(items)
                }.value
                withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                    self?.viewModel.phase = .succeeded
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                try? await Task.sleep(nanoseconds: 820_000_000)
                withAnimation(.easeIn(duration: 0.2)) {
                    self?.viewModel.dismissing = true
                }
                try? await Task.sleep(nanoseconds: 210_000_000)
                self?.extensionContext?.completeRequest(returningItems: nil)
            } catch {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                    self?.viewModel.phase = .failed
                }
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func cancelExtension() {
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

private struct ShareSparkParticle: Identifiable {
    let id: Int
    let angle: Double
    let distance: CGFloat
    let size: CGFloat
    let tintIndex: Int
}

private struct ShareOverlayView: View {
    @ObservedObject var model: ShareViewModel
    let onDismissError: () -> Void
    @Environment(\.colorScheme) private var scheme

    @State private var spinAngle: Double = 0
    @State private var ringTrim: CGFloat = 0
    @State private var checkTrim: CGFloat = 0
    @State private var rippleScale: CGFloat = 0.85
    @State private var rippleOpacity: Double = 0
    @State private var sparkBurst = false
    @State private var badgePop: CGFloat = 1

    private let accent = Color(red: 228.0 / 255.0, green: 93.0 / 255.0, blue: 154.0 / 255.0)
    private let accentLight = Color(red: 255.0 / 255.0, green: 142.0 / 255.0, blue: 192.0 / 255.0)
    private let accentSoft = Color(red: 255.0 / 255.0, green: 204.0 / 255.0, blue: 228.0 / 255.0)

    private let sparks: [ShareSparkParticle] = [
        ShareSparkParticle(id: 0, angle: -90, distance: 34, size: 4.2, tintIndex: 0),
        ShareSparkParticle(id: 1, angle: -28, distance: 36, size: 3.4, tintIndex: 1),
        ShareSparkParticle(id: 2, angle: 30, distance: 33, size: 4.0, tintIndex: 2),
        ShareSparkParticle(id: 3, angle: 92, distance: 35, size: 3.2, tintIndex: 0),
        ShareSparkParticle(id: 4, angle: 150, distance: 36, size: 4.2, tintIndex: 1),
        ShareSparkParticle(id: 5, angle: 212, distance: 34, size: 3.4, tintIndex: 2)
    ]

    private var surfaceColor: Color {
        scheme == .dark
            ? Color(red: 20.0 / 255.0, green: 19.0 / 255.0, blue: 22.0 / 255.0)
            : Color(red: 250.0 / 255.0, green: 248.0 / 255.0, blue: 245.0 / 255.0)
    }

    private var borderColor: Color {
        switch model.phase {
        case .succeeded: return accent.opacity(scheme == .dark ? 0.52 : 0.42)
        case .processing: return accent.opacity(scheme == .dark ? 0.24 : 0.20)
        case .failed: return Color.primary.opacity(0.14)
        }
    }

    private func sparkColor(_ index: Int) -> Color {
        switch index {
        case 0: return accent
        case 1: return accentLight
        default: return accentSoft
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(model.appeared && !model.dismissing ? 0.28 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    if model.phase == .failed {
                        onDismissError()
                    }
                }

            ZStack {
                if model.phase == .succeeded {
                    Circle()
                        .stroke(accent.opacity(rippleOpacity), lineWidth: 1.5)
                        .frame(width: 64, height: 64)
                        .scaleEffect(rippleScale)

                    ForEach(sparks) { spark in
                        let rad = spark.angle * .pi / 180
                        Circle()
                            .fill(sparkColor(spark.tintIndex))
                            .frame(width: spark.size, height: spark.size)
                            .offset(
                                x: sparkBurst ? cos(rad) * spark.distance : 0,
                                y: sparkBurst ? sin(rad) * spark.distance : 0
                            )
                            .scaleEffect(sparkBurst ? 0.35 : 0.9)
                            .opacity(sparkBurst ? 0 : 0.95)
                    }
                }

                cardContent
                    .padding(.horizontal, model.phase == .failed ? 18 : 0)
                    .frame(minWidth: 92, minHeight: 92)
                    .background(surfaceColor, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: 1)
                    )
                    .shadow(
                        color: model.phase == .succeeded
                            ? accent.opacity(scheme == .dark ? 0.34 : 0.22)
                            : Color.black.opacity(scheme == .dark ? 0.42 : 0.16),
                        radius: model.phase == .succeeded ? 26 : 20,
                        x: 0,
                        y: 10
                    )
            }
            .scaleEffect(model.dismissing ? 0.92 : (model.appeared ? badgePop : 0.84))
            .offset(y: model.dismissing ? -12 : 0)
            .opacity(model.dismissing ? 0 : (model.appeared ? 1 : 0))
        }
        .onAppear {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                model.appeared = true
            }
            withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                spinAngle = 360
            }
        }
        .onChange(of: model.phase) { _, next in
            if next == .succeeded {
                triggerSuccessAnimation()
            }
        }
    }

    private func triggerSuccessAnimation() {
        ringTrim = 0
        checkTrim = 0
        rippleScale = 0.85
        rippleOpacity = 0.65
        sparkBurst = false
        badgePop = 0.92

        withAnimation(.spring(response: 0.32, dampingFraction: 0.62)) {
            badgePop = 1.0
        }
        withAnimation(.easeOut(duration: 0.36)) {
            ringTrim = 1
        }
        withAnimation(.easeOut(duration: 0.34).delay(0.10)) {
            checkTrim = 1
        }
        withAnimation(.easeOut(duration: 0.62)) {
            rippleScale = 1.85
            rippleOpacity = 0
        }
        withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.65)) {
            sparkBurst = true
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch model.phase {
        case .processing:
            ZStack {
                Circle()
                    .stroke(accent.opacity(0.16), lineWidth: 2.5)
                    .frame(width: 44, height: 44)
                Circle()
                    .trim(from: 0, to: 0.62)
                    .stroke(
                        AngularGradient(
                            colors: [accent.opacity(0.1), accent, accentLight],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .frame(width: 44, height: 44)
                    .rotationEffect(.degrees(spinAngle))
                Circle()
                    .fill(accent.opacity(0.85))
                    .frame(width: 6, height: 6)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.85)))
        case .succeeded:
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accent.opacity(0.24), accent.opacity(0.06)],
                            center: .center,
                            startRadius: 2,
                            endRadius: 26
                        )
                    )
                    .frame(width: 50, height: 50)
                Circle()
                    .trim(from: 0, to: ringTrim)
                    .stroke(
                        LinearGradient(colors: [accent, accentLight], startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                    )
                    .frame(width: 48, height: 48)
                    .rotationEffect(.degrees(-90))
                ShareCheckmarkShape()
                    .trim(from: 0, to: checkTrim)
                    .stroke(
                        LinearGradient(colors: [accent, accentLight], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 24, height: 24)
            }
            .transition(.opacity)
        case .failed:
            HStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.secondary)
                Button(action: onDismissError) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.85)))
        }
    }
}

private enum ShareImportError: Error {
    case vaultUnavailable
    case nothingToImport
    case invalidPayload
}

private enum DataImportOutcome {
    case savedFile
    case embeddedImage(String)
    case ignored
}

private enum ShareImporter {
    private static let containerIdentifier = "iCloud.com.acdian.reader"
    private static let epubTypeIdentifier = "org.idpf.epub-container"
    private static let markdownTypeIdentifier = "net.daringfireball.markdown"
    private static let bookExtensions: Set<String> = ["epub", "pdf"]
    private static let markdownExtensions: Set<String> = ["md", "markdown", "txt"]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "bmp"]
    private static let nonStandardImageExtensions: Set<String> = ["pic_hd", "pic"]

    static func importItems(_ items: [NSExtensionItem]) async throws {
        guard let containerURL = FileManager.default.url(forUbiquityContainerIdentifier: containerIdentifier) else {
            throw ShareImportError.vaultUnavailable
        }

        let documentsURL = containerURL.appendingPathComponent("Documents", isDirectory: true)
        let booksURL = documentsURL.appendingPathComponent("Attachments/books", isDirectory: true)
        let attachmentsURL = documentsURL.appendingPathComponent("Attachments", isDirectory: true)
        let inboxURL = documentsURL.appendingPathComponent("wandering-wondering", isDirectory: true)

        var savedCount = 0
        var embeddedImages: [String] = []
        var collectedURLs: [URL] = []
        var collectedTexts: [String] = []
        var preferredTitle: String?
        var lastError: Error?

        for item in items {
            if let rawTitle = item.attributedTitle?.string.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawTitle.isEmpty,
               preferredTitle == nil,
               !isWebURLString(rawTitle) {
                preferredTitle = rawTitle
            }

            if let rawContent = item.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawContent.isEmpty {
                if let url = URL(string: rawContent), isWebURL(url) {
                    if !collectedURLs.contains(url) {
                        collectedURLs.append(url)
                    }
                } else if !collectedTexts.contains(rawContent) {
                    collectedTexts.append(rawContent)
                }
            }

            for provider in item.attachments ?? [] {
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
                            forcedExtension: "md"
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
                            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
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
                } catch {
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

            let noteTitle = deriveTitle(
                preferredTitle: preferredTitle,
                texts: collectedTexts,
                urls: collectedURLs,
                embeddedImages: embeddedImages
            )
            let destination = uniqueDestinationURL(in: inboxURL, stem: noteTitle, ext: "md")
            let body = bodyParts.joined(separator: "\n\n") + "\n"
            guard let data = body.data(using: .utf8) else {
                throw ShareImportError.invalidPayload
            }
            try coordinatedWrite(data: data, to: destination)
            savedCount += 1
        } else if !embeddedImages.isEmpty {
            savedCount += embeddedImages.count
        }

        if savedCount == 0 {
            throw lastError ?? ShareImportError.nothingToImport
        }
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

        let ext = fileURL.pathExtension.lowercased()
        let stem = fileURL.deletingPathExtension().lastPathComponent

        var readError: NSError?
        var importError: Error?
        var localEmbeddedImage: String?
        var didSaveFile = false

        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: fileURL, options: [], error: &readError) { readableURL in
            do {
                let readableExt = readableURL.pathExtension.lowercased()
                let resolvedExt = readableExt.isEmpty ? ext : readableExt
                if bookExtensions.contains(resolvedExt) {
                    let destination = uniqueDestinationURL(in: booksURL, stem: stem, ext: resolvedExt)
                    try writeCoordinatedCopy(from: readableURL, to: destination)
                    didSaveFile = true
                } else if markdownExtensions.contains(resolvedExt) {
                    let destination = uniqueDestinationURL(in: inboxURL, stem: stem, ext: "md")
                    try writeCoordinatedCopy(from: readableURL, to: destination)
                    didSaveFile = true
                } else if imageExtensions.contains(resolvedExt) || nonStandardImageExtensions.contains(resolvedExt) || detectedImageExtension(from: readableURL, data: nil) != nil {
                    let finalExt = normalizedImageExtension(for: readableURL, data: nil)
                    let destination = uniqueDestinationURL(in: attachmentsURL, stem: stem, ext: finalExt)
                    try writeCoordinatedCopy(from: readableURL, to: destination)
                    localEmbeddedImage = destination.lastPathComponent
                } else {
                    let destination = uniqueDestinationURL(in: attachmentsURL, stem: stem, ext: resolvedExt)
                    try writeCoordinatedCopy(from: readableURL, to: destination)
                    localEmbeddedImage = destination.lastPathComponent
                }
            } catch {
                importError = error
            }
        }
        if let readError {
            throw readError
        }
        if let importError {
            throw importError
        }
        if let localEmbeddedImage {
            embeddedImages.append(localEmbeddedImage)
        }
        if didSaveFile {
            savedCount += 1
        }
    }

    private static func copyFileRepresentation(
        provider: NSItemProvider,
        typeIdentifier: String,
        toDirectory directory: URL,
        forcedExtension: String?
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
                    let destination = uniqueDestinationURL(in: directory, stem: rawStem, ext: ext)
                    try coordinatedCopy(from: tempURL, to: destination)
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
                        let destination = uniqueDestinationURL(in: booksURL, stem: stem, ext: ext)
                        try coordinatedCopy(from: tempURL, to: destination)
                        continuation.resume(returning: .savedFile)
                    } else if markdownExtensions.contains(ext) {
                        let destination = uniqueDestinationURL(in: inboxURL, stem: stem, ext: "md")
                        try coordinatedCopy(from: tempURL, to: destination)
                        continuation.resume(returning: .savedFile)
                    } else if imageExtensions.contains(ext) || nonStandardImageExtensions.contains(ext) || detectedImageExtension(from: tempURL, data: nil) != nil {
                        let finalExt = normalizedImageExtension(for: tempURL, data: nil)
                        let destination = uniqueDestinationURL(in: attachmentsURL, stem: stem, ext: finalExt)
                        try coordinatedCopy(from: tempURL, to: destination)
                        continuation.resume(returning: .embeddedImage(destination.lastPathComponent))
                    } else if !ext.isEmpty {
                        let destination = uniqueDestinationURL(in: attachmentsURL, stem: stem, ext: ext)
                        try coordinatedCopy(from: tempURL, to: destination)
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

    private static func importImage(provider: NSItemProvider, toDirectory directory: URL) async throws -> String {
        let suggestedName = provider.suggestedName
        let fileResult: String? = await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { tempURL, _ in
                guard let tempURL else {
                    continuation.resume(returning: nil)
                    return
                }
                do {
                    let finalExt = normalizedImageExtension(for: tempURL, data: nil)
                    let stem = nonEmptyStem(suggested: suggestedName, fallbackURL: tempURL, fallbackPrefix: "Image")
                    let destination = uniqueDestinationURL(in: directory, stem: stem, ext: finalExt)
                    try coordinatedCopy(from: tempURL, to: destination)
                    continuation.resume(returning: destination.lastPathComponent)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
        if let fileResult {
            return fileResult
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
                        var readError: NSError?
                        var copyError: Error?
                        var savedName: String?
                        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &readError) { readableURL in
                            do {
                                let ext = normalizedImageExtension(for: readableURL, data: nil)
                                let stem = nonEmptyStem(suggested: suggestedName, fallbackURL: readableURL, fallbackPrefix: "Image")
                                let destination = uniqueDestinationURL(in: directory, stem: stem, ext: ext)
                                try writeCoordinatedCopy(from: readableURL, to: destination)
                                savedName = destination.lastPathComponent
                            } catch {
                                copyError = error
                            }
                        }
                        if let readError { throw readError }
                        if let copyError { throw copyError }
                        guard let savedName else { throw ShareImportError.invalidPayload }
                        continuation.resume(returning: savedName)
                    } else if let image = item as? UIImage {
                        let stem = suggestedStem(suggestedName) ?? "Image-\(timestampString())"
                        let savedName: String? = try autoreleasepool {
                            if let jpeg = image.jpegData(compressionQuality: 0.88) {
                                let destination = uniqueDestinationURL(in: directory, stem: stem, ext: "jpg")
                                try coordinatedWrite(data: jpeg, to: destination)
                                return destination.lastPathComponent
                            } else if let png = image.pngData() {
                                let destination = uniqueDestinationURL(in: directory, stem: stem, ext: "png")
                                try coordinatedWrite(data: png, to: destination)
                                return destination.lastPathComponent
                            }
                            return nil
                        }
                        if let savedName {
                            continuation.resume(returning: savedName)
                        } else {
                            continuation.resume(throwing: ShareImportError.invalidPayload)
                        }
                    } else if let data = item as? Data {
                        let stem = suggestedStem(suggestedName) ?? "Image-\(timestampString())"
                        let ext = normalizedImageExtension(for: nil, data: data)
                        let destination = uniqueDestinationURL(in: directory, stem: stem, ext: ext)
                        try coordinatedWrite(data: data, to: destination)
                        continuation.resume(returning: destination.lastPathComponent)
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
                          let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          let url = URL(string: text) {
                    continuation.resume(returning: url)
                } else if let text = item as? String,
                          let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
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
                    continuation.resume(returning: text)
                } else if let attributed = item as? NSAttributedString {
                    continuation.resume(returning: attributed.string)
                } else if let data = item as? Data, let text = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: text)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func coordinatedCopy(from sourceURL: URL, to destinationURL: URL) throws {
        var readError: NSError?
        var copyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: sourceURL, options: [], error: &readError) { readableURL in
            do {
                try writeCoordinatedCopy(from: readableURL, to: destinationURL)
            } catch {
                copyError = error
            }
        }
        if let readError {
            throw readError
        }
        if let copyError {
            throw copyError
        }
    }

    private static func writeCoordinatedCopy(from readableURL: URL, to destinationURL: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinatorError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: destinationURL, options: .forReplacing, error: &coordinatorError) { targetURL in
            do {
                if fm.fileExists(atPath: targetURL.path) {
                    try fm.removeItem(at: targetURL)
                }
                try fm.copyItem(at: readableURL, to: targetURL)
            } catch {
                copyError = error
            }
        }
        if let coordinatorError {
            throw coordinatorError
        }
        if let copyError {
            throw copyError
        }
    }

    private static func coordinatedWrite(data: Data, to destinationURL: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinatorError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: destinationURL, options: .forReplacing, error: &coordinatorError) { targetURL in
            do {
                try data.write(to: targetURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let coordinatorError {
            throw coordinatorError
        }
        if let writeError {
            throw writeError
        }
    }

    private static func uniqueDestinationURL(in directory: URL, stem: String, ext: String) -> URL {
        let fm = FileManager.default
        let cleaned = sanitizedFilename(stem)
        let baseStem = cleaned.isEmpty ? "Shared-\(timestampString())" : cleaned
        let clampedStem = clampUTF8(baseStem, maxBytes: 180)
        let finalStem = clampedStem.isEmpty ? "Shared-\(timestampString())" : clampedStem
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        var candidateName = "\(finalStem)\(suffix)"
        var candidate = directory.appendingPathComponent(candidateName)
        var counter = 2
        while fm.fileExists(atPath: candidate.path)
                || fm.fileExists(atPath: directory.appendingPathComponent(".\(candidateName).icloud").path) {
            candidateName = "\(finalStem)-\(counter)\(suffix)"
            candidate = directory.appendingPathComponent(candidateName)
            counter += 1
        }
        return candidate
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

    private static func timestampString() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
