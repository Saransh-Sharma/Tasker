import Foundation

/// One task's place in a changed day.
struct FitDecision: Equatable, Sendable {
    let taskID: UUID
    var destination: MoveDestination
    /// The person answered the third-move card, so the count starts over.
    var resetsMoveCount = false
}

/// Today as Make it fit reads it, once, when it opens.
struct FitDay: Equatable, Sendable {
    var now: Date
    var tasks: [PlanningTaskSummary]
    var blocks: [InternalTimeBlock] = []
    /// Events and fixed blocks, today and still ahead.
    var fixed: [PlanningFixedCommitment] = []
    var workingHours: [DateInterval] = []
    var moveCounts: [UUID: Int] = [:]
    /// When a task that asks began to move, where a receipt still says.
    var movedSince: [UUID: Date] = [:]
    var firstTomorrow: PlanningFixedCommitment?
}

/// What the person has chosen so far. Nothing is saved until it is applied.
struct FitDraft: Equatable, Sendable {
    private(set) var day: FitDay
    let calendar: Calendar
    /// The task to start for 10 minutes once the rest is saved.
    private(set) var focusTaskID: UUID?
    /// Set here, so a slip can be corrected here.
    private(set) var estimatedHere: Set<UUID> = []
    private var decisions: [UUID: FitDecision] = [:]

    init(day: FitDay, calendar: Calendar = .current) {
        var ranked = day
        ranked.tasks = KeepOneScenarioBuilder.ranked(day.tasks)
        self.day = ranked
        self.calendar = calendar
    }

    // MARK: Reading

    func destination(of taskID: UUID) -> MoveDestination { decisions[taskID]?.destination ?? .today }

    /// The remainder, recounted from the tasks still on today.
    var fit: SlippingDay.Measure {
        SlippingDay.measure(
            work: SlippingDay.work(in: day.tasks.filter { destination(of: $0.id) == .today }),
            // Judged against every task: a moved task takes its own block along.
            busy: SlippingDay.busy(blocks: day.blocks, events: day.fixed, tasks: day.tasks),
            workingHours: day.workingHours, now: day.now, calendar: calendar
        )
    }

    var movedCount: Int { day.tasks.filter { destination(of: $0.id) != .today }.count }

    /// True while a third move waits for its answer.
    func asks(_ taskID: UUID) -> Bool {
        guard let decision = decisions[taskID], decision.destination != .today,
              decision.resetsMoveCount == false else { return false }
        return ThirdMove.asks(moveCount: day.moveCounts[taskID] ?? 0)
    }

    var openQuestions: Int { day.tasks.filter { asks($0.id) }.count }

    var canApply: Bool { decisions.isEmpty == false && openQuestions == 0 }

    /// In the order of the list, so the same choices make the same change.
    var changes: [FitDecision] { day.tasks.compactMap { decisions[$0.id] } }

    /// Whether "Keep 1 instead" would still change anything.
    var canKeepOne: Bool {
        guard let plan = KeepOneScenarioBuilder.make(from: day.tasks) else { return false }
        return destination(of: plan.keptID) != .today
            || plan.decisions.contains { destination(of: $0.taskID) == .today }
    }

    func offersEstimate(_ task: PlanningTaskSummary) -> Bool {
        (task.estimatedDuration ?? 0) < 30 || estimatedHere.contains(task.id)
    }

    // MARK: Choosing

    /// The rows keep their order while their times change.
    mutating func setEstimate(_ duration: TimeInterval, for taskID: UUID) {
        guard let index = day.tasks.firstIndex(where: { $0.id == taskID }) else { return }
        day.tasks[index].estimatedDuration = duration
        estimatedHere.insert(taskID)
    }

    mutating func move(_ taskID: UUID, to destination: MoveDestination) {
        guard day.tasks.contains(where: { $0.id == taskID }) else { return }
        if focusTaskID == taskID { focusTaskID = nil }
        let resolved = destination.resolved(now: day.now, calendar: calendar)
        decisions[taskID] = resolved == .today ? nil : FitDecision(taskID: taskID, destination: resolved)
    }

    /// The answer to a third move. Picking a day in the row's own menu is the
    /// same answer as "Pick a day…" on the card.
    mutating func answer(_ choice: ThirdMoveChoice, for taskID: UUID) {
        guard ThirdMove.asks(moveCount: day.moveCounts[taskID] ?? 0) else {
            move(taskID, to: choice.destination)
            return
        }
        move(taskID, to: choice.destination)
        decisions[taskID] = FitDecision(
            taskID: taskID,
            destination: choice.destination.resolved(now: day.now, calendar: calendar),
            resetsMoveCount: true
        )
        if choice == .firstTenMinutes { focusTaskID = taskID }
    }

    /// Leaves alone what already has a place other than today.
    mutating func keepOne() {
        guard let plan = KeepOneScenarioBuilder.make(from: day.tasks) else { return }
        move(plan.keptID, to: .today)
        for decision in plan.decisions where destination(of: decision.taskID) == .today {
            move(decision.taskID, to: decision.destination)
        }
    }
}
