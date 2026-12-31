import SwiftUI

/// A row's name in the habit form.
struct HabitEditorLabel: View {
    private let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.lifeboard(.bodyStrong))
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
    }
}

/// "How often": one choice of five, with its own stepper or weekdays.
struct HabitFrequencySection: View {
    @Binding var draft: HabitEditorDraft
    let identifierPrefix: String

    private var choice: Binding<HabitFrequencyChoice> {
        Binding(
            get: { draft.frequency.choice },
            set: { newValue in
                guard newValue != draft.frequency.choice else { return }
                draft.frequency = newValue.start
            }
        )
    }

    /// The last chosen day stays: a habit due on no day is not a schedule.
    private var weekdays: Binding<Set<Int>> {
        Binding(
            get: { if case .someDays(let days) = draft.frequency { days } else { [] } },
            set: { days in if days.isEmpty == false { draft.frequency = .someDays(days) } }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HabitEditorLabel("How often")
                .accessibilityAddTraits(.isHeader)
            OptionRail(
                String(localized: "How often"),
                selection: choice,
                values: draft.frequencyChoices,
                identifierPrefix: "\(identifierPrefix).frequency",
                title: { $0.title },
                showsLabel: false
            )
            if draft.frequency.choice == .someDays {
                TrackWeekdayRail(weekdays: weekdays, showsLabel: false)
            }
            if let stepper = draft.frequency.stepper {
                Stepper(
                    value: Binding(
                        get: { stepper.value },
                        set: { draft.frequency = draft.frequency.counting($0) }
                    ),
                    in: stepper.range
                ) {
                    HabitEditorValue(draft.frequency.text)
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("\(identifierPrefix).frequency.count")
            }
        }
    }
}

/// "How much": just done, an amount with its unit, or a time.
struct HabitAmountSection: View {
    @Binding var draft: HabitEditorDraft
    let identifierPrefix: String

    private var value: Binding<Double> {
        Binding(
            get: { draft.targetConfig.dayAmount?.value ?? 1 },
            set: { draft.targetConfig.dayAmount = draft.targetConfig.dayAmount?.resized(to: max(1, $0)) }
        )
    }

    private var unit: Binding<String> {
        Binding(
            get: { draft.targetConfig.dayAmount?.unit ?? "" },
            set: { draft.targetConfig.dayAmount = draft.targetConfig.dayAmount?.renamed(unit: $0) }
        )
    }

    private var summary: String {
        guard let amount = draft.targetConfig.dayAmount else { return HabitAmountChoice.justDone.title }
        return HabitTemplateCatalog.summary(for: amount.target)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveStack {
                HabitEditorLabel("How much")
                Spacer(minLength: 8)
                menu
            }
            if let amount = draft.targetConfig.dayAmount {
                drum(amount)
                if amount.isTimed == false { unitRow }
            }
        }
    }

