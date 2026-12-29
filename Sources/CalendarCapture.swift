import AppIntents
import CoreGraphics
import CryptoKit
import EventKit
import Foundation
import ImageIO
import MapKit
import Vision

struct CapturedRecurrence: Sendable, Equatable {
    enum Frequency: String, Sendable {
        case daily
        case weekly
        case monthly
        case yearly

        var ekValue: EKRecurrenceFrequency {
            switch self {
            case .daily: return .daily
            case .weekly: return .weekly
            case .monthly: return .monthly
            case .yearly: return .yearly
            }
        }
    }

    let frequency: Frequency
    let interval: Int
    let count: Int?
    let untilDate: Date?
}

struct CapturedCalendarEvent: Sendable, Equatable {
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let timeZoneIdentifier: String?
    let calendarName: String
    let location: String
    let locationQuery: String
    let urlString: String
    let notes: String
    let alarmMinutes: [Int]
    let isFree: Bool
    let recurrence: CapturedRecurrence?
}

struct SavedCalendarResult: Sendable {
    let event: CapturedCalendarEvent
    let resolvedCalendarName: String
    let resolvedLocation: String
    let hasMapPin: Bool
    let skippedDuplicate: Bool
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
            return "未获得日历权限，请打开 ACdian「设置 → 通用 → 日历」或系统设置授权。"
        case .calendarUnavailable:
            return "当前设备没有可用的默认日历。"
        case .calendarSaveFailed(let detail):
            return "写入苹果日历失败：\(detail)"
        }
    }
}

enum CalendarCaptureEngine {
    private static let recentDedupeKey = "calendarCapture.recentFingerprints"
    private static let dedupeWindowSeconds: TimeInterval = 30

