import SwiftUI

/// A task’s optional values as chips that wrap. Tapping one opens its choices
/// under the row, ✕ clears it, and a day is never shown as a deadline.
struct TaskEditorChips: View {
    @Bindable var editor: TaskEditorStore
    let fields: [String]
    @State private var openField: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // One chip nearly fills a line at the larger sizes, so each gets its own.
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(OptionFlow(spacing: 8))
        VStack(alignment: .leading, spacing: 12) {
            layout {
                ForEach(fields, id: \.self) { chip($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if fields.contains("Duration"), let line = TaskEditorChipCopy.focusLine(for: editor.draft) {
                Text(line)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .accessibilityIdentifier("task.editor.focus-time")
            }

            if let openField {
                picker(openField)
                    .transition(.opacity)
            }
        }
        .lifeBoardMotion(.cardReflow, value: openField)
    }

    private func chip(_ field: String) -> some View {
        let value = TaskEditorChipCopy.value(
            for: field,
            draft: editor.draft,
            projectName: editor.projects.first { $0.id == editor.draft.projectID }?.name ?? editor.draft.projectName,
            lifeAreaName: editor.lifeAreas.first { $0.id == editor.draft.lifeAreaID }?.name,
            tagNames: editor.tags.filter { editor.draft.tagIDs.contains($0.id) }.map(\.name)
        )
        return ValueChip(
            label: field,
            state: value.map(ValueChipPresentation.State.filled) ?? .empty,
            systemImage: TaskEditorChipCopy.symbol(for: field),
            onEdit: { openField = openField == field ? nil : field },
            onClear: { clear(field) }
        )
        .accessibilityIdentifier("task.editor.chip.\(field.lowercased())")
    }

    private func clear(_ field: String) {
        if openField == field { openField = nil }
        var draft = editor.draft
        switch field {
        case "When": draft = TaskEditorSchedule.setting(.anytime, on: draft)
        case "Deadline": draft = TaskEditorSchedule.settingDeadline(nil, on: draft)
        case "Duration": draft = TaskEditorSchedule.settingDuration(nil, on: draft)
        case "Reminder": draft.alertReminderTime = nil
        case "Repeat": draft.repeatPattern = nil
        case "Priority": draft.priority = .low
        case "Tags": draft.tagIDs = []
        case "Project":
            // The chip names the area only when there is no project.
            if draft.projectID == ProjectConstants.inboxProjectID {
                draft.lifeAreaID = nil
            } else {
                editor.chooseProject(ProjectConstants.inboxProjectID)
                return
            }
        default: return
        }
        editor.draft = draft
    }

    @ViewBuilder
    private func picker(_ field: String) -> some View {
        switch field {
        case "When": TaskEditorWhenPicker(editor: editor).taskEditorSurface()
        case "Deadline": TaskEditorDeadlinePicker(editor: editor).taskEditorSurface()
        case "Duration": TaskEditorDurationPicker(editor: editor).taskEditorSurface()
        case "Reminder": TaskEditorReminderPicker(editor: editor).taskEditorSurface()
        case "Repeat": TaskEditorRecurrenceSection(editor: editor)
        case "Project": TaskEditorPlacePicker(editor: editor).taskEditorSurface()
        case "Priority": priorityOptions.taskEditorSurface()
        default: TaskEditorRelationsSection(editor: editor, content: .tags)
        }
    }

    private var priorityOptions: some View {
        OptionFlow(spacing: 8) {
            ForEach(TaskPriority.allCases, id: \.self) { priority in
                CaptureOptionButton(title: priority.displayName, isSelected: editor.draft.priority == priority) {
                    editor.draft.priority = priority
                }
            }
        }
    }
}

// MARK: - Pickers

private struct TaskEditorWhenPicker: View {
    @Bindable var editor: TaskEditorStore

    private var day: Date? { TaskEditorSchedule.day(of: editor.draft) }
    private var start: Date? { TaskEditorSchedule.timedStart(of: editor.draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionFlow(spacing: 8) {
                TaskEditorDayOptions(selected: day, identifierPrefix: "task.editor.when") { choose($0) }
                CaptureOptionButton(title: String(localized: "Time"), isSelected: start != nil) { toggleTime() }
                    .accessibilityIdentifier("task.editor.when.time")
            }
            DatePicker("Day", selection: Binding(get: { day ?? Date() }, set: { choose($0) }), displayedComponents: .date)
            if let start {
                DatePicker("Time", selection: Binding(get: { start }, set: { set(.timed($0)) }), displayedComponents: .hourAndMinute)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.editor.when")
    }

    private func choose(_ day: Date) {
        editor.draft = TaskEditorSchedule.settingDay(day, on: editor.draft)
    }

    private func toggleTime() {
        let chosen = day ?? Date()
        set(start == nil ? .timed(TaskWhenSelection.defaultStart(on: chosen)) : .day(chosen))
    }

    private func set(_ selection: TaskWhenSelection) {
        editor.draft = TaskEditorSchedule.setting(selection, on: editor.draft)
    }
}

/// Today and Tomorrow, the two days most often meant.
private struct TaskEditorDayOptions: View {
    let selected: Date?
    let identifierPrefix: String
    let onChoose: (Date) -> Void

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        CaptureOptionButton(title: String(localized: "Today"), isSelected: isSelected(today)) { onChoose(today) }
            .accessibilityIdentifier("\(identifierPrefix).today")
        CaptureOptionButton(title: String(localized: "Tomorrow"), isSelected: isSelected(tomorrow)) { onChoose(tomorrow) }
            .accessibilityIdentifier("\(identifierPrefix).tomorrow")
    }

    private func isSelected(_ day: Date) -> Bool {
        selected.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false
    }
}

private struct TaskEditorDeadlinePicker: View {
    @Bindable var editor: TaskEditorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionFlow(spacing: 8) {
                TaskEditorDayOptions(selected: editor.draft.dueDate, identifierPrefix: "task.editor.deadline") { set($0) }
            }
            DatePicker(
                "Deadline",
                selection: Binding(get: { editor.draft.dueDate ?? Date() }, set: { set($0) }),
                displayedComponents: .date
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.editor.deadline")
    }

    /// A deadline is a day, not a time.
    private func set(_ date: Date) {
        editor.draft = TaskEditorSchedule.settingDeadline(Calendar.current.startOfDay(for: date), on: editor.draft)
    }
}

/// Preset lengths first: getting to two hours in 5-minute steps took
/// twenty-four taps.
private struct TaskEditorDurationPicker: View {
    private static let presets = [15, 30, 45, 60, 120]
    @Bindable var editor: TaskEditorStore

    private var minutes: Int { Int(((editor.draft.estimatedDuration ?? 0) / 60).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionFlow(spacing: 8) {
                ForEach(Self.presets, id: \.self) { preset in
                    CaptureOptionButton(title: LifeBoardDuration.text(minutes: preset), isSelected: minutes == preset) {
                        set(minutes == preset ? nil : preset)
                    }
                    .accessibilityIdentifier("task.editor.estimate.\(preset)")
                }
            }
            Stepper(value: Binding(get: { max(5, minutes) }, set: { set($0) }), in: 5...1_440, step: 5) {
                Text(minutes == 0 ? String(localized: "Not set") : LifeBoardDuration.text(minutes: minutes))
                    .monospacedDigit()
            }
        }
    }

    private func set(_ minutes: Int?) {
        editor.draft = TaskEditorSchedule.settingDuration(minutes.map { TimeInterval($0 * 60) }, on: editor.draft)
    }
}

private struct TaskEditorReminderPicker: View {
    @Bindable var editor: TaskEditorStore

    var body: some View {
        let start = TaskEditorSchedule.timedStart(of: editor.draft)
        VStack(alignment: .leading, spacing: 12) {
            CaptureReminderOptions(
                due: TaskEditorSchedule.reminderBase(of: editor.draft),
                isAllDay: start == nil,
                lead: TaskEditorSchedule.reminderLead(of: editor.draft),
                hidesOff: editor.draft.alertReminderTime == nil
            ) { choice in
                editor.draft = TaskEditorSchedule.settingReminder(choice, on: editor.draft)
            }
            if let reminder = editor.draft.alertReminderTime {
                DatePicker(
                    "Reminder",
                    selection: Binding(get: { reminder }, set: { editor.draft.alertReminderTime = $0 }),
                    displayedComponents: [.date, .hourAndMinute]
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.editor.reminder")
    }
}

/// Project, its section, and the life area.
private struct TaskEditorPlacePicker: View {
    @Bindable var editor: TaskEditorStore
    @Environment(\.projectDoor) private var projectDoor

    private var sections: [TaskerProjectSection] {
        editor.sections.filter { $0.projectID == editor.draft.projectID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Project") {
                Picker("Project", selection: Binding(get: { editor.draft.projectID }, set: { editor.chooseProject($0) })) {
                    ForEach(editor.projects, id: \.id) { project in
                        Text(project.name).tag(project.id)
                    }
                }
                .labelsHidden()
            }
            if let projectDoor, editor.draft.projectID != ProjectConstants.inboxProjectID {
                Button("Open project", systemImage: "folder") {
                    Haptic.pick.play()
                    Task { await projectDoor.open(editor.draft.projectID) }
                }
                .lifeboardFont(.buttonSmall)
                .frame(minHeight: 44)
                .accessibilityIdentifier("task.editor.project.open")
            }
            TaskEditorNameField(
                prompt: "New project",
                failure: String(localized: "Couldn’t add project. Try again."),
                identifier: "task.editor.project.new",
                onAdd: { await editor.addProject(named: $0) }
            )
            if sections.isEmpty == false {
                LabeledContent("Section") {
                    Picker("Section", selection: Binding(get: { editor.draft.sectionID }, set: { editor.draft.sectionID = $0 })) {
                        Text("No section").tag(UUID?.none)
                        ForEach(sections, id: \.id) { section in
                            Text(section.name).tag(Optional(section.id))
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("task.editor.section")
                }
            }
            if editor.lifeAreas.isEmpty == false {
                LabeledContent("Life area") {
                    Picker("Life area", selection: Binding(get: { editor.draft.lifeAreaID }, set: { editor.draft.lifeAreaID = $0 })) {
                        Text("No life area").tag(UUID?.none)
                        ForEach(editor.lifeAreas, id: \.id) { area in
                            Text(area.name).tag(Optional(area.id))
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("task.editor.life-area")
                }
            }
        }
        .tint(Color(SemanticColorTokens.inkPrimary))
    }
}

/// One line that adds something by name. The words stay until it is saved.
struct TaskEditorNameField: View {
    let prompt: LocalizedStringKey
    let failure: String
    let identifier: String
    var takesFocus = false
    var onFocusChange: (Bool) -> Void = { _ in }
    let onAdd: @MainActor (String) async -> Bool

    @State private var name = ""
    @State private var isAdding = false
    @State private var didFail = false
    @FocusState private var isFocused: Bool

    private var isEmpty: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField(prompt, text: $name, prompt: Text(prompt).foregroundColor(Color(SemanticColorTokens.inkSecondary)), axis: .vertical)
                    .lineLimit(1...4)
                    .textInputAutocapitalization(.sentences)
                    .returnKey(.done, text: $name, perform: add)
                    .focused($isFocused)
                    .onChange(of: isFocused) { _, value in onFocusChange(value) }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier(identifier)
                Button("Add", action: add)
                    .lifeboardFont(.buttonSmall)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(isEmpty || isAdding)
            }
            if didFail {
                Text(failure)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.foundationDanger))
            }
        }
        .onAppear { if takesFocus { isFocused = true } }
        .onDisappear { onFocusChange(false) }
    }

    private func add() {
        guard isEmpty == false, isAdding == false else { return }
        isAdding = true
        Task {
            let submitted = name
            let isSaved = await onAdd(submitted)
            isAdding = false
            didFail = isSaved == false
            if isSaved {
                if name == submitted { name = "" }
                isFocused = true
                Haptic.commit.play()
            } else {
                Haptic.fail.play()
            }
        }
    }
}
