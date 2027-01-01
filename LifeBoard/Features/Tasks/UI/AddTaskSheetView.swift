//
//  AddTaskSheetView.swift
//  LifeBoard
//

import SwiftUI
import UIKit

public struct AddTaskSheetView: View {
    @StateObject private var viewModel: AddTaskViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.lifeboardTokens) private var tokens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeboardLayoutClass) private var layoutClass

    private let onTaskCreated: ((UUID) -> Void)?
    private let onDismissWithoutTask: (() -> Void)?

    @FocusState private var titleFieldFocused: Bool
    @FocusState private var descriptionFieldFocused: Bool
    @State private var selectedDetent: PresentationDetent = .medium
    @State private var showDiscardConfirmation = false
    @State private var showAddAnother = false
    @State private var successFlash = false
    @State private var didCreateTask = false
    @State private var pendingBehavior: TaskSubmissionBehavior?
    @State private var successResetTask: Task<Void, Never>?
    @State private var showTimeEditor = false
    @State private var showDetails = false
    @State private var didAttemptSave = false
    @State private var didAutoFocusTitleField = false
    @State private var previewPop = false
    @State private var previewPopTask: Task<Void, Never>?

    private var spacing: SemanticSpacingTokens { tokens.spacing }
    // The iPad form sheet is 580 points wide and resolves to the phone
    // layout. Its medium height cuts through the first row of date controls.
    private var needsFullHeight: Bool {
        UIDevice.current.userInterfaceIdiom != .phone
    }
    private var canCreate: Bool {
        viewModel.viewState.canSubmit && !viewModel.isLoading
    }
    private var isPreviewAwaiting: Bool {
        viewModel.taskName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func triggerPreviewPop() {
        guard !reduceMotion else { return }
        previewPopTask?.cancel()
        withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) { previewPop = true }
        previewPopTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard Task.isCancelled == false else { return }
            withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) { previewPop = false }
        }
    }

    public init(
        viewModel: AddTaskViewModel,
        onTaskCreated: ((UUID) -> Void)? = nil,
        onDismissWithoutTask: (() -> Void)? = nil
    ) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.onTaskCreated = onTaskCreated
        self.onDismissWithoutTask = onDismissWithoutTask
    }

    public var body: some View {
        VStack(spacing: 0) {
            // One primary action: "Add task" at the bottom. The bar's own
            // "Done" duplicated it; ⌘Return now lives on the bottom button.
            AddTaskNavigationBar(
                containerMode: .sheet,
                title: "New task",
                canSave: canCreate,
                showsSave: false,
                onCancel: handleCancel,
                onSave: handleCreate
            )
            .padding(.horizontal, spacing.s16)
            .padding(.top, spacing.s8)

            // Outside the scroll view: raising the keyboard scrolled the field
            // half under the bar.
            VStack(spacing: spacing.s8) {
                AddTaskTitleField(
                    text: $viewModel.taskName,
                    isFocused: $titleFieldFocused,
                    placeholder: "Task name",
                    onSubmit: handleCreate
                )

                if let validationText {
                    AddTaskErrorView(message: validationText)
                        .accessibilityIdentifier("addTask.validation")
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, spacing.s16)
            .padding(.top, spacing.s8)
            .lifeBoardMotion(.localState, value: validationText)

            ScrollView {
                VStack(spacing: spacing.s16) {
                    TaskTimelinePreview(
                        title: viewModel.taskName,
                        scheduledStartAt: viewModel.scheduledStartAt,
                        scheduledEndAt: viewModel.scheduledEndAt,
                        dueDate: viewModel.plannedDate,
                        duration: viewModel.estimatedDuration,
                        lifeArea: selectedLifeArea,
                        isAwaiting: isPreviewAwaiting,
                        action: { showTimeEditor = true }
                    )
                    .scaleEffect(previewPop && !reduceMotion ? 1.03 : 1.0)
                    .animation(MotionProfile.localState.animation(reduceMotion: reduceMotion), value: previewPop)
                    .cardEntrance(index: 0)

                    // What the title will become, before it is saved: "Call mom
                    // tomorrow 3pm #family" files a dated, tagged task.
                    if let parsed = viewModel.typedTitleParse {
                        AddTaskUnderstoodLine(parsed: parsed)
                            .transition(.opacity)
                    }

                    TaskEssentials(
                        viewModel: viewModel,
                        scheduledStartAt: viewModel.scheduledStartAt,
                        scheduledEndAt: viewModel.scheduledEndAt,
                        dueDate: viewModel.plannedDate,
                        duration: $viewModel.estimatedDuration,
                        selectedLifeArea: selectedLifeArea,
                        onEditTime: { showTimeEditor = true }
                    )
                    .cardEntrance(index: 1)

                    CalmInlineReveal(
                        title: "Refine",
                        collapsedHint: detailsSummary,
                        isExpanded: $showDetails,
                        accessibilityID: "addTask.detailsDisclosure",
                        onToggle: toggleDetails
                    ) {
                        AddTaskDetails(
                            viewModel: viewModel,
                            descriptionFocused: $descriptionFieldFocused,
                            onExpand: expandSheet
                        )
                    }
                    .cardEntrance(index: 2)
                }
                .padding(.horizontal, spacing.s16)
                .padding(.top, spacing.s12)
                .padding(.bottom, spacing.s20)
            }

            AddTaskCreateButton(
                isEnabled: canCreate,
                isLoading: viewModel.isLoading,
                successFlash: successFlash,
                showAddAnother: showAddAnother,
                buttonTitle: "Add task",
                submitsWithCommandReturn: true,
                onCreateAction: handleCreate,
                onAddAnotherAction: handleAddAnother
            )
            .accessibilityIdentifier("addTask.createButton")
            .padding(.top, needsFullHeight ? spacing.s8 : 0)
            .padding(.horizontal, spacing.s16)
            .padding(.bottom, spacing.s16)
        }
        .lifeboardReadableContent(maxWidth: layoutClass.isPad ? 720 : .infinity, alignment: .center)
        .background(AddTaskBackground().ignoresSafeArea())
        // `.contain` makes the sheet's root a real accessibility container, so
        // "addTask.view" is reachable (a bare stack never is) and its children
        // keep their own identifiers instead of inheriting this one.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("addTask.view")
        .observeScenicPanel("capture")
        // On the root so it is an ancestor of every field: the Mac's
        // accessibility cancel and VoiceOver's scrub reach Cancel from anywhere.
        .accessibilityAction(.escape, handleCancel)
        // Esc with the title field focused: same path as Cancel, so unsaved
        // changes still ask first.
        .escapeCancels(perform: handleCancel)
        .presentationDetents(
            needsFullHeight ? [.large] : [.medium, .large],
            selection: needsFullHeight ? .constant(.large) : $selectedDetent
        )
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.modal)
        .presentationBackground(.clear)
        .interactiveDismissDisabled(viewModel.hasUnsavedChanges)
        .sheet(isPresented: $showTimeEditor) {
            TaskTimeEditorSheet(viewModel: viewModel)
        }
        .confirmationDialog(
            "Discard changes?",
            isPresented: $showDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) {
                dismiss()
            }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your changes will be lost.")
        }
        .overlay(
            Color.lifeboard(.statusSuccess)
                .opacity(successFlash ? 0.06 : 0)
                .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: successFlash)
                .allowsHitTesting(false)
        )
        .onAppear(perform: handleAppear)
        .onDisappear {
            successResetTask?.cancel()
            previewPopTask?.cancel()
            if didCreateTask == false {
                onDismissWithoutTask?()
            }
        }
        .onChange(of: viewModel.lastCreatedTaskID) { _, taskID in
            guard let taskID, let pendingBehavior else { return }
            handleCreatedTask(taskID, behavior: pendingBehavior)
        }
        .onChange(of: isPreviewAwaiting) { _, isEmpty in if isEmpty == false { didAttemptSave = false } }
        // The preview settles on structural changes (time, duration); title
        // typing updates the preview text under a quiet content transition,
        // so the card no longer pops on every keystroke.
        .onChange(of: viewModel.scheduledStartAt) { _, _ in triggerPreviewPop() }
        .onChange(of: viewModel.estimatedDuration) { _, _ in triggerPreviewPop() }
        .onChange(of: viewModel.selectedLifeAreaID) { _, _ in triggerPreviewPop() }
    }

    private var selectedLifeArea: LifeArea? {
        guard let id = viewModel.selectedLifeAreaID else { return nil }
        return viewModel.lifeAreas.first { $0.id == id }
    }

    private var validationText: String? {
        if let error = viewModel.errorMessage {
            return error
        }
        return ValidationError.shown(from: viewModel.validationErrors, didAttemptSave: didAttemptSave)?.errorDescription
    }

    private var detailsSummary: String {
        var parts: [String] = []
        if viewModel.selectedProjectID != ProjectConstants.inboxProjectID {
            parts.append(viewModel.selectedProject)
        }
        if viewModel.taskDetails.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            parts.append(String(localized: "Notes"))
        }
        if viewModel.selectedPriority != .low {
            parts.append(String(localized: "\(viewModel.selectedPriority.displayName) priority"))
        }
        if viewModel.selectedTagIDs.isEmpty == false {
            parts.append(viewModel.selectedTagIDs.count == 1 ? String(localized: "1 tag") : String(localized: "\(viewModel.selectedTagIDs.count) tags"))
        }
        return parts.isEmpty ? String(localized: "Project, notes, tags and more") : parts.joined(separator: ", ")
    }

    private func handleAppear() {
        if viewModel.scheduledStartAt == nil, viewModel.hasExplicitSchedule == false {
            viewModel.restoreDefaultSchedule()
        }
        if ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_TEST_README_LIFE_OS_TOUR") {
            titleFieldFocused = false
            return
        }
        guard layoutClass == .phone, didAutoFocusTitleField == false else { return }
        didAutoFocusTitleField = true
        // Immediately: the keyboard rises with the sheet instead of a beat
        // after it, so the first keystroke is never lost.
        titleFieldFocused = true
    }

    private func handleCancel() {
        Haptic.pick.play()
        if viewModel.hasUnsavedChanges {
            showDiscardConfirmation = true
        } else {
            dismiss()
        }
    }

    private func handleCreate() {
        guard canCreate else {
            if isPreviewAwaiting {
                didAttemptSave = true
                viewModel.validateInput()
                titleFieldFocused = true
            }
            return
        }
        pendingBehavior = .dismiss
        showAddAnother = false
        submit()
    }

    private func handleAddAnother() {
        guard canCreate else { return }
        pendingBehavior = .addAnother
        showAddAnother = false
        submit()
    }

    /// Applies what the title says (date, time, tags, project, priority)
    /// before saving, the way the composer and the Inbox already do.
    private func submit() {
        applyUITestDeadlineIfRequested()
        Task { @MainActor in
            await viewModel.applyTypedTitleParse()
            viewModel.createTask()
        }
    }

    /// UI tests only. Add Task schedules a task but never gives it a deadline
    /// ("when is not deadline"), and Home's Tasks card lists due tasks, so the
    /// suites that complete, undo and delete from that card launch with
    /// `-LIFEBOARD_TEST_NEW_TASKS_DUE_TODAY` to make a new task due today.
    private func applyUITestDeadlineIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-UI_TESTING"),
              arguments.contains("-LIFEBOARD_TEST_NEW_TASKS_DUE_TODAY"),
              viewModel.dueDate == nil else { return }
        viewModel.dueDate = Calendar.current.startOfDay(for: Date())
    }

    private func handleCreatedTask(_ taskID: UUID, behavior: TaskSubmissionBehavior) {
        pendingBehavior = nil
        didCreateTask = true
        onTaskCreated?(taskID)

        switch behavior {
        case .dismiss:
            // After the task exists: `lastCreatedTaskID` only changes on a
            // successful save.
            Haptic.commit.play()
            dismiss()
        case .addAnother:
            runSuccessReset {
                viewModel.resetForm()
                showAddAnother = true
                showDetails = false
                selectedDetent = .medium
            }
        }
    }

    private func runSuccessReset(afterReset: @escaping @MainActor () -> Void) {
        successResetTask?.cancel()
        Haptic.commit.play()
        withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) {
            successFlash = true
        }
        successResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard Task.isCancelled == false else { return }
            withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) {
                successFlash = false
                afterReset()
            }
        }
    }

    private func toggleDetails() {
        withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
            showDetails.toggle()
        }
        if showDetails {
            expandSheet()
        }
    }

    private func expandSheet() {
        Haptic.pick.play()
        withAnimation(MotionProfile.route.animation(reduceMotion: reduceMotion)) {
            selectedDetent = .large
        }
    }
}

