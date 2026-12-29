import LifeBoardDomain
import SwiftUI

/// Days off and a pause for every habit at once, as rows of Habit settings.
struct HabitAllTimeOffRows: View {
    /// The settings below edit the same stored days, so they are read again.
    let onChange: () async -> Void

    @Environment(\.habitTimeOff) private var store
    @State private var model = HabitTimeOffModel(scope: .all)
    @State private var showsPause = false

    var body: some View {
        if let store {
            HabitDaysOffSection(
                days: Binding(get: { model.status.daysOff }, set: { model.setDaysOff($0) }),
                identifierPrefix: "track.habits.all"
            )
            .task { await model.load(from: store) }
            .onReceive(NotificationCenter.default.publisher(for: .homeHabitMutation)) { _ in
                Task {
                    await model.load(from: store)
                    await onChange()
                }
            }
            pauseRow(store)
            if let message = model.errorMessage {
                Text(message)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            HabitPauseReceiptBar(model: model)
        }
    }

    private func pauseRow(_ store: HabitTimeOffStore) -> some View {
        let isPaused = model.status.pause != .active
        return Button {
            Haptic.pick.play()
            if isPaused {
                Task { if await model.resume() == false { Haptic.fail.play() } }
            } else {
                showsPause = true
            }
        } label: {
            AdaptiveStack {
                Label(
                    isPaused ? "Resume all habits" : "Pause all habits",
                    systemImage: isPaused ? "play.fill" : "pause.fill"
                )
                if let title = model.status.pause.title() {
                    Spacer(minLength: 8)
                    Text(title)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
            }
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier("track.habits.all.pause")
        .sheet(isPresented: $showsPause) {
            HabitPauseSheet(habitID: nil, store: store) { receipt in
                Task { await model.didPause(receipt) }
            }
        }
    }
}
