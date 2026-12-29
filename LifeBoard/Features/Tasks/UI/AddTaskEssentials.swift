import SwiftUI

/// The essentials: time, deadline, reminder and area as chips that wrap, over the
/// always-visible duration presets. The Time chip keeps the
/// `addTask.schedule.timeRow` identifier and the duration presets keep
/// `addTask.scheduleEditor` / `addTask.schedule.duration.*`, all of which the UI suite
/// asserts on directly (no expand step), so they must remain mounted and hittable.
struct TaskEssentials: View {
    @ObservedObject var viewModel: AddTaskViewModel
    let scheduledStartAt: Date?
    let scheduledEndAt: Date?
    var dueDate: Date? = nil
    @Binding var duration: TimeInterval?
    let selectedLifeArea: LifeArea?
    let onEditTime: () -> Void

    @State private var showLifeArea = false
    @State private var showReminder = false
    @State private var showDeadlinePicker = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var timeText: String {
        guard let scheduledStartAt else { return AddTaskViewModel.anytimeLabel(day: dueDate) }
        return AddTaskViewModel.scheduleDateTimeSummary(start: scheduledStartAt, end: scheduledEndAt)
    }

    var body: some View {
        // One chip fills a line at accessibility sizes, so each gets its own.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(FullWidthOptionFlow())
        VStack(alignment: .leading, spacing: 12) {
            layout {
                ValueChip(label: String(localized: "Time"), state: .filled(timeText), systemImage: "clock", onEdit: onEditTime)
                    .accessibilityIdentifier("addTask.schedule.timeRow")

                ValueChip(
                    label: String(localized: "Deadline"),
                    state: viewModel.deadlineLabel.map(ValueChipPresentation.State.filled) ?? .empty,
                    systemImage: "flag",
                    onEdit: { showDeadlinePicker = true },
                    onClear: { viewModel.dueDate = nil }
                )
                .accessibilityIdentifier("addTask.deadlineChip")

                ValueChip(
                    label: String(localized: "Reminder"),
                    state: viewModel.reminderLabel.map(ValueChipPresentation.State.filled) ?? .empty,
                    systemImage: "bell",
                    onEdit: { toggle($showReminder) },
                    onClear: { viewModel.setReminder(.off) }
                )
                .accessibilityIdentifier("addTask.reminderChip")

                ValueChip(
                    label: String(localized: "Life area"),
                    state: (selectedLifeArea?.name).map(ValueChipPresentation.State.filled) ?? .empty,
                    systemImage: selectedLifeArea?.icon ?? "circle.dashed",
                    onEdit: { toggle($showLifeArea) },
                    onClear: { viewModel.selectedLifeAreaID = nil }
                )
                .accessibilityIdentifier("addTask.lifeAreaChip")
            }

            if showReminder {
                CaptureReminderOptions(
                    due: scheduledStartAt ?? dueDate,
                    isAllDay: scheduledStartAt == nil,
                    lead: viewModel.selectedReminderLead,
                    hidesOff: viewModel.hasReminder == false
                ) { choice in
                    viewModel.setReminder(choice)
                    toggle($showReminder)
                }
                .transition(.opacity)
            }

            if showLifeArea {
                LifeAreaPicker(viewModel: viewModel)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .top)),
                        removal: .opacity
                    ))
            }

            DurationPicker(duration: $duration)
        }
        .sheet(isPresented: $showDeadlinePicker) {
            AddTaskCustomDatePickerSheet(dueDate: deadline, isPresented: $showDeadlinePicker)
        }
    }

    /// A deadline is a day, not a time.
    private var deadline: Binding<Date?> {
        Binding(
            get: { viewModel.dueDate },
            set: { viewModel.dueDate = $0.map { Calendar.current.startOfDay(for: $0) } }
        )
    }

    private func toggle(_ isShown: Binding<Bool>) {
        withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) { isShown.wrappedValue.toggle() }
    }
}

private struct DurationPicker: View {
    @Binding var duration: TimeInterval?
    @State private var showCustomDuration = false
    @State private var customMinutes = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let presets: [(label: String, minutes: Int)] = [15, 30, 45, 60, 90].map {
        (LifeBoardDuration.text(minutes: $0), $0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Duration")
                .font(.lifeboard(.callout).weight(.semibold))
                .foregroundStyle(Color.lifeboard(.textPrimary))

            FullWidthOptionFlow() {
                ForEach(presets, id: \.minutes) { preset in
                    AddTaskMetadataChip(
                        icon: "timer",
                        text: preset.label,
                        isActive: matches(minutes: preset.minutes)
                    ) {
                        withAnimation(MotionProfile.selection.animation(reduceMotion: reduceMotion)) {
                            duration = TimeInterval(preset.minutes * 60)
                            showCustomDuration = false
                        }
                    }
                    .accessibilityIdentifier("addTask.schedule.duration.\(preset.minutes)")
                }

                AddTaskMetadataChip(
                    icon: "pencil",
                    text: customTitle,
                    isActive: showCustomDuration || isCustomDuration,
                    action: toggleCustom
                )
            }

            if showCustomDuration {
                HStack(spacing: 8) {
                    TextField("Minutes", text: $customMinutes, prompt: Text("Minutes").foregroundColor(Color(SemanticColorTokens.inkSecondary)))
                        .font(.lifeboard(.callout))
                        .padKeyboard(.numberPad)
                        .padding(.horizontal, 12)
                        .frame(width: 116, height: 44)
                        .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
                        .accessibilityIdentifier("addTask.schedule.customDurationField")

                    Button("Set", action: applyCustom)
                        .font(.lifeboard(.callout).weight(.semibold))
                        .foregroundStyle(Color.lifeboard(.accentPrimary))
                        .frame(minWidth: 44, minHeight: 44)
                        .buttonStyle(.plain)

                    Spacer(minLength: 0)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(16)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
        .accessibilityIdentifier("addTask.scheduleEditor")
    }

    private var customTitle: String {
        guard isCustomDuration, let duration else { return "Custom" }
        return Self.durationLabel(duration)
    }

    private var isCustomDuration: Bool {
        guard let duration else { return false }
        let minutes = Int((duration / 60).rounded())
        return presets.contains { $0.minutes == minutes } == false
    }

    private func matches(minutes: Int) -> Bool {
        guard let duration else { return false }
        return Int((duration / 60).rounded()) == minutes
    }

    private func toggleCustom() {
        customMinutes = duration.map { "\(max(1, Int(($0 / 60).rounded())))" } ?? ""
        withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
            showCustomDuration.toggle()
        }
    }

    private func applyCustom() {
        guard let minutes = Int(customMinutes), minutes > 0 else { return }
        duration = TimeInterval(minutes * 60)
        withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
            showCustomDuration = false
        }
    }

    private static func durationLabel(_ duration: TimeInterval) -> String {
        LifeBoardDuration.text(minutes: max(1, Int((duration / 60).rounded())))
    }
}

/// `OptionFlow`, taking the whole width it is offered.
///
/// On its own it is as wide as its widest row. That leaves no slack, so rounding
/// could wrap the row’s last chip when placed, one line more than was measured,
/// and the next section was drawn over it.
private struct FullWidthOptionFlow: Layout {
    private var flow: OptionFlow { OptionFlow(spacing: 8) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = flow.sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
        guard let width = proposal.width, width.isFinite else { return size }
        return CGSize(width: max(width, size.width), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        flow.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
    }
}
