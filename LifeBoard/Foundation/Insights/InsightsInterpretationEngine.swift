import Foundation

/// The floor the review lens and the day loop share.
enum InsightsInterpretationService {
    /// Below this many recorded days nothing is claimed. Three days is the
    /// same floor the weekly reflection uses before it will call anything a
    /// pattern. Overview's claim compares two weeks and needs
    /// `InsightWindow.daysNeeded`.
    static let minimumDaysForPattern = 3
}
