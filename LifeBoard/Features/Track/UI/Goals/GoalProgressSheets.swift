import LifeBoardUI
import SwiftUI

/// Sets what a measured goal reads now.
struct GoalProgressSheet: View {
    let goal: GoalDefinition
    /// In the goal's stored unit.
    let onSave: (Double) -> Void
    @State private var text: String
    @Environment(\.dismiss) private var dismiss

    init(goal: GoalDefinition, current: Double?, onSave: @escaping (Double) -> Void) {
        self.goal = goal
        self.onSave = onSave
        _text = State(initialValue: current.map { GoalNumber.text($0 / Self.scale(goal)) } ?? "")
    }

    /// Time is stored in seconds and typed in minutes.
    private static func scale(_ goal: GoalDefinition) -> Double { goal.type == .duration ? 60 : 1 }

    private var unit: String {
        goal.type == .duration ? String(localized: "minutes") : goal.unitLabel ?? String(localized: "Amount")
    }

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Set progress"),
            confirmTitle: String(localized: "Save"),
            isConfirmEnabled: GoalNumber.value(text) != nil,
            titleDisplayMode: .inline,
            detents: [.medium, .large],
            identifier: "goal.progress.sheet",
            onConfirm: save
        ) {
            ComposerSection(goal.title) {
                ComposerField(
                    "Progress",
                    prompt: unit,
                    text: $text,
                    keyboard: .decimalPad,
                    showsLabel: false,
                    identifier: "goal.progress.value"
                )
            }
        }
    }

    private func save() {
        guard let value = GoalNumber.value(text) else { return }
        onSave(value * Self.scale(goal))
        dismiss()
    }
}

struct GoalDateSheet: View {
    let title: String
    let onSave: (Date) -> Void
    @State private var date: Date
    @Environment(\.dismiss) private var dismiss

    init(goal: GoalDefinition, onSave: @escaping (Date) -> Void) {
        title = goal.title
        self.onSave = onSave
        _date = State(initialValue: goal.targetDate ?? GoalForm.defaultDate())
    }

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Change date"),
            confirmTitle: String(localized: "Save"),
            titleDisplayMode: .inline,
            detents: [.medium, .large],
            identifier: "goal.date.sheet",
            onConfirm: {
                onSave(date)
                dismiss()
            }
        ) {
            ComposerSection(title) {
                DateCapsuleRow("Due", selection: $date, components: [.date], identifier: "goal.date.value")
            }
        }
    }
}

enum GoalNumber {
    static func value(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        return Double(trimmed).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }

    static func text(_ value: Double) -> String {
        value.formatted(
            .number.grouping(.never).precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US_POSIX"))
        )
    }
}
