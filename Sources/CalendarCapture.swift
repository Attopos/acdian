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
    private static let dedupeWindowSeconds: TimeInterval = 12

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
        你是苹果日历（Apple Calendar）结构化日程提取专家。请从输入的截图 OCR 文字或消息中提取所有日程并尽可能完整地填好苹果日历的全部原生字段。仅输出严格合法的 JSON，绝不要输出 Markdown 代码块或任何解释。

        当前本地时间：\(nowFmt.string(from: now)) \(zhWeekday(now))（时区 \(timeZone.identifier)，偏移 \(tzOffset)）
        本周范围（周一至周日）：\(dayFmt.string(from: thisMonday)) ~ \(dayFmt.string(from: thisSunday))
        下周范围（周一至周日）：\(dayFmt.string(from: nextMonday)) ~ \(dayFmt.string(from: nextSunday))
        未来 14 天日期对照：
        \(referenceRows.joined(separator: " | "))
        \(calendarLine)

        输出 JSON 结构：
        {"events":[{"title":"简明清晰的日程标题","calendar":"从现有日历分组中选最匹配的准确名称，无匹配填空字符串","start":"YYYY-MM-DDTHH:mm:ss\(tzOffset)","end":"YYYY-MM-DDTHH:mm:ss\(tzOffset)","allDay":false,"timeZone":"\(timeZone.identifier)","location":"完整地点（含城市/大厦/楼层/房间号或线上平台名，无则空字符串）","locationQuery":"仅线下实体地点填写适合 Apple Maps 检索的地标或街道地址，线上会议或无地点填空字符串","url":"完整的 http/https 会议链接或活动网址，无则空字符串","notes":"参会人、会议号/密码、座位/订单/取票码、核心议程与关键背景细节，无则空字符串","alarms":[15],"availability":"busy","recurrence":null}]}

        字段填写规则：
        1. 时间：严格参照日期对照表和本周/下周范围计算相对日期；若仅写了月日未写年份，默认取不早于今天的最近年份；若原文明确标注了跨时区（如 EST/PST/JST/UTC+9），换算成带准确偏移的 ISO8601 时间并在 timeZone 填对应 IANA 时区。
        2. 时长与全天：有开始无结束默认持续 60 分钟；仅写了日期未写具体时间设 allDay 为 true，start 为当天 00:00:00，end 为当天 23:59:59。
        3. 日历分组（calendar）：只能从「用户苹果日历现有分组」中精确挑一个最贴合场景的分组名（如工作会议选工作/Work、个人生活选个人/Personal），严禁编造不存在的分组名；不确定就留空字符串。
        4. 地点（location & locationQuery）：务必完整抓取截图里的所有地址、商场/写字楼、航站楼、车站、门牌、楼层与房间号放进 location；若是实体地点，把最利于地图精确定位的地标/地址词填进 locationQuery（例如 location 填「腾讯滨海大厦 南塔1208会议室」，locationQuery 填「腾讯滨海大厦」）；若是线上会议（腾讯会议/Zoom/飞书等），location 填平台名，locationQuery 留空。
        5. 链接（url）：有会议链接、活动报名页、文档链接时单独提取完整 https://... 填进 url（不要漏掉）。
        6. 提醒（alarms）：提前提醒的分钟数数组；航班/高铁/重要面试/线下重要活动用 [60, 15]，普通日程用 [15]，全天日程用 []；若原文明确写了提醒时间按原文填。
        7. 忙碌状态（availability）：正式会议/出行/约会填 "busy"，仅作参考/休假/待定填 "free"。
        8. 重复规则（recurrence）：非重复填 null；若原文明确写了重复（如每周二例会、每月1日），填 {"frequency":"daily|weekly|monthly|yearly","interval":1,"count":null,"until":null}（until 为 YYYY-MM-DD）。
        9. 备注（notes）：把会议号、入会密码、联系人、电话、座位号、票号、着装要求、议题要点按行整齐写入 notes。
        10. 一张图里有多个独立日程时全部放入 events；完全没有日程信息返回 {"events":[]}。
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
        let userPayload = "请从以下内容中提取苹果日历日程与全部字段：\n\n\(text)"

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
            let notes = (item["notes"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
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

        let toWrite = filterRecentDuplicates(events)
        guard !toWrite.isEmpty else {
            return events.map {
                let cal = resolveTargetCalendar(named: $0.calendarName, writableCalendars: calendars, defaultCalendar: defaultCalendar)
                return SavedCalendarResult(event: $0, resolvedCalendarName: cal.title, resolvedLocation: $0.location, hasMapPin: false)
            }
        }

        var resolvedLocations: [Int: EKStructuredLocation] = [:]
        for (idx, item) in toWrite.enumerated() {
            if !item.location.isEmpty || !item.locationQuery.isEmpty {
                if let structured = await resolveStructuredLocation(displayLocation: item.location, query: item.locationQuery) {
                    resolvedLocations[idx] = structured
                }
            }
        }

        var results: [SavedCalendarResult] = []
        do {
            for (idx, item) in toWrite.enumerated() {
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
                results.append(SavedCalendarResult(
                    event: item,
                    resolvedCalendarName: targetCal.title,
                    resolvedLocation: ekEvent.location ?? item.location,
                    hasMapPin: resolvedLocations[idx] != nil
                ))
            }
            try store.commit()
            return results
        } catch {
            store.reset()
            throw CalendarCaptureError.calendarSaveFailed(error.localizedDescription)
        }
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

        func describe(_ item: SavedCalendarResult) -> String {
            let ev = item.event
            let day = dateFmt.string(from: ev.startDate)
            let when: String
            if ev.isAllDay {
                when = "\(day) 全天"
            } else {
                when = "\(day) \(timeFmt.string(from: ev.startDate))–\(timeFmt.string(from: ev.endDate))"
            }
            var extras: [String] = []
            if !item.resolvedLocation.isEmpty {
                extras.append(item.resolvedLocation)
            }
            if !ev.urlString.isEmpty {
                extras.append("含链接")
            }
            let suffix = extras.isEmpty ? "" : " · " + extras.joined(separator: " · ")
            return "\(ev.title)（\(when)\(suffix)）"
        }

        if saved.count == 1, let first = saved.first {
            let calPrefix = first.resolvedCalendarName.isEmpty ? "日历" : "「\(first.resolvedCalendarName)」"
            return "已加入\(calPrefix)：\(describe(first))"
        }
        let joined = saved.prefix(3).map(describe).joined(separator: "；")
        let extra = saved.count > 3 ? " 等 \(saved.count) 条" : ""
        return "已加入 \(saved.count) 条日程：\(joined)\(extra)"
    }
}

struct CreateCalendarFromImageIntent: AppIntent {
    static var title: LocalizedStringResource = "从图片创建日程"
    static var description = IntentDescription("识别截图或图片中的全部日历字段（标题、时间、日历分组、地图地点、链接与备注），自动写入苹果日历。")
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
    static var description = IntentDescription("从文字或聊天记录提取全部日历字段并直接写入苹果日历。")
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
