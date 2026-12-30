import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum AIKeychain {
    private static let cacheLock = NSLock()
    private static var memoryCache: [String: String] = [:]

    private static func cacheKey(named: String, vaultRoot: URL?) -> String {
        named + "|" + (vaultRoot?.path ?? "")
    }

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

    private static func readKeyRecord(at url: URL, coordinated: Bool) -> (text: String, modified: Date)? {
        let fm = FileManager.default
        let placeholder = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
        if !fm.fileExists(atPath: url.path) {
            if fm.fileExists(atPath: placeholder.path) {
                try? fm.startDownloadingUbiquitousItem(at: url)
            }
            return nil
        }
        if coordinated {
            var coordError: NSError?
            var result: (String, Date)?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordError) { actual in
                guard let data = try? Data(contentsOf: actual),
                      let text = String(data: data, encoding: .utf8) else { return }
                let mtime = (try? actual.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                result = (text.trimmingCharacters(in: .whitespacesAndNewlines), mtime)
            }
            return result
        }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else { return nil }
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), mtime)
    }

    private static func writeKey(_ trimmed: String, to url: URL, coordinated: Bool) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let data = Data(trimmed.utf8)
        if coordinated {
            var coordError: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { target in
                try? data.write(to: target, options: .atomic)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            }
            return
        }
        try? data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func invalidateCache() {
        cacheLock.lock()
        memoryCache.removeAll()
        cacheLock.unlock()
    }

    static func load(named: String = "ai-key", vaultRoot: URL? = nil) -> String {
        let key = cacheKey(named: named, vaultRoot: vaultRoot)
        cacheLock.lock()
        if let hit = memoryCache[key] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let localURL = localFileURL(named: named)
        let localRec = readKeyRecord(at: localURL, coordinated: false)
        let cloudURL = cloudFileURL(named: named, vaultRoot: vaultRoot)
        let cloudRec = cloudURL.flatMap { readKeyRecord(at: $0, coordinated: true) }

        let resolved: String
        if let local = localRec, let cloud = cloudRec {
            if cloud.modified > local.modified {
                if cloud.text != local.text {
                    writeKey(cloud.text, to: localURL, coordinated: false)
                }
                resolved = cloud.text
            } else if local.modified > cloud.modified {
                if local.text != cloud.text, let cloudURL {
                    writeKey(local.text, to: cloudURL, coordinated: true)
                }
                resolved = local.text
            } else {
                resolved = local.text.isEmpty ? cloud.text : local.text
            }
        } else if let local = localRec {
            if !local.text.isEmpty, let cloudURL {
                let placeholder = cloudURL.deletingLastPathComponent().appendingPathComponent("." + cloudURL.lastPathComponent + ".icloud")
                if !FileManager.default.fileExists(atPath: placeholder.path) {
                    writeKey(local.text, to: cloudURL, coordinated: true)
                }
            }
            resolved = local.text
        } else if let cloud = cloudRec {
            writeKey(cloud.text, to: localURL, coordinated: false)
            resolved = cloud.text
        } else {
            resolved = ""
        }

        let cloudPlaceholderExists: Bool = {
            guard let cloudURL else { return false }
            let placeholder = cloudURL.deletingLastPathComponent().appendingPathComponent("." + cloudURL.lastPathComponent + ".icloud")
            return FileManager.default.fileExists(atPath: placeholder.path)
        }()
        if !cloudPlaceholderExists && !(resolved.isEmpty && cloudURL != nil) {
            cacheLock.lock()
            memoryCache[key] = resolved
            cacheLock.unlock()
        }
        return resolved
    }

    static func save(_ value: String, named: String = "ai-key", vaultRoot: URL? = nil) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        writeKey(trimmed, to: localFileURL(named: named), coordinated: false)
        if let cloud = cloudFileURL(named: named, vaultRoot: vaultRoot) {
            writeKey(trimmed, to: cloud, coordinated: true)
        }
        let prefix = named + "|"
        let key = cacheKey(named: named, vaultRoot: vaultRoot)
        cacheLock.lock()
        for existing in memoryCache.keys where existing.hasPrefix(prefix) {
            memoryCache.removeValue(forKey: existing)
        }
        memoryCache[key] = trimmed
        cacheLock.unlock()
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
        let full: String
        if clean.hasSuffix("/chat/completions") { full = clean }
        else if clean.hasSuffix("/v1") { full = clean + "/chat/completions" }
        else { full = clean + "/v1/chat/completions" }
        guard let url = URL(string: full),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