    static func calendarAuthorized() -> Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    static func calendarWritable() -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        return status == .fullAccess || status == .writeOnly
    }

    static func requestCalendarPermission() async -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .fullAccess { return true }
        if status == .denied || status == .restricted { return false }
        let store = EKEventStore()
        if let granted = try? await store.requestFullAccessToEvents(), granted {
            return true
        }
        return EKEventStore.authorizationStatus(for: .event) == .writeOnly
    }

    static func captureAndSave(imageData: Data, now: Date = Date(), timeZone: TimeZone = .current) async throws -> String {
        let ocrText = try await extractText(from: imageData)
        return try await captureAndSave(text: ocrText, now: now, timeZone: timeZone)
    }

    static func captureAndSave(text: String, now: Date = Date(), timeZone: TimeZone = .current) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CalendarCaptureError.noTextDetected }

        let store = EKEventStore()
        try await ensureCalendarAccess(store: store)

        let writableCalendars = fetchWritableCalendars(store: store)
        let defaultName = store.defaultCalendarForNewEvents?.title ?? ""
        let calendarNames = writableCalendars.map(\.title)

        let vaultRoot = resolveCloudVaultRoot()
        let events = try await parseEvents(
            from: trimmed,
            now: now,
            timeZone: timeZone,
            availableCalendars: calendarNames,
            defaultCalendarName: defaultName,
            vaultRoot: vaultRoot
        )
        guard !events.isEmpty else { throw CalendarCaptureError.noEventFound }
        let saved = try await saveToCalendar(events, store: store, writableCalendars: writableCalendars, timeZone: timeZone)
        return formatSummary(saved, timeZone: timeZone)
    }

    private static func resolveCloudVaultRoot() -> URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: ShareClipConstants.cloudContainerID)?
            .appendingPathComponent("Documents", isDirectory: true)
    }

    private static func ensureCalendarAccess(store: EKEventStore) async throws {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess:
            return
        case .writeOnly:
            _ = try? await store.requestFullAccessToEvents()
            return
        case .notDetermined:
            if let granted = try? await store.requestFullAccessToEvents(), granted {
                return
            }
            if let writeGranted = try? await store.requestWriteOnlyAccessToEvents(), writeGranted {
                return
            }
            throw CalendarCaptureError.calendarPermissionDenied
        case .denied, .restricted:
            throw CalendarCaptureError.calendarPermissionDenied
        @unknown default:
            let granted = (try? await store.requestFullAccessToEvents()) ?? false
            guard granted else { throw CalendarCaptureError.calendarPermissionDenied }
        }
    }

    private static func fetchWritableCalendars(store: EKEventStore) -> [EKCalendar] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        return store.calendars(for: .event).filter { $0.allowsContentModifications }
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

    static func buildCalendarPrompt(
        now: Date,
        timeZone: TimeZone,
        availableCalendars: [String],
        defaultCalendarName: String
    ) -> String {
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

        let uniqueCals = Array(NSOrderedSet(array: availableCalendars.filter { !$0.isEmpty })) as? [String] ?? []
        let calendarLine: String
        if !uniqueCals.isEmpty {
            let defSuffix = defaultCalendarName.isEmpty ? "" : "（默认：\(defaultCalendarName)）"
            calendarLine = "用户苹果日历现有分组：\(uniqueCals.joined(separator: "、"))\(defSuffix)"
        } else {
            calendarLine = "用户苹果日历现有分组：使用默认日历（calendar 字段留空字符串）"
        }

        return """
        你是苹果日历（Apple Calendar）结构化日程提取专家。核心原则：信息严格拆进各自原生字段，重点一眼可见，严禁把所有信息糊成一团。仅输出严格合法的 JSON，绝不要输出 Markdown 代码块或任何解释。

        当前本地时间：\(nowFmt.string(from: now)) \(zhWeekday(now))（时区 \(timeZone.identifier)，偏移 \(tzOffset)）
        本周范围（周一至周日）：\(dayFmt.string(from: thisMonday)) ~ \(dayFmt.string(from: thisSunday))
        下周范围（周一至周日）：\(dayFmt.string(from: nextMonday)) ~ \(dayFmt.string(from: nextSunday))
        未来 14 天日期对照：
        \(referenceRows.joined(separator: " | "))
        \(calendarLine)

        输出 JSON 结构：
        {"events":[{"title":"极简核心事件名（≤18字，只写做什么/和谁/航班号）","calendar":"精确匹配现有日历分组名，无匹配填空字符串","start":"YYYY-MM-DDTHH:mm:ss\(tzOffset)","end":"YYYY-MM-DDTHH:mm:ss\(tzOffset)","allDay":false,"timeZone":"\(timeZone.identifier)","location":"完整地点（城市/大厦/楼层/房间号或线上平台名，无则空字符串）","locationQuery":"仅线下实体地点填适合 Apple Maps 检索的地标或街道地址，线上会议或无地点填空字符串","url":"完整的 http/https 会议链接或活动网址，无则空字符串","summary":"1句核心议题/目的（≤30字，无补充信息则留空）","people":"参会人/联系人（逗号分隔，无则空字符串）","meetingCode":"会议号/密码/取票码/订单号/座位号（无则空字符串）","actionItems":"需提前准备或注意事项（简短1行，无则空字符串）","alarms":[15],"availability":"busy","recurrence":null}]}

        字段拆分铁律：
        1. title 必须短而有重点（≤18字，如「高德产品一面」「Q4 复盘会」「CA1831 北京→上海」），严禁把时间、日期、长地址或网址塞进 title。
        2. 时间：严格参照日期对照表和本周/下周范围计算相对日期；仅写月日默认取不早于今天的最近年份；明确跨时区时换算准确偏移并填 timeZone。有开始无结束默认 60 分钟；仅日期无时间设 allDay:true（00:00:00 ~ 23:59:59）。
        3. calendar：只能从「用户苹果日历现有分组」中精确选一个最匹配的分组名，严禁编造；不确定填空字符串。
        4. location & locationQuery：线下地点完整保留大厦/楼层/房间号进 location，把适合地图定位的地标/街道填进 locationQuery；线上会议 location 填平台名（如「腾讯会议」「飞书会议」），locationQuery 留空。
        5. url：有链接务必单独拆进 url，不要混在 title 或 summary 里。
        6. summary / people / meetingCode / actionItems：严格按字段拆干净，严禁照抄整段原始 OCR，严禁重复 title、时间、location、url 中已有的信息；哪项没有就直接填空字符串。
        7. alarms：航班/高铁/重要面试/线下重要活动用 [60, 15]，普通日程用 [15]，全天日程用 []。
        8. availability：正式会议/出行/约会填 "busy"，参考/休假/待定填 "free"。
        9. recurrence：非重复填 null；明确重复填 {"frequency":"daily|weekly|monthly|yearly","interval":1,"count":null,"until":null}。
        10. 一张图有多个独立日程时全部放进 events；完全没有日程信息返回 {"events":[]}。
        """
    }

    static func parseEvents(
        from text: String,
        now: Date = Date(),
        timeZone: TimeZone = .current,
        availableCalendars: [String] = [],
        defaultCalendarName: String = "",
        vaultRoot: URL? = nil
    ) async throws -> [CapturedCalendarEvent] {
        let defaults = UserDefaults.standard
        let deepseekKey = AIKeychain.load(vaultRoot: vaultRoot).trimmingCharacters(in: .whitespacesAndNewlines)
        let geminiKey = AIKeychain.load(named: "gemini-key", vaultRoot: vaultRoot).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !deepseekKey.isEmpty || !geminiKey.isEmpty else {
            throw CalendarCaptureError.missingAIKey
        }

        let systemPrompt = buildCalendarPrompt(
            now: now,
            timeZone: timeZone,
            availableCalendars: availableCalendars,
            defaultCalendarName: defaultCalendarName
        )
        let userPayload = "请从以下内容中提取苹果日历日程与结构化字段：\n\n\(text)"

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
                    maxTokens: 900,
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
                    maxTokens: 900,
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

        var result: [CapturedCalendarEvent] = []
        for item in rawItems {
            let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }

            let tzID = (item["timeZone"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let eventTZ = (!tzID.isEmpty ? TimeZone(identifier: tzID) : nil) ?? timeZone
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = eventTZ

            let startStr = (item["start"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsedStart = parseFlexibleDate(startStr, timeZone: eventTZ) else { continue }
            let endStr = (item["end"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let parsedEnd = endStr.isEmpty ? nil : parseFlexibleDate(endStr, timeZone: eventTZ)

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

            let calendarName = (item["calendar"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let location = (item["location"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let locationQuery = (item["locationQuery"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let urlString = sanitizeURLString(item["url"] as? String ?? "")
            let notes = buildStructuredNotes(from: item)
            let availabilityStr = (item["availability"] as? String ?? "busy").lowercased()
            let isFree = availabilityStr == "free"

            let alarms: [Int]
            if isAllDay {
                alarms = []
            } else if let arr = item["alarms"] as? [Any] {
                let parsed = arr.compactMap { v -> Int? in
                    if let n = v as? Int { return n }
                    if let d = v as? Double { return Int(d) }
                    return nil
                }.filter { $0 > 0 && $0 <= 10080 }
                alarms = Array(Set(parsed)).sorted(by: >)
            } else if let single = item["alarmMinutesBefore"] as? Int, single > 0 {
                alarms = [single]
            } else {
                alarms = [15]
            }

            let recurrence = decodeRecurrence(item["recurrence"] as? [String: Any], timeZone: eventTZ)

            result.append(CapturedCalendarEvent(
                title: title,
                startDate: finalStart,
                endDate: finalEnd,
                isAllDay: isAllDay,
                timeZoneIdentifier: tzID.isEmpty ? nil : eventTZ.identifier,
                calendarName: calendarName,
                location: location,
                locationQuery: locationQuery,
                urlString: urlString,
                notes: notes,
                alarmMinutes: alarms,
                isFree: isFree,
                recurrence: recurrence
            ))
        }
        return result
    }

    private static func buildStructuredNotes(from item: [String: Any]) -> String {
        let fieldOrder: [(String, String)] = [
            ("summary", "重点"),
            ("people", "人物"),
            ("meetingCode", "凭证"),
            ("actionItems", "准备")
        ]
        var lines: [String] = []
        for (key, label) in fieldOrder {
            if let raw = item[key] as? String {
                let clean = raw
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " / ")
                if !clean.isEmpty {
                    lines.append("\(label)：\(clean)")
                }
            }
        }
        if lines.isEmpty, let legacy = item["notes"] as? String {
            let trimmed = legacy.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                lines.append(trimmed)
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func decodeRecurrence(_ dict: [String: Any]?, timeZone: TimeZone) -> CapturedRecurrence? {
        guard let dict,
              let freqRaw = (dict["frequency"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let freq = CapturedRecurrence.Frequency(rawValue: freqRaw) else {
            return nil
        }
        let interval = max(1, (dict["interval"] as? Int) ?? Int((dict["interval"] as? Double) ?? 1))
        let count: Int? = {
            if let n = dict["count"] as? Int, n > 0 { return n }
            if let d = dict["count"] as? Double, d > 0 { return Int(d) }
            return nil
        }()
        let untilDate: Date? = {
            guard let u = dict["until"] as? String, !u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return parseFlexibleDate(u, timeZone: timeZone)?.date
        }()
        return CapturedRecurrence(frequency: freq, interval: interval, count: count, untilDate: untilDate)
    }

    private static func sanitizeURLString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return ""
        }
        return url.absoluteString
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

    private static func isOnlinePlatformLocation(_ loc: String) -> Bool {
        let lower = loc.lowercased()
        let markers = ["zoom", "teams", "腾讯会议", "飞书", "钉钉", "google meet", "webex", "线上", "online", "远程", "视频会议", "http://", "https://"]
        return markers.contains { lower.contains($0) }
    }

    private static func resolveStructuredLocation(displayLocation: String, query: String) async -> EKStructuredLocation? {
        let primaryQuery = !query.isEmpty ? query : (isOnlinePlatformLocation(displayLocation) ? "" : displayLocation)
        let trimmedQuery = primaryQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedQuery.count >= 2 else { return nil }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmedQuery
        request.resultTypes = [.pointOfInterest, .address]

        let search = MKLocalSearch(request: request)
        let mapItem: MKMapItem? = await withTaskGroup(of: MKMapItem?.self) { group in
            group.addTask {
                let response = try? await search.start()
                return response?.mapItems.first
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                search.cancel()
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let mapItem else { return nil }
        let structured = EKStructuredLocation(mapItem: mapItem)
        if !displayLocation.isEmpty {
            structured.title = displayLocation
        }
        return structured
    }

    private static func resolveTargetCalendar(
        named: String,
        writableCalendars: [EKCalendar],
        defaultCalendar: EKCalendar
    ) -> EKCalendar {
        let needle = named.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty, !writableCalendars.isEmpty else { return defaultCalendar }
        if let exact = writableCalendars.first(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == needle }) {
            return exact
        }
        if let partial = writableCalendars.first(where: {
            let t = $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return t.contains(needle) || needle.contains(t)
        }) {
            return partial
        }
        return defaultCalendar
    }

    private static func normalizeForCompare(_ text: String) -> String {
        let folded = text.lowercased()
        let allowed = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || ($0.value >= 0x4E00 && $0.value <= 0x9FFF) }
        return String(String.UnicodeScalarView(allowed))
    }

    private static func diceSimilarity(_ a: String, _ b: String) -> Double {
        if a.isEmpty || b.isEmpty { return 0 }
        if a == b { return 1 }
        let ca = Array(a), cb = Array(b)
        if ca.count < 2 || cb.count < 2 {
            return a.contains(b) || b.contains(a) ? 0.8 : 0
        }
        var bigramsA: [String: Int] = [:]
        for i in 0..<(ca.count - 1) {
            let g = String([ca[i], ca[i + 1]])
            bigramsA[g, default: 0] += 1
        }
        var overlap = 0
        for i in 0..<(cb.count - 1) {
            let g = String([cb[i], cb[i + 1]])
            if let count = bigramsA[g], count > 0 {
                overlap += 1
                bigramsA[g] = count - 1
            }
        }
        return Double(2 * overlap) / Double((ca.count - 1) + (cb.count - 1))
    }

    private static func extractLongDigitCodes(from text: String) -> Set<String> {
        let collapsed = text.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "")
        guard let regex = try? NSRegularExpression(pattern: "\\d{8,12}") else { return [] }
        let ns = collapsed as NSString
        let matches = regex.matches(in: collapsed, range: NSRange(location: 0, length: ns.length))
        return Set(matches.map { ns.substring(with: $0.range) })
    }

    private static func normalizedURLKey(_ raw: String) -> String {
        guard !raw.isEmpty, let url = URL(string: raw), let host = url.host?.lowercased() else { return "" }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        return host + "/" + path
    }

    private static func isDuplicateOfExisting(_ candidate: CapturedCalendarEvent, existing: EKEvent, timeZone: TimeZone) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone

        if candidate.isAllDay || existing.isAllDay {
            guard candidate.isAllDay == existing.isAllDay,
                  let exStart = existing.startDate,
                  cal.isDate(candidate.startDate, inSameDayAs: exStart) else {
                return false
            }
        } else {
            guard let exStart = existing.startDate, let exEnd = existing.endDate else { return false }
            let startDiff = abs(candidate.startDate.timeIntervalSince(exStart))
            let endDiff = abs(candidate.endDate.timeIntervalSince(exEnd))
            guard startDiff <= 900 && endDiff <= 1800 else { return false }
        }

        let candURL = normalizedURLKey(candidate.urlString)
        let exURL = normalizedURLKey(existing.url?.absoluteString ?? "")
        if !candURL.isEmpty && candURL == exURL {
            return true
        }

        let candCodes = extractLongDigitCodes(from: candidate.notes + " " + candidate.location)
        if !candCodes.isEmpty {
            let exCodes = extractLongDigitCodes(from: (existing.notes ?? "") + " " + (existing.location ?? ""))
            if !candCodes.isDisjoint(with: exCodes) {
                return true
            }
        }

        let nt1 = normalizeForCompare(candidate.title)
        let nt2 = normalizeForCompare(existing.title ?? "")
        if nt1.isEmpty || nt2.isEmpty { return false }
        if nt1 == nt2 { return true }
        let shorter = min(nt1.count, nt2.count)
        if shorter >= 3 && (nt1.contains(nt2) || nt2.contains(nt1)) { return true }
        return diceSimilarity(nt1, nt2) >= 0.55
    }

    private static func findExistingDuplicate(
        for candidate: CapturedCalendarEvent,
        store: EKEventStore,
        timeZone: TimeZone
    ) -> EKEvent? {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        let queryStart = candidate.startDate.addingTimeInterval(-3600)
        let queryEnd = max(candidate.endDate, candidate.startDate).addingTimeInterval(3600)
        let predicate = store.predicateForEvents(withStart: queryStart, end: queryEnd, calendars: nil)
        let existing = store.events(matching: predicate)
        return existing.first { isDuplicateOfExisting(candidate, existing: $0, timeZone: timeZone) }
    }

    private static func fingerprint(for event: CapturedCalendarEvent) -> String {
        let raw = "\(normalizeForCompare(event.title))|\(Int(event.startDate.timeIntervalSince1970))|\(Int(event.endDate.timeIntervalSince1970))|\(event.isAllDay)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func isRecentDuplicate(_ event: CapturedCalendarEvent, now: Date = Date()) -> Bool {
        let defaults = UserDefaults.standard
        let cutoff = now.timeIntervalSince1970 - dedupeWindowSeconds
        let stored = ((defaults.dictionary(forKey: recentDedupeKey) as? [String: Double]) ?? [:]).filter { $0.value >= cutoff }
        return stored[fingerprint(for: event)] != nil
    }

    private static func recordRecentFingerprints(_ events: [CapturedCalendarEvent], now: Date = Date()) {
        let defaults = UserDefaults.standard
        let cutoff = now.timeIntervalSince1970 - dedupeWindowSeconds
        var stored = ((defaults.dictionary(forKey: recentDedupeKey) as? [String: Double]) ?? [:]).filter { $0.value >= cutoff }
        for ev in events {
            stored[fingerprint(for: ev)] = now.timeIntervalSince1970
        }
        defaults.set(stored, forKey: recentDedupeKey)
    }

    static func saveToCalendar(
        _ events: [CapturedCalendarEvent],
        store: EKEventStore = EKEventStore(),
        writableCalendars: [EKCalendar] = [],
        timeZone: TimeZone = .current
    ) async throws -> [SavedCalendarResult] {
        try await ensureCalendarAccess(store: store)

        guard let defaultCalendar = store.defaultCalendarForNewEvents else {
            throw CalendarCaptureError.calendarUnavailable
        }
        let calendars = writableCalendars.isEmpty ? fetchWritableCalendars(store: store) : writableCalendars

        var pendingWrites: [(index: Int, event: CapturedCalendarEvent)] = []
        var skippedMap: [Int: SavedCalendarResult] = [:]
        var batchSeen: [CapturedCalendarEvent] = []

        for (idx, item) in events.enumerated() {
            if let existing = findExistingDuplicate(for: item, store: store, timeZone: timeZone) {
                skippedMap[idx] = SavedCalendarResult(
                    event: item,
                    resolvedCalendarName: existing.calendar?.title ?? defaultCalendar.title,
                    resolvedLocation: existing.location ?? item.location,
                    hasMapPin: existing.structuredLocation != nil,
                    skippedDuplicate: true
                )
                continue
            }
            if isRecentDuplicate(item) || batchSeen.contains(where: {
                abs($0.startDate.timeIntervalSince(item.startDate)) <= 900 &&
                diceSimilarity(normalizeForCompare($0.title), normalizeForCompare(item.title)) >= 0.7
            }) {
                let cal = resolveTargetCalendar(named: item.calendarName, writableCalendars: calendars, defaultCalendar: defaultCalendar)
                skippedMap[idx] = SavedCalendarResult(
                    event: item,
                    resolvedCalendarName: cal.title,
                    resolvedLocation: item.location,
                    hasMapPin: false,
                    skippedDuplicate: true
                )
                continue
            }
            batchSeen.append(item)
            pendingWrites.append((idx, item))
        }

        var resolvedLocations: [Int: EKStructuredLocation] = [:]
        if !pendingWrites.isEmpty {
            await withTaskGroup(of: (Int, EKStructuredLocation?).self) { group in
                for pair in pendingWrites {
                    let item = pair.event
                    if !item.location.isEmpty || !item.locationQuery.isEmpty {
                        group.addTask {
                            let loc = await resolveStructuredLocation(displayLocation: item.location, query: item.locationQuery)
                            return (pair.index, loc)
                        }
                    }
                }
                for await (idx, loc) in group {
                    if let loc { resolvedLocations[idx] = loc }
                }
            }
        }

        var savedMap: [Int: SavedCalendarResult] = skippedMap
        if !pendingWrites.isEmpty {
            do {
                for pair in pendingWrites {
                    let idx = pair.index
                    let item = pair.event
                    let targetCal = resolveTargetCalendar(named: item.calendarName, writableCalendars: calendars, defaultCalendar: defaultCalendar)
                    let ekEvent = EKEvent(eventStore: store)
                    ekEvent.calendar = targetCal
                    ekEvent.title = item.title
                    ekEvent.startDate = item.startDate
                    ekEvent.endDate = item.endDate
                    ekEvent.isAllDay = item.isAllDay
                    if let tzID = item.timeZoneIdentifier, let tz = TimeZone(identifier: tzID) {
                        ekEvent.timeZone = tz
                    } else {
                        ekEvent.timeZone = timeZone
                    }
                    if let structured = resolvedLocations[idx] {
                        ekEvent.structuredLocation = structured
                        if !item.location.isEmpty {
                            ekEvent.location = item.location
                        }
                    } else if !item.location.isEmpty {
                        ekEvent.location = item.location
                    }
                    if !item.urlString.isEmpty, let url = URL(string: item.urlString) {
                        ekEvent.url = url
                    }
                    if !item.notes.isEmpty {
                        ekEvent.notes = item.notes
                    }
                    ekEvent.availability = item.isFree ? .free : .busy
                    if !item.isAllDay {
                        for minutes in item.alarmMinutes where minutes > 0 {
                            ekEvent.addAlarm(EKAlarm(relativeOffset: -Double(minutes * 60)))
                        }
                    }
                    if let rec = item.recurrence {
                        let end: EKRecurrenceEnd?
                        if let until = rec.untilDate {
                            end = EKRecurrenceEnd(end: until)
                        } else if let count = rec.count, count > 0 {
                            end = EKRecurrenceEnd(occurrenceCount: count)
                        } else {
                            end = nil
                        }
                        let rule = EKRecurrenceRule(recurrenceWith: rec.frequency.ekValue, interval: rec.interval, end: end)
                        ekEvent.addRecurrenceRule(rule)
                    }
                    try store.save(ekEvent, span: .thisEvent, commit: false)
                    savedMap[idx] = SavedCalendarResult(
                        event: item,
                        resolvedCalendarName: targetCal.title,
                        resolvedLocation: ekEvent.location ?? item.location,
                        hasMapPin: resolvedLocations[idx] != nil,
                        skippedDuplicate: false
                    )
                }
                try store.commit()
                recordRecentFingerprints(pendingWrites.map(\.event))
            } catch {
                store.reset()
                throw CalendarCaptureError.calendarSaveFailed(error.localizedDescription)
            }
        }

        return (0..<events.count).compactMap { savedMap[$0] }
    }

    static func formatSummary(_ saved: [SavedCalendarResult], timeZone: TimeZone = .current) -> String {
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

        func formatOne(_ item: SavedCalendarResult, prefixIndex: Int? = nil) -> String {
            let ev = item.event
            let day = dateFmt.string(from: ev.startDate)
            let when = ev.isAllDay ? "\(day) 全天" : "\(day) \(timeFmt.string(from: ev.startDate))–\(timeFmt.string(from: ev.endDate))"
            let mark = item.skippedDuplicate ? "↺ 已存在" : "✓"
            let head = prefixIndex.map { "\($0). \(mark) \(ev.title)" } ?? "\(mark) \(ev.title)"

            var lines: [String] = [head, "时间  \(when)"]
            if !item.resolvedCalendarName.isEmpty {
                lines.append("日历  \(item.resolvedCalendarName)")
            }
            if !item.resolvedLocation.isEmpty {
                lines.append("地点  \(item.resolvedLocation)")
            }
            if !ev.urlString.isEmpty {
                let host = URL(string: ev.urlString)?.host ?? ev.urlString
                lines.append("链接  \(host)")
            }
            if !ev.notes.isEmpty {
                let firstNote = ev.notes.components(separatedBy: .newlines).first ?? ""
                if !firstNote.isEmpty {
                    lines.append(firstNote)
                }
            }
            return lines.joined(separator: "\n")
        }

        if saved.count == 1, let first = saved.first {
            return formatOne(first)
        }
        let addedCount = saved.filter { !$0.skippedDuplicate }.count
        let dupCount = saved.filter { $0.skippedDuplicate }.count
        var headerParts: [String] = []
        if addedCount > 0 { headerParts.append("新增 \(addedCount) 条") }
        if dupCount > 0 { headerParts.append("跳过重复 \(dupCount) 条") }
        let header = headerParts.joined(separator: "，")
        let blocks = saved.prefix(3).enumerated().map { idx, item in formatOne(item, prefixIndex: idx + 1) }
        return ([header] + blocks).joined(separator: "\n\n")
    }
}

struct CreateCalendarFromImageIntent: AppIntent {
    static var title: LocalizedStringResource = "从图片创建日程"
    static var description = IntentDescription("识别截图或图片中的全部日历字段（标题、时间、日历分组、地图地点、链接与备注），自动去重并写入苹果日历。")
    static var openAppWhenRun: Bool = false

    @Parameter(
        title: "图片",
        supportedTypeIdentifiers: ["public.image"],
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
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
    static var description = IntentDescription("从文字或聊天记录提取全部日历字段，自动去重并写入苹果日历。")
    static var openAppWhenRun: Bool = false

    @Parameter(
        title: "文字",
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("从 \(\.$text) 创建苹果日历日程")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let summary = try await CalendarCaptureEngine.captureAndSave(text: text)
        return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
    }
}
