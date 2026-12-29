import SwiftUI
import AVFoundation
import Speech
import UIKit
import QuartzCore

enum VoiceFeedbackState: Equatable {
    case idle
    case busy
    case done
    case denied
    case failed
}

private final class VoiceAudioWriter: @unchecked Sendable {
    var file: AVAudioFile?
    var lastLevelTime: CFTimeInterval = 0

    init(_ file: AVAudioFile?) {
        self.file = file
    }

    static func copyBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0,
              let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
        copy.frameLength = buffer.frameLength
        let frames = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        if buffer.format.isInterleaved {
            let byteCount = frames * Int(buffer.format.streamDescription.pointee.mBytesPerFrame)
            if let src = buffer.audioBufferList.pointee.mBuffers.mData,
               let dst = copy.mutableAudioBufferList.pointee.mBuffers.mData {
                memcpy(dst, src, byteCount)
            }
        } else if let srcData = buffer.floatChannelData, let dstData = copy.floatChannelData {
            let byteCount = frames * MemoryLayout<Float>.size
            for ch in 0..<channels {
                memcpy(dstData[ch], srcData[ch], byteCount)
            }
        } else if let srcData = buffer.int16ChannelData, let dstData = copy.int16ChannelData {
            let byteCount = frames * MemoryLayout<Int16>.size
            for ch in 0..<channels {
                memcpy(dstData[ch], srcData[ch], byteCount)
            }
        } else if let srcData = buffer.int32ChannelData, let dstData = copy.int32ChannelData {
            let byteCount = frames * MemoryLayout<Int32>.size
            for ch in 0..<channels {
                memcpy(dstData[ch], srcData[ch], byteCount)
            }
        }
        return copy
    }
}

@MainActor final class VoiceCapture: ObservableObject {
    @Published var isRecording = false
    @Published var transcript = ""
    @Published var audioLevel: CGFloat = 0
    @Published var feedback: VoiceFeedbackState = .idle
    @Published var shakeTrigger = 0
    @Published var completedEntry: VaultEntry?