enum AIServiceError: LocalizedError {
    case missingKey
    case invalidURL
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingKey: return "请先在设置中填写 API Key。"
        case .invalidURL: return "AI Base URL 格式无效。"
        case .httpError(let code, let detail): return "AI 请求失败（HTTP \(code)）：\(detail)"
        case .emptyResponse: return "AI 未返回有效内容。"
        }
    }
}

enum AIScenario: String, CaseIterable, Identifiable, Codable {
    case comment
    case pageSummary
    case shareTLDR
    case moduleOverview
    case voiceCapture
    case voiceTranscribe

    var id: String { rawValue }

    var title: String {
        switch self {
        case .comment: return "批注问答"
        case .pageSummary: return "页面摘要"
        case .shareTLDR: return "分享速览"
        case .moduleOverview: return "模块导览"
        case .voiceCapture: return "语音整理"
        case .voiceTranscribe: return "语音转写"
        }
    }

    var subtitle: String {
        switch self {
        case .comment: return "划词批注与文章上下文问答"
        case .pageSummary: return "单篇笔记核心主旨与要点提炼"
        case .shareTLDR: return "微信与分享内容的极简顶部 TL;DR"
        case .moduleOverview: return "模块知识脉络与重点方向导览"
        case .voiceCapture: return "意图还原、ASR 纠错与自动写注"
        case .voiceTranscribe: return "原生音频转文字与口语清理"
        }
    }

    var temperature: Double {
        switch self {
        case .comment: return 0.35
        case .pageSummary: return 0.3
        case .shareTLDR: return 0.2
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
        case .shareTLDR:
            return """
            你是高密度 TL;DR 提炼器。既要抓核心问题，也要讲清关键过程与因果机制，严禁写成长篇大论或空洞口号：
            1. 第一行：**核心问题与结论**：1 句话（≤ 45 字）点明文章在回答什么核心问题及最终判断，禁止「本文介绍了」「作者认为」等套话。
            2. 下方 3–4 条要点（`- ` 开头，每条 35–55 字）：按「动因/前提 → 关键机制或演变过程 → 结果/转折」写清中间是怎么发生或如何推导的，保留具体关键事实或数据，不要只丢结论词。
            3. 总字数严格控制在 180–260 字（英文 110–170 词）；绝不寒暄、不加标题或代码块。跟随原文语言输出。
            """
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
    static func complete(
        config: AIConfig,
        system: String,
        user: String,
        temperature: Double = 0.4,
        maxTokens: Int? = nil,
        timeout: TimeInterval = 60
    ) async throws -> String {
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIServiceError.missingKey }
        guard let url = config.endpointURL else { throw AIServiceError.invalidURL }
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: [String:Any] = [
            "model": model.isEmpty ? AIConfig.defaultModel : model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            "temperature": temperature
        ]
        if let maxTokens, maxTokens > 0 {
            body["max_tokens"] = maxTokens
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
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
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any],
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

    private static func geminiEndpointURL(baseURL: String, model: String) -> URL? {
        var cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanBase.isEmpty { cleanBase = defaultGeminiBaseURL }
        while cleanBase.hasSuffix("/") { cleanBase.removeLast() }
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetModel = cleanModel.isEmpty ? defaultGeminiModel : cleanModel
        guard let encodedModel = targetModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(cleanBase)/v1beta/models/\(encodedModel):generateContent"),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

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
        guard let url = geminiEndpointURL(baseURL: baseURL, model: model) else {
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
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(status, String(text.prefix(240)))
        }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any],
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

    static func completeGemini(
        apiKey: String,
        model: String = defaultGeminiModel,
        baseURL: String = defaultGeminiBaseURL,
        system: String,
        user: String,
        temperature: Double = 0.2,
        maxTokens: Int? = nil,
        timeout: TimeInterval = 35
    ) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIServiceError.missingKey }
        guard let url = geminiEndpointURL(baseURL: baseURL, model: model) else {
            throw AIServiceError.invalidURL
        }
        var genConfig: [String:Any] = ["temperature": temperature]
        if let maxTokens, maxTokens > 0 {
            genConfig["maxOutputTokens"] = maxTokens
        }
        let body: [String:Any] = [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": [["parts": [["text": user]]]],
            "generationConfig": genConfig
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(status, String(text.prefix(240)))
        }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any],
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

