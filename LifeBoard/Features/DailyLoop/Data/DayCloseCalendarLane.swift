import Foundation

/// The external calendar's part of the ribbon.
struct DayCloseCalendarLane: Sendable {
    var commitments: [PlanningFixedCommitment] = []
    /// True only when there is no calendar to read: access is not granted, or
    /// nothing was injected to read it with.
    var isUnavailable = false

    /// Reads the day with the same rules as Plan: all-day events and events
    /// marked free do not claim time, so they are not drawn. An event that runs
    /// past midnight counts only for the part inside this day.
    static func read(
        from repository: (any PlanningCalendarContextRepository)?,
        start: Date,
        end: Date
    ) async -> DayCloseCalendarLane {
        guard let repository, await repository.authorization() == .authorized else {
            return DayCloseCalendarLane(isUnavailable: true)
        }
        guard let context = try? await repository.fetchCommitments(from: start, to: end) else {
            return DayCloseCalendarLane()
        }
        guard context.authorization == .authorized else {
            return DayCloseCalendarLane(isUnavailable: true)
        }
        let timed = context.commitments.filter { event in
            event.isAllDay == false && event.isBusy && event.startAt < end && event.endAt > start
        }
        return DayCloseCalendarLane(commitments: timed.map { event in
            PlanningFixedCommitment(
                id: event.id,
                title: event.title,
                startAt: max(event.startAt, start),
                endAt: min(event.endAt, end),
                source: .externalCalendar
            )
        })
    }
}
