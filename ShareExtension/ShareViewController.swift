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
            }
        }

        if !embeddedImages.isEmpty || !collectedURLs.isEmpty || !collectedTexts.isEmpty {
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
        }

        if savedCount == 0 {
            throw ShareImportError.nothingToImport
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

        if bookExtensions.contains(ext) {
            let destination = uniqueDestinationURL(in: booksURL, stem: stem, ext: ext)
            try coordinatedCopy(from: fileURL, to: destination)
            savedCount += 1
        } else if markdownExtensions.contains(ext) {
            let destination = uniqueDestinationURL(in: inboxURL, stem: stem, ext: "md")
            try coordinatedCopy(from: fileURL, to: destination)
            savedCount += 1
        } else if imageExtensions.contains(ext) {
            let destination = uniqueDestinationURL(in: attachmentsURL, stem: stem, ext: ext)
            try coordinatedCopy(from: fileURL, to: destination)
            embeddedImages.append(destination.lastPathComponent)
        } else {
            let destination = uniqueDestinationURL(in: attachmentsURL, stem: stem, ext: ext)
            try coordinatedCopy(from: fileURL, to: destination)
            embeddedImages.append(destination.lastPathComponent)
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
                    } else if imageExtensions.contains(ext) {
                        let destination = uniqueDestinationURL(in: attachmentsURL, stem: stem, ext: ext)
                        try coordinatedCopy(from: tempURL, to: destination)
                        continuation.resume(returning: .embeddedImage(destination.lastPathComponent))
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
                    let ext = resolvedExtension(suggested: suggestedName, fallbackURL: tempURL)
                    let finalExt = ext.isEmpty ? "jpg" : ext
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
                        let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased()
                        let stem = nonEmptyStem(suggested: suggestedName, fallbackURL: url, fallbackPrefix: "Image")
                        let destination = uniqueDestinationURL(in: directory, stem: stem, ext: ext)
                        try coordinatedCopy(from: url, to: destination)
                        continuation.resume(returning: destination.lastPathComponent)
                    } else if let image = item as? UIImage {
                        let stem = suggestedStem(suggestedName) ?? "Image-\(timestampString())"
                        if let png = image.pngData() {
                            let destination = uniqueDestinationURL(in: directory, stem: stem, ext: "png")
                            try coordinatedWrite(data: png, to: destination)
                            continuation.resume(returning: destination.lastPathComponent)
                        } else if let jpeg = image.jpegData(compressionQuality: 0.9) {
                            let destination = uniqueDestinationURL(in: directory, stem: stem, ext: "jpg")
                            try coordinatedWrite(data: jpeg, to: destination)
                            continuation.resume(returning: destination.lastPathComponent)
                        } else {
                            continuation.resume(throwing: ShareImportError.invalidPayload)
                        }
                    } else if let data = item as? Data {
                        let stem = suggestedStem(suggestedName) ?? "Image-\(timestampString())"
                        let destination = uniqueDestinationURL(in: directory, stem: stem, ext: "jpg")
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
                try fm.copyItem(at: sourceURL, to: targetURL)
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
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        var candidate = directory.appendingPathComponent("\(baseStem)\(suffix)")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseStem)-\(counter)\(suffix)")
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
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t")
        let parts = raw.components(separatedBy: forbidden)
        let joined = parts.joined(separator: " ")
        let collapsed = joined
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        return collapsed.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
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