    static func lightweightTLDR(
        vaultRoot: URL?,
        customPrompt: String? = nil,
        title: String,
        body: String
    ) async throws -> String? {
        let compacted = compactTextForTLDR(body)
        guard compacted.count >= 40 else { return nil }
        let defaults = UserDefaults.standard
        let resolvedPrompt: String = {
            if let custom = customPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return custom
            }
            if let saved = defaults.string(forKey: "aiPrompt.\(AIScenario.shareTLDR.rawValue)")?.trimmingCharacters(in: .whitespacesAndNewlines),
               !saved.isEmpty {
                return saved
            }
            return AIScenario.shareTLDR.defaultPrompt
        }()
        let userPayload = title.isEmpty ? compacted : "标题：\(title)\n\n正文：\n\(compacted)"
        let deepseekKey = AIKeychain.load(vaultRoot: vaultRoot).trimmingCharacters(in: .whitespacesAndNewlines)
        let geminiKey = AIKeychain.load(named: "gemini-key", vaultRoot: vaultRoot).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !deepseekKey.isEmpty || !geminiKey.isEmpty else { return nil }

        var rawOutput: String?
        var lastError: Error?

        if !deepseekKey.isEmpty {
            let savedBase = defaults.string(forKey: "aiBaseURL") ?? AIConfig.defaultBaseURL
            let savedModel = (defaults.string(forKey: "aiModel") ?? AIConfig.defaultModel).trimmingCharacters(in: .whitespacesAndNewlines)
            let fastModel: String
            if savedModel.isEmpty || savedModel.lowercased().contains("reasoner") || savedModel.lowercased().contains("r1") {
                fastModel = "deepseek-chat"
            } else {
                fastModel = savedModel
            }
            let config = AIConfig(baseURL: savedBase, model: fastModel, apiKey: deepseekKey)
            do {
                rawOutput = try await complete(
                    config: config,
                    system: resolvedPrompt,
                    user: userPayload,
                    temperature: AIScenario.shareTLDR.temperature,
                    maxTokens: 520,
                    timeout: 30
                )
            } catch {
                lastError = error
            }
        }
        if rawOutput == nil, !geminiKey.isEmpty {
            let savedBase = defaults.string(forKey: "geminiBaseURL") ?? defaultGeminiBaseURL
            let savedModel = (defaults.string(forKey: "geminiModel") ?? defaultGeminiModel).trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = savedModel.lowercased()
            let fastModel = (savedModel.isEmpty || lower.contains("pro") || lower.contains("hydrogen")) ? defaultGeminiModel : savedModel
            do {
                rawOutput = try await completeGemini(
                    apiKey: geminiKey,
                    model: fastModel,
                    baseURL: savedBase,
                    system: resolvedPrompt,
                    user: userPayload,
                    temperature: AIScenario.shareTLDR.temperature,
                    maxTokens: 520,
                    timeout: 30
                )
            } catch {
                lastError = error
            }
        }
        guard let output = rawOutput else {
            if let lastError { throw lastError }
            return nil
        }
        let formatted = sanitizeTLDROutput(output)
        return formatted.isEmpty ? nil : formatted
    }

    static func compactTextForTLDR(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        if let regex = try? NSRegularExpression(pattern: #"!\[\[[^\]]+\]\]"#) {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        if let regex = try? NSRegularExpression(pattern: #"!\[[^\]]*\]\([^\)]+\)"#) {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        if let regex = try? NSRegularExpression(pattern: #"\n{3,}"#) {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n\n")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count <= 8500 { return text }
        let head = String(text.prefix(6200))
        let tail = String(text.suffix(2200))
        return head + "\n\n…\n\n" + tail
    }

    static func sanitizeTLDROutput(_ raw: String) -> String {
        var s = stripThinking(raw)
        if s.hasPrefix("```") {
            var lines = s.components(separatedBy: "\n")
            if !lines.isEmpty { lines.removeFirst() }
            if let last = lines.last, last.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                lines.removeLast()
            }
            s = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var lines = s.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        lines = lines.map { line in
            if line.hasPrefix(">") {
                return line.dropFirst().trimmingCharacters(in: .whitespaces)
            }
            return line
        }.filter { line in
            let low = line.lowercased()
            return !low.hasPrefix("[!tldr]") && !low.hasPrefix("[!abstract]") && low != "tl;dr" && low != "tldr" && low != "tl;dr:"
        }
        if lines.count > 10 {
            lines = Array(lines.prefix(10))
        }
        return lines.joined(separator: "\n")
    }

    static func pingGemini(apiKey: String, model: String = defaultGeminiModel, baseURL: String = defaultGeminiBaseURL) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIServiceError.missingKey }
        guard let url = geminiEndpointURL(baseURL: baseURL, model: model) else {
            throw AIServiceError.invalidURL
        }
        let body: [String:Any] = [
            "contents": [["parts": [["text": "Reply with OK."]]]]
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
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
        let sx = rect.width / 24, sy = rect.height / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var p = Path()
        p.move(to: pt(20.616, 10.835))
        p.addCurve(to: pt(16.166, 7.834), control1: pt(18.955, 10.128), control2: pt(17.444, 9.109))
        p.addCurve(to: pt(12.488, 1.382), control1: pt(14.386, 6.05), control2: pt(13.116, 3.822))
        p.addCurve(to: pt(12, 1.003), control1: pt(12.432, 1.16), control2: pt(12.23, 1.003))
        p.addCurve(to: pt(11.513, 1.382), control1: pt(11.771, 1.003), control2: pt(11.569, 1.16))
        p.addCurve(to: pt(7.834, 7.834), control1: pt(10.884, 3.822), control2: pt(9.613, 6.05))
        p.addCurve(to: pt(3.384, 10.835), control1: pt(6.556, 9.109), control2: pt(5.045, 10.128))
        p.addCurve(to: pt(1.382, 11.513), control1: pt(2.734, 11.115), control2: pt(2.066, 11.34))
        p.addCurve(to: pt(1, 12.001), control1: pt(1.158, 11.568), control2: pt(1, 11.77))
        p.addCurve(to: pt(1.382, 12.488), control1: pt(1, 12.231), control2: pt(1.158, 12.433))
        p.addCurve(to: pt(3.384, 13.165), control1: pt(2.066, 12.66), control2: pt(2.732, 12.885))
        p.addCurve(to: pt(7.834, 16.166), control1: pt(5.045, 13.872), control2: pt(6.556, 14.891))
        p.addCurve(to: pt(11.513, 22.619), control1: pt(9.614, 17.95), control2: pt(10.885, 20.178))
        p.addCurve(to: pt(12, 23.001), control1: pt(11.568, 22.843), control2: pt(11.77, 23.001))
        p.addCurve(to: pt(12.488, 22.619), control1: pt(12.231, 23.001), control2: pt(12.433, 22.843))
        p.addCurve(to: pt(13.165, 20.616), control1: pt(12.66, 21.934), control2: pt(12.885, 21.268))
        p.addCurve(to: pt(16.166, 16.166), control1: pt(13.872, 18.955), control2: pt(14.891, 17.444))
        p.addCurve(to: pt(22.619, 12.488), control1: pt(17.95, 14.386), control2: pt(20.178, 13.116))
        p.addCurve(to: pt(22.998, 12), control1: pt(22.841, 12.432), control2: pt(22.998, 12.23))
        p.addCurve(to: pt(22.619, 11.513), control1: pt(22.998, 11.771), control2: pt(22.841, 11.569))
        p.addCurve(to: pt(20.616, 10.835), control1: pt(21.934, 11.341), control2: pt(21.265, 11.114))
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
        p.move(to: pt(23.748, 4.482))
        p.addCurve(to: pt(23.236, 4.716), control1: pt(23.494, 4.358), control2: pt(23.384, 4.595))
        p.addCurve(to: pt(23.099, 4.852), control1: pt(23.185, 4.755), control2: pt(23.142, 4.806))
        p.addCurve(to: pt(21.726, 5.478), control1: pt(22.727, 5.249), control2: pt(22.293, 5.509))
        p.addCurve(to: pt(19.563, 6.326), control1: pt(20.897, 5.432), control2: pt(20.189, 5.692))
        p.addCurve(to: pt(18.316, 4.778), control1: pt(19.43, 5.544), control2: pt(18.988, 5.078))
        p.addCurve(to: pt(17.361, 4.128), control1: pt(17.964, 4.622), control2: pt(17.608, 4.467))
        p.addCurve(to: pt(17.056, 3.354), control1: pt(17.189, 3.887), control2: pt(17.142, 3.618))
        p.addCurve(to: pt(16.763, 3.004), control1: pt(17.001, 3.194), control2: pt(16.946, 3.031))
        p.addCurve(to: pt(16.407, 3.28), control1: pt(16.563, 2.973), control2: pt(16.485, 3.14))
        p.addCurve(to: pt(15.985, 5.12), control1: pt(16.094, 3.852), control2: pt(15.973, 4.482))
        p.addCurve(to: pt(17.823, 8.513), control1: pt(16.012, 6.556), control2: pt(16.618, 7.7))
        p.addCurve(to: pt(17.952, 8.836), control1: pt(17.96, 8.606), control2: pt(17.995, 8.7))
        p.addCurve(to: pt(17.686, 9.669), control1: pt(17.87, 9.116), control2: pt(17.772, 9.388))
        p.addCurve(to: pt(17.357, 9.809), control1: pt(17.631, 9.848), control2: pt(17.549, 9.886))
        p.addCurve(to: pt(15.621, 8.629), control1: pt(16.708, 9.53), control2: pt(16.119, 9.13))
        p.addCurve(to: pt(13.024, 6.171), control1: pt(14.764, 7.801), control2: pt(13.99, 6.887))
        p.addCurve(to: pt(12.335, 5.7), control1: pt(12.8, 6.006), control2: pt(12.57, 5.849))
        p.addCurve(to: pt(12.723, 3.864), control1: pt(11.35, 4.743), control2: pt(12.465, 3.957))
        p.addCurve(to: pt(11.944, 3.436), control1: pt(12.993, 3.766), control2: pt(12.816, 3.432))
        p.addCurve(to: pt(9.257, 4.12), control1: pt(11.072, 3.44), control2: pt(10.274, 3.731))
        p.addCurve(to: pt(8.792, 4.257), control1: pt(9.106, 4.178), control2: pt(8.95, 4.224))
        p.addCurve(to: pt(5.909, 4.155), control1: pt(7.842, 4.078), control2: pt(6.87, 4.044))
        p.addCurve(to: pt(1.412, 6.778), control1: pt(4.024, 4.365), control2: pt(2.519, 5.257))
        p.addCurve(to: pt(0.152, 12.85), control1: pt(0.082, 8.606), control2: pt(-0.231, 10.684))
        p.addCurve(to: pt(3.512, 18.503), control1: pt(0.555, 15.134), control2: pt(1.721, 17.025))
        p.addCurve(to: pt(9.95, 20.643), control1: pt(5.37, 20.036), control2: pt(7.509, 20.787))
        p.addCurve(to: pt(14.944, 18.783), control1: pt(11.432, 20.558), control2: pt(13.083, 20.359))
        p.addCurve(to: pt(16.724, 19.18), control1: pt(15.414, 19.017), control2: pt(15.906, 19.11))
        p.addCurve(to: pt(18.429, 19.052), control1: pt(17.354, 19.239), control2: pt(17.96, 19.15))
        p.addCurve(to: pt(18.848, 18.091), control1: pt(19.164, 18.896), control2: pt(19.113, 18.215))
        p.addCurve(to: pt(16.735, 17.165), control1: pt(16.693, 17.087), control2: pt(17.166, 17.496))
        p.addCurve(to: pt(20.127, 10.162), control1: pt(17.831, 15.869), control2: pt(19.481, 14.523))
        p.addCurve(to: pt(20.127, 9.317), control1: pt(20.177, 9.815), control2: pt(20.134, 9.597))
        p.addCurve(to: pt(20.357, 9.061), control1: pt(20.123, 9.147), control2: pt(20.162, 9.08))
        p.addCurve(to: pt(21.902, 8.586), control1: pt(20.898, 9.005), control2: pt(21.423, 8.844))
        p.addCurve(to: pt(23.995, 5.069), control1: pt(23.298, 7.823), control2: pt(23.862, 6.571))
        p.addCurve(to: pt(23.748, 4.481), control1: pt(24.015, 4.839), control2: pt(23.991, 4.602))
        p.closeSubpath()
        p.move(to: pt(11.581, 18))
        p.addCurve(to: pt(8.061, 15.84), control1: pt(9.492, 16.358), control2: pt(8.479, 15.817))
        p.addCurve(to: pt(7.826, 16.603), control1: pt(7.669, 15.864), control2: pt(7.74, 16.311))
        p.addCurve(to: pt(8.197, 17.342), control1: pt(7.916, 16.891), control2: pt(8.033, 17.089))
        p.addCurve(to: pt(8.084, 17.945), control1: pt(8.311, 17.509), control2: pt(8.389, 17.758))
        p.addCurve(to: pt(6.187, 17.778), control1: pt(7.411, 18.361), control2: pt(6.242, 17.805))
        p.addCurve(to: pt(2.886, 14.471), control1: pt(4.826, 16.976), control2: pt(3.687, 15.918))
        p.addCurve(to: pt(1.588, 9.989), control1: pt(2.112, 13.078), control2: pt(1.662, 11.584))
        p.addCurve(to: pt(2.065, 9.397), control1: pt(1.568, 9.603), control2: pt(1.681, 9.467))
        p.addCurve(to: pt(3.594, 9.358), control1: pt(2.569, 9.301), control2: pt(3.086, 9.287))
        p.addCurve(to: pt(9.062, 12.132), control1: pt(5.726, 9.67), control2: pt(7.54, 10.623))
        p.addCurve(to: pt(11.264, 15.023), control1: pt(9.93, 12.992), control2: pt(10.587, 14.019))
        p.addCurve(to: pt(13.744, 17.937), control1: pt(11.984, 16.089), control2: pt(12.758, 17.105))
        p.addCurve(to: pt(14.635, 18.614), control1: pt(14.092, 18.229), control2: pt(14.369, 18.451))
        p.addCurve(to: pt(11.581, 18), control1: pt(13.833, 18.704), control2: pt(12.495, 18.724))
        p.closeSubpath()
        p.move(to: pt(12.581, 11.56))
        p.addCurve(to: pt(12.713, 11.307), control1: pt(12.581, 11.459), control2: pt(12.63, 11.365))
        p.addCurve(to: pt(12.996, 11.273), control1: pt(12.796, 11.25), control2: pt(12.902, 11.237))
        p.addCurve(to: pt(13.196, 11.561), control1: pt(13.117, 11.316), control2: pt(13.198, 11.432))
        p.addCurve(to: pt(13.105, 11.779), control1: pt(13.196, 11.643), control2: pt(13.164, 11.722))
        p.addCurve(to: pt(12.886, 11.868), control1: pt(13.047, 11.837), control2: pt(12.968, 11.869))
        p.addCurve(to: pt(12.669, 11.778), control1: pt(12.805, 11.868), control2: pt(12.726, 11.836))
        p.addCurve(to: pt(12.582, 11.56), control1: pt(12.612, 11.72), control2: pt(12.581, 11.641))
        p.closeSubpath()
        p.move(to: pt(15.691, 13.156))
        p.addCurve(to: pt(15.101, 13.316), control1: pt(15.491, 13.237), control2: pt(15.292, 13.307))
        p.addCurve(to: pt(14.303, 13.062), control1: pt(14.814, 13.326), control2: pt(14.532, 13.236))
        p.addCurve(to: pt(13.751, 12.304), control1: pt(14.029, 12.832), control2: pt(13.833, 12.704))
        p.addCurve(to: pt(13.767, 11.716), control1: pt(13.723, 12.109), control2: pt(13.728, 11.91))
        p.addCurve(to: pt(13.528, 10.989), control1: pt(13.837, 11.389), control2: pt(13.759, 11.179))
        p.addCurve(to: pt(12.84, 10.79), control1: pt(13.341, 10.833), control2: pt(13.102, 10.79))
        p.addCurve(to: pt(12.586, 10.712), control1: pt(12.75, 10.785), control2: pt(12.663, 10.758))
        p.addCurve(to: pt(12.472, 10.354), control1: pt(12.476, 10.658), control2: pt(12.386, 10.522))
        p.addCurve(to: pt(12.664, 10.144), control1: pt(12.5, 10.3), control2: pt(12.632, 10.168))
        p.addCurve(to: pt(13.81, 10.16), control1: pt(13.02, 9.942), control2: pt(13.431, 10.008))
        p.addCurve(to: pt(14.811, 10.942), control1: pt(14.162, 10.304), control2: pt(14.428, 10.568))
        p.addCurve(to: pt(15.496, 11.856), control1: pt(15.202, 11.393), control2: pt(15.273, 11.518))
        p.addCurve(to: pt(15.941, 12.704), control1: pt(15.672, 12.121), control2: pt(15.832, 12.393))
        p.addCurve(to: pt(15.691, 13.156), control1: pt(16.008, 12.899), control2: pt(15.922, 13.058))
        p.closeSubpath()
        return p
    }
}

