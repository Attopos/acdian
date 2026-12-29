import SwiftUI

struct CalendarCaptureSheetHost: View {
    @ObservedObject private var coordinator = CalendarCaptureCoordinator.shared

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .sheet(item: $coordinator.pendingSession) { session in
                CalendarDraftReviewSheet(session: session) {
                    coordinator.dismiss()
                }
            }
    }
}

struct CalendarDraftReviewSheet: View {
    @State private var session: CalendarCaptureDraftSession
    @State private var activeIndex: Int = 0
    @State private var saving = false
    @State private var savedSuccess = false
    @State private var errorMessage: String?
    let onClose: () -> Void

    private static let alarmPresets: [(label: String, minutes: [Int])] = [
        ("无", []),
        ("15分钟", [15]),
        ("1小时", [60]),
        ("1h+15m", [60, 15])
    ]

    init(session: CalendarCaptureDraftSession, onClose: @escaping () -> Void) {
        _session = State(initialValue: session)
        self.onClose = onClose
    }

    private var clampedIndex: Int {
        min(max(0, activeIndex), max(0, session.drafts.count - 1))
    }

    private var includedCount: Int {
        session.drafts.filter { $0.included && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    var body: some View {
        ZStack {
            PaperSurface()
            VStack(spacing: 0) {
                ACPrintSheetHeader(title: "确认日程", onClose: onClose)

                if session.usedOfflineFallback {
                    HStack(spacing: 8) {
                        Rectangle().fill(Color.acPink).frame(width: 2.5, height: 14)
                        Text("离线规则提取，请核对时间与标题")
                            .font(ACFont.tech(11, weight: .semibold))
                            .foregroundStyle(Color.acPink)
                        Spacer()
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                }

                if session.drafts.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(session.drafts.enumerated()), id: \.element.id) { idx, draft in
                                let selected = idx == clampedIndex
                                Button {
                                    activeIndex = idx
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: draft.included ? "checkmark.square.fill" : "square")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(selected ? ACPalette.onAccent : (draft.included ? Color.acPink : Color.ink.opacity(0.45)))
                                        Text(draft.title.isEmpty ? "日程 \(idx + 1)" : draft.title)
                                            .font(.editorial(13, weight: selected ? .bold : .medium))
                                            .foregroundStyle(selected ? ACPalette.onAccent : Color.ink)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(selected ? ACPalette.accentFill : Color.canvas)
                                    .overlay(Rectangle().strokeBorder(selected ? ACPalette.accentFill : Color.ink.opacity(0.28), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                    }
                }

                if session.drafts.indices.contains(clampedIndex) {
                    ScrollView {
                        draftForm(binding: $session.drafts[clampedIndex])
                            .padding(.horizontal, 18)
                            .padding(.top, 12)
                            .padding(.bottom, 24)
                    }
                }

                if let errorMessage {
                    HStack(spacing: 8) {
                        Rectangle().fill(Color.acPink).frame(width: 2.5)
                        Text(errorMessage)
                            .font(ACFont.tech(11.5, weight: .semibold))
                            .foregroundStyle(Color.acPink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
                }

                Rectangle().fill(Color.ink.opacity(0.20)).frame(height: 1)

                HStack(spacing: 12) {
                    Button(action: onClose) {
                        Text("取消")
                            .font(.editorial(14.5, weight: .medium))
                            .foregroundStyle(Color.ink.opacity(0.76))
                            .frame(minWidth: 64, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        commitSave()
                    } label: {
                        HStack(spacing: 8) {
                            if saving {
                                ACPressSpinner(size: 13)
                            } else if savedSuccess {
                                ACBrushCheckView(size: 15, animated: true)
                            }
                            Text(includedCount > 1 ? "写入 \(includedCount) 条日程" : "确认写入日历")
                                .font(.editorial(14.5, weight: .bold))
                                .foregroundStyle(ACPalette.onAccent)
                        }
                        .padding(.horizontal, 18)
                        .frame(minHeight: 42)
                        .background(ACPalette.accentFill)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ACStampPressStyle(depth: 1.5))
                    .disabled(saving || savedSuccess || includedCount == 0)
                    .opacity(includedCount == 0 ? 0.42 : 1)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 620)
        #endif
    }

    @ViewBuilder
    private func draftForm(binding: Binding<CalendarEventDraft>) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let dup = binding.wrappedValue.duplicateSummary {
                HStack(alignment: .center, spacing: 10) {
                    Rectangle().fill(Color.acPink).frame(width: 2.5)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("苹果日历已有相似日程")
                            .font(ACFont.tech(11, weight: .bold))
                            .foregroundStyle(Color.acPink)
                        Text(dup)
                            .font(.editorial(13, weight: .medium))
                            .foregroundStyle(Color.ink.opacity(0.84))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    Toggle("", isOn: binding.included)
                        .labelsHidden()
                        .tint(ACPalette.accentFill)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
            } else if session.drafts.count > 1 {
                HStack {
                    Text("录入此条日程")
                        .font(.editorial(13.5, weight: .medium))
                        .foregroundStyle(Color.ink.opacity(0.76))
                    Spacer()
                    Toggle("", isOn: binding.included)
                        .labelsHidden()
                        .tint(ACPalette.accentFill)
                }
            }

            fieldBlock(label: "标题") {
                TextField("事件核心标题", text: binding.title)
                    .font(.editorial(17, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .textFieldStyle(.plain)
                    .padding(.vertical, 6)
            }

            if !session.availableCalendars.isEmpty {
                fieldBlock(label: "日历分组") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(session.availableCalendars, id: \.self) { calName in
                                let active = binding.wrappedValue.calendarName == calName
                                Button {
                                    binding.wrappedValue.calendarName = calName
                                } label: {
                                    Text(calName)
                                        .font(ACFont.tech(11.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? ACPalette.onAccent : Color.ink.opacity(0.80))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(active ? ACPalette.accentFill : Color.clear)
                                        .overlay(Rectangle().strokeBorder(active ? ACPalette.accentFill : Color.ink.opacity(0.28), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            fieldBlock(label: "时间") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("全天")
                            .font(.editorial(14, weight: .medium))
                            .foregroundStyle(Color.ink.opacity(0.82))
                        Spacer()
                        Toggle("", isOn: binding.isAllDay)
                            .labelsHidden()
                            .tint(ACPalette.accentFill)
                    }

                    let components: DatePickerComponents = binding.wrappedValue.isAllDay ? [.date] : [.date, .hourAndMinute]
                    DatePicker("开始", selection: binding.startDate, displayedComponents: components)
                        .font(.editorial(14, weight: .medium))
                        .tint(ACPalette.accentFill)
                        .onChange(of: binding.wrappedValue.startDate) { _, newStart in
                            if !binding.wrappedValue.isAllDay && binding.wrappedValue.endDate <= newStart {
                                binding.wrappedValue.endDate = newStart.addingTimeInterval(3600)
                            }
                        }

                    DatePicker("结束", selection: binding.endDate, in: binding.wrappedValue.startDate..., displayedComponents: components)
                        .font(.editorial(14, weight: .medium))
                        .tint(ACPalette.accentFill)
                }
            }

            fieldBlock(label: "地点") {
                TextField("地址 / 大厦房间 / 线上会议平台", text: binding.location)
                    .font(.editorial(14.5, weight: .regular))
                    .foregroundStyle(Color.ink)
                    .textFieldStyle(.plain)
                    .padding(.vertical, 4)
            }

            fieldBlock(label: "链接") {
                TextField("https://...", text: binding.urlString)
                    .font(ACFont.tech(12.5, weight: .regular))
                    .foregroundStyle(Color.ink)
                    .textFieldStyle(.plain)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    #endif
                    .padding(.vertical, 4)
            }

            if !binding.wrappedValue.isAllDay {
                fieldBlock(label: "提醒") {
                    HStack(spacing: 8) {
                        ForEach(Self.alarmPresets, id: \.label) { preset in
                            let active = binding.wrappedValue.alarmMinutes.sorted(by: >) == preset.minutes.sorted(by: >)
                            Button {
                                binding.wrappedValue.alarmMinutes = preset.minutes
                            } label: {
                                Text(preset.label)
                                    .font(ACFont.tech(11, weight: active ? .bold : .medium))
                                    .foregroundStyle(active ? ACPalette.onAccent : Color.ink.opacity(0.78))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(active ? ACPalette.accentFill : Color.clear)
                                    .overlay(Rectangle().strokeBorder(active ? ACPalette.accentFill : Color.ink.opacity(0.26), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            fieldBlock(label: "备注拆解") {
                VStack(alignment: .leading, spacing: 10) {
                    subNoteRow(label: "重点", placeholder: "核心议题或目的", text: binding.summary)
                    subNoteRow(label: "人物", placeholder: "参会人 / 联系人", text: binding.people)
                    subNoteRow(label: "凭证", placeholder: "会议号 / 密码 / 票号", text: binding.meetingCode)
                    subNoteRow(label: "准备", placeholder: "会前准备或注意事项", text: binding.actionItems)
                }
            }
        }
    }

    private func fieldBlock<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(ACFont.tech(10.5, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(Color.ink.opacity(0.54))
            content()
            Rectangle()
                .fill(Color.faint)
                .frame(height: 0.9)
        }
    }

    private func subNoteRow(label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(ACFont.tech(11, weight: .bold))
                .foregroundStyle(Color.acPink.opacity(0.85))
                .frame(width: 30, alignment: .leading)
            TextField(placeholder, text: text)
                .font(.editorial(13.5, weight: .regular))
                .foregroundStyle(Color.ink)
                .textFieldStyle(.plain)
        }
    }

    private func commitSave() {
        guard !saving else { return }
        saving = true
        errorMessage = nil
        let snapshot = session
        Task {
            do {
                let saved = try await CalendarCaptureEngine.saveSession(snapshot, allowDuplicatesForIncluded: true)
                let summary = CalendarCaptureEngine.formatSummary(saved)
                await MainActor.run {
                    saving = false
                    savedSuccess = true
                    CalendarCaptureCoordinator.shared.lastSavedBanner = summary
                }
                try? await Task.sleep(nanoseconds: 420_000_000)
                await MainActor.run {
                    onClose()
                }
            } catch {
                await MainActor.run {
                    saving = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
