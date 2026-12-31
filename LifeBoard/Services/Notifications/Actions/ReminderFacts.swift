import Foundation
import LifeBoardDomain
import LifeBoardUI

/// What a habit reminder says under the habit's name.
enum HabitReminderFacts {
    static func category(for row: HabitLibraryRow) -> NotificationReplyCategory {
        smallTarget(of: row) == nil ? .habit : .habitWithSmall
    }

    /// "20 min · small is 10 min", else "12-day streak", else the target.
    ///
    /// A repeating reminder keeps these words for as long as it is pending. A
    /// streak in it would be wrong the day after one was lost, so only
    /// `isNextOnly`, a reminder that fires once and next, may name it.
    static func body(for row: HabitLibraryRow, isNextOnly: Bool) -> String {
        let target = row.targetConfig?.effectiveTarget ?? (row.kind == .negative ? .avoidance : .binary)
        if let small = smallTarget(of: row) {
            return String(localized: "\(amount(target)) · small is \(amount(small))")
        }
        if isNextOnly, row.currentStreak >= 2,
           let streak = HabitStreakLines.streak(row.currentStreak, isQuit: row.kind == .negative) {
            return streak
        }
        switch target {
        case .binary: return String(localized: "Due today")
        case .avoidance: return String(localized: "Check in today")
        case .quantitative, .quota, .timed: return HabitTemplateCatalog.summary(for: target)
        }
    }

    private static func smallTarget(of row: HabitLibraryRow) -> HabitTarget? {
        guard let config = row.targetConfig, let small = config.minimumTarget,
              let full = HabitAmountRule.target(for: config.effectiveTarget),
              let counting = HabitAmountRule.countingAmount(for: config), counting < full else { return nil }
        return small
    }

    /// "20 min", "8 glasses", "5×".
    private static func amount(_ target: HabitTarget) -> String {
        switch target {
        case .quantitative(let value, let unit):
            let number = value.formatted(.number.precision(.fractionLength(0...1)))
            return unit.isEmpty ? number : "\(number) \(unit)"
        case .quota(let count, _): return "\(count)×"
        case .timed, .binary, .avoidance: return HabitTemplateCatalog.summary(for: target)
        }
    }
}

/// What a finished session says: "Draft budget", "25 min done".
enum FocusEndFacts {
    /// Names the app gives a session that has none of its own.
    private static let genericTitles = ["", "Focus session", "Protected focus"]

    static func title(_ sessionTitle: String) -> String {
        let name = sessionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return genericTitles.contains(name) ? String(localized: "Focus") : name
    }

    static func body(duration: TimeInterval) -> String {
        String(localized: "\(LifeBoardDuration.text(seconds: duration)) done")
    }
}

/// Which tasks are left tonight, by the rule Home and Close the day count with.
/// The planned day and "Someday" live in the plan, not on the stored task.
struct EveningPlanReader: Sendable {
    /// Nil where there is no plan to read; then the stored dates decide.
    let openTasks: (@Sendable () async throws -> [PlanningTaskSummary])?
    let calendar: Calendar

    /// Passes nil when the plan could not be read: no count beats a wrong one.
    func left(in tasks: [TaskDefinition], on day: Date, completion: @escaping @Sendable ([UUID]?) -> Void) {
        guard let openTasks else {
            let summaries = tasks.filter { $0.isComplete == false && $0.parentTaskID == nil }.map {
                PlanningTaskSummary(
                    id: $0.id, title: $0.title, dueDate: $0.dueDate, metadata: PlanningTaskMetadata(taskID: $0.id),
                    scheduledStartAt: $0.scheduledStartAt
                )
            }
            completion(ids(summaries, on: day))
            return
        }
        Task {
            do {
                completion(ids(try await openTasks(), on: day))
            } catch {
                logError(event: "evening_plan_unread", message: "Could not read tonight's tasks", fields: ["error": String(describing: error)])
                completion(nil)
            }
        }
    }

    private func ids(_ summaries: [PlanningTaskSummary], on day: Date) -> [UUID] {
        TodaysOpenTasks.all(in: summaries, on: day, calendar: calendar).map(\.id)
    }
}

/// "5 done, 2 left" on the evening notification, and the tasks behind
/// "Move 2 to Tomorrow".
enum EveningReminder {
    private static let taskIDsKey = "lifeboard.reply.task_ids"

    static func taskIDs(in info: [AnyHashable: Any]) -> [UUID] {
        (info[taskIDsKey] as? String ?? "").split(separator: ",").compactMap { UUID(uuidString: String($0)) }
    }

    /// What a repeated evening notification has to keep.
    static func carriedInfo(from info: [AnyHashable: Any]) -> [String: String] {
        (info[taskIDsKey] as? String).map { [taskIDsKey: $0] } ?? [:]
    }

    /// Only tonight's gets numbers. Every change to a task schedules it again,
    /// so they stay true; the ones for later nights are written days ahead.
    static func filledIn(
        _ request: LocalNotificationRequest,
        tasks: [TaskDefinition],
        left: [UUID]?,
        now: Date,
        calendar: Calendar
    ) -> LocalNotificationRequest {
        guard let left, calendar.isDate(request.fireDate, inSameDayAs: now) else { return request }
        // A step belongs to its task and is never counted on its own.
        let done = tasks.filter { task in
            task.parentTaskID == nil && task.isComplete
                && task.dateCompleted.map { calendar.isDate($0, inSameDayAs: now) } == true
        }.count
        guard done > 0 || left.isEmpty == false else { return request }

        let body = switch (done, left.count) {
        case (_, 0): String(localized: "\(done) done")
        case (0, _): String(localized: "\(left.count) left")
        default: String(localized: "\(done) done, \(left.count) left")
        }
        // Past the last registered number the button is left out.
        let moves = left.count <= NotificationReplyCategory.mostMoves ? left : []
        return LocalNotificationRequest(
            id: request.id,
            kind: request.kind,
            title: request.title,
            body: body,
            fireDate: request.fireDate,
            route: request.route,
            categoryIdentifier: NotificationReplyCategory.evening(moves: moves.count).identifier,
            userInfo: moves.isEmpty ? [:] : [taskIDsKey: moves.map(\.uuidString).sorted().joined(separator: ",")]
        )
    }
}
