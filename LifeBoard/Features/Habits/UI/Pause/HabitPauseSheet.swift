import LifeBoardDomain
import SwiftUI

/// "Pause this habit" or "Pause all habits": for a week, until a date, or until
/// it is resumed.
struct HabitPauseSheet: View {
    private enum Length: CaseIterable {
        case week, date, open

        var title: String {
            switch self {
            case .week: String(localized: "For a week")
            case .date: String(localized: "Until a date")
            case .open: String(localized: "Until I resume")
            }
        }
    }

    /// Nil when opened for every habit.
    let habitID: UUID?
    let store: HabitTimeOffStore
    /// Called once saved. The host shows the receipt.
    let onPaused: @MainActor (HabitPauseReceipt) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pausesAll: Bool
    @State private var length = Length.week
    @State private var resumeDate: Date
    @State private var phase: LifeBoardComposerPhase = .idle

    init(habitID: UUID?, store: HabitTimeOffStore, onPaused: @escaping @MainActor (HabitPauseReceipt) -> Void) {
        self.habitID = habitID
        self.store = store
        self.onPaused = onPaused
        _pausesAll = State(initialValue: habitID == nil)
        _resumeDate = State(initialValue: HabitPauseLength.week.resumeDate(from: Date()) ?? Date())
    }

    private var tomorrow: Date {
        Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date()
    }

    private var chosen: HabitPauseLength {
        switch length {
        case .week: .week
        case .date: .until(resumeDate)
        case .open: .untilResumed
        }
    }

    private var isRunning: Bool {
        if case .running = phase { true } else { false }
    }

    var body: some View {
        ComposerScaffold(
            title: pausesAll ? String(localized: "Pause all habits") : String(localized: "Pause this habit"),
            titleDisplayMode: .inline,
            detents: [.medium, .large],
            identifier: "habit.pause.sheet",
            isDismissBlocked: isRunning
        ) {
            sections
        } commit: {
            ComposerCommitBar(
                title: String(localized: "Pause"),
                phase: phase,
                isEnabled: true,
                identifier: "habit.pause.commit",
                action: commit
            )
        }
    }

    @ViewBuilder
    private var sections: some View {
        if habitID != nil {
            OptionRail(
                String(localized: "Pause"),
                selection: $pausesAll,
                values: [false, true],
                identifierPrefix: "habit.pause.scope",
                title: { $0 ? String(localized: "All habits") : String(localized: "This habit") },
                showsLabel: false
            )
        }
        OptionRail(
            String(localized: "How long"),
            selection: $length,
            values: Length.allCases,
            identifierPrefix: "habit.pause.length",
            title: { $0.title }
        )
        if length == .date {
            DateCapsuleRow(
                String(localized: "Resumes"), selection: $resumeDate, components: [.date],
                minimum: tomorrow, identifier: "habit.pause.date"
            )
        } else if let date = chosen.resumeDate(from: Date()) {
            Text("Resumes \(HabitPauseState.day(date))")
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .accessibilityIdentifier("habit.pause.resumes")
        }
    }

    private func commit() {
        guard isRunning == false else { return }
        phase = .running(progress: nil)
        let scope: HabitTimeOffScope = pausesAll ? .all : habitID.map(HabitTimeOffScope.habit) ?? .all
        let length = chosen
        Task {
            do {
                if let receipt = try await store.pause(scope, for: length) {
                    Haptic.commit.play()
                    onPaused(receipt)
                }
                dismiss()
            } catch {
                Haptic.fail.play()
                phase = .recoverableFailure(.init(message: String(localized: "Couldn’t pause."), recovery: .retry))
            }
        }
    }
}

/// The receipt of a pause or a resume, with Undo.
struct HabitPauseReceiptBar: View {
    let model: HabitTimeOffModel

    var body: some View {
        if let receipt = model.receipt {
            ReceiptBar(
                ActionReceiptPresentation(id: receipt.id, message: receipt.message),
                undo: {
                    Task {
                        // The bar already played the undo haptic and closed.
                        if await model.undo(receipt) == false { Haptic.fail.play() }
                    }
                },
                destination: nil,
                onDismiss: { model.receipt = nil }
            )
        }
    }
}
