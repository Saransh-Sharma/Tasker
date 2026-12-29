import Foundation

/// Which calendars Eva may read for a turn.
enum EvaCalendarSelection {
    /// Only calendars the person chose in Settings and that still exist.
    ///
    /// An empty choice reads nothing: Settings shows it as "None"
    /// (`SettingsViewModel.calendarStatusSummary`), so Eva must not treat it
    /// as every calendar.
    static func calendarIDs(available: [String], selected: [String]) -> Set<String> {
        Set(available).intersection(selected)
    }
}
