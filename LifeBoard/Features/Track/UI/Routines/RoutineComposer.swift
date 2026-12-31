import SwiftUI

/// The routine composer over a Track store. Asking about notifications waits
/// until a routine with a reminder is saved.
struct RoutineComposerSheet: View {
    let store: TrackFoundationStore
    let routine: RoutineDefinition?
    let sourcePickerRepository: any TypedSourcePickerRepository

    var body: some View {
        RoutineComposer(
            existing: routine,
            schedule: routine.flatMap { routine in
                store.routineSchedules.first(where: { $0.routineID == routine.id })
            },
            sourcePickerRepository: sourcePickerRepository
        ) { title, steps, weekdays, daypart, reminder in
            await store.saveRoutine(
                existing: routine,
                title: title,
                steps: steps,
                weekdays: weekdays,
                daypart: daypart,
                reminderTimeMinutes: reminder
            )
            guard store.errorMessage == nil else { return false }
            if reminder != nil {
                await PermissionPrimingCoordinator.shared.offerAfterReward(
                    kind: .notifications,
                    trigger: "routine_scheduled"
                )
            }
            return true
        }
    }
}

/// Minutes after midnight, as the reminder picker's date and back.
enum RoutineReminderTime {
    static func date(minutes: Int, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    static func minutes(of date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// Where the picker starts for a time of day.
    static func suggestion(for daypart: ResolvedDaypart) -> Int {
        switch daypart {
        case .morning: 8 * 60
        case .afternoon: 13 * 60
        case .evening: 18 * 60
        case .night: 21 * 60
        }
    }
}

/// What the composer edits.
private struct RoutineDraft {
    struct Step: Identifiable {
        let id: UUID
        var title: String
        var kind: RoutineStepKind
        var durationMinutes: Double
        var isRequired: Bool
        var isSkippable: Bool
        var keepInShort: Bool
        /// Comma-separated, as typed.
        var choices: String
        var branches: [RoutineBranchCondition]
        var linkedID: UUID?
        var linkedTitle: String

        init(step: RoutineStep? = nil) {
            id = step?.id ?? UUID()
            title = step?.title ?? ""
            kind = step?.kind ?? .instruction
            durationMinutes = max(1, (step?.duration ?? 120) / 60)
            isRequired = step?.isRequired ?? true
            isSkippable = step?.isSkippable ?? false
            keepInShort = step?.isKeptInShort ?? false
            choices = step?.choices.joined(separator: ", ") ?? ""
            branches = step?.branches ?? []
            linkedID = step?.linkedEntityID
            linkedTitle = step?.linkedEntityID == nil
                ? ""
                : ((step?.kind ?? .task) == .habit ? String(localized: "Linked habit") : String(localized: "Linked task"))
        }

        var parsedChoices: [String] {
            choices.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.isEmpty == false }
        }
    }

    var title: String
    var steps: [Step]
    var weekdays: Set<Int>
    var daypart: ResolvedDaypart?
    var reminderMinutes: Int?

    init(routine: RoutineDefinition?, schedule: RoutineSchedule?) {
        title = routine?.title ?? ""
        steps = routine?.steps.map { Step(step: $0) } ?? [Step()]
        weekdays = schedule?.weekdays ?? Set(1...7)
        daypart = schedule == nil ? .morning : schedule?.daypart
        reminderMinutes = schedule?.reminderTimeMinutes
    }

    var isValid: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && weekdays.isEmpty == false
            && steps.isEmpty == false
            && RoutineValidator().validate(RoutineDefinition(title: title, steps: routineSteps)).isValid
    }

