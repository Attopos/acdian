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
        let bannerShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let ctaShape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        ZStack {
            PaperSurface()
            VStack(spacing: 0) {
                ACPrintSheetHeader(title: "确认日程", onClose: onClose)

                if session.usedOfflineFallback {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.acPink)
                            .frame(width: 5.5, height: 5.5)
                        Text("离线规则提取，请核对时间与标题")
                            .font(ACFont.tech(11, weight: .semibold))
                            .foregroundStyle(Color.acPink)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.acPink.opacity(0.07), in: bannerShape)
                    .overlay(bannerShape.strokeBorder(Color.acPink.opacity(0.18), lineWidth: 0.8))
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                }

                if session.drafts.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(session.drafts.enumerated()), id: \.element.id) { idx, draft in
                                let selected = idx == clampedIndex
                                let tabShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                                Button {
                                    activeIndex = idx
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: draft.included ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(selected ? ACPalette.onAccent : (draft.included ? Color.acPink : Color.ink.opacity(0.40)))
                                        Text(draft.title.isEmpty ? "日程 \(idx + 1)" : draft.title)
                                            .font(.editorial(13, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(selected ? ACPalette.onAccent : Color.ink)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6.5)
                                    .background(selected ? ACPalette.accentFill : ACPalette.surfaceCard, in: tabShape)
                                    .overlay(
                                        tabShape.strokeBorder(
                                            selected ? Color.clear : Color.ink.opacity(0.09),
                                            lineWidth: 0.8
                                        )
                                    )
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
                            .padding(.top, 10)
                            .padding(.bottom, 24)
                    }
                }

                if let errorMessage {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.acPink)
                            .frame(width: 5.5, height: 5.5)
                        Text(errorMessage)
                            .font(ACFont.tech(11.5, weight: .semibold))
                            .foregroundStyle(Color.acPink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.acPink.opacity(0.07), in: bannerShape)
                    .overlay(bannerShape.strokeBorder(Color.acPink.opacity(0.18), lineWidth: 0.8))
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
                }

                Rectangle()
                    .fill(Color.ink.opacity(0.08))
                    .frame(height: 0.8)

                HStack(spacing: 12) {
                    Button(action: onClose) {
                        Text("取消")
                            .font(.editorial(14, weight: .medium))
                            .foregroundStyle(Color.ink.opacity(0.74))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 40)
                            .background(Color.ink.opacity(0.05), in: ctaShape)
                            .overlay(ctaShape.strokeBorder(Color.ink.opacity(0.08), lineWidth: 0.8))
                            .contentShape(ctaShape)
                    }
                    .buttonStyle(ACStampPressStyle(depth: 1.2))

                    Spacer()

                    Button {
                        commitSave()
                    } label: {
                        HStack(spacing: 8) {
                            if saving {
                                ACPressSpinner(size: 13, onAccent: true)
                            } else if savedSuccess {
                                ACCharcoalIcon(glyph: .sparkStar, size: 14, lineWidth: 1.8, tint: .onAccent)
                            }
                            Text(includedCount > 1 ? "写入 \(includedCount) 条日程" : "确认写入日历")
                                .font(.editorial(14.5, weight: .semibold))
                                .foregroundStyle(ACPalette.onAccent)
                        }
                        .padding(.horizontal, 18)
                        .frame(minHeight: 40)
                        .background(ACPalette.accentFill, in: ctaShape)
                        .shadow(color: Color.acPink.opacity(includedCount == 0 ? 0 : 0.16), radius: 10, x: 0, y: 3)
                        .contentShape(ctaShape)
                    }
                    .buttonStyle(ACStampPressStyle(depth: 1.5))
                    .disabled(saving || savedSuccess || includedCount == 0)
                    .opacity(includedCount == 0 ? 0.42 : 1)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 620)
        #endif
    }

    @ViewBuilder
    private func draftForm(binding: Binding<CalendarEventDraft>) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let chipShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        VStack(alignment: .leading, spacing: 11) {
            if let dup = binding.wrappedValue.duplicateSummary {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("苹果日历已有相似日程")
                            .font(ACFont.tech(11, weight: .semibold))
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
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.acPink.opacity(0.065), in: cardShape)
                .overlay(cardShape.strokeBorder(Color.acPink.opacity(0.18), lineWidth: 0.8))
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
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(ACPalette.surfaceCard, in: cardShape)
                .overlay(cardShape.strokeBorder(Color.ink.opacity(0.08), lineWidth: 0.8))
            }

            fieldBlock(label: "标题") {
                TextField("事件核心标题", text: binding.title)
                    .font(.editorial(16.5, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .textFieldStyle(.plain)
                    .padding(.vertical, 3)
            }

            if !session.availableCalendars.isEmpty {
                fieldBlock(label: "日历分组") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(session.availableCalendars, id: \.self) { calName in
                                let active = binding.wrappedValue.calendarName == calName
                                Button {
                                    binding.wrappedValue.calendarName = calName
                                } label: {
                                    Text(calName)
                                        .font(ACFont.tech(11.5, weight: active ? .semibold : .medium))
                                        .foregroundStyle(active ? ACPalette.onAccent : Color.ink.opacity(0.78))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(active ? ACPalette.accentFill : Color.ink.opacity(0.045), in: chipShape)
                                        .overlay(
                                            chipShape.strokeBorder(
                                                active ? Color.clear : Color.ink.opacity(0.08),
                                                lineWidth: 0.8
                                            )
                                        )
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
                    .padding(.vertical, 2)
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
                    .padding(.vertical, 2)
            }

            if !binding.wrappedValue.isAllDay {
                fieldBlock(label: "提醒") {
                    HStack(spacing: 7) {
                        ForEach(Self.alarmPresets, id: \.label) { preset in
                            let active = binding.wrappedValue.alarmMinutes.sorted(by: >) == preset.minutes.sorted(by: >)
                            Button {
                                binding.wrappedValue.alarmMinutes = preset.minutes
                            } label: {
                                Text(preset.label)
                                    .font(ACFont.tech(11, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? ACPalette.onAccent : Color.ink.opacity(0.76))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(active ? ACPalette.accentFill : Color.ink.opacity(0.045), in: chipShape)
                                    .overlay(
                                        chipShape.strokeBorder(
                                            active ? Color.clear : Color.ink.opacity(0.08),
                                            lineWidth: 0.8
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            fieldBlock(label: "备注拆解") {
                VStack(alignment: .leading, spacing: 9) {
                    subNoteRow(label: "重点", placeholder: "核心议题或目的", text: binding.summary)
                    subNoteRow(label: "人物", placeholder: "参会人 / 联系人", text: binding.people)
                    subNoteRow(label: "凭证", placeholder: "会议号 / 密码 / 票号", text: binding.meetingCode)
                    subNoteRow(label: "准备", placeholder: "会前准备或注意事项", text: binding.actionItems)
                }
            }
        }
    }

    private func fieldBlock<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 7) {
            Text(label)
                .font(ACFont.tech(10.5, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Color.ink.opacity(0.50))
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ACPalette.surfaceCard, in: cardShape)
        .overlay(cardShape.strokeBorder(Color.ink.opacity(0.08), lineWidth: 0.8))
    }

    private func subNoteRow(label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(ACFont.tech(11, weight: .semibold))
                .foregroundStyle(ACPalette.mineralIndigo.opacity(0.88))
                .frame(width: 32, alignment: .leading)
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
