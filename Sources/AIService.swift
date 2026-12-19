import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#endif

enum AIKeychain {
    private static func localFileURL(named: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("ACdian", isDirectory: true).appendingPathComponent(named)
    }

    private static func cloudFileURL(named: String, vaultRoot: URL? = nil) -> URL? {
        if let root = vaultRoot,
           root.path.contains("Mobile Documents/iCloud~com~acdian~reader"),
           root.lastPathComponent == "Documents" {
            return root.deletingLastPathComponent()
                .appendingPathComponent("Config", isDirectory: true)
                .appendingPathComponent(named)
        }
        #if os(macOS)
        let container = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Mobile Documents/iCloud~com~acdian~reader", isDirectory: true)
        if FileManager.default.fileExists(atPath: container.path) {
            return container.appendingPathComponent("Config", isDirectory: true).appendingPathComponent(named)
        }
        #endif
        return nil
    }

    private static func readKey(at url: URL) -> String {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            let placeholder = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
            if fm.fileExists(atPath: placeholder.path) {
                try? fm.startDownloadingUbiquitousItem(at: url)
            }
            return ""
        }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func writeKey(_ trimmed: String, to url: URL) {
        let fm = FileManager.default
        if trimmed.isEmpty {
            try? fm.removeItem(at: url)
            return
        }
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let data = trimmed.data(using: .utf8) {
            try? data.write(to: url, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    static func load(named: String = "ai-key", vaultRoot: URL? = nil) -> String {
        let localURL = localFileURL(named: named)
        let local = readKey(at: localURL)
        if !local.isEmpty {
            if let cloud = cloudFileURL(named: named, vaultRoot: vaultRoot), !FileManager.default.fileExists(atPath: cloud.path) {
                writeKey(local, to: cloud)
            }
            return local
        }
        if let cloud = cloudFileURL(named: named, vaultRoot: vaultRoot) {
            let synced = readKey(at: cloud)
            if !synced.isEmpty {
                writeKey(synced, to: localURL)
                return synced
            }
        }
        return ""
    }

    static func save(_ value: String, named: String = "ai-key", vaultRoot: URL? = nil) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        writeKey(trimmed, to: localFileURL(named: named))
        if let cloud = cloudFileURL(named: named, vaultRoot: vaultRoot) {
            writeKey(trimmed, to: cloud)
        }
    }
}

struct AIConfig {
    static let defaultBaseURL = "https://api.deepseek.com"
    static let defaultModel = "deepseek-flash"
    static let defaultCommentPrompt = "直奔结论、极简高密度作答（默认控制在 80–150 字以内，除非问题明确要求展开）。第一句直接给核心结论，必要时配 2–3 条短要点；数学或科学公式统一用 $...$ 或 $$...$$ LaTeX 表达。严禁寒暄、铺垫、复述原问题与总结陈词。"

    var baseURL: String
    var model: String
    var apiKey: String

    var isReady: Bool { !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var authorTag: String {
        let lower = model.lowercased()
        if lower.contains("deepseek") { return "@deepseek" }
        if lower.contains("claude") { return "@claude" }
        if lower.contains("gemini") { return "@gemini" }
        if lower.contains("gpt") || lower.contains("o1") || lower.contains("o3") { return "@gpt" }
        let stem = lower.split(whereSeparator: { $0 == "/" || $0 == "-" || $0 == ":" }).first.map(String.init) ?? "ai"
        return "@" + (stem.isEmpty ? "ai" : stem)
    }

    var endpointURL: URL? {
        var clean = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { clean = Self.defaultBaseURL }
        while clean.hasSuffix("/") { clean.removeLast() }
        if clean.hasSuffix("/chat/completions") { return URL(string: clean) }
        if clean.hasSuffix("/v1") { return URL(string: clean + "/chat/completions") }
        return URL(string: clean + "/v1/chat/completions")
    }
}

enum AIServiceError: LocalizedError {
    case missingKey
    case invalidURL
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingKey: return "请先在左下角「设置」中填写 AI API Key。"
        case .invalidURL: return "AI Base URL 格式无效。"
        case .httpError(let code, let detail): return "AI 请求失败（HTTP \(code)）：\(detail)"
        case .emptyResponse: return "AI 未返回有效内容。"
        }
    }
}

enum AIScenario: String, CaseIterable, Identifiable, Codable {
    case comment
    case pageSummary
    case moduleOverview
    case voiceCapture
    case voiceTranscribe