    var routineSteps: [RoutineStep] {
        steps.enumerated().map { index, draft in
            let choices: [String] = switch draft.kind {
            case .choice: draft.parsedChoices
            case .checkIn: RoutineCheckInForm(choices: draft.parsedChoices).choices
            case .task, .habit, .timer, .instruction: []
            }
            let mutation: RoutineLinkedMutationKind? = switch draft.kind {
            case .task: .completeTask
            case .habit: .completeHabitOccurrence
            case .checkIn, .timer, .instruction, .choice: nil
            }
            let laterIDs = Set(steps.dropFirst(index + 1).map(\.id))
            var step = RoutineStep(
                id: draft.id,
                title: draft.title,
                kind: draft.kind,
                ordinal: index,
                duration: draft.kind == .timer ? draft.durationMinutes * 60 : nil,
                isRequired: draft.isRequired,
                isSkippable: draft.isSkippable,
                linkedEntityID: draft.linkedID,
                linkedMutation: mutation,
                choices: choices,
                branches: draft.kind != .choice ? [] : draft.branches.filter {
                    choices.contains($0.expectedResponse) && laterIDs.contains($0.destinationStepID)
                }
            )
            step.keepInShort = draft.keepInShort ? true : nil
            return step
        }
    }

    func steps(after id: UUID) -> [Step] {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return [] }
        return Array(steps.dropFirst(index + 1))
    }

    func canMove(_ id: UUID, by offset: Int) -> Bool {
        steps.firstIndex { $0.id == id }.map { steps.indices.contains($0 + offset) } ?? false
    }

    mutating func move(_ id: UUID, by offset: Int) {
        guard let index = steps.firstIndex(where: { $0.id == id }), steps.indices.contains(index + offset) else { return }
        steps.swapAt(index, index + offset)
    }

    mutating func apply(_ kind: RoutineTemplateKind) {
        guard let template = RoutineTemplateCatalog.definition(for: kind) else { return }
        title = template.title
        steps = template.steps.map { Step(step: $0) }
        daypart = switch kind {
        case .morning, .workStart: .morning
        case .evening, .shutdown: .evening
        case .workout, .care, .custom: nil
        }
    }
}

private struct RoutineComposer: View {
    let isNew: Bool
    let sourcePickerRepository: any TypedSourcePickerRepository
    let save: (String, [RoutineStep], Set<Int>, ResolvedDaypart?, Int?) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RoutineDraft
    @State private var commitPhase: LifeBoardComposerPhase = .idle

    init(
        existing: RoutineDefinition?,
        schedule: RoutineSchedule?,
        sourcePickerRepository: any TypedSourcePickerRepository,
        save: @escaping (String, [RoutineStep], Set<Int>, ResolvedDaypart?, Int?) async -> Bool
    ) {
        isNew = existing == nil
        self.sourcePickerRepository = sourcePickerRepository
        self.save = save
        _draft = State(initialValue: RoutineDraft(routine: existing, schedule: schedule))
    }

    var body: some View {
        ComposerScaffold(
            title: isNew ? String(localized: "New routine") : String(localized: "Edit next run"),
            identifier: "track.routine.composer"
        ) {
            RoutineNameSection(draft: $draft, offersTemplates: isNew)
            RoutineScheduleSection(draft: $draft)
            RoutineStepsSection(draft: $draft, sourcePickerRepository: sourcePickerRepository)
        } commit: {
            ComposerCommitBar(
                title: isNew ? String(localized: "Create routine") : String(localized: "Save routine"),
                phase: commitPhase,
                isEnabled: draft.isValid,
                identifier: "track.routine.commit",
                action: commit
            )
        }
    }

    private func commit() {
        if case .running = commitPhase { return }
        let draft = draft
        commitPhase = .running(progress: nil)
        Task {
            let reminder = draft.daypart == nil ? nil : draft.reminderMinutes
            if await save(draft.title, draft.routineSteps, draft.weekdays, draft.daypart, reminder) {
                commitPhase = .success(receipt: .init())
                dismiss()
            } else {
                commitPhase = .recoverableFailure(.init(
                    message: String(localized: "Couldn’t save routine."),
                    recovery: .retry
                ))
            }
        }
    }
}

private struct RoutineNameSection: View {
    @Binding var draft: RoutineDraft
    let offersTemplates: Bool

