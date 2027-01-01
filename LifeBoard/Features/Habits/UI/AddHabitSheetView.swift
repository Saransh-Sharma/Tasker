//
//  AddHabitSheetView.swift
//  LifeBoard
//
//  A new habit: its name, a template or two, and the shared editor form.
//

import SwiftUI

public struct AddHabitSheetView: View {
    @StateObject var viewModel: AddHabitViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @Environment(\.habitDaysOffWriter) private var daysOffWriter

    private let onHabitCreated: ((UUID) -> Void)?
    private let onDismissWithoutHabit: (() -> Void)?

    @FocusState private var nameIsFocused: Bool
    @State private var showDiscardConfirmation = false
    @State private var selectedTemplateID: String?
    @State private var isMoreExpanded = false
    @State private var createdHabitID: UUID?
    @State private var didReport = false
    @State private var isFinishing = false
    @State private var snackbar: SnackbarData?

    public init(
        viewModel: AddHabitViewModel,
        onHabitCreated: ((UUID) -> Void)? = nil,
        onDismissWithoutHabit: (() -> Void)? = nil
    ) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.onHabitCreated = onHabitCreated
        self.onDismissWithoutHabit = onDismissWithoutHabit
    }

    public var body: some View {
        page
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("addHabit.view")
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(30)
            .interactiveDismissDisabled(viewModel.hasUnsavedChanges)
            // Esc behaves like Cancel, including asking before unsaved changes go.
            .escapeCancels(perform: handleCancel)
            .lifeboardSnackbar($snackbar)
            .onAppear(perform: start)
            .onDisappear {
                guard didReport == false else { return }
                // Closed after the habit saved but its days off did not.
                if let createdHabitID { onHabitCreated?(createdHabitID) } else { onDismissWithoutHabit?() }
            }
    }

    private var page: some View {
        VStack(spacing: 0) {
            HabitEditorBar(
                canSave: viewModel.canSubmit, isSaving: viewModel.isSaving || isFinishing,
                onCancel: handleCancel, onSave: handleCreate
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HabitNameSection(
                        name: $viewModel.habitName,
                        isFocused: $nameIsFocused,
                        selectedTemplateID: selectedTemplateID,
                        onSubmit: handleCreate,
                        onPickTemplate: apply
                    )
                    form
                    if let message = viewModel.errorMessage ?? viewModel.reminderWindowValidationError {
                        HabitInlineError(message: message)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: viewModel.draft.amountChoice) { _, _ in nameIsFocused = false }
            .onChange(of: viewModel.draft.hasReminder) { _, _ in nameIsFocused = false }
            .onChange(of: viewModel.draft.frequency.choice) { _, _ in nameIsFocused = false }
        }
        .lifeboardReadableContent(maxWidth: layoutClass.isPad ? 680 : .infinity, alignment: .center)
        .background(Color(SemanticColorTokens.foundationCanvas).ignoresSafeArea())
        .confirmationDialog("Discard changes?", isPresented: $showDiscardConfirmation, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your changes won’t be saved.")
        }
    }

    private var form: some View {
        HabitEditorForm(
            draft: $viewModel.draft,
            isMoreExpanded: $isMoreExpanded,
            lifeAreas: viewModel.lifeAreas,
            projects: viewModel.projects,
            iconOptions: viewModel.availableIconOptions,
            identifierPrefix: "addHabit"
        ) {
            if daysOffWriter != nil {
                HabitDaysOffSection(days: $viewModel.daysOff, identifierPrefix: "addHabit")
            }
        }
    }
}

extension AddHabitSheetView {
    private func start() {
        viewModel.loadIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard layoutClass == .phone, selectedTemplateID == nil, viewModel.habitName.isEmpty else { return }
            nameIsFocused = true
        }
    }

    /// A template fills the form; it does not lock it.
    private func apply(_ template: HabitTemplate) {
        selectedTemplateID = template.id
        nameIsFocused = false
        viewModel.applyPrefill(HabitTemplateCatalog.prefill(
            for: template,
            lifeAreaID: viewModel.selectedLifeAreaID,
            projectID: viewModel.selectedProjectID
        ))
    }

    private func handleCancel() {
        // No haptic: cancelling is not an event worth a buzz.
        if viewModel.hasUnsavedChanges, createdHabitID == nil {
            showDiscardConfirmation = true
        } else {
            dismiss()
        }
    }

    private func handleCreate() {
        // Saved already, only its days off are missing: Done tries those again.
        if let createdHabitID {
            Task { await finish(createdHabitID) }
            return
        }
        guard viewModel.canSubmit else { return }
        viewModel.createHabit { result in
            Task { @MainActor in
                switch result {
                case .success(let habit):
                    createdHabitID = habit.id
                    await finish(habit.id)
                case .failure:
                    Haptic.fail.play()
                    // The area is the one thing Done cannot always fill in.
                    if viewModel.selectedLifeAreaID == nil { isMoreExpanded = true }
                    snackbar = SnackbarData(message: String(localized: "Couldn’t save habit. Try again."), autoDismissSeconds: 4)
                }
            }
        }
    }

    /// The habit is saved; its days off follow, then the sheet closes.
    private func finish(_ habitID: UUID) async {
        guard !isFinishing, !didReport else { return }
        isFinishing = true
        defer { isFinishing = false }
        do {
            try await daysOffWriter?.save(viewModel.daysOff, for: habitID)
        } catch {
            Haptic.fail.play()
            snackbar = SnackbarData(message: String(localized: "Couldn’t save days off. Try again."), autoDismissSeconds: 4)
            return
        }
        didReport = true
        onHabitCreated?(habitID)
        Haptic.commit.play()
        dismiss()
    }
}

/// Cancel, the title, and Done, which only waits for a name.
private struct HabitEditorBar: View {
    let canSave: Bool
    let isSaving: Bool
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button("Cancel", action: onCancel)
                .font(.lifeboard(.callout))
                .foregroundStyle(Color.lifeboard.textSecondary)
                .minimumHitTarget()
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("addHabit.cancelButton")
            Spacer(minLength: 8)
            Text("New habit")
                .font(.lifeboard(.headline))
                .foregroundStyle(Color.lifeboard.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button(action: onSave) {
                Text("Done")
                    .font(.lifeboard(.bodyEmphasis))
                    .foregroundStyle(canSave ? Color.lifeboard.accentPrimary : Color.lifeboard.textQuaternary)
                    .opacity(isSaving ? 0 : 1)
                    .overlay { if isSaving { ProgressView().controlSize(.small) } }
                    .minimumHitTarget()
            }
            .disabled(canSave == false)
            // ⌘Return, not Return: Return belongs to the name field.
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityIdentifier("addHabit.createButton")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}
