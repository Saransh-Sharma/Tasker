import Foundation
import LifeBoardDomain

/// The morning in one line: "4 planned · 5h 20m · first at 9:00 AM".
///
/// Takes numbers and times only, so no task or event title can reach the Lock
/// Screen through it.
enum MorningBriefLine {
    /// A part that is zero or unknown is left out; `nil` when all of them are.
    static func text(
        plannedCount: Int,
        estimate: TimeInterval,
        firstAt: Date?,
        calendar: Calendar = .current
    ) -> String? {
        var parts: [String] = []
        if plannedCount > 0 { parts.append(String(localized: "\(plannedCount) planned")) }
        if let duration = duration(estimate) { parts.append(duration) }
        if let firstAt {
            let time = firstAt.formatted(Date.FormatStyle(
                date: .omitted, time: .shortened,
                locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
            ))
            parts.append(parts.isEmpty ? String(localized: "First at \(time)") : String(localized: "first at \(time)"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: RowFact.separator)
    }

    /// "5h 20m", "5h", "45m", as Home's header writes it.
    private static func duration(_ seconds: TimeInterval) -> String? {
        let minutes = Int((seconds / 60).rounded())
        guard minutes > 0 else { return nil }
        if minutes < 60 { return String(localized: "\(minutes)m") }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? String(localized: "\(hours)h") : String(localized: "\(hours)h \(rest)m")
    }
}