    var id: String { rawValue }

    var title: String {
        switch self {
        case .comment: return "批注问答"
        case .pageSummary: return "页面摘要"
        case .moduleOverview: return "模块导览"
        case .voiceCapture: return "语音整理"
        case .voiceTranscribe: return "语音转写"
        }
    }

    var subtitle: String {
        switch self {
        case .comment: return "划词批注与文章上下文问答"
        case .pageSummary: return "单篇笔记核心主旨与要点提炼"
        case .moduleOverview: return "模块知识脉络与重点方向导览"
        case .voiceCapture: return "意图还原、ASR 纠错与自动写注"
        case .voiceTranscribe: return "原生音频转文字与口语清理"
        }
    }

    var temperature: Double {
        switch self {
        case .comment: return 0.35
        case .pageSummary: return 0.3
        case .moduleOverview: return 0.4
        case .voiceCapture: return 0.25
        case .voiceTranscribe: return 0.1
        }
    }

    var defaultPrompt: String {
        switch self {
        case .comment:
            return AIConfig.defaultCommentPrompt
        case .pageSummary:
            return "你是精炼的知识整理助手。请用中文输出高密度、结构清晰的内容提炼：先用一句话概括核心主旨，再用 3-6 条要点总结关键逻辑与结论。不要寒暄。"
        case .moduleOverview:
            return "你是个人知识库（Mind Palace）整理助手。请根据该模块下的文件清单与片段，用中文提炼一份安静、高密度的模块导览：1) 这个模块的核心主题与知识脉络（2-3 句）；2) 当前沉淀的 3-5 个重点方向；3) 近期关注点。不要寒暄。"
        case .voiceCapture:
            return """
            你是私人语音思考整理与自动写注助手。严格按以下标记输出，不要代码块或寒暄：
            TITLE: <6到18字精炼标题，无标点与斜杠>
            ---BODY---
            <1. 识别说话真实意图，结合上下文纠正语音转文字的同音/近音错字、中英混说拼写与专有名词错误；2. 去除口水话与重复，保留全部原意与观点，按逻辑清晰分段或列要点；3. 严禁编造说话人未提及的新观点>
            ---NOTES---
            <以无序列表输出 2-4 条自动写注：指出隐含假设或潜在盲点、补充关键概念或延伸追问，每条简明扼要>
            """
        case .voiceTranscribe:
            return "请将这段语音准确转写为干净的文字。要求：去除“呃、那个、就是、然后”等无意义口语词和重复口误，修正中英文混说与专有名词拼写，补全恰当标点，严格忠实原意，绝不扩写、绝不添加任何解释或前缀。"
        }
    }
}

enum AIService {
    static func complete(config: AIConfig, system: String, user: String, temperature: Double = 0.4) async throws -> String {
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIServiceError.missingKey }
        guard let url = config.endpointURL else { throw AIServiceError.invalidURL }
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String:Any] = [
            "model": model.isEmpty ? AIConfig.defaultModel : model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            "temperature": temperature
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(status, String(text.prefix(240)))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let choices = json["choices"] as? [[String:Any]],
              let message = choices.first?["message"] as? [String:Any],
              let rawContent = message["content"] as? String else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(status, String(raw.prefix(200)))
        }
        let cleaned = stripThinking(rawContent)
        guard !cleaned.isEmpty else { throw AIServiceError.emptyResponse }
        return cleaned
    }

    private static func stripThinking(_ text: String) -> String {
        var s = text
        if let regex = try? NSRegularExpression(pattern: "<think>[\\s\\S]*?</think>", options: [.caseInsensitive]) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        if let openRange = s.range(of: "<think>", options: .caseInsensitive) {
            s = String(s[..<openRange.lowerBound])
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let defaultGeminiBaseURL = "https://generativelanguage.googleapis.com"
    static let defaultGeminiModel = "gemini-3.8-flash"

    static func transcribeAudioWithGemini(
        apiKey: String,
        model: String = defaultGeminiModel,
        baseURL: String = defaultGeminiBaseURL,
        prompt: String? = nil,
        audioData: Data,
        mimeType: String = "audio/mp4"
    ) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIServiceError.missingKey }
        var cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanBase.isEmpty { cleanBase = defaultGeminiBaseURL }
        while cleanBase.hasSuffix("/") { cleanBase.removeLast() }
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetModel = cleanModel.isEmpty ? defaultGeminiModel : cleanModel
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
        guard let url = URL(string: "\(cleanBase)/v1beta/models/\(targetModel):generateContent?key=\(encodedKey)") else {
            throw AIServiceError.invalidURL
        }
        let instruction = (prompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? prompt!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "请将这段语音准确转写为干净的文字。要求：去除“呃、那个、就是、然后”等无意义口语词和重复口误，修正中英文混说与专有名词拼写，补全恰当标点，严格忠实原意，绝不扩写、绝不添加任何解释或前缀。"
        let body: [String:Any] = [
            "contents": [[
                "parts": [
                    ["text": instruction],
                    ["inline_data": ["mime_type": mimeType, "data": audioData.base64EncodedString()]]
                ]
            ]],
            "generationConfig": ["temperature": 0.1]
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(status, String(text.prefix(240)))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let candidates = json["candidates"] as? [[String:Any]],
              let content = candidates.first?["content"] as? [String:Any],
              let parts = content["parts"] as? [[String:Any]] else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(status, String(raw.prefix(200)))
        }
        let joined = parts.compactMap { $0["text"] as? String }.joined()
        let cleaned = stripThinking(joined)
        guard !cleaned.isEmpty else { throw AIServiceError.emptyResponse }
        return cleaned
    }

    static func pingGemini(apiKey: String, model: String = defaultGeminiModel, baseURL: String = defaultGeminiBaseURL) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIServiceError.missingKey }
        var cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanBase.isEmpty { cleanBase = defaultGeminiBaseURL }
        while cleanBase.hasSuffix("/") { cleanBase.removeLast() }
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetModel = cleanModel.isEmpty ? defaultGeminiModel : cleanModel
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
        guard let url = URL(string: "\(cleanBase)/v1beta/models/\(targetModel):generateContent?key=\(encodedKey)") else {
            throw AIServiceError.invalidURL
        }
        let body: [String:Any] = [
            "contents": [["parts": [["text": "Reply with OK."]]]]
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(status, String(text.prefix(200)))
        }
        return "OK"
    }
}