/// "Understood: Tomorrow, 3:00 PM · #family" under the title field.
private struct AddTaskUnderstoodLine: View {
    let parsed: ParsedCapture

    private var parts: [String] {
        var values: [String] = []
        if let date = parsed.dueDate {
            values.append(parsed.isAllDay
                ? date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
                : date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))
        }
        if let duration = parsed.duration { values.append(LifeBoardDuration.text(seconds: duration)) }
        if parsed.repeatPattern != nil { values.append("Repeats") }
        if let priority = parsed.priority { values.append("\(priority.displayName) priority") }
        if let project = parsed.projectName { values.append("+\(project)") }
        values.append(contentsOf: parsed.tags.map { "#\($0)" })
        if let context = parsed.context { values.append("@\(context)") }
        return values
    }

    var body: some View {
        Label {
            Text("Found: \(parts.joined(separator: " · "))")
        } icon: {
            Image(systemName: "text.badge.checkmark")
        }
        .font(.lifeboard(.caption1))
        .foregroundStyle(Color.lifeboard(.textSecondary))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("addTask.understood")
    }
}

private enum TaskSubmissionBehavior {
    case dismiss
    case addAnother
}

struct LifeAreaPicker: View {
    @ObservedObject var viewModel: AddTaskViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ComposerOptionGrid(
            title: "Life area",
            helperText: nil,
            options: viewModel.lifeAreas.map {
                ComposerOption(
                    id: $0.id,
                    title: $0.name,
                    icon: $0.icon,
                    accentHex: LifeAreaColorPalette.normalizeOrMap(hex: $0.color, for: $0.id)
                )
            },
            selectedID: viewModel.selectedLifeAreaID,
            noneOptionTitle: "Any area",
            emptyStateText: viewModel.lifeAreas.isEmpty ? String(localized: "No life areas yet") : nil,
            accessibilityIdentifier: "addTask.lifeAreaSelector"
        ) { selectedID in
            withAnimation(MotionProfile.selection.animation(reduceMotion: reduceMotion)) {
                viewModel.selectedLifeAreaID = selectedID
            }
        }
    }
}

