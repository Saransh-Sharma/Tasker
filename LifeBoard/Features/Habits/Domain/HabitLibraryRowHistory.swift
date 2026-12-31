import Foundation
import LifeBoardDomain

extension HabitLibraryRow {
    /// This row, with the days `previous` already had when a refresh brings none.
    func keepingHistory(of previous: HabitLibraryRow) -> HabitLibraryRow {
        guard last14Days.isEmpty, previous.last14Days.isEmpty == false else { return self }
        return HabitLibraryRow(
            habitID: habitID,
            title: title,
            kind: kind,
            trackingMode: trackingMode,
            cadence: cadence,
            lifeAreaID: lifeAreaID,
            lifeAreaName: lifeAreaName,
            projectID: projectID,
            projectName: projectName,
            icon: icon,
            colorHex: colorHex,
            isPaused: isPaused,
            isArchived: isArchived,
            currentStreak: currentStreak,
            bestStreak: bestStreak,
            last14Days: previous.last14Days,
            nextDueAt: nextDueAt,
            lastCompletedAt: lastCompletedAt,
            reminderWindowStart: reminderWindowStart,
            reminderWindowEnd: reminderWindowEnd,
            notes: notes,
            targetConfig: targetConfig,
            scheduleAnchor: scheduleAnchor,
            createdAt: createdAt
        )
    }
}