    var body: some View {
        ComposerSection("Routine") {
            ComposerField(
                "Routine name",
                prompt: "Routine name",
                text: $draft.title,
                showsLabel: false,
                identifier: "track.routine.name"
            )
            if offersTemplates {
                Menu("Use template", systemImage: "sparkles.rectangle.stack") {
                    ForEach(RoutineTemplateKind.allCases.filter { $0 != .custom }, id: \.self) { kind in
                        Button(Self.title(kind)) { draft.apply(kind) }
                    }
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("track.routine.template")
            }
        }
    }

    /// Menu names only. `.shutdown` stays the stored key; the glossary retires
    /// "Shutdown" as a name, so the end-of-work routine pairs with Work start.
    private static func title(_ kind: RoutineTemplateKind) -> String {
        switch kind {
        case .morning: String(localized: "Morning")
        case .evening: String(localized: "Evening")
        case .workStart: String(localized: "Work start")
        case .shutdown: String(localized: "Work end")
        case .workout: String(localized: "Workout")
        case .care: String(localized: "Care")
        case .custom: String(localized: "Custom")
        }
    }
}

/// A reminder belongs to a routine with a time of day, so "Any time" hides it.
private struct RoutineScheduleSection: View {
    @Binding var draft: RoutineDraft

    var body: some View {
        ComposerSection("Schedule") {
            MenuRow(
                "Time of day",
                selection: $draft.daypart,
                values: [ResolvedDaypart?.none] + ResolvedDaypart.allCases.map(Optional.some),
                title: { $0?.trackDisplayName ?? String(localized: "Any time") },
                identifier: "routine.daypart"
            )
            TrackWeekdayRail(weekdays: $draft.weekdays, showsLabel: false)
            if let daypart = draft.daypart {
                Toggle("Reminder", isOn: Binding(
                    get: { draft.reminderMinutes != nil },
                    set: { draft.reminderMinutes = $0 ? RoutineReminderTime.suggestion(for: daypart) : nil }
                ))
                .toggleStyle(.lifeBoardClay)
                .accessibilityIdentifier("routine.reminder")
                if let minutes = draft.reminderMinutes {
                    DateCapsuleRow(
                        "Reminder time",
                        selection: Binding(
                            get: { RoutineReminderTime.date(minutes: minutes) },
                            set: { draft.reminderMinutes = RoutineReminderTime.minutes(of: $0) }
                        ),
                        components: [.time],
                        identifier: "routine.reminder.time"
                    )
                }
            }
        }
        .lifeBoardMotion(.localState, value: draft.reminderMinutes == nil)
    }
}

private struct RoutineStepsSection: View {
    @Binding var draft: RoutineDraft
    let sourcePickerRepository: any TypedSourcePickerRepository
    @State private var linking: LinkTarget?

    private struct LinkTarget: Identifiable { let id: UUID }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach($draft.steps) { $step in
                let id = step.id
                RoutineStepSection(
                    step: $step,
                    position: (draft.steps.firstIndex { $0.id == id } ?? 0) + 1,
                    laterSteps: draft.steps(after: id),
                    stepCount: draft.steps.count,
                    pickLink: { linking = LinkTarget(id: id) },
                    move: { draft.move(id, by: $0) },
                    remove: { draft.steps.removeAll { $0.id == id } }
                )
            }
            Button("Add step", systemImage: "plus") { draft.steps.append(.init()) }
                .buttonStyle(.lifeBoardChip)
                .frame(minHeight: 44)
                .accessibilityIdentifier("routine.step.add")
        }
        .lifeBoardMotion(.cardReflow, value: draft.steps.map(\.id))
        .sheet(item: $linking) { target in picker(for: target.id) }
    }

    private func picker(for id: UUID) -> some View {
        let isHabit = draft.steps.first { $0.id == id }?.kind == .habit
        return TypedSourcePickerView(
            title: isHabit ? String(localized: "Link habit") : String(localized: "Link task"),
            kinds: [isHabit ? .habit : .task],
            repository: sourcePickerRepository
        ) { item in
            guard let index = draft.steps.firstIndex(where: { $0.id == id }) else { return }
            draft.steps[index].linkedID = item.id
            draft.steps[index].linkedTitle = item.title
        }
    }
}