private struct AddTaskDetails: View {
    @ObservedObject var viewModel: AddTaskViewModel
    @FocusState.Binding var descriptionFocused: Bool
    let onExpand: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            CalmFieldGroup(title: "Notes") {
                AddTaskDescriptionField(
                    text: $viewModel.taskDetails,
                    isFocused: $descriptionFocused
                )
            }

            CalmFieldGroup(title: "Organize") {
                if viewModel.filteredProjectsForSelectedLifeArea.isEmpty == false {
                    AddTaskEntityPicker(
                        label: "Project",
                        items: viewModel.filteredProjectsForSelectedLifeArea.map {
                            AddTaskEntityPickerItem(id: $0.id, name: $0.name, icon: nil, accentHex: nil)
                        },
                        selectedID: Binding(
                            get: {
                                viewModel.selectedProjectID == ProjectConstants.inboxProjectID ? nil : viewModel.selectedProjectID
                            },
                            set: { viewModel.selectProject(id: $0) }
                        )
                    )
                }

                AddTaskPriorityPicker(selectedPriority: $viewModel.selectedPriority)

                if viewModel.sections.isEmpty == false {
                    AddTaskEntityPicker(
                        label: "Section",
                        items: viewModel.sections.map {
                            AddTaskEntityPickerItem(id: $0.id, name: $0.name, icon: nil, accentHex: nil)
                        },
                        selectedID: $viewModel.selectedSectionID
                    )
                }

                AddTaskTagMultiSelect(
                    tags: viewModel.tags,
                    selectedTagIDs: $viewModel.selectedTagIDs,
                    onCreateTag: { name, completion in
                        viewModel.createTag(name: name) { didCreate in
                            completion(didCreate)
                        }
                    }
                )

                AddTaskEnumChipRow(
                    label: "Energy",
                    displayName: { $0.displayName },
                    icon: { $0.emoji.isEmpty ? "bolt" : $0.emoji },
                    selected: $viewModel.selectedEnergy
                )

                AddTaskRepeatEditor(repeatPattern: $viewModel.repeatPattern)
            }