    var onAutoFinish: ((String, URL?) -> Void)?

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"zh-CN")) ?? SFSpeechRecognizer(locale:Locale.current)
    private let writeQueue = DispatchQueue(label:"com.acdian.voice.write",qos:.userInitiated)
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var audioWriter: VoiceAudioWriter?
    private var audioFileURL: URL?
    private var finishContinuation: CheckedContinuation<String, Never>?
    private var resetTask: Task<Void, Never>?
    private var maxDurationTask: Task<Void, Never>?
    private var token = UUID()
    private var activeGeminiCount = 0
    private var analyzeInFlight = false
    private var requestingPermission = false
    private var lastToggleAt: Date = .distantPast
    private var observers: [NSObjectProtocol] = []

    init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue:raw) == .began else { return }
            Task { @MainActor [weak self] in
                self?.autoFinishIfRecording()
            }
        })
        observers.append(nc.addObserver(forName:AVAudioSession.routeChangeNotification,object:nil,queue:.main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue:raw) == .oldDeviceUnavailable else { return }
            Task { @MainActor [weak self] in
                self?.autoFinishIfRecording()
            }
        })
        observers.append(nc.addObserver(forName:UIApplication.willResignActiveNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.autoFinishIfRecording()
            }
        })
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func autoFinishIfRecording() {
        guard isRecording else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let (text, audioURL) = await self.finish()
            if let handler = self.onAutoFinish {
                handler(text, audioURL)
            } else if let audioURL {
                try? FileManager.default.removeItem(at:audioURL)
            }
        }
    }

    private static let maxContextualStrings = 64
    private static let coreContextualStrings: [String] = [
        "ACdian", "DeepSeek", "Flash Card", "Obsidian", "TestFlight",
        "iCloud", "EPUB", "Markdown", "API Key", "Claude", "Gemini",
        "Kimi", "Kubernetes", "Agent", "Readwise", "Reader",
        "Prompt", "SwiftUI", "GitHub", "SQLite"
    ]

    static func buildBoundedContextualStrings(dynamicTerms: [String], limit: Int = 64) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        func append(_ raw: String) {
            guard result.count < limit else { return }
            let trimmed = raw.trimmingCharacters(in:.whitespacesAndNewlines)
            guard trimmed.count >= 2, trimmed.count <= 28 else { return }
            let key = trimmed.lowercased()
            guard !seen.contains(key) else { return }
            seen.insert(key)
            result.append(trimmed)
        }
        for term in coreContextualStrings { append(term) }
        for term in dynamicTerms { append(term) }
        return result
    }

    func start(bypassDebounce: Bool = false, dynamicTerms: [String] = []) {
        let now = Date()
        guard !isRecording, !requestingPermission else { return }
        if !bypassDebounce, now.timeIntervalSince(lastToggleAt) < 0.35 { return }
        lastToggleAt = now
        let mic = AVAudioApplication.shared.recordPermission
        let speech = SFSpeechRecognizer.authorizationStatus()
        guard mic == .granted && speech == .authorized else {
            if mic == .denied || speech == .denied || speech == .restricted {
                triggerTransient(.denied,shake:true)
            } else {
                requestingPermission = true
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let okMic = await AVAudioApplication.requestRecordPermission()
                    let okSpeech = await withCheckedContinuation { c in
                        SFSpeechRecognizer.requestAuthorization { c.resume(returning:$0 == .authorized) }
                    }
                    self.requestingPermission = false
                    if okMic && okSpeech {
                        self.start(bypassDebounce:true,dynamicTerms:dynamicTerms)
                    } else {
                        self.triggerTransient(.denied,shake:true)
                    }
                }
            }
            return
        }
        guard let recognizer, recognizer.isAvailable else { triggerTransient(.failed,shake:true); return }
        teardown()
        resetTask?.cancel()
        if activeGeminiCount == 0 && !analyzeInFlight && feedback != .busy { feedback = .idle; completedEntry = nil }
        let currentToken = UUID()
        token = currentToken; transcript = ""; audioLevel = 0
        do {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playAndRecord,mode:.voiceChat,options:[.defaultToSpeaker,.allowBluetooth,.duckOthers])
            } catch {
                try session.setCategory(.record,mode:.measurement,options:.duckOthers)
            }
            try session.setActive(true,options:.notifyOthersOnDeactivation)
        } catch { triggerTransient(.failed,shake:true); return }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        req.contextualStrings = Self.buildBoundedContextualStrings(dynamicTerms:dynamicTerms)
        request = req
        let input = engine.inputNode
        try? input.setVoiceProcessingEnabled(true)
        var format = input.outputFormat(forBus:0)
        if format.sampleRate <= 0 || format.channelCount == 0 {
            try? input.setVoiceProcessingEnabled(false)
            format = input.outputFormat(forBus:0)
        }
        guard format.sampleRate > 0, format.channelCount > 0 else {
            teardown()
            triggerTransient(.failed,shake:true)
            return
        }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("acdian-voice-\(UUID().uuidString).m4a")
        let aacSettings: [String:Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: Int(format.channelCount),
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]
        let file = try? AVAudioFile(forWriting:tempURL,settings:aacSettings,commonFormat:format.commonFormat,interleaved:format.isInterleaved)
        let writer = VoiceAudioWriter(file)
        audioWriter = writer
        audioFileURL = file != nil ? tempURL : nil
        let queue = writeQueue

        input.removeTap(onBus:0)
        input.installTap(onBus:0,bufferSize:1024,format:format) { [weak self] buf, _ in
            req.append(buf)
            if let copy = VoiceAudioWriter.copyBuffer(buf) {
                queue.async {
                    try? writer.file?.write(from:copy)
                }
            }
            let nowTime = CACurrentMediaTime()
            guard nowTime - writer.lastLevelTime >= 0.055 else { return }
            writer.lastLevelTime = nowTime
            guard let ptr = buf.floatChannelData?[0], buf.frameLength > 0 else { return }
            let n = Int(buf.frameLength)
            var sum: Float = 0
            for i in 0..<n { sum += ptr[i] * ptr[i] }
            let db = max(-50,min(0,20 * log10(max(sqrt(sum / Float(n)),0.00001))))
            let level = CGFloat((db + 50) / 50)
            Task { @MainActor [weak self] in
                guard let self, self.token == currentToken, self.isRecording else { return }
                self.audioLevel = self.audioLevel * 0.4 + level * 0.6
            }
        }
        engine.prepare()
        do { try engine.start() } catch { teardown(); triggerTransient(.failed,shake:true); return }
        isRecording = true
        maxDurationTask?.cancel()
        maxDurationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000_000)
            guard let self, self.token == currentToken, self.isRecording else { return }
            self.autoFinishIfRecording()
        }
        task = recognizer.recognitionTask(with:req) { [weak self] res, err in
            let text = res?.bestTranscription.formattedString
            let done = (res?.isFinal ?? false) || err != nil
            Task { @MainActor [weak self] in
                guard let self, self.token == currentToken else { return }
                if let text { self.transcript = text }
                if done {
                    if self.finishContinuation != nil {
                        self.resolveFinish()
                    } else if self.isRecording {
                        self.autoFinishIfRecording()
                    }
                }
            }
        }
    }

    func finish() async -> (text: String, audioURL: URL?) {
        guard isRecording else { return ("", nil) }
        lastToggleAt = Date()
        maxDurationTask?.cancel(); maxDurationTask = nil
        isRecording = false; audioLevel = 0
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus:0)
        request?.endAudio()
        let capturedURL = audioFileURL
        audioFileURL = nil
        let writerToClose = audioWriter
        audioWriter = nil
        writeQueue.sync {
            writerToClose?.file = nil
        }
        let currentToken = token
        let text = await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in
            finishContinuation = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds:120_000_000)
                guard let self, self.token == currentToken else { return }
                self.resolveFinish()
            }
        }
        teardown()
        return (text.trimmingCharacters(in:.whitespacesAndNewlines), capturedURL)
    }

    func cancel() {
        lastToggleAt = Date()
        maxDurationTask?.cancel(); maxDurationTask = nil
        isRecording = false; resolveFinish()
        let urlToDelete = audioFileURL
        audioFileURL = nil
        teardown()
        if let u = urlToDelete { try? FileManager.default.removeItem(at:u) }
        UIImpactFeedbackGenerator(style:.soft).impactOccurred()
    }

    func shakeReject() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        shakeTrigger &+= 1
    }

    private static func splitTitleAndBody(_ rawText: String) -> (String, String) {
        let cleanRaw = rawText.replacingOccurrences(of:"\r\n",with:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
        let singleLine = cleanRaw.replacingOccurrences(of:"\n",with:" ").trimmingCharacters(in:.whitespacesAndNewlines)
        if singleLine.count <= 42 {
            let t = singleLine.trimmingCharacters(in:CharacterSet(charactersIn:"。！？.,!? "))
            return (t.isEmpty ? singleLine : t, "")
        }
        let cut = String(singleLine.prefix(36)).trimmingCharacters(in:CharacterSet(charactersIn:"。！？，、.,!? "))
        return (cut.isEmpty ? String(singleLine.prefix(36)) : cut, cleanRaw + "\n")
    }

    nonisolated private static func preserveAudio(_ audioURL: URL, vaultRoot: URL?) -> URL {
        guard let root = vaultRoot else { return audioURL }
        let fm = FileManager.default
        let dir = root.appendingPathComponent("Attachments",isDirectory:true)
        do {
            try fm.createDirectory(at:dir,withIntermediateDirectories:true)
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier:"en_US_POSIX")
            fmt.dateFormat = "yyyyMMdd-HHmmss"
            let stem = "voice-\(fmt.string(from:Date()))"
            var counter = 0
            while counter < 200 {
                let name = counter == 0 ? "\(stem).m4a" : "\(stem)-\(counter).m4a"
                let dest = dir.appendingPathComponent(name)
                if fm.fileExists(atPath:dest.path) || fm.fileExists(atPath:CloudFiles.placeholder(of:dest).path) {
                    counter += 1
                    continue
                }
                var copied = false
                try FileCoordination.writing(dest,options:[]) {
                    if !fm.fileExists(atPath:dest.path) && !fm.fileExists(atPath:CloudFiles.placeholder(of:dest).path) {
                        try fm.copyItem(at:audioURL,to:dest)
                        copied = true
                    }
                }
                if copied {
                    try? fm.removeItem(at:audioURL)
                    return dest
                }
                counter += 1
            }
        } catch {}
        return audioURL
    }

    func saveRaw(_ rawText: String, audioURL: URL?, model: AppModel) {
        let cleanRaw = rawText.replacingOccurrences(of:"\r\n",with:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
        let geminiKey = model.geminiAPIKey
        let hasAudio = audioURL != nil && !geminiKey.isEmpty

        guard !cleanRaw.isEmpty || hasAudio else {
            if let audioURL { try? FileManager.default.removeItem(at:audioURL) }
            shakeReject(); return
        }

        let initialTitle: String
        let initialBody: String
        if !cleanRaw.isEmpty {
            (initialTitle, initialBody) = Self.splitTitleAndBody(cleanRaw)
        } else {
            let fmt = DateFormatter(); fmt.locale = Locale(identifier:"en_US_POSIX"); fmt.dateFormat = "HH-mm-ss"
            initialTitle = "语音 \(fmt.string(from:Date()))"
            initialBody = ""
        }

        guard let entry = model.saveVoiceNote(inFolder:"wandering-wondering",title:initialTitle,content:initialBody) else {
            if let audioURL { _ = Self.preserveAudio(audioURL,vaultRoot:model.index?.root) }
            triggerTransient(.failed,shake:true); return
        }

        guard hasAudio, let audioURL else {
            if let audioURL { try? FileManager.default.removeItem(at:audioURL) }
            completedEntry = entry
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if activeGeminiCount == 0 && !analyzeInFlight {
                triggerTransient(.done,shake:false,duration:2.6)
            }
            return
        }

        resetTask?.cancel()
        activeGeminiCount += 1
        feedback = .busy
        completedEntry = entry
        let gmModel = model.geminiModel
        let gmBase = model.geminiBaseURL
        let gmPrompt = model.prompt(for:.voiceTranscribe)
        let vaultRoot = model.index?.root
        var bg = UIBackgroundTaskIdentifier.invalid
        func endBG() { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }
        bg = UIApplication.shared.beginBackgroundTask(withName:"VoiceGeminiTranscribe") { endBG() }
        Task { @MainActor [weak self] in
            defer {
                if let self {
                    self.activeGeminiCount = max(0, self.activeGeminiCount - 1)
                }
                endBG()
            }
            do {
                let audioData = try await Task.detached(priority:.userInitiated) {
                    try Data(contentsOf:audioURL)
                }.value
                guard !audioData.isEmpty else { throw AIServiceError.emptyResponse }
                let cleaned = try await AIService.transcribeAudioWithGemini(
                    apiKey:geminiKey,
                    model:gmModel,
                    baseURL:gmBase,
                    prompt:gmPrompt,
                    audioData:audioData,
                    mimeType:"audio/mp4"
                )
                try? FileManager.default.removeItem(at:audioURL)
                let (newTitle, newBody) = Self.splitTitleAndBody(cleaned)
                let updated = model.saveVoiceNote(inFolder:"wandering-wondering",title:newTitle,content:newBody,updating:entry) ?? entry
                guard let self else { return }
                self.completedEntry = updated
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                if self.activeGeminiCount <= 1 && !self.analyzeInFlight {
                    self.triggerTransient(.done,shake:false,duration:2.6)
                }
            } catch {
                let preserved = await Task.detached(priority:.utility) {
                    Self.preserveAudio(audioURL,vaultRoot:vaultRoot)
                }.value
                guard let self else { return }
                if cleanRaw.isEmpty {
                    if preserved.deletingLastPathComponent().lastPathComponent == "Attachments" {
                        let link = "![[\(preserved.lastPathComponent)]]\n"
                        _ = model.saveVoiceNote(inFolder:"wandering-wondering",title:nil,content:link,updating:entry)
                    }
                    self.completedEntry = nil
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    if self.activeGeminiCount <= 1 && !self.analyzeInFlight {
                        self.triggerTransient(.failed,shake:true)
                    }
                } else {
                    self.completedEntry = entry
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    if self.activeGeminiCount <= 1 && !self.analyzeInFlight {
                        self.triggerTransient(.done,shake:false,duration:2.2)
                    }
                }
            }
        }
    }

    func analyzeCurrentNote(model: AppModel) {
        guard !analyzeInFlight, activeGeminiCount == 0, feedback != .busy else { return }
        guard let entry = model.selected, entry.ext == "md", !model.selectedIsReadOnly else {
            shakeReject(); return
        }
        let bodyText = model.text.trimmingCharacters(in:.whitespacesAndNewlines)
        let titleText = AppModel.editableName(entry).trimmingCharacters(in:.whitespacesAndNewlines)
        let source = bodyText.isEmpty ? titleText : bodyText
        guard !source.isEmpty else { shakeReject(); return }
        let config = model.aiConfig
        guard config.isReady else { triggerTransient(.failed,shake:true); return }
        let systemPrompt = model.isCustomPrompt(for:.voiceCapture)
            ? model.prompt(for:.voiceCapture)
            : Self.noteFeedbackPrompt(language:model.language)
        resetTask?.cancel()
        analyzeInFlight = true
        feedback = .busy
        completedEntry = nil
        var bg = UIBackgroundTaskIdentifier.invalid
        func endBG() { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }
        bg = UIApplication.shared.beginBackgroundTask(withName:"VoiceCaptureAI") { endBG() }
        Task { @MainActor [weak self] in
            defer {
                self?.analyzeInFlight = false
                endBG()
            }
            do {
                let res = try await AIService.complete(config:config,system:systemPrompt,user:source,temperature:AIScenario.voiceCapture.temperature)
                let (_, feedbackText) = Self.parse(res,fallback:source)
                guard !feedbackText.isEmpty else {
                    self?.triggerTransient(.failed,shake:true); return
                }
                let fb = "> [!idea] AI\n" + feedbackText.components(separatedBy:"\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator:"\n")
                let cur = model.index?.files.first { $0.relativePath == entry.relativePath } ?? entry
                let root = model.index?.root
                let latestDisk = (try? VaultFileIO.readMarkdown(at:cur.url,allowedRoot:root)) ?? model.text
                let trimmedLatest = latestDisk.trimmingCharacters(in:.whitespacesAndNewlines)
                let updatedContent = trimmedLatest.isEmpty ? (fb + "\n") : (trimmedLatest + "\n\n" + fb + "\n")
                var updated = model.saveVoiceNote(
                    inFolder:"wandering-wondering",
                    title:nil,
                    content:updatedContent,
                    updating:cur
                )
                if updated == nil {
                    _ = try VaultFileIO.saveMerging(updatedContent,at:cur.url,base:latestDisk,allowedRoot:root)
                    if model.selected?.relativePath == cur.relativePath {
                        model.open(cur,skipConfirmation:true,fromDisk:true)
                    }
                    updated = cur
                }
                guard let self else { return }
                self.completedEntry = updated ?? cur
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.triggerTransient(.done,shake:false,duration:2.2)
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                self?.triggerTransient(.failed,shake:true)
            }
        }
    }

    func consumeCompleted() -> VaultEntry? {
        guard feedback == .done, let entry = completedEntry else { return nil }
        resetTask?.cancel(); feedback = .idle; completedEntry = nil
        return entry
    }

    private func triggerTransient(_ state: VoiceFeedbackState, shake: Bool, duration: Double = 1.6) {
        resetTask?.cancel()
        feedback = state
        if shake { shakeReject() }
        resetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds:UInt64(duration * 1_000_000_000))
            guard let self, !Task.isCancelled, self.feedback == state else { return }
            self.feedback = .idle
            self.completedEntry = nil
        }
    }

    private func resolveFinish() {
        guard let c = finishContinuation else { return }
        finishContinuation = nil; c.resume(returning:transcript)
    }

    private func teardown() {
        token = UUID(); audioLevel = 0
        if engine.isRunning { engine.stop() }
        let input = engine.inputNode
        input.removeTap(onBus:0)
        if input.isVoiceProcessingEnabled {
            try? input.setVoiceProcessingEnabled(false)
        }
        request?.endAudio(); request = nil; task?.cancel(); task = nil
        let writerToClose = audioWriter
        audioWriter = nil
        if let writerToClose {
            writeQueue.sync {
                writerToClose.file = nil
            }
        }
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }

    private static func noteFeedbackPrompt(language: AppLanguage) -> String {
        switch language {
        case .english:
            return "You are a sharp thinking partner. Read the note and return 2 to 4 concise, concrete Markdown bullet annotations that challenge assumptions, surface a blind spot, or suggest a next thought. Output only the bullets."
        case .spanish:
            return "Eres un compañero de pensamiento preciso. Lee la nota y devuelve de 2 a 4 viñetas Markdown breves y concretas que cuestionen supuestos, revelen puntos ciegos o sugieran el siguiente paso. Devuelve solo las viñetas."
        case .simplifiedChinese:
            return "你是一位敏锐的思考搭档。阅读笔记后，直接输出 2～4 条简短具体的 Markdown 要点，用来补充盲区、质疑前提或推进下一步思考。只输出要点，不要复述原文。"
        }
    }

    private static func parse(_ raw: String, fallback: String) -> (String, String) {
        let s = raw.replacingOccurrences(of:"\r\n",with:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
        var title = ""
        var feedback = s
        let notesPattern = #"---\s*(?:NOTES|FEEDBACK)\s*---"#
        let bodyPattern = #"---\s*BODY\s*---"#
        if let nr = s.range(of:notesPattern,options:[.regularExpression,.caseInsensitive]) {
            let head = s[..<nr.lowerBound]
            title = head.components(separatedBy:"\n").first { $0.uppercased().contains("TITLE:") }?
                .replacingOccurrences(of:"TITLE:",with:"",options:.caseInsensitive).trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            feedback = String(s[nr.upperBound...]).trimmingCharacters(in:.whitespacesAndNewlines)
        } else if s.range(of:bodyPattern,options:[.regularExpression,.caseInsensitive]) != nil {
            feedback = ""
        } else {
            let lines = s.components(separatedBy:"\n")
            if let first = lines.first, first.uppercased().hasPrefix("TITLE:") {
                title = first.replacingOccurrences(of:"TITLE:",with:"",options:.caseInsensitive).trimmingCharacters(in:.whitespacesAndNewlines)
                feedback = lines.dropFirst().joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
            }
        }
        title = title.trimmingCharacters(in:CharacterSet(charactersIn:"《》\"'「」【】#* "))
        if title.isEmpty { title = String(fallback.prefix(16)).trimmingCharacters(in:.whitespacesAndNewlines) }
        return (title.isEmpty ? "Flash Card" : title, feedback)
    }
}

