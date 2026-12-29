import AppIntents
import CoreGraphics
import CryptoKit
import EventKit
import Foundation
import ImageIO
import Vision

struct CapturedCalendarEvent: Sendable, Equatable {
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let location: String
    let notes: String
    let alarmMinutesBefore: Int?
}

enum CalendarCaptureError: LocalizedError {
    case unreadableImage
    case noTextDetected
    case missingAIKey
    case invalidAIResponse
    case noEventFound
    case calendarPermissionDenied
    case calendarUnavailable
    case calendarSaveFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableImage:
            return "无法读取图片内容。"
        case .noTextDetected:
            return "图片中未识别到有效文字。"
        case .missingAIKey:
            return "请先在 ACdian 设置中配置 DeepSeek 或 Gemini API Key。"
        case .invalidAIResponse:
            return "日程解析结果格式异常，请重试。"
        case .noEventFound:
            return "未在内容中识别到明确的日程或时间。"
        case .calendarPermissionDenied:
            return "未获得日历写入权限，请打开 ACdian「设置 → 通用 → 日历」或系统设置授权。"
        case .calendarUnavailable:
            return "当前设备没有可用的默认日历。"
        case .calendarSaveFailed(let detail):
            return "写入苹果日历失败：\(detail)"
        }
    }
}

enum CalendarCaptureEngine {
    private static let recentDedupeKey = "calendarCapture.recentFingerprints"
    private static let dedupeWindowSeconds: TimeInterval = 12

