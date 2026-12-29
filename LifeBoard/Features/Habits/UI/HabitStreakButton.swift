import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// Habit detail's streak: "12-day streak · best 39 · 1 cover left". Opens
/// "How streaks work".
struct HabitStreakButton: View {
    let row: HabitLibraryRow
    /// A change here means a day was logged, so the covers are read again.
    let history: [HabitDayMark]
    /// The screen's calendar draws the same reading.
    var onRead: (HabitStreakReading?) -> Void = { _ in }

    private struct Version: Equatable {
        let habitID: UUID
        let streak: Int
        let history: [HabitDayMark]
    }

    @Environment(\.habitRunReader) private var reader
    @State private var reading: HabitStreakReading?
    @State private var showsSheet = false

    var body: some View {
        Button {
            Haptic.pick.play()
            showsSheet = true
        } label: {
            HStack(spacing: 8) {
                Text(headline)
                    .lifeboardFont(.body)
                    .monospacedDigit()
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right")
                    .lifeboardFont(.meta)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens how streaks work")
        .accessibilityIdentifier("habitDetail.streak")
        .habitStreakSheet(habitID: row.habitID, title: row.title, isPresented: $showsSheet, reading: reading)
        .task(id: Version(habitID: row.habitID, streak: row.currentStreak, history: history)) {
            // Without it the line leaves the covers out; the sheet can retry.
            reading = try? await reader?.reading(for: row.habitID)
            onRead(reading)
        }
    }

    private var headline: String {
        HabitStreakLines.headline(
            streak: row.currentStreak, best: row.bestStreak, isQuit: row.kind == .negative, run: reading?.run
        )
    }
}