    private var menu: some View {
        Menu {
            Picker("How much", selection: $draft.amountChoice) {
                ForEach(HabitAmountChoice.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 8) {
                HabitEditorValue(summary)
                Image(systemName: "chevron.down")
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("How much")
        .accessibilityValue(summary)
        .accessibilityIdentifier("\(identifierPrefix).amount")
    }

    private func drum(_ amount: HabitDayAmount) -> some View {
        ValueDrum(
            amount.isTimed ? String(localized: "Minutes") : String(localized: "Amount"),
            value: value,
            in: 1...max(amount.isTimed ? 480 : 100, amount.value * 2),
            step: amount.step,
            coarseStep: amount.step * 5,
            unit: amount.unit,
            fractionDigits: 0,
            identifier: "\(identifierPrefix).target.value",
            keyboardPrompt: amount.isTimed ? String(localized: "Minutes") : String(localized: "Amount")
        )
    }

    private var unitRow: some View {
        AdaptiveStack {
            HabitEditorLabel("Unit")
            Spacer(minLength: 8)
            TextField(
                "Unit", text: unit,
                prompt: Text("Unit").foregroundColor(Color(SemanticColorTokens.inkSecondary))
            )
            .multilineTextAlignment(.trailing)
            .textInputAutocapitalization(.never)
            .frame(maxWidth: 160, minHeight: 44)
            .accessibilityIdentifier("\(identifierPrefix).target.unit")
        }
    }
}

/// The small version, with its own amount.
struct HabitSmallVersionSection: View {
    @Binding var draft: HabitEditorDraft
    let identifierPrefix: String

    private var value: Binding<Double> {
        Binding(
            get: { draft.targetConfig.dayAmount?.smallValue ?? 1 },
            set: { newValue in
                guard var amount = draft.targetConfig.dayAmount else { return }
                amount.setSmall(newValue)
                draft.targetConfig.dayAmount = amount
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $draft.hasSmallVersion) { HabitEditorLabel("Small version") }
                .frame(minHeight: 44)
                .accessibilityIdentifier("\(identifierPrefix).small")
            if let amount = draft.targetConfig.dayAmount, let small = amount.smallValue {
                // Always below the whole, and never tighter than what is saved.
                let least = min(small, amount.step)
                Stepper(value: value, in: least...max(small, amount.value - amount.step, least), step: amount.step) {
                    HabitEditorValue("\(small.formatted(.number.precision(.fractionLength(0...1)))) \(amount.unit)")
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("\(identifierPrefix).small.value")
            }
        }
    }
}

/// One reminder time and its switch.
struct HabitReminderSection: View {
    @Binding var draft: HabitEditorDraft
    let identifierPrefix: String

    var body: some View {
        AdaptiveStack {
            HabitEditorLabel("Reminder")
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            if draft.hasReminder {
                DatePicker("Reminder time", selection: $draft.reminderDate, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("\(identifierPrefix).reminder.time")
            }
            // The app's toggle style draws its label even when it is hidden, and
            // gives it the row's whole width.
            Toggle(isOn: $draft.hasReminder) { EmptyView() }
                .fixedSize()
                .frame(minHeight: 44)
                .accessibilityLabel("Reminder")
                .accessibilityIdentifier("\(identifierPrefix).reminder")
        }
    }
}

/// "3 a week", "20 min": the value beside a row's name or stepper.
struct HabitEditorValue: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(verbatim: text)
            .font(.lifeboard(.body))
            .monospacedDigit()
            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
    }
}

extension EnvironmentValues {
    /// Set in `sceneCapabilities`. Without it New habit has nowhere to keep
    /// days off, so the row stays out.
    @Entry var habitDaysOffWriter: HabitDaysOffWriter? = nil
}

/// "Days off": dates that never count against the habit.
struct HabitDaysOffSection: View {
    @Binding var days: Set<PlanningDay>
    let identifierPrefix: String
    @State private var isExpanded = false

    private var dates: Binding<Set<DateComponents>> {
        Binding(
            get: { Self.components(of: days) },
            set: { days = Self.days(from: $0) }
        )
    }

    static func components(of days: Set<PlanningDay>, calendar: Calendar = .current) -> Set<DateComponents> {
        Set(days.compactMap { day in
            day.startDate(calendar: calendar).map { calendar.dateComponents([.calendar, .era, .year, .month, .day], from: $0) }
        })
    }

    static func days(from components: Set<DateComponents>, calendar: Calendar = .current) -> Set<PlanningDay> {
        Set(components.compactMap { calendar.date(from: $0) }.map {
            PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar)
        })
    }

    private var summary: String {
        switch days.count {
        case 0: String(localized: "None")
        case 1: String(localized: "1 day off")
        default: String(localized: "\(days.count) days off")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Haptic.pick.play()
                isExpanded.toggle()
            } label: {
                AdaptiveStack {
                    HabitEditorLabel("Days off")
                    Spacer(minLength: 8)
                    HabitEditorValue(summary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Days off")
            .accessibilityValue(summary)
            .accessibilityIdentifier("\(identifierPrefix).daysOff")
            if isExpanded {
                MultiDatePicker("Days off", selection: dates, in: Calendar.current.startOfDay(for: Date())...)
                    .accessibilityIdentifier("\(identifierPrefix).daysOff.calendar")
            }
        }
        .lifeBoardMotion(.localState, value: isExpanded)
    }
}
