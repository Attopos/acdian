import SwiftUI
import AVFoundation
import Speech
import UIKit

@MainActor final class VoiceCapture: ObservableObject {
    @Published var isRecording = false
    @Published var transcript = ""
    @Published var audioLevel: CGFloat = 0
    @Published var duration: TimeInterval = 0
    @Published var statusText: String?
    @Published var statusEntry: VaultEntry?
    @Published var statusBusy = false

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"zh-CN")) ?? SFSpeechRecognizer(locale:Locale.current)
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timer: Timer?
    private var startedAt: Date?
    private var finishContinuation: CheckedContinuation<String, Never>?
    private var dismissTask: Task<Void, Never>?
    private var token = UUID()

    func start() {
        let mic = AVAudioApplication.shared.recordPermission
        let speech = SFSpeechRecognizer.authorizationStatus()
        guard mic == .granted && speech == .authorized else {
            if mic == .denied || speech == .denied || speech == .restricted {
                showStatus("请在系统设置中开启麦克风和语音识别权限",seconds:4)
            } else {
                Task {
                    let okMic = await AVAudioApplication.requestRecordPermission()
                    let okSpeech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning:$0 == .authorized) } }
                    showStatus(okMic && okSpeech ? "权限已开启，现在可以按住说话了" : "请先允许麦克风和语音识别权限",seconds:3.5)
                }
            }
            return
        }
        guard let recognizer, recognizer.isAvailable else { showStatus("语音识别暂不可用",seconds:3); return }
        teardown()
        let currentToken = UUID()
        token = currentToken; transcript = ""; audioLevel = 0; duration = 0
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record,mode:.measurement,options:.duckOthers)
            try session.setActive(true,options:.notifyOthersOnDeactivation)
        } catch { showStatus("无法启动麦克风",seconds:3); return }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        request = req
        let input = engine.inputNode
        input.removeTap(onBus:0)
        input.installTap(onBus:0,bufferSize:1024,format:input.outputFormat(forBus:0)) { [weak self] buf, _ in
            req.append(buf)
            guard let ptr = buf.floatChannelData?[0], buf.frameLength > 0 else { return }
            let n = Int(buf.frameLength)
            var sum: Float = 0
            for i in 0..<n { sum += ptr[i] * ptr[i] }
            let db = max(-50,min(0,20 * log10(max(sqrt(sum / Float(n)),0.00001))))
            let level = CGFloat((db + 50) / 50)
            Task { @MainActor [weak self] in
                guard let self, self.token == currentToken, self.isRecording else { return }
                self.audioLevel = self.audioLevel * 0.45 + level * 0.55
            }
        }
        engine.prepare()
        do { try engine.start() } catch { teardown(); showStatus("录音启动失败",seconds:3); return }
        startedAt = Date(); isRecording = true
        timer = Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let start = self.startedAt, self.isRecording else { return }
                self.duration = Date().timeIntervalSince(start)
            }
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

    func finish() async -> String {
        guard isRecording else { return "" }
        isRecording = false; timer?.invalidate(); timer = nil; audioLevel = 0
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus:0)
        request?.endAudio()
        let currentToken = token
        let text = await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in
            finishContinuation = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds:300_000_000)
                guard let self, self.token == currentToken else { return }
                self.resolveFinish()
            }
        }
        teardown()
        return text.trimmingCharacters(in:.whitespacesAndNewlines)
    }

    func cancel() {
        isRecording = false; resolveFinish(); teardown()
        showStatus("已取消录音",seconds:2)
    }

    func submit(_ rawText: String, model: AppModel) {
        let fmt = DateFormatter(); fmt.locale = Locale(identifier:"en_US_POSIX"); fmt.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let quote = rawText.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator:"\n")
        let initial = "# 语音闪念\n\n> [!info] DeepSeek V4.1 Flash 正在后台整理中…\n\n> [!quote]- 原始语音记录\n\(quote)\n"
        guard let entry = model.saveVoiceNote(inFolder:"wandering-wondering",title:"语音闪念 \(fmt.string(from:Date()))",content:initial) else {
            showStatus("无法保存语音笔记",seconds:3); return
        }
        let config = model.aiConfig
        guard config.isReady else {
            let body = "# 语音闪念\n\n> [!warning] 未配置 DeepSeek API Key，已保留语音原文\n\n> [!quote]- 原始语音记录\n\(quote)\n"
            _ = model.saveVoiceNote(inFolder:"wandering-wondering",title:nil,content:body,updating:entry)
            showStatus("原文已保存，请先在设置中填写 API Key",seconds:4); return
        }
        showStatus("DeepSeek 正在后台整理…",busy:true,seconds:nil)
        var bg = UIBackgroundTaskIdentifier.invalid
        func endBG() { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }
        bg = UIApplication.shared.beginBackgroundTask(withName:"VoiceCaptureAI") { endBG() }
        let voiceSystem = model.prompt(for:.voiceCapture)
        Task {
            defer { endBG() }
            do {
                let res = try await AIService.complete(config:config,system:voiceSystem,user:rawText,temperature:AIScenario.voiceCapture.temperature)
                let (title, body, notes) = Self.parse(res,fallback:rawText)
                let noteBlock = notes.isEmpty ? "" : "\n\n> [!idea] 自动写注\n" + notes.components(separatedBy:"\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator:"\n")
                let final = "# \(title)\n\n\(body)\(noteBlock)\n\n> [!quote]- 原始语音记录\n\(quote)\n"
                let updated = model.saveVoiceNote(inFolder:"wandering-wondering",title:title,content:final,updating:entry) ?? entry
                showStatus("已整理：\(title)",entry:updated,seconds:6)
            } catch {
                let fail = "# 语音闪念\n\n> [!warning] 后台整理失败\n> \(error.localizedDescription)\n\n> [!quote]- 原始语音记录\n\(quote)\n"
                _ = model.saveVoiceNote(inFolder:"wandering-wondering",title:nil,content:fail,updating:entry)
                showStatus("原文已保存，整理失败",seconds:4)
            }
        }
    }

    func showStatus(_ text: String, entry: VaultEntry? = nil, busy: Bool = false, seconds: Double?) {
        dismissTask?.cancel()
        statusText = text; statusEntry = entry; statusBusy = busy
        guard let seconds else { return }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds:UInt64(seconds * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.clearStatus()
        }
    }

    func clearStatus() {
        dismissTask?.cancel(); dismissTask = nil
        statusText = nil; statusEntry = nil; statusBusy = false
    }

    private func resolveFinish() {
        guard let c = finishContinuation else { return }
        finishContinuation = nil; c.resume(returning:transcript)
    }

    private func teardown() {
        token = UUID(); timer?.invalidate(); timer = nil; startedAt = nil; audioLevel = 0
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus:0)
        request?.endAudio(); request = nil; task?.cancel(); task = nil
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }

    private static func parse(_ raw: String, fallback: String) -> (String, String, String) {
        let s = raw.replacingOccurrences(of:"\r\n",with:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
        var title = "", body = s, notes = ""
        if let br = s.range(of:"---BODY---") {
            title = s[..<br.lowerBound].components(separatedBy:"\n").first { $0.uppercased().contains("TITLE:") }?
                .replacingOccurrences(of:"TITLE:",with:"",options:.caseInsensitive).trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            let rest = String(s[br.upperBound...])
            if let nr = rest.range(of:"---NOTES---") ?? rest.range(of:"---FEEDBACK---") {
                body = String(rest[..<nr.lowerBound]).trimmingCharacters(in:.whitespacesAndNewlines)
                notes = String(rest[nr.upperBound...]).trimmingCharacters(in:.whitespacesAndNewlines)
            } else { body = rest.trimmingCharacters(in:.whitespacesAndNewlines) }
        }
        title = title.trimmingCharacters(in:CharacterSet(charactersIn:"《》\"'「」【】#* "))
        if title.isEmpty { title = String(fallback.prefix(16)).trimmingCharacters(in:.whitespacesAndNewlines) }
        return (title.isEmpty ? "语音闪念" : title, body.isEmpty ? fallback : body, notes)
    }
}