            TaskEditorSectionCard(
                section: .relationships,
                summary: viewModel.relationshipsSummary,
                isExpanded: viewModel.isSectionExpanded(.relationships)
            ) {
                viewModel.toggleSection(.relationships)
                if viewModel.isSectionExpanded(.relationships) {
                    viewModel.loadRelationshipTaskOptionsIfNeeded()
                    onExpand()
                }
            } content: {
                VStack(spacing: 12) {
                    if viewModel.availableParentTasks.isEmpty == false {
                        AddTaskTaskPicker(
                            label: "Parent task",
                            tasks: viewModel.availableParentTasks,
                            selectedTaskID: $viewModel.selectedParentTaskID
                        )
                    }
                    if viewModel.availableDependencyTasks.isEmpty == false {
                        AddTaskDependenciesPicker(
                            tasks: viewModel.availableDependencyTasks,
                            selectedTaskIDs: $viewModel.selectedDependencyTaskIDs,
                            dependencyKind: $viewModel.selectedDependencyKind
                        )
                    }
                }
            }
        }
    }
}

private struct TaskTimeEditorSheet: View {
    @ObservedObject var viewModel: AddTaskViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draftDate: Date = Date()

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                DatePicker(
                    "Start",
                    selection: $draftDate,
                    in: Date()...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.graphical)
                .tint(Color.lifeboard(.accentPrimary))
                .accessibilityIdentifier("addTask.schedule.timePicker")

