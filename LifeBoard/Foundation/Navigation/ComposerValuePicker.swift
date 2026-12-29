import SwiftUI

/// The open chip’s choices, inline above the keyboard. Nothing here takes the
/// keyboard away from the draft.
struct ComposerValuePicker: View {
    let field: CaptureValueField
    let parsed: ParsedCapture
    /// The second value is true when the choice leaves nothing more to pick.
    let onPick: (CaptureValueChange, Bool) -> Void

    var body: some View {
        Group {
            switch field {
            case .when:
                ComposerWhenPicker(parsed: parsed) { onPick($0, false) }
            case .reminder:
                CaptureReminderOptions(
                    due: parsed.dueDate,
                    isAllDay: parsed.isAllDay,
                    lead: parsed.wantsReminder == true ? parsed.reminderLead ?? 0 : nil
                ) { onPick(.reminder($0), true) }
            case .duration:
                ComposerDurationPicker(duration: parsed.duration) { onPick(.duration($0), $1) }
            case .repeatPattern:
                repeatOptions
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lifeThread.interpretation.picker")
    }

    private var repeatOptions: some View {
        let day = parsed.dueDate ?? Date()
        return OptionFlow(spacing: 8) {
            ForEach(CaptureRepeatChoice.allCases, id: \.self) { choice in
                CaptureOptionButton(title: choice.name, isSelected: choice.pattern(on: day) == parsed.repeatPattern) {
                    onPick(.repeats(choice), true)
                }
            }
        }
    }
}

/// One choice in a picker. The chosen one carries a tick as well as a colour.
struct CaptureOptionButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptic.pick.play()
            action()
        } label: {
            HStack(spacing: 8) {
                if isSelected {
                    Image(systemName: "checkmark").accessibilityHidden(true)
                }
                Text(title)
            }
            .foregroundStyle(isSelected ? Color.lifeboard(.accentPrimary) : Color.lifeboard(.textPrimary))
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// At time, 10 min before, 1 hour before, Off. Shared with New task.
struct CaptureReminderOptions: View {
    let due: Date?
    let isAllDay: Bool
    /// Seconds before the time, or nil when there is no reminder.
    let lead: TimeInterval?
    /// "Off" is no choice while there is nothing to turn off.
    var hidesOff = false
    let onChoose: (CaptureReminderChoice) -> Void

    private var choices: [CaptureReminderChoice] {
        CaptureReminderChoice.available(for: due, isAllDay: isAllDay).filter { hidesOff == false || $0 != .off }
    }

    var body: some View {
        OptionFlow(spacing: 8) {
            ForEach(choices, id: \.self) { choice in
                CaptureOptionButton(title: title(choice), isSelected: choice.lead == lead) { onChoose(choice) }
            }
        }
    }

    /// Without a time of its own, a task’s "At time" names the hour it means.
    private func title(_ choice: CaptureReminderChoice) -> String {
        guard choice == .atTime, due == nil || isAllDay else { return choice.name }
        let now = Date()
        let date = ParsedCapture.reminderDate(for: due, isAllDay: isAllDay, lead: 0, now: now, calendar: .current)
        return InterpretationChip.whenLabel(date, isAllDay: false, now: now, calendar: .current)
    }
}

private struct ComposerWhenPicker: View {
    private enum Wheel { case day, time }

    let parsed: ParsedCapture
    let onPick: (CaptureValueChange) -> Void
    @State private var wheel: Wheel?

    private var calendar: Calendar { .current }
    private var hasTime: Bool { parsed.dueDate != nil && parsed.isAllDay == false }

    private var presets: [(title: String, day: Date)] {
        let today = calendar.startOfDay(for: Date())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        // The same Saturday "weekend" means when it is typed.
        let saturday = calendar.nextDate(after: Date(), matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)
        var presets: [(title: String, day: Date)] = [
            (title: String(localized: "Today"), day: today),
            (title: String(localized: "Tomorrow"), day: tomorrow)
        ]
        if let saturday { presets.append((title: String(localized: "Weekend"), day: calendar.startOfDay(for: saturday))) }
        return presets
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OptionFlow(spacing: 8) {
                ForEach(presets, id: \.title) { preset in
                    CaptureOptionButton(title: preset.title, isSelected: isSelected(preset.day)) {
                        wheel = nil
                        onPick(.day(preset.day))
                    }
                }
                CaptureOptionButton(title: String(localized: "Pick…"), isSelected: wheel == .day) {
                    wheel = wheel == .day ? nil : .day
                }
                CaptureOptionButton(title: String(localized: "Time"), isSelected: wheel == .time) { toggleTime() }
            }
            switch wheel {
            case .day:
                DatePicker("Date", selection: day, in: calendar.startOfDay(for: Date())..., displayedComponents: .date)
                    .modifier(InlineWheel())
            case .time:
                DatePicker("Time", selection: time, in: timeRange, displayedComponents: .hourAndMinute)
                    .modifier(InlineWheel())
            case nil:
                EmptyView()
            }
        }
        .lifeBoardMotion(.cardReflow, value: wheel)
    }

    private func isSelected(_ day: Date) -> Bool {
        parsed.dueDate.map { calendar.isDate($0, inSameDayAs: day) } ?? false
    }

    /// Opening the wheel sets the time it shows, so the chip and wheel agree.
    private func toggleTime() {
        guard wheel != .time else {
            wheel = nil
            return
        }
        wheel = .time
        if hasTime == false { onPick(.time(suggestedTime)) }
    }

    /// The next whole hour today, or 9:00 on another day.
    private var suggestedTime: CaptureClockTime {
        if let due = parsed.dueDate, calendar.isDateInToday(due) == false { return CaptureClockTime(hour: 9, minute: 0) }
        return CaptureClockTime(ParsedCapture.reminderDate(for: nil, isAllDay: false, lead: 0, now: Date(), calendar: calendar))
    }

    private var timeRange: ClosedRange<Date> {
        let now = Date()
        let day = calendar.startOfDay(for: parsed.dueDate ?? now)
        let end = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? now
        return min(max(day, now), end)...end
    }

    private var day: Binding<Date> {
        Binding(get: { parsed.dueDate ?? Date() }, set: { onPick(.day(calendar.startOfDay(for: $0))) })
    }

    private var time: Binding<Date> {
        Binding(get: { parsed.dueDate ?? Date() }, set: { onPick(.time(CaptureClockTime($0))) })
    }
}

private struct ComposerDurationPicker: View {
    private static let presets = [15, 25, 45, 60]

