import SwiftUI

/// Under the deck: the four ways on for a task that would move a third time,
/// then the receipt for the answer.
///
/// An answer is saved at once, so its receipt stays here with its own Undo
/// while the next card comes up.
struct DayCloseThirdMove: View {
    private struct Answered: Equatable {
        let result: MoveResult
        let receipt: ActionReceiptPresentation
    }

    let store: DayCloseStore
    let onOpenFocus: ((UUID) -> Void)?

    @Environment(\.focusQuickStart) private var focusQuickStart
    @State private var answered: Answered?
    @State private var failure: String?
    @State private var isSaving = false
    @State private var picksDay = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let task = store.currentCard, store.isAskingThirdMove(task.id) { choices(for: task) }
            if let failure {
                Text(failure)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            if let answered {
                ReceiptBar(
                    answered.receipt,
                    undo: { undo(answered) },
                    onDismiss: { self.answered = nil }
                )
                .accessibilityIdentifier("dayClose.thirdMove.receipt")
            }
        }
    }

    private func choices(for task: PlanningTaskSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ThirdMoveCard(
                title: task.title,
                moveCount: store.evening.moveCounts[task.id] ?? 0,
                since: store.evening.movedSince[task.id],
                offersFocus: focusQuickStart != nil && onOpenFocus != nil,
                onPickDay: { picksDay = true },
                onChoose: { answer($0, for: task) }
            )
            // The one other way out the card does not offer.
            Button {
                store.decide(.doneAnyway, for: task.id)
                Haptic.pick.play()
            } label: {
                Label(DayCloseDirection.doneAnyway.title, systemImage: DayCloseDirection.doneAnyway.symbolName)
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityIdentifier("dayClose.thirdMove.doneAnyway")
        }
        .dayCloseCard()
        .disabled(isSaving)
        .sheet(isPresented: $picksDay) {
            DayCloseDayPicker(firstDay: store.tomorrowStart ?? store.calendar.startOfDay(for: HomeReferenceClock.now)) { answer(.day($0), for: task) }
        }
    }

    private func answer(_ choice: ThirdMoveChoice, for task: PlanningTaskSummary) {
        guard isSaving == false else { return }
        isSaving = true
        failure = nil
        Task {
            defer { isSaving = false }
            guard let result = try? await store.answerThirdMove(choice, for: task.id) else {
                Haptic.fail.play()
                failure = String(localized: "Couldn’t move task. Try again.")
                return
            }
            if let receiptID = result.receiptID, let text = result.receiptText {
                answered = Answered(result: result, receipt: ActionReceiptPresentation(id: receiptID, message: text))
            }
            Haptic.commit.play()
            if choice == .firstTenMinutes { await startFocus(on: task.id) }
        }
    }

    private func startFocus(on taskID: UUID) async {
        let outcome = await focusQuickStart?.start(
            taskID: taskID, estimate: ThirdMoveChoice.focusDuration, origin: .home
        )
        guard let sessionID = outcome?.sessionID else {
            Haptic.fail.play()
            failure = String(localized: "Couldn’t start focus. Try again.")
            return
        }
        onOpenFocus?(sessionID)
    }

    private func undo(_ undone: Answered) {
        Task {
            do {
                try await store.undoThirdMove(undone.result)
                answered = nil
                failure = nil
            } catch {
                Haptic.fail.play()
                // The bar dismisses itself on Undo; bring it back to try again.
                answered = undone
                failure = String(localized: "Couldn’t undo move. Try again.")
            }
        }
    }
}

/// "Pick a day…": tomorrow or later.
private struct DayCloseDayPicker: View {
    let onPick: (Date) -> Void

    let firstDay: Date
    @State private var day: Date
    @Environment(\.dismiss) private var dismiss

    init(firstDay: Date, onPick: @escaping (Date) -> Void) {
        self.firstDay = firstDay
        self.onPick = onPick
        _day = State(initialValue: firstDay)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Day", selection: $day, in: firstDay..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(16)
            }
            .navigationTitle("Pick a day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onPick(day)
                        dismiss()
                    }
                    .accessibilityIdentifier("dayClose.thirdMove.day.confirm")
                }
            }
        }
    }
}