enum AIProviderKind: String, CaseIterable, Identifiable {
    case deepseek
    case gemini

    var id: String { rawValue }

    var name: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .gemini: return "Gemini"
        }
    }

    var presets: [String] {
        switch self {
        case .deepseek: return ["deepseek-flash", "deepseek-chat", "deepseek-reasoner"]
        case .gemini: return ["gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-4-hydrogen"]
        }
    }

    var scenarios: [AIScenario] {
        switch self {
        case .deepseek: return [.comment, .pageSummary, .moduleOverview, .voiceCapture]
        case .gemini: return [.voiceTranscribe]
        }
    }
}

private struct GeminiStarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let cx = rect.midX, cy = rect.midY
        var p = Path()
        p.move(to: CGPoint(x: cx, y: rect.minY + h * 0.04))
        p.addCurve(
            to: CGPoint(x: rect.maxX - w * 0.04, y: cy),
            control1: CGPoint(x: cx, y: rect.minY + h * 0.37),
            control2: CGPoint(x: rect.minX + w * 0.63, y: cy)
        )
        p.addCurve(
            to: CGPoint(x: cx, y: rect.maxY - h * 0.04),
            control1: CGPoint(x: rect.minX + w * 0.63, y: cy),
            control2: CGPoint(x: cx, y: rect.minY + h * 0.63)
        )
        p.addCurve(
            to: CGPoint(x: rect.minX + w * 0.04, y: cy),
            control1: CGPoint(x: cx, y: rect.minY + h * 0.63),
            control2: CGPoint(x: rect.minX + w * 0.37, y: cy)
        )
        p.addCurve(
            to: CGPoint(x: cx, y: rect.minY + h * 0.04),
            control1: CGPoint(x: rect.minX + w * 0.37, y: cy),
            control2: CGPoint(x: cx, y: rect.minY + h * 0.37)
        )
        p.closeSubpath()
        return p
    }
}

