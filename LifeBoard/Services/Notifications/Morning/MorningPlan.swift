import Foundation
import LifeBoardDomain

/// What the next mornings hold, read once each time notifications are planned.
struct MorningPlan: Sendable {
    /// `nil` when the plan could not be read.
    let openTasks: [PlanningTaskSummary]?
    /// Start times only: an event's title never leaves the reader.
    let eventStarts: [Date]
    let calendar: Calendar

    /// The body for `day`, or `nil` when that morning has nothing to say.
    /// `moment` is when it is read, so "first" is the first still ahead.
    func body(on day: Date, readAt moment: Date) -> String? {
        // No count beats a wrong one.
        guard let openTasks else { return String(localized: "See what’s planned.") }
        let planned = TodaysOpenTasks.all(in: openTasks, on: day, calendar: calendar)
        let taskStarts = planned.compactMap(\.scheduledStartAt)
            // A start at midnight is a day, not a time.
            .filter { TaskScheduleNormalizer.isDateOnly($0, calendar: calendar) == false }
        return MorningBriefLine.text(
            plannedCount: planned.count,
            estimate: planned.reduce(0) { $0 + max(0, $1.estimatedDuration ?? 0) },
            firstAt: (taskStarts + eventStarts)
                .filter { $0 >= moment && calendar.isDate($0, inSameDayAs: day) }
                .min(),
            calendar: calendar
        )
    }
}

/// Reads the plan and the calendar for the mornings that have a notification.
struct MorningPlanReader: Sendable {
    /// Nil where there is no plan to read; then the stored dates decide.
    let openTasks: (@Sendable () async throws -> [PlanningTaskSummary])?
    /// Nil where there is no calendar to read.
    let commitments: (@Sendable (Date, Date) async throws -> [CalendarCommitment])?
    let calendar: Calendar

    static let daysAhead = 3

    func read(_ tasks: [TaskDefinition], now: Date, completion: @escaping @Sendable (MorningPlan) -> Void) {
        let stored = tasks.filter { $0.isComplete == false && $0.parentTaskID == nil }.map {
            PlanningTaskSummary(
                id: $0.id, title: $0.title, dueDate: $0.dueDate, estimatedDuration: $0.estimatedDuration,
                metadata: PlanningTaskMetadata(taskID: $0.id), scheduledStartAt: $0.scheduledStartAt
            )
        }
        guard openTasks != nil || commitments != nil else {
            completion(MorningPlan(openTasks: stored, eventStarts: [], calendar: calendar))
            return
        }
        Task {
            completion(MorningPlan(
                openTasks: await plannedTasks(stored: stored),
                eventStarts: await eventStarts(now: now),
                calendar: calendar
            ))
        }
    }

    private func plannedTasks(stored: [PlanningTaskSummary]) async -> [PlanningTaskSummary]? {
        guard let openTasks else { return stored }
        do {
            return try await openTasks()
        } catch {
            logError(event: "morning_plan_unread", message: "Could not read the next mornings", fields: ["error": String(describing: error)])
            return nil
        }
    }

    private func eventStarts(now: Date) async -> [Date] {
        let start = calendar.startOfDay(for: now)
        guard let commitments, let end = calendar.date(byAdding: .day, value: Self.daysAhead, to: start) else { return [] }
        do {
            return Self.starts(of: try await commitments(start, end))
        } catch {
            logError(event: "morning_calendar_unread", message: "Could not read the next mornings' events", fields: ["error": String(describing: error)])
            return []
        }
    }

    /// Timed events the person has not turned down.
    static func starts(of commitments: [CalendarCommitment]) -> [Date] {
        commitments
            .filter { $0.isAllDay == false && $0.participation != .declined && $0.eventState != .cancelled }
            .map(\.startAt)
    }
}