    static func calendarAuthorized() -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        return status == .writeOnly || status == .fullAccess
    }

    static func requestCalendarPermission() async -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .writeOnly || status == .fullAccess { return true }
        if status == .denied || status == .restricted { return false }
        let store = EKEventStore()
        return (try? await store.requestWriteOnlyAccessToEvents()) ?? false
    }

    static func captureAndSave(imageData: Data, now: Date = Date(), timeZone: TimeZone = .current) async throws -> String {
        let ocrText = try await extractText(from: imageData)
        return try await captureAndSave(text: ocrText, now: now, timeZone: timeZone)
    }

    static func captureAndSave(text: String, now: Date = Date(), timeZone: TimeZone = .current) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CalendarCaptureError.noTextDetected }
        let vaultRoot = resolveCloudVaultRoot()
        let events = try await parseEvents(from: trimmed, now: now, timeZone: timeZone, vaultRoot: vaultRoot)
        guard !events.isEmpty else { throw CalendarCaptureError.noEventFound }
        let saved = try await saveToCalendar(events, timeZone: timeZone)
        return formatSummary(saved, timeZone: timeZone)
    }

    private static func resolveCloudVaultRoot() -> URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: ShareClipConstants.cloudContainerID)?
            .appendingPathComponent("Documents", isDirectory: true)
    }

    static func extractText(from imageData: Data) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(imageData as CFData, nil) else {
                throw CalendarCaptureError.unreadableImage
            }
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 2200
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
                    ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw CalendarCaptureError.unreadableImage
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            if #available(iOS 16.0, macOS 13.0, *) {
                request.automaticallyDetectsLanguage = true
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])

            let observations = request.results ?? []
            struct LineBox {
                let text: String
                let midY: CGFloat
                let minX: CGFloat
            }
            let boxes: [LineBox] = observations.compactMap { obs in
                guard let top = obs.topCandidates(1).first else { return nil }
                let str = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !str.isEmpty else { return nil }
                return LineBox(text: str, midY: obs.boundingBox.midY, minX: obs.boundingBox.minX)
            }
            guard !boxes.isEmpty else { throw CalendarCaptureError.noTextDetected }

            let sortedByY = boxes.sorted { a, b in
                if abs(a.midY - b.midY) > 0.014 { return a.midY > b.midY }
                return a.minX < b.minX
            }
            var rows: [[LineBox]] = []
            for box in sortedByY {
                if var last = rows.last, let anchor = last.first, abs(anchor.midY - box.midY) <= 0.016 {
                    last.append(box)
                    rows[rows.count - 1] = last
                } else {
                    rows.append([box])
                }
            }
            let lines = rows.map { row in
                row.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: "  ")
            }
            let joined = lines.joined(separator: "\n")
            return joined.count > 6000 ? String(joined.prefix(6000)) : joined
        }.value
    }

    static func buildCalendarPrompt(now: Date, timeZone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = 2

        let dayFmt = DateFormatter()
        dayFmt.calendar = cal
        dayFmt.timeZone = timeZone
        dayFmt.locale = Locale(identifier: "en_US_POSIX")
        dayFmt.dateFormat = "yyyy-MM-dd"

        let nowFmt = DateFormatter()
        nowFmt.calendar = cal
        nowFmt.timeZone = timeZone
        nowFmt.locale = Locale(identifier: "en_US_POSIX")
        nowFmt.dateFormat = "yyyy-MM-dd HH:mm"

        let zhWeekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        func zhWeekday(_ d: Date) -> String {
            let idx = max(0, min(6, cal.component(.weekday, from: d) - 1))
            return zhWeekdays[idx]
        }

        let offsetSec = timeZone.secondsFromGMT(for: now)
        let sign = offsetSec >= 0 ? "+" : "-"
        let absSec = abs(offsetSec)
        let tzOffset = String(format: "%@%02d:%02d", sign, absSec / 3600, (absSec % 3600) / 60)

        var referenceRows: [String] = []
        let startOfToday = cal.startOfDay(for: now)
        let labels = [0: "今天", 1: "明天", 2: "后天"]
        for delta in 0..<14 {
            if let d = cal.date(byAdding: .day, value: delta, to: startOfToday) {
                let prefix = labels[delta].map { "\($0) " } ?? ""
                referenceRows.append("\(prefix)\(dayFmt.string(from: d)) \(zhWeekday(d))")
            }
        }
        let weekdayNum = cal.component(.weekday, from: startOfToday)
        let daysFromMonday = (weekdayNum + 5) % 7
        let thisMonday = cal.date(byAdding: .day, value: -daysFromMonday, to: startOfToday) ?? startOfToday
        let thisSunday = cal.date(byAdding: .day, value: 6, to: thisMonday) ?? startOfToday
        let nextMonday = cal.date(byAdding: .day, value: 7, to: thisMonday) ?? startOfToday
        let nextSunday = cal.date(byAdding: .day, value: 13, to: thisMonday) ?? startOfToday

        return """
        你是精准的日程提取器。请从输入的截图 OCR 文字或消息中提取所有需要加入日历的日程，仅输出严格合法的 JSON，绝不要输出 Markdown 代码块或任何解释。

        当前本地时间：\(nowFmt.string(from: now)) \(zhWeekday(now))（时区 \(timeZone.identifier)，偏移 \(tzOffset)）
        本周范围（周一至周日）：\(dayFmt.string(from: thisMonday)) ~ \(dayFmt.string(from: thisSunday))
        下周范围（周一至周日）：\(dayFmt.string(from: nextMonday)) ~ \(dayFmt.string(from: nextSunday))
        未来 14 天日期对照：
        \(referenceRows.joined(separator: " | "))

        输出 JSON 结构：
        {"events":[{"title":"简明清晰的日程标题","start":"YYYY-MM-DDTHH:mm:ss\(tzOffset)","end":"YYYY-MM-DDTHH:mm:ss\(tzOffset)","allDay":false,"location":"","notes":"","alarmMinutesBefore":15}]}

        规则：
        1. 严格参照上面的日期对照表和本周/下周范围计算相对日期（如“明天”“这周五”“下周三”）；若只写了月日且未写年份，默认取不早于今天的最近年份。
        2. 若有明确开始时间但未写结束时间，默认持续 60 分钟；若仅写了日期未写具体几点，设 allDay 为 true，start 为当天 00:00:00，end 为当天 23:59:59。
        3. 标题要简洁具体（可含核心主题、人名或公司），地点/会议链接填 location，其余关键背景/参会信息/验证码填 notes；无则填空字符串。
        4. alarmMinutesBefore 默认 15（全天日程填 0）。
        5. 一张图里有多个独立日程时全部放进 events 数组；如果完全没有日程或时间信息，返回 {"events":[]}。
        """
    }

    static func parseEvents(
        from text: String,
        now: Date = Date(),
        timeZone: TimeZone = .current,
        vaultRoot: URL? = nil
    ) async throws -> [CapturedCalendarEvent] {
        let defaults = UserDefaults.standard
        let deepseekKey = AIKeychain.load(vaultRoot: vaultRoot).trimmingCharacters(in: .whitespacesAndNewlines)
        let geminiKey = AIKeychain.load(named: "gemini-key", vaultRoot: vaultRoot).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !deepseekKey.isEmpty || !geminiKey.isEmpty else {
            throw CalendarCaptureError.missingAIKey
        }

        let systemPrompt = buildCalendarPrompt(now: now, timeZone: timeZone)
        let userPayload = "请从以下内容中提取日程：\n\n\(text)"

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
                rawOutput = try await AIService.complete(
                    config: config,
                    system: systemPrompt,
                    user: userPayload,
                    temperature: 0.1,
                    maxTokens: 700,
                    timeout: 25
                )
            } catch {
                lastError = error
            }
        }

        if rawOutput == nil, !geminiKey.isEmpty {
            let savedBase = defaults.string(forKey: "geminiBaseURL") ?? AIService.defaultGeminiBaseURL
            let savedModel = (defaults.string(forKey: "geminiModel") ?? AIService.defaultGeminiModel).trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = savedModel.lowercased()
            let fastModel = (savedModel.isEmpty || lower.contains("pro") || lower.contains("hydrogen")) ? AIService.defaultGeminiModel : savedModel
            do {
                rawOutput = try await AIService.completeGemini(
                    apiKey: geminiKey,
                    model: fastModel,
                    baseURL: savedBase,
                    system: systemPrompt,
                    user: userPayload,
                    temperature: 0.1,
                    maxTokens: 700,
                    timeout: 25
                )
            } catch {
                lastError = error
            }
        }

        guard let output = rawOutput else {
            if let lastError { throw lastError }
            throw CalendarCaptureError.invalidAIResponse
        }
        return try decodeEventsJSON(output, timeZone: timeZone)
    }

    static func decodeEventsJSON(_ raw: String, timeZone: TimeZone = .current) throws -> [CapturedCalendarEvent] {
        let cleaned = extractJSONPayload(raw)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            throw CalendarCaptureError.invalidAIResponse
        }

        let rawItems: [[String: Any]]
        if let dict = obj as? [String: Any] {
            if let arr = dict["events"] as? [[String: Any]] {
                rawItems = arr
            } else if dict["title"] != nil && dict["start"] != nil {
                rawItems = [dict]
            } else {
                rawItems = []
            }
        } else if let arr = obj as? [[String: Any]] {
            rawItems = arr
        } else {
            throw CalendarCaptureError.invalidAIResponse
        }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var result: [CapturedCalendarEvent] = []
        for item in rawItems {
            let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let startStr = (item["start"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsedStart = parseFlexibleDate(startStr, timeZone: timeZone) else { continue }
            let endStr = (item["end"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let parsedEnd = endStr.isEmpty ? nil : parseFlexibleDate(endStr, timeZone: timeZone)

            let explicitAllDay = (item["allDay"] as? Bool) ?? false
            let isAllDay = explicitAllDay || parsedStart.dateOnly

            let finalStart: Date
            let finalEnd: Date
            if isAllDay {
                finalStart = cal.startOfDay(for: parsedStart.date)
                let endDayStart = cal.startOfDay(for: parsedEnd?.date ?? parsedStart.date)
                let endBase = endDayStart >= finalStart ? endDayStart : finalStart
                finalEnd = cal.date(byAdding: DateComponents(day: 1, second: -1), to: endBase) ?? finalStart
            } else {
                finalStart = parsedStart.date
                if let pe = parsedEnd?.date, pe > finalStart {
                    finalEnd = pe
                } else {
                    finalEnd = finalStart.addingTimeInterval(3600)
                }
            }

            let location = (item["location"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let notes = (item["notes"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawAlarm: Int? = {
                if let n = item["alarmMinutesBefore"] as? Int { return n }
                if let d = item["alarmMinutesBefore"] as? Double { return Int(d) }
                return nil
            }()
            let alarm: Int? = isAllDay ? nil : ((rawAlarm ?? 15) > 0 ? (rawAlarm ?? 15) : nil)

            result.append(CapturedCalendarEvent(
                title: title,
                startDate: finalStart,
                endDate: finalEnd,
                isAllDay: isAllDay,
                location: location,
                notes: notes,
                alarmMinutesBefore: alarm
            ))
        }
        return result
    }

    private static func extractJSONPayload(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            if let nl = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: nl)...])
            }
            if let close = s.range(of: "```", options: .backwards) {
                s = String(s[..<close.lowerBound])
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let objStart = s.firstIndex(of: "{"), let objEnd = s.lastIndex(of: "}"), objStart < objEnd {
            if let arrStart = s.firstIndex(of: "["), arrStart < objStart,
               let arrEnd = s.lastIndex(of: "]"), arrEnd > objEnd {
                return String(s[arrStart...arrEnd])
            }
            return String(s[objStart...objEnd])
        }
        if let arrStart = s.firstIndex(of: "["), let arrEnd = s.lastIndex(of: "]"), arrStart < arrEnd {
            return String(s[arrStart...arrEnd])
        }
        return s
    }

    private static func parseFlexibleDate(_ raw: String, timeZone: TimeZone) -> (date: Date, dateOnly: Bool)? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: s) { return (d, false) }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return (d, false) }

        let formats: [(String, Bool)] = [
            ("yyyy-MM-dd'T'HH:mm:ss", false),
            ("yyyy-MM-dd'T'HH:mm", false),
            ("yyyy-MM-dd HH:mm:ss", false),
            ("yyyy-MM-dd HH:mm", false),
            ("yyyy/MM/dd HH:mm", false),
            ("yyyy-MM-dd", true),
            ("yyyy/MM/dd", true)
        ]
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone
        for (fmt, dateOnly) in formats {
            df.dateFormat = fmt
            if let d = df.date(from: s) {
                return (d, dateOnly)
            }
        }
        return nil
    }

    private static func fingerprint(for event: CapturedCalendarEvent) -> String {
        let raw = "\(event.title)|\(Int(event.startDate.timeIntervalSince1970))|\(Int(event.endDate.timeIntervalSince1970))|\(event.isAllDay)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func filterRecentDuplicates(_ events: [CapturedCalendarEvent], now: Date = Date()) -> [CapturedCalendarEvent] {
        let defaults = UserDefaults.standard
        let cutoff = now.timeIntervalSince1970 - dedupeWindowSeconds
        var stored = (defaults.dictionary(forKey: recentDedupeKey) as? [String: Double]) ?? [:]
        stored = stored.filter { $0.value >= cutoff }
        var fresh: [CapturedCalendarEvent] = []
        for ev in events {
            let fp = fingerprint(for: ev)
            if stored[fp] == nil {
                fresh.append(ev)
                stored[fp] = now.timeIntervalSince1970
            }
        }
        defaults.set(stored, forKey: recentDedupeKey)
        return fresh
    }

    static func saveToCalendar(_ events: [CapturedCalendarEvent], timeZone: TimeZone = .current) async throws -> [CapturedCalendarEvent] {
        let store = EKEventStore()
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .writeOnly, .fullAccess:
            break
        case .notDetermined:
            let granted = (try? await store.requestWriteOnlyAccessToEvents()) ?? false
            guard granted else { throw CalendarCaptureError.calendarPermissionDenied }
        case .denied, .restricted:
            throw CalendarCaptureError.calendarPermissionDenied
        @unknown default:
            let granted = (try? await store.requestWriteOnlyAccessToEvents()) ?? false
            guard granted else { throw CalendarCaptureError.calendarPermissionDenied }
        }

        guard let targetCalendar = store.defaultCalendarForNewEvents else {
            throw CalendarCaptureError.calendarUnavailable
        }

        let toWrite = filterRecentDuplicates(events)
        guard !toWrite.isEmpty else { return events }

        do {
            for item in toWrite {
                let ekEvent = EKEvent(eventStore: store)
                ekEvent.calendar = targetCalendar
                ekEvent.title = item.title
                ekEvent.startDate = item.startDate
                ekEvent.endDate = item.endDate
                ekEvent.isAllDay = item.isAllDay
                ekEvent.timeZone = timeZone
                if !item.location.isEmpty {
                    ekEvent.location = item.location
                }
                if !item.notes.isEmpty {
                    ekEvent.notes = item.notes
                }
                if let minutes = item.alarmMinutesBefore, minutes > 0, !item.isAllDay {
                    ekEvent.addAlarm(EKAlarm(relativeOffset: -Double(minutes * 60)))
                }
                try store.save(ekEvent, span: .thisEvent, commit: false)
            }
            try store.commit()
            return toWrite
        } catch {
            store.reset()
            throw CalendarCaptureError.calendarSaveFailed(error.localizedDescription)
        }
    }

    static func formatSummary(_ events: [CapturedCalendarEvent], timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let dateFmt = DateFormatter()
        dateFmt.calendar = cal
        dateFmt.timeZone = timeZone
        dateFmt.locale = Locale(identifier: "zh_CN")
        dateFmt.dateFormat = "M月d日 EEE"

        let timeFmt = DateFormatter()
        timeFmt.calendar = cal
        timeFmt.timeZone = timeZone
        timeFmt.locale = Locale(identifier: "en_US_POSIX")
        timeFmt.dateFormat = "HH:mm"

        func describe(_ ev: CapturedCalendarEvent) -> String {
            let day = dateFmt.string(from: ev.startDate)
            let when: String
            if ev.isAllDay {
                when = "\(day) 全天"
            } else {
                let s = timeFmt.string(from: ev.startDate)
                let e = timeFmt.string(from: ev.endDate)
                when = "\(day) \(s)–\(e)"
            }
            let loc = ev.location.isEmpty ? "" : " · \(ev.location)"
            return "\(ev.title)（\(when)\(loc)）"
        }

        if events.count == 1, let first = events.first {
            return "已加入日历：\(describe(first))"
        }
        let joined = events.prefix(3).map(describe).joined(separator: "；")
        let extra = events.count > 3 ? " 等 \(events.count) 条" : ""
        return "已加入 \(events.count) 条日程：\(joined)\(extra)"
    }
}

struct CreateCalendarFromImageIntent: AppIntent {
    static var title: LocalizedStringResource = "从图片创建日程"
    static var description = IntentDescription("识别截图或图片中的日程信息，自动写入苹果日历。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "图片", supportedTypeIdentifiers: ["public.image"])
    var image: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("从 \(\.$image) 创建苹果日历日程")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let summary = try await CalendarCaptureEngine.captureAndSave(imageData: image.data)
        return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
    }
}

struct CreateCalendarFromTextIntent: AppIntent {
    static var title: LocalizedStringResource = "从文字创建日程"
    static var description = IntentDescription("从文字或聊天记录提取日程并直接写入苹果日历。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "文字")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("从 \(\.$text) 创建苹果日历日程")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let summary = try await CalendarCaptureEngine.captureAndSave(text: text)
        return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
    }
}