struct VoiceCaptureOverlay: View {
    @ObservedObject var model: AppModel
    @ObservedObject var services: IOSPlatformServices
    @Binding var compactColumn: NavigationSplitViewColumn
    @StateObject private var vc = VoiceCapture()
    @State private var pressing = false
    @State private var cancelling = false
    @State private var keyboardVisible = false

    var body: some View {
        ZStack(alignment:.bottom) {
            if vc.isRecording { Color.black.opacity(0.3).ignoresSafeArea().transition(.opacity) }
            VStack(spacing:12) {
                if vc.isRecording { recordingHUD }
                else if let text = vc.statusText { statusBar(text) }
                if (!services.readerStatusBarHidden && !keyboardVisible) || vc.isRecording { holdButton }
            }
            .padding(.horizontal,20).padding(.bottom,14)
        }
        .animation(ACMotion.gentle,value:vc.isRecording)
        .animation(ACMotion.gentle,value:cancelling)
        .animation(ACMotion.gentle,value:vc.statusText)
        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
    }

    private var recordingHUD: some View {
        let secs = max(0,Int(vc.duration))
        return VStack(spacing:10) {
            HStack {
                Text(cancelling ? "松手取消" : "正在聆听…").font(.system(size:13.5,weight:.semibold)).foregroundStyle(cancelling ? Color.red : Color.ink)
                Spacer()
                Text(String(format:"%d:%02d",secs / 60,secs % 60)).font(.system(size:13,weight:.medium,design:.monospaced)).foregroundStyle(.secondary)
            }
            HStack(spacing:5) {
                ForEach(0..<11,id:\.self) { i in
                    let w = max(0.25,1 - abs(CGFloat(i) - 5) / 5 * 0.7)
                    Capsule().fill(cancelling ? Color.red.opacity(0.75) : Color.acPink).frame(width:4,height:max(6,min(32,6 + vc.audioLevel * 30 * w)))
                }
            }.frame(height:32)
            Text(vc.transcript.isEmpty ? "说出你的想法，松手即交由 DeepSeek 整理…" : vc.transcript)
                .font(.editorial(15)).foregroundStyle(vc.transcript.isEmpty ? .secondary : Color.ink)
                .lineLimit(5).frame(maxWidth:.infinity,minHeight:42,alignment:.topLeading)
            Text(cancelling ? "松开手指即可放弃" : "↑ 上滑取消 · 松手发送").font(.system(size:12,weight:.medium)).foregroundStyle(cancelling ? Color.red : .secondary)
        }
        .padding(16).frame(maxWidth:420)
        .background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:20,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:20,style:.continuous).strokeBorder((cancelling ? Color.red : Color.acPink).opacity(0.38),lineWidth:1))
    }

    private var holdButton: some View {
        let active = vc.isRecording, bg: Color = active && cancelling ? .red : .acPink
        return HStack(spacing:10) {
            Image(systemName:active ? (cancelling ? "xmark" : "waveform") : "mic.fill").font(.system(size:22,weight:.semibold))
            Text(active ? (cancelling ? "松手 取消" : "松手 发送") : "按住 说话").font(.system(size:18,weight:.semibold))
        }
        .foregroundStyle(.white)
        .frame(width:active ? 252 : 224,height:active ? 68 : 64)
        .background(bg,in:Capsule())
        .shadow(color:bg.opacity(active ? 0.45 : 0.3),radius:active ? 18 : 10,y:6)
        .contentShape(Capsule())
        .gesture(DragGesture(minimumDistance:0).onChanged { v in
            if !pressing {
                pressing = true; cancelling = false
                UIImpactFeedbackGenerator(style:.medium).impactOccurred()
                vc.start()
            }
            guard vc.isRecording else { return }
            let hit = v.translation.height < -72
            if hit != cancelling { cancelling = hit; UIImpactFeedbackGenerator(style:.light).impactOccurred() }
        }.onEnded { _ in
            guard pressing else { return }
            pressing = false; let drop = cancelling; cancelling = false
            guard vc.isRecording else { return }
            if drop { vc.cancel(); return }
            let elapsed = vc.duration
            Task {
                let text = await vc.finish()
                if text.isEmpty { vc.showStatus(elapsed < 0.4 ? "按住时间太短" : "未识别到语音",seconds:2.5) }
                else { UINotificationFeedbackGenerator().notificationOccurred(.success); vc.submit(text,model:model) }
            }
        })
        .accessibilityIdentifier("voiceCaptureButton")
    }

    private func statusBar(_ text: String) -> some View {
        HStack(spacing:10) {
            if vc.statusBusy { ProgressView().controlSize(.small).tint(.acPink) }
            else { Image(systemName:vc.statusEntry != nil ? "checkmark.circle.fill" : "mic.circle.fill").foregroundStyle(Color.acPink) }
            Text(text).font(.system(size:13,weight:.medium)).foregroundStyle(Color.ink).lineLimit(2)
            Spacer(minLength:4)
            if let entry = vc.statusEntry {
                Button("查看") { model.open(entry,skipConfirmation:true); compactColumn = .detail; vc.clearStatus() }
                    .font(.system(size:13,weight:.semibold)).foregroundStyle(Color.acPink)
            } else if !vc.statusBusy {
                Button { vc.clearStatus() } label: { Image(systemName:"xmark").font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary) }
            }
        }
        .padding(.horizontal,14).padding(.vertical,10).frame(maxWidth:400)
        .background(.ultraThinMaterial,in:Capsule())
    }
}
