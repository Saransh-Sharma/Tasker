import SwiftUI

/// The answer being given in the runner, tied to the step it belongs to.
///
/// Asking for another step's answer returns nil, so nothing has to be cleared
/// when the step changes.
struct RoutineStepAnswer: Equatable {
    private var stepID: UUID?
    private var value: String?

    /// What the control shows for a step, exactly as typed.
    func value(for stepID: UUID?) -> String? {
        guard let stepID, stepID == self.stepID else { return nil }
        return value
    }

    /// What is saved with the run: trimmed, and nil when there is no answer.
    func response(for stepID: UUID?) -> String? {
        guard let text = value(for: stepID)?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.isEmpty == false else { return nil }
        return text
    }

    mutating func set(_ value: String?, for stepID: UUID) {
        self.stepID = stepID
        self.value = value
    }
}

/// How a check-in step is answered. Stored as the step's `choices`; a step with
/// none, which is every check-in made before this existed, takes a note.
enum RoutineCheckInForm: String, CaseIterable, Hashable, Sendable {
    case note
    case scale
    case yesNo

    init(choices: [String]) {
        self = Self.allCases.first { $0.choices == choices } ?? .note
    }

    var choices: [String] {
        switch self {
        case .note: []
        case .scale: (1...5).map(String.init)
        case .yesNo: [String(localized: "Yes"), String(localized: "No")]
        }
    }

    var displayName: String {
        switch self {
        case .note: String(localized: "Note")
        case .scale: String(localized: "1–5")
        case .yesNo: String(localized: "Yes or no")
        }
    }
}

struct RoutineRecordedAnswer: Identifiable, Equatable {
    let id: UUID
    let title: String
    let answer: String
}

extension RoutineRun {
    /// Answers kept in `RoutineStepEvent.response`. A skipped step holds its
    /// reason in the same field, which is not an answer.
    var recordedAnswers: [RoutineRecordedAnswer] {
        events.compactMap { event in
            guard event.wasSkipped == false,
                  let response = event.response, response.isEmpty == false,
                  let step = versionSnapshot.steps.first(where: { $0.id == event.stepID })
            else { return nil }
            let isScale = step.kind == .checkIn && RoutineCheckInForm(choices: step.choices) == .scale
            return RoutineRecordedAnswer(id: event.id, title: step.title, answer: isScale ? "\(response)/5" : response)
        }
    }
}

/// The runner's answer control: a rail or a field for a check-in, a menu for a
/// choice, and nothing for steps that ask nothing.
struct RoutineStepAnswerControl: View {
    let step: RoutineStep
    @Binding var response: String?

    var body: some View {
        if step.kind == .checkIn {
            if step.choices.isEmpty {
                ComposerField(
                    "Answer",
                    prompt: step.needsAnswer ? String(localized: "Answer") : String(localized: "Optional"),
                    text: text,
                    shape: .prose(lineLimit: 1...4),
                    showsLabel: false,
                    identifier: "track.routine.answer"
                )
            } else {
                OptionRail(
                    "Answer",
                    selection: text,
                    values: step.choices,
                    identifierPrefix: "track.routine.answer",
                    title: { $0 },
                    showsLabel: false
                )
            }
        } else if step.choices.isEmpty == false {
            Menu {
                ForEach(step.choices, id: \.self) { choice in
                    Button(choice) { response = choice }
                }
            } label: {
                LabeledContent("Response", value: response ?? String(localized: "Choose"))
            }
            .frame(minHeight: 44)
        }
    }

    private var text: Binding<String> {
        Binding(get: { response ?? "" }, set: { response = $0 })
    }
}

/// The composer's choice of answer for a check-in step.
struct RoutineCheckInFormPicker: View {
    /// The draft step's comma-separated choices.
    @Binding var choices: String
    let parsed: [String]

    var body: some View {
        MenuRow(
            "Answer",
            selection: Binding(
                get: { RoutineCheckInForm(choices: parsed) },
                set: { choices = $0.choices.joined(separator: ", ") }
            ),
            values: RoutineCheckInForm.allCases,
            title: \.displayName,
            identifier: "routine.step.answer"
        )
    }
}

/// One past run: when, how it ended, and what was answered.
struct RoutineRunHistoryRow: View {
    let run: RoutineRun

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(
                run.startedAt.formatted(date: .abbreviated, time: .shortened),
                value: run.status.displayName
            )
            ForEach(run.recordedAnswers) { item in
                Text("\(item.title) · \(item.answer)")
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