private struct RoutineStepSection: View {
    @Binding var step: RoutineDraft.Step
    let position: Int
    let laterSteps: [RoutineDraft.Step]
    let stepCount: Int
    let pickLink: () -> Void
    let move: (Int) -> Void
    let remove: () -> Void

    var body: some View {
        ComposerSection(String(localized: "Step \(position)")) {
            HStack(spacing: 8) {
                ComposerField(
                    "Step title", prompt: "Step title", text: $step.title,
                    showsLabel: false, identifier: "routine.step.title"
                )
                actions
            }
            MenuRow(
                "Type", selection: $step.kind, values: RoutineStepKind.allCases,
                title: \.displayName, identifier: "routine.step.type"
            )
            RoutineStepKindFields(step: $step, laterSteps: laterSteps, pickLink: pickLink)
            RoutineStepToggles(step: $step, offersShort: stepCount > 1)
        }
    }

    private var actions: some View {
        Menu {
            Button("Move up", systemImage: "arrow.up") { move(-1) }
                .disabled(position == 1)
            Button("Move down", systemImage: "arrow.down") { move(1) }
                .disabled(position == stepCount)
            Button("Delete step", systemImage: "trash", role: .destructive, action: remove)
                .disabled(stepCount == 1)
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
        }
        .accessibilityLabel("Actions for step \(position)")
        .accessibilityIdentifier("routine.step.actions")
    }
}

private struct RoutineStepToggles: View {
    @Binding var step: RoutineDraft.Step
    /// A short version needs a step to leave out.
    let offersShort: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Required", isOn: $step.isRequired)
            Toggle("Can skip", isOn: $step.isSkippable)
            if offersShort {
                Toggle("Keep in short", isOn: $step.keepInShort)
                    .accessibilityIdentifier("routine.step.keepInShort")
            }
        }
        .toggleStyle(.lifeBoardClay)
    }
}

/// What only this type of step needs.
private struct RoutineStepKindFields: View {
    @Binding var step: RoutineDraft.Step
    let laterSteps: [RoutineDraft.Step]
    let pickLink: () -> Void

    var body: some View {
        switch step.kind {
        case .timer:
            Stepper(
                "Duration: \(LifeBoardDuration.text(minutes: Int(step.durationMinutes)))",
                value: $step.durationMinutes,
                in: 1...120
            )
            if step.durationMinutes <= 0 {
                Text("Set at least one minute.").foregroundStyle(.secondary)
            }
        case .choice:
            ComposerField("Choices", prompt: "Tea, coffee", text: $step.choices, identifier: "routine.step.choices")
            ForEach(step.parsedChoices, id: \.self) { choice in
                MenuRow(
                    String(localized: "If “\(choice)”"),
                    selection: destination(for: choice),
                    values: [UUID?.none] + laterSteps.map { Optional($0.id) },
                    title: { id in laterSteps.first { $0.id == id }?.title ?? String(localized: "Next step") }
                )
            }
        case .checkIn:
            RoutineCheckInFormPicker(choices: $step.choices, parsed: step.parsedChoices)
        case .task, .habit:
            linkButton
        case .instruction:
            EmptyView()
        }
    }

    private var linkButton: some View {
        Button(action: pickLink) {
            HStack {
                Text(linkTitle)
                    .foregroundStyle(Color(step.linkedID == nil ? SemanticColorTokens.inkSecondary : SemanticColorTokens.inkPrimary))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("routine.step.link")
    }

    private var linkTitle: String {
        guard step.linkedID == nil else { return step.linkedTitle }
        return step.kind == .task ? String(localized: "Link a task") : String(localized: "Link a habit")
    }

    /// Where an answer leads. Nil goes to the next step.
    private func destination(for choice: String) -> Binding<UUID?> {
        Binding(
            get: { step.branches.first { $0.expectedResponse == choice }?.destinationStepID },
            set: { destinationID in
                step.branches.removeAll { $0.expectedResponse == choice }
                guard let destinationID else { return }
                step.branches.append(.init(
                    sourceStepID: step.id,
                    operation: .equals,
                    expectedResponse: choice,
                    destinationStepID: destinationID
                ))
            }
        )
    }
}
