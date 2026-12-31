import LifeBoardDomain
import SwiftUI

/// Pause, slip, restore and archive, at the end of habit detail.
struct HabitDetailStatusSection: View {
    @ObservedObject var viewModel: HabitDetailViewModel
    let timeOff: HabitTimeOffModel
    /// Paused or resumed without the store that keeps an end date.
    let onToggled: () -> Void
    let onArchived: () -> Void
    let onRestored: () -> Void
    let onSlip: () -> Void

    @Environment(\.habitTimeOff) private var store
    @State private var showsPause = false
    @State private var confirmsSlip = false

    private var pause: HabitPauseState {
        viewModel.row.isPaused ? .untilResumed : timeOff.status.pause
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if viewModel.row.isArchived {
                restoreButton
            } else {
                pauseButton
                if viewModel.row.trackingMode == .lapseOnly { slipButton }
                archiveButton
            }
            if let message = timeOff.errorMessage {
                Text(message)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabled(viewModel.isSaving)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habitDetail.status")
        .sheet(isPresented: $showsPause) {
            if let store {
                HabitPauseSheet(habitID: viewModel.row.habitID, store: store) { receipt in
                    Task { await timeOff.didPause(receipt) }
                }
            }
        }
    }

    private var pauseButton: some View {
        Button(
            pause == .active ? "Pause habit" : "Resume habit",
            systemImage: pause == .active ? "pause.fill" : "play.fill",
            action: togglePause
        )
        .buttonStyle(DetailCapsuleButtonStyle(tone: .quiet))
        .accessibilityIdentifier("habitDetail.pause")
    }

    private func togglePause() {
        Haptic.pick.play()
        guard store != nil else {
            viewModel.togglePause { if $0 { onToggled() } }
            return
        }
        guard pause != .active else {
            showsPause = true
            return
        }
        Task {
            if await timeOff.resume() == false { Haptic.fail.play() }
        }
    }

    /// Same words and flow as Home's "Log a slip…": confirm, save, then a
    /// receipt with Undo.
    private var slipButton: some View {
        Button(HomeHabitCopy.logSlip, systemImage: "arrow.uturn.backward.circle") { confirmsSlip = true }
            .buttonStyle(DetailCapsuleButtonStyle(tone: .warning))
            .confirmationDialog(HomeHabitCopy.slipConfirmTitle, isPresented: $confirmsSlip, titleVisibility: .visible) {
                Button(HomeHabitCopy.slipConfirmAction, action: onSlip)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(HomeHabitCopy.slipConfirmMessage)
            }
    }

    @ViewBuilder
    private var restoreButton: some View {
        if viewModel.canRestoreFromArchive {
            Button("Restore habit", systemImage: "arrow.uturn.backward") {
                viewModel.restoreFromArchive { if $0 { onRestored() } }
            }
            .buttonStyle(DetailCapsuleButtonStyle(tone: .quiet))
            .accessibilityIdentifier("habit.detail.restore")
        }
    }

    private var archiveButton: some View {
        Button("Archive habit", systemImage: "archivebox.fill") {
            viewModel.archive { if $0 { onArchived() } }
        }
        .buttonStyle(DetailCapsuleButtonStyle(tone: .danger))
    }
}