struct AIProviderLogo: View {
    let provider: AIProviderKind
    var size: CGFloat = 20

    var body: some View {
        let radius = round(size * 0.28)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(provider == .deepseek ? ACPalette.mineralIndigo.opacity(0.11) : Color.acPink.opacity(0.11))
            switch provider {
            case .deepseek:
                DeepSeekWhaleShape()
                    .fill(ACPalette.mineralIndigo)
                    .padding(size * 0.17)
            case .gemini:
                GeminiStarShape()
                    .fill(Color.acPink)
                    .padding(size * 0.17)
            }
        }
        .frame(width: size, height: size)
    }
}

struct AISummaryOverlay: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var copied = false

    var body: some View {
        let rawTitle = model.aiSummaryTitle?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let displayTitle = rawTitle.isEmpty ? model.localized("页面摘要") : rawTitle
        #if os(macOS)
        PaletteOverlay(width:620,showPaperclip:false,onClose:{ model.dismissAISummary() }) {
            HStack(alignment:.center,spacing:10) {
                Image(systemName:"sparkles")
                    .font(.system(size:12.5,weight:.semibold))
                    .foregroundStyle(Color.acPink)
                Text(displayTitle)
                    .font(.editorial(16,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Spacer()
                if !model.aiSummaryBody.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.aiSummaryBody,forType:.string)
                        withAnimation(ACPaperMotion.stampPress) { copied = true }
                        DispatchQueue.main.asyncAfter(deadline:.now() + 1.5) {
                            withAnimation(ACMotion.gentle) { copied = false }
                        }
                    } label: {
                        Group {
                            if copied {
                                ACBrushCheckView(size:13,animated:true)
                            } else {
                                Image(systemName:"doc.on.doc")
                                    .font(.system(size:11,weight:.semibold))
                                    .foregroundStyle(Color.ink.opacity(0.68))
                            }
                        }
                        .frame(width:28,height:28)
                        .background(Circle().fill(Color.ink.opacity(0.055)))
                        .contentShape(Circle())
                    }
                    .buttonStyle(ACStampPressStyle(depth:1.5))
                    .help(model.localized(copied ? "已复制" : "复制"))
                    .accessibilityLabel(model.localized(copied ? "已复制" : "复制"))
                }
                Button { model.dismissAISummary() } label: {
                    Image(systemName:"xmark")
                        .font(.system(size:10.5,weight:.semibold))
                        .foregroundStyle(Color.ink.opacity(0.68))
                        .frame(width:28,height:28)
                        .background(Circle().fill(Color.ink.opacity(0.055)))
                        .contentShape(Circle())
                }
                .buttonStyle(ACStampPressStyle(depth:1.5))
                .help(model.localized("收起"))
            }
            .padding(.horizontal,20)
            .padding(.vertical,14)

            Rectangle()
                .fill(Color.ink.opacity(0.08))
                .frame(height:0.8)

            BookScrollView(accent:Color.acPink,inset:12,trailing:4) {
                VStack(alignment:.leading,spacing:12) {
                    if model.aiSummaryLoading {
                        ACSpriteLoopView(kind:.eye,height:112,fps:6.0)
                            .frame(maxWidth:.infinity)
                            .padding(.vertical,24)
                    } else if let error = model.aiSummaryError {
                        let errShape = RoundedRectangle(cornerRadius:10,style:.continuous)
                        Text(error)
                            .font(.system(size:13,weight:.medium))
                            .foregroundStyle(Color.acPink)
                            .textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .padding(.horizontal,14)
                            .padding(.vertical,11)
                            .background(Color.acPink.opacity(0.07),in:errShape)
                            .overlay(errShape.strokeBorder(Color.acPink.opacity(0.18),lineWidth:0.8))
                    } else if let attributed = try? AttributedString(markdown:ACSummaryMarkdown.sanitize(model.aiSummaryBody),options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) {
                        Text(attributed)
                            .font(.editorial(14.5))
                            .lineSpacing(6.5)
                            .foregroundStyle(Color.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    } else {
                        Text(model.aiSummaryBody)
                            .font(.editorial(14.5))
                            .lineSpacing(6.5)
                            .foregroundStyle(Color.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
                .padding(22)
            }
            .frame(maxHeight:460)
            .fixedSize(horizontal:false,vertical:true)
        }
        #else
        GeometryReader { geo in
            let cardWidth = min(560, max(240, geo.size.width - 28))
            let maxCardHeight = min(540, max(120, geo.size.height - 32))
            let cardShape = RoundedRectangle(cornerRadius:16,style:.continuous)
            ZStack {
                Color.black.opacity(colorScheme == .dark ? 0.44 : 0.22)
                    .ignoresSafeArea()
                    .onTapGesture { model.dismissAISummary() }

                VStack(alignment:.leading,spacing:0) {
                    HStack(alignment:.center,spacing:10) {
                        Image(systemName:"sparkles")
                            .font(.system(size:13,weight:.semibold))
                            .foregroundStyle(Color.acPink)
                        Text(displayTitle)
                            .font(.editorial(16,weight:.semibold))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                        Spacer(minLength:4)
                        if !model.aiSummaryBody.isEmpty {
                            Button {
                                UIPasteboard.general.string = model.aiSummaryBody
                                withAnimation(ACPaperMotion.stampPress) { copied = true }
                                DispatchQueue.main.asyncAfter(deadline:.now() + 1.5) {
                                    withAnimation(ACMotion.gentle) { copied = false }
                                }
                            } label: {
                                Group {
                                    if copied {
                                        ACBrushCheckView(size:13,animated:true)
                                    } else {
                                        Image(systemName:"doc.on.doc")
                                            .font(.system(size:11,weight:.semibold))
                                            .foregroundStyle(Color.ink.opacity(0.68))
                                    }
                                }
                                .frame(width:28,height:28)
                                .background(Circle().fill(Color.ink.opacity(0.06)))
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                            }
                            .padding(-8)
                            .buttonStyle(ACStampPressStyle(depth:1.5))
                            .accessibilityLabel(model.localized(copied ? "已复制" : "复制"))
                        }
                        Button { model.dismissAISummary() } label: {
                            Image(systemName:"xmark")
                                .font(.system(size:11,weight:.semibold))
                                .foregroundStyle(Color.ink.opacity(0.68))
                                .frame(width:28,height:28)
                                .background(Circle().fill(Color.ink.opacity(0.06)))
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .padding(-8)
                        .buttonStyle(ACStampPressStyle(depth:1.5))
                        .keyboardShortcut(.escape,modifiers:[])
                        .accessibilityLabel(model.localized("收起"))
                    }
                    .padding(.horizontal,18)
                    .padding(.top,14)
                    .padding(.bottom,12)
                    .onAppear {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
                    }

                    Rectangle()
                        .fill(Color.ink.opacity(0.08))
                        .frame(height:0.8)

                    ViewThatFits(in:.vertical) {
                        iosSummaryContent
                        ScrollView(.vertical,showsIndicators:true) {
                            iosSummaryContent
                        }
                    }
                    .frame(maxHeight:max(140, maxCardHeight - 62))
                }
                .frame(width:cardWidth)
                .background(ACPalette.surfaceCard)
                .clipShape(cardShape)
                .overlay(cardShape.strokeBorder(Color.ink.opacity(0.10),lineWidth:0.85))
                .shadow(color:.black.opacity(colorScheme == .dark ? 0.36 : 0.14),radius:26,x:0,y:10)
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        #endif
    }

    #if !os(macOS)
    private var iosSummaryContent: some View {
        VStack(alignment:.leading,spacing:12) {
            if model.aiSummaryLoading {
                ACSpriteLoopView(kind:.eye,height:108,fps:6.0)
                    .frame(maxWidth:.infinity)
                    .padding(.vertical,24)
            } else if let error = model.aiSummaryError {
                let errShape = RoundedRectangle(cornerRadius:10,style:.continuous)
                Text(error)
                    .font(.system(size:13.5,weight:.medium))
                    .foregroundStyle(Color.acPink)
                    .textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.horizontal,14)
                    .padding(.vertical,11)
                    .background(Color.acPink.opacity(0.07),in:errShape)
                    .overlay(errShape.strokeBorder(Color.acPink.opacity(0.18),lineWidth:0.8))
            } else if let attributed = try? AttributedString(markdown:ACSummaryMarkdown.sanitize(model.aiSummaryBody),options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) {
                Text(attributed)
                    .font(.editorial(15))
                    .lineSpacing(6.5)
                    .foregroundStyle(Color.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading)
            } else {
                Text(model.aiSummaryBody)
                    .font(.editorial(15))
                    .lineSpacing(6.5)
                    .foregroundStyle(Color.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
        }
        .padding(20)
    }
    #endif
}

enum ACSummaryMarkdown {
    static func sanitize(_ raw: String) -> String {
        raw.components(separatedBy: "\n").map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("#") else { return line }
            let stripped = trimmed.drop { $0 == "#" }
            guard let first = stripped.first, first == " " || first == "\t" else { return line }
            let text = stripped.trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? "" : "**\(text)**"
        }.joined(separator: "\n")
    }
}
