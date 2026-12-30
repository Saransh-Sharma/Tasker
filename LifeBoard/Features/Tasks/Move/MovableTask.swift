import Foundation

/// The parts of a task row a move changes that `PlanningTaskMetadata` does not
/// carry. Both sides of the change go into the planning receipt, so its Undo
/// puts the deadline, the time and the move count back exactly.
public struct TaskMoveState: Codable, Hashable, Sendable {
    public var dueDate: Date?
    public var scheduledStartAt: Date?
    public var scheduledEndAt: Date?
    public var isAllDay: Bool
    /// `TaskDefinition.replanCount`: how often this task has been moved.
    public var moveCount: Int

    public init(
        dueDate: Date? = nil,
        scheduledStartAt: Date? = nil,
        scheduledEndAt: Date? = nil,
        isAllDay: Bool = false,
        moveCount: Int = 0
    ) {
        self.dueDate = dueDate
        self.scheduledStartAt = scheduledStartAt
        self.scheduledEndAt = scheduledEndAt
        self.isAllDay = isAllDay
        self.moveCount = max(0, moveCount)
    }
}

extension PlanningTaskMetadata {
    /// Older stores filled empty timeline fields from the deadline on launch.
    /// Only that exact duplicate on an unplanned Someday record is ambiguous.
    /// Preserve independent starts, explicit planned days and all stored values.
    func planningStart(_ start: Date?, deadline: Date?) -> Date? {
        if planningDay == nil, unscheduledDisposition == .someday, start == deadline { return nil }
        return start
    }
}

/// Everything a move reads about one task.
struct MovableTask: Identifiable, Equatable, Sendable {
    var id: UUID { planning.taskID }
    var planning: PlanningTaskMetadata
    var state: TaskMoveState
    var estimatedDuration: TimeInterval?
    var isComplete: Bool

    init(
        planning: PlanningTaskMetadata,
        state: TaskMoveState = TaskMoveState(),
        estimatedDuration: TimeInterval? = nil,
        isComplete: Bool = false
    ) {
        self.planning = planning
        self.state = state
        self.estimatedDuration = estimatedDuration
        self.isComplete = isComplete
    }

    /// How long the task needs: its own slot, else its estimate, else 30 min.
    var duration: TimeInterval {
        if let start = state.scheduledStartAt, let end = state.scheduledEndAt, end > start {
            return end.timeIntervalSince(start)
        }
        if let estimatedDuration, estimatedDuration > 0 { return estimatedDuration }
        return 30 * 60
    }

    /// The day Plan shows the task on: its planned day, or the day of its time.
    func day(calendar: Calendar) -> PlanningDay? {
        planning.planningDay ?? planning.planningStart(state.scheduledStartAt, deadline: state.dueDate).map {
            PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar)
        }
    }

    func isPlanned(on date: Date, calendar: Calendar) -> Bool {
        guard planning.unscheduledDisposition == .inbox, let day = day(calendar: calendar) else { return false }
        let target = PlanningDay(date: date, timeZone: calendar.timeZone, calendar: calendar)
        // Not `==`: a day planned before a flight carries the old time zone.
        return (day.year, day.month, day.day) == (target.year, target.month, target.day)
    }

    func rests(as disposition: UnscheduledDisposition, calendar: Calendar) -> Bool {
        planning.unscheduledDisposition == disposition && day(calendar: calendar) == nil
    }
}

protocol MovableTaskReading: Sendable {
    /// The tasks in the order asked for. Throws when one no longer exists.
    func movableTasks(ids: [UUID]) async throws -> [MovableTask]
}
