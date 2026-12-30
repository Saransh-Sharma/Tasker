import LifeBoardDomain
import SwiftUI

/// Pausing and resuming a habit from the tree. The habit's own flag knows only
/// "until I resume"; a pause with an end comes from its days off.
extension LifeManagementView {
    func habitPause(_ row: HabitLibraryRow) -> HabitPauseState {
        Self.pause(of: row, stored: habitPauses)
    }

    static func pause(of row: HabitLibraryRow, stored: [UUID: HabitPauseState]) -> HabitPauseState {
        row.isPaused ? .untilResumed : stored[row.habitID] ?? .active
    }

    func loadHabitPauses() async {
        guard let pauses = try? await habitTimeOff?.pauses() else { return }
        habitPauses = pauses
    }

    /// "Pause", or "Resume" with the day it would be back by itself.
    @ViewBuilder
    func habitPauseButton(_ row: HabitLibraryRow) -> some View {
        let pause = habitPause(row)
        if pause == .active {
            Button("Pause", systemImage: "pause.fill") { viewModel.toggleHabitPause(row.habitID) }
        } else {
            Button { resumeHabit(row) } label: {
                Text("Resume")
                if case .until = pause, let title = pause.title() { Text(title) }
                Image(systemName: "play.fill")
            }
        }
    }

    private func resumeHabit(_ row: HabitLibraryRow) {
        guard let habitTimeOff else {
            viewModel.toggleHabitPause(row.habitID)
            return
        }
        Task {
            do {
                if let receipt = try await habitTimeOff.resume(.habit(row.habitID)) {
                    viewModel.snackbar = SnackbarData(message: receipt.message, actions: [
                        SnackbarAction(title: "Undo") { undoResume(receipt, in: habitTimeOff) }
                    ])
                }
                viewModel.reload()
            } catch {
                Haptic.fail.play()
                viewModel.snackbar = SnackbarData(message: String(localized: "Couldn’t resume habit. Try again."))
            }
        }
    }

    private func undoResume(_ receipt: HabitPauseReceipt, in store: HabitTimeOffStore) {
        Task {
            do {
                try await store.undo(receipt)
                viewModel.reload()
            } catch {
                Haptic.fail.play()
                viewModel.snackbar = SnackbarData(message: String(localized: "Couldn’t undo. Try again."))
            }
        }
    }
}
