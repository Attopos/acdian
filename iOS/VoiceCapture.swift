import SwiftUI
import AVFoundation
import Speech
import UIKit

enum VoiceFeedbackState: Equatable {
    case idle
    case busy
    case done
    case denied
    case failed
}

@MainActor final class VoiceCapture: ObservableObject {
    @Published var isRecording = false
    @Published var transcript = ""
    @Published var audioLevel: CGFloat = 0
    @Published var feedback: VoiceFeedbackState = .idle
    @Published var shakeTrigger = 0
    @Published var completedEntry: VaultEntry?

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"zh-CN")) ?? SFSpeechRecognizer(locale:Locale.current)
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var audioFile: AVAudioFile?
    private var audioFileURL: URL?
    private var finishContinuation: CheckedContinuation<String, Never>?
    private var resetTask: Task<Void, Never>?
    private var maxDurationTask: Task<Void, Never>?
    private var token = UUID()
    private var aiInFlight = false
    private var lastToggleAt: Date = .distantPast

    func start() {
        let now = Date()
        guard !isRecording, now.timeIntervalSince(lastToggleAt) >= 0.35 else { return }
        lastToggleAt = now
        let mic = AVAudioApplication.shared.recordPermission
        let speech = SFSpeechRecognizer.authorizationStatus()
        guard mic == .granted && speech == .authorized else {
            if mic == .denied || speech == .denied || speech == .restricted {
                triggerTransient(.denied,shake:true)
            } else {
                Task {
                    let okMic = await AVAudioApplication.requestRecordPermission()
                    let okSpeech = await withCheckedContinuation { c in
                        SFSpeechRecognizer.requestAuthorization { c.resume(returning:$0 == .authorized) }
                    }
                    if okMic && okSpeech {
                        start()
                    } else {
                        triggerTransient(.denied,shake:true)
                    }
                }
            }
            return
        }
        guard let recognizer, recognizer.isAvailable else { triggerTransient(.failed,shake:true); return }
        teardown()
        resetTask?.cancel()
        if feedback != .busy { feedback = .idle; completedEntry = nil }
        let currentToken = UUID()
        token = currentToken; transcript = ""; audioLevel = 0
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record,mode:.measurement,options:.duckOthers)
            try session.setActive(true,options:.notifyOthersOnDeactivation)
        } catch { triggerTransient(.failed,shake:true); return }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        req.contextualStrings = [
            "ACdian", "DeepSeek", "Flash Card", "Obsidian", "TestFlight",
            "iCloud", "EPUB", "Markdown", "API Key", "Claude", "Gemini",
            "Kimi", "Prysm", "Kubernetes", "Agent", "Readwise", "Reader",
            "Prompt", "SwiftUI", "GitHub", "SQLite"
        ]
        request = req
        let input = engine.inputNode
        let format = input.outputFormat(forBus:0)
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("acdian-voice-\(UUID().uuidString).m4a")
        let aacSettings: [String:Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]
        let file = try? AVAudioFile(forWriting:tempURL,settings:aacSettings,commonFormat:format.commonFormat,interleaved:format.isInterleaved)
        audioFile = file
        audioFileURL = file != nil ? tempURL : nil

        input.removeTap(onBus:0)
        input.installTap(onBus:0,bufferSize:512,format:format) { [weak self] buf, _ in
            req.append(buf)
            try? file?.write(from:buf)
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
            self.cancel()
        }
        task = recognizer.recognitionTask(with:req) { [weak self] res, err in
            let text = res?.bestTranscription.formattedString
            let done = (res?.isFinal ?? false) || err != nil
            Task { @MainActor [weak self] in
                guard let self, self.token == currentToken else { return }
                if let text { self.transcript = text }
                if done { self.resolveFinish() }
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
        audioFile = nil
        let capturedURL = audioFileURL
        audioFileURL = nil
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
        if let u = audioFileURL { try? FileManager.default.removeItem(at:u) }
        audioFile = nil; audioFileURL = nil
        teardown()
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
            if let audioURL { try? FileManager.default.removeItem(at:audioURL) }
            triggerTransient(.failed,shake:true); return
        }

        guard hasAudio, !aiInFlight, let audioURL, let audioData = try? Data(contentsOf:audioURL), !audioData.isEmpty else {
            if let audioURL { try? FileManager.default.removeItem(at:audioURL) }
            completedEntry = entry
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            triggerTransient(.done,shake:false,duration:2.6)
            return
        }

        try? FileManager.default.removeItem(at:audioURL)
        resetTask?.cancel()
        aiInFlight = true
        feedback = .busy
        completedEntry = entry
        let gmModel = model.geminiModel
        let gmBase = model.geminiBaseURL
        let gmPrompt = model.prompt(for:.voiceTranscribe)
        var bg = UIBackgroundTaskIdentifier.invalid
        func endBG() { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }
        bg = UIApplication.shared.beginBackgroundTask(withName:"VoiceGeminiTranscribe") { endBG() }
        Task {
            defer { aiInFlight = false; endBG() }
            do {
                let cleaned = try await AIService.transcribeAudioWithGemini(
                    apiKey:geminiKey,
                    model:gmModel,
                    baseURL:gmBase,
                    prompt:gmPrompt,
                    audioData:audioData,
                    mimeType:"audio/mp4"
                )
                let (newTitle, newBody) = Self.splitTitleAndBody(cleaned)
                let updated = model.saveVoiceNote(inFolder:"wandering-wondering",title:newTitle,content:newBody,updating:entry) ?? entry
                completedEntry = updated
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                triggerTransient(.done,shake:false,duration:2.6)
            } catch {
                completedEntry = entry
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                triggerTransient(.done,shake:false,duration:2.2)
            }
        }
    }

    func analyzeCurrentNote(model: AppModel) {
        guard !aiInFlight, feedback != .busy else { return }
        guard let entry = model.selected, entry.ext == "md", !model.selectedIsReadOnly else {
            shakeReject(); return
        }
        let bodyText = model.text.trimmingCharacters(in:.whitespacesAndNewlines)
        let titleText = AppModel.editableName(entry).trimmingCharacters(in:.whitespacesAndNewlines)
        let source = bodyText.isEmpty ? titleText : bodyText
        guard !source.isEmpty else { shakeReject(); return }
        let config = model.aiConfig
        guard config.isReady else { triggerTransient(.failed,shake:true); return }
        resetTask?.cancel()
        aiInFlight = true
        feedback = .busy
        completedEntry = nil
        var bg = UIBackgroundTaskIdentifier.invalid
        func endBG() { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }
        bg = UIApplication.shared.beginBackgroundTask(withName:"VoiceCaptureAI") { endBG() }
        Task {
            defer { aiInFlight = false; endBG() }
            do {
                let res = try await AIService.complete(config:config,system:Self.prompt,user:source)
                let (_, feedbackText) = Self.parse(res,fallback:source)
                guard !feedbackText.isEmpty else {
                    triggerTransient(.failed,shake:true); return
                }
                let fb = "> [!idea] DeepSeek 反馈\n" + feedbackText.components(separatedBy:"\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator:"\n")
                let updatedContent = bodyText.isEmpty ? (fb + "\n") : (bodyText + "\n\n" + fb + "\n")
                let updated = model.saveVoiceNote(
                    inFolder:"wandering-wondering",
                    title:nil,
                    content:updatedContent,
                    updating:entry
                ) ?? entry
                completedEntry = updated
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                triggerTransient(.done,shake:false,duration:2.2)
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                triggerTransient(.failed,shake:true)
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
        engine.inputNode.removeTap(onBus:0)
        request?.endAudio(); request = nil; task?.cancel(); task = nil
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }

    private static let prompt = """
    你是私人思考反馈助手。严禁输出思考过程、寒暄或复述原文，严格按以下两段输出：
    TITLE: <6到18字精炼标题，无标点与斜杠>
    ---FEEDBACK---
    <80到180字高密度反馈：先用1句话提炼核心要点，再指出潜在盲点或延伸视角，并给1-2个具体追问或下一步>
    """

    private static func parse(_ raw: String, fallback: String) -> (String, String) {
        let s = raw.replacingOccurrences(of:"\r\n",with:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
        var title = "", feedback = s
        if let fr = s.range(of:"---FEEDBACK---") {
            title = s[..<fr.lowerBound].components(separatedBy:"\n").first { $0.uppercased().contains("TITLE:") }?
                .replacingOccurrences(of:"TITLE:",with:"",options:.caseInsensitive).trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            feedback = String(s[fr.upperBound...]).trimmingCharacters(in:.whitespacesAndNewlines)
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

private struct SpeechBubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 22
        let tailH: CGFloat = 10
        let bodyRect = CGRect(x:rect.minX,y:rect.minY,width:rect.width,height:rect.height - tailH)
        var p = Path(roundedRect:bodyRect,cornerRadius:r,style:.continuous)
        let tx = bodyRect.maxX - 34
        p.move(to:CGPoint(x:tx - 10,y:bodyRect.maxY - 1))
        p.addQuadCurve(to:CGPoint(x:tx + 4,y:rect.maxY),control:CGPoint(x:tx - 2,y:rect.maxY))
        p.addQuadCurve(to:CGPoint(x:tx + 10,y:bodyRect.maxY - 1),control:CGPoint(x:tx + 8,y:bodyRect.maxY + 2))
        p.closeSubpath()
        return p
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
    @State private var spinAngle: Double = 0
    @State private var wavePhase: Double = 0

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
                Color.black.opacity(0.24)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { stopAndSave() }
            }
            VStack(alignment:.trailing,spacing:14) {
                if vc.isRecording {
                    wechatBubble
                        .transition(.scale(scale:0.8,anchor:.bottomTrailing).combined(with:.opacity))
                }
                if (!services.readerStatusBarHidden && !keyboardVisible && !hiddenByScreen) || vc.isRecording {
                    if canAnalyzeNote {
                        aiAssistButton
                            .transition(.scale(scale:0.75).combined(with:.opacity))
                    }
                    HStack(spacing:14) {
                        if vc.isRecording {
                            Button { vc.cancel() } label: {
                                Image(systemName:"xmark")
                                    .font(.system(size:20,weight:.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width:52,height:52)
                                    .background(Color.red.opacity(0.92),in:Circle())
                                    .shadow(color:.black.opacity(0.22),radius:10,y:4)
                            }
                            .buttonStyle(.plain)
                            .transition(.scale(scale:0.6).combined(with:.opacity))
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
        .animation(.spring(response:0.24,dampingFraction:0.8),value:vc.isRecording)
        .animation(.spring(response:0.26,dampingFraction:0.78),value:vc.feedback)
        .animation(.spring(response:0.26,dampingFraction:0.8),value:canAnalyzeNote)
        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
    }

    private var wechatBubble: some View {
        VStack(alignment:.leading,spacing:12) {
            if !vc.transcript.isEmpty {
                Text(vc.transcript)
                    .font(.editorial(16))
                    .foregroundStyle(Color.white)
                    .lineLimit(6)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack(spacing:5) {
                ForEach(0..<13,id:\.self) { i in
                    let center = 1 - abs(CGFloat(i) - 6) / 6 * 0.65
                    let ripple = CGFloat(0.65 + 0.35 * sin(wavePhase + Double(i) * 0.55))
                    let h = max(7,min(34,8 + (0.22 + vc.audioLevel * 0.95) * 28 * center * ripple))
                    Capsule()
                        .fill(Color.white.opacity(0.95))
                        .frame(width:4,height:h)
                        .animation(.easeOut(duration:0.08),value:vc.audioLevel)
                }
            }
            .frame(maxWidth:.infinity)
            .frame(height:34)
        }
        .padding(.horizontal,20)
        .padding(.top,18)
        .padding(.bottom,28)
        .frame(width:vc.transcript.isEmpty ? 200 : 292)
        .background(Color.acPink,in:SpeechBubbleShape())
        .shadow(color:Color.acPink.opacity(0.36),radius:18,y:8)
        .onAppear {
            wavePhase = 0
            withAnimation(.linear(duration:1.4).repeatForever(autoreverses:false)) { wavePhase = .pi * 2 }
        }
    }

    private var aiAssistButton: some View {
        let busy = vc.feedback == .busy
        return Button {
            guard !busy else { return }
            UIImpactFeedbackGenerator(style:.medium).impactOccurred()
            vc.analyzeCurrentNote(model:model)
        } label: {
            ZStack {
                if busy {
                    Circle()
                        .trim(from:0.08,to:0.72)
                        .stroke(Color.acPink.opacity(0.9),style:StrokeStyle(lineWidth:3,lineCap:.round))
                        .frame(width:62,height:62)
                        .rotationEffect(.degrees(spinAngle))
                        .onAppear {
                            spinAngle = 0
                            withAnimation(.linear(duration:0.85).repeatForever(autoreverses:false)) { spinAngle = 360 }
                        }
                }
                Image(systemName:"sparkles")
                    .font(.system(size:22,weight:.semibold))
                    .foregroundStyle(Color.acPink)
                    .frame(width:52,height:52)
                    .background(.ultraThinMaterial,in:Circle())
                    .overlay(Circle().strokeBorder(Color.acPink.opacity(0.35),lineWidth:1.2))
                    .shadow(color:.black.opacity(0.16),radius:10,y:4)
            }
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier("aiAssistButton")
    }

    private var recordButton: some View {
        let active = vc.isRecording
        let diameter: CGFloat = active ? 82 : 74
        let bg: Color = {
            if active { return .acPink }
            switch vc.feedback {
            case .denied, .failed: return .orange
            case .idle, .busy, .done: return .acPink
            }
        }()
        let symbol: String = {
            if active { return "stop.fill" }
            switch vc.feedback {
            case .done: return "checkmark"
            case .denied: return "mic.slash.fill"
            case .failed: return "exclamationmark"
            case .idle, .busy: return "mic.fill"
            }
        }()

        return Button {
            if active {
                stopAndSave()
            } else if let doneEntry = vc.consumeCompleted() {
                model.open(doneEntry,skipConfirmation:true)
                compactColumn = .detail
            } else {
                UIImpactFeedbackGenerator(style:.medium).impactOccurred()
                vc.start()
            }
        } label: {
            ZStack {
                if active {
                    Circle()
                        .stroke(Color.acPink.opacity(0.35),lineWidth:3)
                        .frame(width:diameter + 14 + vc.audioLevel * 18,height:diameter + 14 + vc.audioLevel * 18)
                        .animation(.easeOut(duration:0.08),value:vc.audioLevel)
                }
                if vc.feedback == .busy && !active && !canAnalyzeNote {
                    Circle()
                        .trim(from:0.08,to:0.72)
                        .stroke(Color.acPink.opacity(0.88),style:StrokeStyle(lineWidth:3.5,lineCap:.round))
                        .frame(width:diameter + 12,height:diameter + 12)
                        .rotationEffect(.degrees(spinAngle))
                        .onAppear {
                            spinAngle = 0
                            withAnimation(.linear(duration:0.85).repeatForever(autoreverses:false)) { spinAngle = 360 }
                        }
                }
                Image(systemName:symbol)
                    .font(.system(size:active ? 28 : 29,weight:.semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width:diameter,height:diameter)
                    .background(bg,in:Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(active ? 0.35 : 0.2),lineWidth:1.5))
                    .shadow(color:bg.opacity(active ? 0.45 : 0.32),radius:active ? 20 : 12,y:6)
            }
        }
        .buttonStyle(.plain)
        .modifier(ShakeEffect(animatableData:CGFloat(vc.shakeTrigger)))
        .animation(.easeInOut(duration:0.32),value:vc.shakeTrigger)
        .accessibilityIdentifier("voiceCaptureButton")
    }

    private func stopAndSave() {
        UIImpactFeedbackGenerator(style:.light).impactOccurred()
        Task {
            let (text, audioURL) = await vc.finish()
            vc.saveRaw(text,audioURL:audioURL,model:model)
        }
    }
}