    let duration: TimeInterval?
    /// The second value is false while the stepper may still move.
    let onPick: (TimeInterval, Bool) -> Void
    @State private var showsStepper = false

    private var minutes: Int { max(5, Int(((duration ?? 30 * 60) / 60).rounded())) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OptionFlow(spacing: 8) {
                ForEach(Self.presets, id: \.self) { preset in
                    CaptureOptionButton(
                        title: LifeBoardDuration.text(minutes: preset),
                        isSelected: showsStepper == false && duration != nil && minutes == preset
                    ) { onPick(TimeInterval(preset * 60), true) }
                }
                CaptureOptionButton(
                    title: String(localized: "Custom"),
                    isSelected: showsStepper || (duration != nil && Self.presets.contains(minutes) == false)
                ) { showsStepper.toggle() }
            }
            if showsStepper {
                Stepper(value: Binding(get: { minutes }, set: { onPick(TimeInterval($0 * 60), false) }), in: 5...480, step: 5) {
                    Text(LifeBoardDuration.text(minutes: minutes))
                        .lifeboardFont(.buttonSmall)
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                }
                .frame(minHeight: 44)
            }
        }
        .lifeBoardMotion(.cardReflow, value: showsStepper)
    }
}

/// A wheel short enough to sit above the keyboard.
private struct InlineWheel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .frame(height: 120)
            .clipped()
    }
}

extension CaptureReminderChoice {
    var name: String {
        switch self {
        case .atTime: String(localized: "At time")
        case .tenMinutesBefore: String(localized: "10 min before")
        case .oneHourBefore: String(localized: "1 hour before")
        case .off: String(localized: "Off")
        }
    }
}

private extension CaptureRepeatChoice {
    var name: String {
        switch self {
        case .daily: String(localized: "Daily")
        case .weekdays: String(localized: "Weekdays")
        case .weekly: String(localized: "Weekly")
        case .everyTwoWeeks: String(localized: "Every 2 weeks")
        case .monthly: String(localized: "Monthly")
        }
    }
}