                TaskTimelinePreview(
                    title: viewModel.taskName,
                    scheduledStartAt: draftDate,
                    scheduledEndAt: draftDate.addingTimeInterval(viewModel.estimatedDuration ?? AddTaskViewModel.defaultEstimatedDuration),
                    duration: viewModel.estimatedDuration,
                    lifeArea: selectedLifeArea,
                    action: {}
                )
                .allowsHitTesting(false)
            }
            .padding(20)
            .background(AddTaskBackground().ignoresSafeArea())
            .navigationTitle("Task time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .bottomBar) {
                    // A task does not need a slot. "Anytime" keeps the chosen day
                    // (unless it is today) and drops the time.
                    Button("Anytime") {
                        let isToday = Calendar.current.isDateInToday(draftDate)
                        viewModel.setAnytime(on: isToday ? nil : draftDate)
                        dismiss()
                    }
                    .accessibilityIdentifier("addTask.schedule.anytime")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set") {
                        viewModel.setScheduledDate(draftDate)
                        viewModel.setScheduledStartTime(draftDate)
                        dismiss()
                    }
                    .accessibilityIdentifier("addTask.schedule.timePickerConfirm")
                }
            }
        }
        .accessibilityIdentifier("addTask.schedule.timePickerSheet")
        .onAppear {
            draftDate = viewModel.scheduledStartAt
                ?? viewModel.plannedDate.map { day in
                    let time = AddTaskViewModel.defaultScheduledStart()
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                    return Calendar.current.date(bySettingHour: parts.hour ?? 9, minute: parts.minute ?? 0, second: 0, of: day) ?? time
                }
                ?? AddTaskViewModel.defaultScheduledStart()
        }
    }

    private var selectedLifeArea: LifeArea? {
        guard let id = viewModel.selectedLifeAreaID else { return nil }
        return viewModel.lifeAreas.first { $0.id == id }
    }
}

private struct AddTaskErrorView: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.lifeboard(.callout))
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .symbolRenderingMode(.multicolor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .lifeBoardClaySurface(.resting, cornerRadius: Radius.card, fill: Color.lifeboard(.statusWarning).opacity(0.14))
    }
}

/// Borrow the host's light through the sheet material without starting a
/// second landscape behind the keyboard or the nested date picker.
private struct AddTaskBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let solid = opaque || contrast == .increased || typeSize.isAccessibilitySize
        Color.lifeboard(.bgCanvas)
            .opacity(solid ? 1 : 0.70)
            .background(.regularMaterial)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