private struct DeepSeekWhaleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24, sy = rect.height / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var p = Path()
        p.move(to: pt(2.2, 14.2))
        p.addCurve(to: pt(9.2, 5.6), control1: pt(2.0, 9.2), control2: pt(4.8, 5.6))
        p.addCurve(to: pt(17.4, 11.4), control1: pt(13.2, 5.6), control2: pt(15.2, 9.0))
        p.addCurve(to: pt(21.6, 7.2), control1: pt(19.0, 10.6), control2: pt(20.6, 8.6))
        p.addCurve(to: pt(20.4, 12.6), control1: pt(22.2, 9.2), control2: pt(21.6, 11.2))
        p.addCurve(to: pt(22.4, 15.2), control1: pt(21.5, 13.0), control2: pt(22.4, 14.0))
        p.addCurve(to: pt(17.6, 15.0), control1: pt(21.0, 15.8), control2: pt(19.2, 15.6))
        p.addCurve(to: pt(9.6, 19.2), control1: pt(15.4, 17.6), control2: pt(12.8, 19.2))
        p.addCurve(to: pt(2.2, 14.2), control1: pt(5.4, 19.2), control2: pt(2.4, 17.2))
        p.closeSubpath()
        return p
    }
}

struct AIProviderLogo: View {
    let provider: AIProviderKind
    var size: CGFloat = 20

    var body: some View {
        Group {
            switch provider {
            case .deepseek:
                ZStack {
                    DeepSeekWhaleShape()
                        .fill(Color(red: 0.36, green: 0.50, blue: 0.98))
                    Circle()
                        .fill(Color.canvas)
                        .frame(width: size * 0.13, height: size * 0.13)
                        .offset(x: -size * 0.21, y: -size * 0.02)
                }
            case .gemini:
                GeminiStarShape()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.38, green: 0.62, blue: 0.98),
                                Color(red: 0.66, green: 0.52, blue: 0.94)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        }
        .frame(width: size, height: size)
    }
}

#if os(macOS)
struct AISummaryOverlay: View {
    @EnvironmentObject var model: AppModel
    @State private var copied = false

    var body: some View {
        PaletteOverlay(width:620,onClose:{ model.dismissAISummary() }) {
            HStack(spacing:10) {
                Image(systemName:"sparkles").font(.system(size:14,weight:.medium)).foregroundStyle(model.accentColor)
                Text(model.aiSummaryTitle ?? "")
                    .font(.system(size:15,weight:.semibold,design:.serif))
                    .lineLimit(1)
                Spacer()
                if !model.aiSummaryBody.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.aiSummaryBody,forType:.string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline:.now() + 1.5) { copied = false }
                    } label: {
                        Image(systemName:copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size:12,weight:.semibold))
                            .foregroundStyle(copied ? model.accentColor : .secondary)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width:28,height:24)
                            .background(Color.wash,in:Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button { model.dismissAISummary() } label: {
                    Image(systemName:"xmark").font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
                        .frame(width:24,height:24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal,18).frame(height:50)

            Rectangle().fill(Color.faint).frame(height:1)

            BookScrollView(accent:model.accentColor,inset:12,trailing:4) {
                VStack(alignment:.leading,spacing:12) {
                    if model.aiSummaryLoading {
                        HStack {
                            Spacer()
                            Image(systemName:"sparkles")
                                .font(.system(size:22,weight:.light))
                                .foregroundStyle(model.accentColor)
                                .symbolEffect(.pulse)
                                .padding(.vertical,28)
                            Spacer()
                        }
                    } else if let error = model.aiSummaryError {
                        Text(error).font(.system(size:13)).foregroundStyle(model.accentColor).textSelection(.enabled)
                    } else if let attributed = try? AttributedString(markdown:model.aiSummaryBody,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) {
                        Text(attributed)
                            .font(.system(size:14))
                            .lineSpacing(6)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    } else {
                        Text(model.aiSummaryBody)
                            .font(.system(size:14))
                            .lineSpacing(6)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
                .padding(20)
            }
            .frame(maxHeight:460)
            .fixedSize(horizontal:false,vertical:true)
        }
    }
}
#endif