private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX:sin(animatableData * .pi * 5) * 9,y:0))
    }
}

struct VoiceCaptureOverlay: View {
    @ObservedObject var model: AppModel
    @ObservedObject var services: IOSPlatformServices
    @Binding var compactColumn: NavigationSplitViewColumn
    @StateObject private var vc = VoiceCapture()
    @State private var keyboardVisible = false
    @State private var recordStartDate: Date?
    @State private var recBlink = false

    private var canAnalyzeNote: Bool {
        guard !vc.isRecording, let entry = model.selected else { return false }
        return entry.ext == "md" && !model.selectedIsReadOnly
    }

    private var hiddenByScreen: Bool {
        if model.showingTrash { return true }
        if let sel = model.selected, sel.ext == "epub" || sel.ext == "pdf" { return true }
        if let mod = model.activeModule, mod.kind == .books || mod.kind == .attachments { return true }
        return false
    }

    var body: some View {
        ZStack(alignment:.bottomTrailing) {
            if vc.isRecording {
                Color.canvas.opacity(0.84)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { stopAndSave() }
            }
            VStack(alignment:.trailing,spacing:14) {
                if vc.isRecording {
                    dictaphoneSlip
                        .transition(.move(edge:.bottom).combined(with:.opacity))
                }
                if (!services.readerStatusBarHidden && !keyboardVisible && !hiddenByScreen) || vc.isRecording {
                    if canAnalyzeNote {
                        aiAssistButton
                            .transition(.scale(scale:0.85).combined(with:.opacity))
                    }
                    HStack(spacing:14) {
                        if vc.isRecording {
                            cancelButton
                                .transition(.scale(scale:0.75).combined(with:.opacity))
                        }
                        recordButton
                    }
                }
            }
            .padding(.horizontal,20)
            .padding(.bottom,22)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
        .ignoresSafeArea(.keyboard,edges:.bottom)
        .animation(.spring(response:0.26,dampingFraction:0.80),value:vc.isRecording)
        .animation(.spring(response:0.26,dampingFraction:0.78),value:vc.feedback)
        .animation(.spring(response:0.26,dampingFraction:0.80),value:canAnalyzeNote)
        .onChange(of:vc.isRecording) { _, active in
            if active {
                recordStartDate = Date()
                recBlink = false
                withAnimation(.easeInOut(duration:0.55).repeatForever(autoreverses:true)) {
                    recBlink = true
                }
            } else {
                recordStartDate = nil
                recBlink = false
            }
        }
        .onAppear {
            vc.onAutoFinish = { [weak vc, weak model] text, audioURL in
                guard let vc, let model else {
                    if let audioURL { try? FileManager.default.removeItem(at:audioURL) }
                    return
                }
                vc.saveRaw(text,audioURL:audioURL,model:model)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
    }

    private func formattedElapsed(at date: Date) -> String {
        let elapsed = max(0,Int(date.timeIntervalSince(recordStartDate ?? date)))
        return String(format:"%02d:%02d",elapsed / 60,elapsed % 60)
    }

    private var dictaphoneSlip: some View {
        VStack(alignment:.trailing,spacing:10) {
            HStack(spacing:10) {
                ACSignalArtwork(kind:.wave,height:34)
                HStack(spacing:6) {
                    Rectangle()
                        .fill(Color.acPink)
                        .frame(width:6,height:6)
                        .opacity(recBlink ? 1 : 0.25)
                    TimelineView(.periodic(from:.now,by:0.25)) { context in
                        Text(formattedElapsed(at:context.date))
                            .font(ACFont.tech(12.5,weight:.bold))
                            .monospacedDigit()
                            .tracking(1.0)
                            .foregroundStyle(Color.ink)
                    }
                }
            }

            if !vc.transcript.isEmpty {
                VStack(alignment:.leading,spacing:6) {
                    Text(vc.transcript)
                        .font(.editorial(16,weight:.medium))
                        .foregroundStyle(Color.ink)
                        .lineLimit(6)
                        .frame(maxWidth:.infinity,alignment:.leading)
                    ACBrushUnderlineView(height:5,animatedDraw:false,seed:0x7B19D42A)
                }
            }

            TimelineView(.animation(minimumInterval:1.0 / 30.0,paused:!vc.isRecording)) { context in
                let phase = vc.isRecording ? context.date.timeIntervalSinceReferenceDate * 5.5 : 0
                HStack(alignment:.bottom,spacing:4) {
                    ForEach(0..<15,id:\.self) { i in
                        let dist = abs(CGFloat(i) - 7) / 7
                        let center = 1 - dist * 0.58
                        let ripple = CGFloat(0.62 + 0.38 * sin(phase + Double(i) * 0.62))
                        let h = max(5,min(32,6 + (0.20 + vc.audioLevel * 1.05) * 28 * center * ripple))
                        let isHot = dist < 0.42
                        Rectangle()
                            .fill(isHot ? Color.acPink : Color.ink.opacity(0.76))
                            .frame(width:3.5,height:h)
                            .animation(.easeOut(duration:0.08),value:vc.audioLevel)
                    }
                }
                .frame(height:34,alignment:.bottom)
            }
        }
        .frame(maxWidth:vc.transcript.isEmpty ? 220 : 300,alignment:.trailing)
    }

    private var cancelButton: some View {
        Button { vc.cancel() } label: {
            ZStack {
                ACChamferedShape(chamfer:8)
                    .fill(Color.ink)
                ACWornInkOverlay(seed:0x21C4A97E,opacity:0.12)
                    .clipShape(ACChamferedShape(chamfer:8))
                ACWildCrossMark(color:Color.acPink.opacity(0.50),seed:0x21C4A97E,lineWidth:1.3)
                    .padding(8)
                Image(systemName:"xmark")
                    .font(.system(size:18,weight:.bold))
                    .foregroundStyle(Color.canvas)
            }
            .frame(width:52,height:52)
            .overlay(ACChamferedShape(chamfer:8).stroke(Color.acPink,lineWidth:1.5))
            .background {
                ACChamferedShape(chamfer:8)
                    .fill(Color.ink)
                    .offset(x:3,y:3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2,haptic:.medium))
        .accessibilityLabel(model.localized("取消"))
    }

    private var aiAssistButton: some View {
        let busy = vc.feedback == .busy
        return Button {
            guard !busy else { return }
            vc.analyzeCurrentNote(model:model)
        } label: {
            ZStack {
                PaperSurface()
                if busy {
                    ACPressSpinner(size:18)
                } else {
                    Image(systemName:"sparkles")
                        .font(.system(size:20,weight:.semibold))
                        .foregroundStyle(Color.acPink)
                }
            }
            .frame(width:52,height:52)
            .overlay(Rectangle().strokeBorder(Color.ink,lineWidth:1.5))
            .overlay(alignment:.topTrailing) {
                ACCropMark(size:6,opacity:0.55).padding(3)
            }
            .background {
                Rectangle()
                    .fill(Color.ink)
                    .offset(x:3,y:3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2,haptic:.medium))
        .disabled(busy)
        .accessibilityLabel("AI")
        .accessibilityIdentifier("aiAssistButton")
    }

    private var recordButton: some View {
        let active = vc.isRecording
        let isError = !active && (vc.feedback == .denied || vc.feedback == .failed)
        let isDone = !active && vc.feedback == .done
        let isBusy = !active && vc.feedback == .busy && !canAnalyzeNote
        let side: CGFloat = active ? 74 : 68
        let shape = ACChamferedShape(chamfer:10)

        return Button {
            if active {
                stopAndSave()
            } else if let doneEntry = vc.consumeCompleted() {
                model.open(doneEntry,skipConfirmation:true)
                compactColumn = .detail
            } else {
                vc.start(dynamicTerms:recentVaultHotwords())
            }
        } label: {
            let isIdle = !active && !isError && !isDone && !isBusy
            let shadowColor: Color = isIdle ? Color.acPink.opacity(0.90) : (isError ? Color.ink.opacity(0.32) : Color.ink)
            ZStack {
                if active {
                    shape.fill(ACPalette.accentFill)
                    ACWornInkOverlay(seed:0x8F1E3A7C,opacity:0.10).clipShape(shape)
                } else if isDone || isBusy {
                    PaperSurface().clipShape(shape)
                } else {
                    shape.fill(Color.ink)
                    ACWornInkOverlay(seed:0x8F1E3A7C,opacity:0.14).clipShape(shape)
                }

                if isError {
                    ACWildCrossMark(color:Color.acPink.opacity(0.62),seed:0x9A42E1B3,lineWidth:1.4)
                        .padding(10)
                }

                if active {
                    Image(systemName:"stop.fill")
                        .font(.system(size:22,weight:.bold))
                        .foregroundStyle(ACPalette.onAccent)
                } else if isBusy {
                    ACPressSpinner(size:20)
                } else if isDone {
                    Image(systemName:"arrow.up.right")
                        .font(.system(size:22,weight:.bold))
                        .foregroundStyle(Color.acPink)
                } else if isError {
                    Image(systemName:vc.feedback == .denied ? "mic.slash.fill" : "exclamationmark")
                        .font(.system(size:24,weight:.bold))
                        .foregroundStyle(Color.canvas)
                } else {
                    Image(systemName:"mic.fill")
                        .font(.system(size:24,weight:.semibold))
                        .foregroundStyle(Color.canvas)
                }
            }
            .frame(width:side,height:side)
            .overlay(alignment:.topTrailing) {
                if isIdle {
                    Rectangle()
                        .fill(Color.acPink)
                        .frame(width:7,height:7)
                        .padding(7)
                }
            }
            .overlay {
                if isIdle {
                    ACChamferedShape(chamfer:8)
                        .stroke(Color.canvas.opacity(0.25),lineWidth:0.9)
                        .padding(2.5)
                        .allowsHitTesting(false)
                }
            }
            .overlay(shape.stroke(isError || isDone ? Color.acPink : Color.ink,lineWidth:1.6))
            .background {
                shape
                    .fill(shadowColor)
                    .offset(x:active ? 3 : 4,y:active ? 3 : 4)
            }
            .overlay {
                if active {
                    let spread = 8 + vc.audioLevel * 12
                    ZStack {
                        VStack {
                            HStack {
                                ACCropMark(size:9,color:Color.acPink,opacity:0.95)
                                Spacer()
                                ACCropMark(size:9,color:Color.acPink,opacity:0.95)
                            }
                            Spacer()
                            HStack {
                                ACCropMark(size:9,color:Color.acPink,opacity:0.95)
                                Spacer()
                                ACCropMark(size:9,color:Color.acPink,opacity:0.95)
                            }
                        }
                    }
                    .frame(width:side + spread * 2,height:side + spread * 2)
                    .animation(.easeOut(duration:0.08),value:vc.audioLevel)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ACStampPressStyle(depth:2.5,haptic:.heavy))
        .modifier(ShakeEffect(animatableData:CGFloat(vc.shakeTrigger)))
        .animation(.easeInOut(duration:0.32),value:vc.shakeTrigger)
        .accessibilityLabel(active ? model.localized("停止") : (isDone ? model.localized("打开") : "Mic"))
        .accessibilityIdentifier("voiceCaptureButton")
    }

    private func recentVaultHotwords() -> [String] {
        var terms: [String] = []
        if let sel = model.selected, sel.ext == "md" {
            terms.append(contentsOf:extractLexiconTerms(from:sel.name))
        }
        if let files = model.index?.files {
            let recent = files
                .filter { $0.ext == "md" && !$0.name.hasPrefix(".") }
                .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
                .prefix(40)
            for entry in recent {
                let parts = entry.relativePath.split(separator:"/")
                if let top = parts.first, !top.hasPrefix(".") {
                    terms.append(String(top))
                }
                if parts.count >= 3 {
                    terms.append(String(parts[1]))
                }
                terms.append(contentsOf:extractLexiconTerms(from:entry.name))
            }
        }
        return terms
    }

    private func extractLexiconTerms(from fileName: String) -> [String] {
        let stem = fileName.hasSuffix(".md") ? String(fileName.dropLast(3)) : fileName
        let clean = stem.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        var out: [String] = []
        if clean.count >= 2 && clean.count <= 20 {
            out.append(clean)
        }
        let separators = CharacterSet(charactersIn:" ·-—_|:：()（）[]【】/，,。")
        for token in clean.components(separatedBy:separators) {
            let t = token.trimmingCharacters(in:.whitespacesAndNewlines)
            if t.count >= 2 && t.count <= 20 {
                out.append(t)
            }
        }
        return out
    }

    private func stopAndSave() {
        UIImpactFeedbackGenerator(style:.light).impactOccurred()
        Task {
            let (text, audioURL) = await vc.finish()
            vc.saveRaw(text,audioURL:audioURL,model:model)
        }
    }
}
