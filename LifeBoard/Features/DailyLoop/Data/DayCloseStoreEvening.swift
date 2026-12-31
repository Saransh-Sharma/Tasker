import Foundation

/// What Close the day reads besides the day itself.
struct DayCloseEveningFacts {
    /// Tomorrow's events and time blocks, so a busy hour is not offered.
    var tomorrowBusy: [DateInterval] = []
    /// Asks in place of a third move; without it every move goes ahead.
    var thirdMove: FitPlanUseCase?
    var moveCounts: [UUID: Int] = [:]
    var movedSince: [UUID: Date] = [:]
    /// Tasks that already left this day before it was closed.
    var movedEarlier: Set<UUID> = []
    /// Tasks someone tried to send to Tomorrow and is now being asked about.
    var asked: Set<UUID> = []
}

/// Close the day's shortcuts and its first task for tomorrow.
extension DayCloseStore {
    /// Every task still undecided goes to Tomorrow, except the ones for which
    /// it would be a third move: they stay on the deck, asking. One Undo brings
    /// the rest back; closing the day still writes one receipt for everything.
    func moveAllToTomorrow() {
        let asking = remainingCards.map(\.id).filter { asksBeforeMoving($0) }
        let moving = remainingCards.map(\.id).filter { asking.contains($0) == false }
        evening.asked.formUnion(asking)
        for id in moving { record(.tomorrow, for: id) }
        if moving.isEmpty == false { decidedTogether = Set(moving) }
    }

    var canMoveAllToTomorrow: Bool {
        remainingCount > 1 && remainingCards.contains { asksBeforeMoving($0.id) == false }
    }

    // MARK: - The third move

    func asksBeforeMoving(_ taskID: UUID) -> Bool {
        guard evening.thirdMove != nil, let count = evening.moveCounts[taskID] else { return false }
        return ThirdMove.asks(moveCount: count)
    }

    func isAskingThirdMove(_ taskID: UUID) -> Bool {
        evening.asked.contains(taskID) && asksBeforeMoving(taskID)
    }

    /// Records the decision, or asks when it would be the task's third move.
    func decide(_ direction: DayCloseDirection, for taskID: UUID) {
        if direction == .tomorrow, asksBeforeMoving(taskID) {
            evening.asked.insert(taskID)
        } else {
            record(direction, for: taskID)
        }
    }

    /// Unlike a card's decision, an answer is saved at once, with its own Undo.
    func answerThirdMove(_ choice: ThirdMoveChoice, for taskID: UUID, now: Date = Date()) async throws -> MoveResult {
        guard let plan = evening.thirdMove else { return .unchanged }
        let result = try await plan.answer(choice, taskID: taskID, now: now)
        evening.asked.remove(taskID)
        await load()
        return result
    }

    func undoThirdMove(_ result: MoveResult) async throws {
        try await evening.thirdMove?.moves.undo(result)
        await load()
    }

    // MARK: - First tomorrow

    func setAnchorStart(_ start: Date?) {
        anchorStart = start
        saveDraft()
    }

    /// The day after the one being closed, at midnight.
    var tomorrowStart: Date? {
        carryDay?.startDate(calendar: calendar)
    }

    func carryLabel(now: Date) -> String {
        guard let start = tomorrowStart, now >= start else { return String(localized: "Tomorrow") }
        if calendar.isDate(start, inSameDayAs: now) { return String(localized: "Today") }
        return start.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day())
    }

    /// Free times for tomorrow's first task; empty until one is chosen.
    var anchorStartTimes: [Date] {
        guard let tomorrowStart, let anchorTaskID,
              let task = unfinished.first(where: { $0.id == anchorTaskID }) else { return [] }
        return DayCloseFirstTomorrow.startTimes(
            on: tomorrowStart, duration: DayCloseFirstTomorrow.duration(of: task),
            busy: evening.tomorrowBusy, calendar: calendar
        )
    }

    /// Counts that cannot be read are left out, and those tasks move unasked.
    func readEveningFacts() async -> DayCloseEveningFacts {
        var facts = evening
        facts.tomorrowBusy = await readTomorrowBusy()
        facts.movedEarlier = await readMovedEarlier()
        guard let plan = facts.thirdMove, unfinished.isEmpty == false else { return facts }
        let tasks = (try? await plan.moves.tasks(ids: unfinished.map(\.id))) ?? []
        facts.moveCounts = Dictionary(tasks.map { ($0.id, $0.state.moveCount) }, uniquingKeysWith: { first, _ in first })
        let asking = Set(facts.moveCounts.filter { ThirdMove.asks(moveCount: $0.value) }.keys)
        facts.movedSince = (try? await plan.movedSince(asking)) ?? [:]
        return facts
    }

    /// Blocks that cannot be read are left out; the time is a choice, not a promise.
    private func readTomorrowBusy() async -> [DateInterval] {
        guard let start = tomorrowStart, let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let lane = await DayCloseCalendarLane.read(from: calendarContext, start: start, end: end)
        let blocks = (try? await reader.fetchTimeBlocks(from: start, to: end)) ?? []
        return lane.commitments.map { DateInterval(start: $0.startAt, end: $0.endAt) }
            + blocks.map { DateInterval(start: $0.startAt, end: $0.endAt) }
    }

    /// When the evening's note was written, on the day it is about: closing
    /// yesterday at 1 AM files the note under yesterday.
    func noteDate(now: Date = Date()) -> Date {
        guard let tomorrowStart, now >= tomorrowStart else { return now }
        return tomorrowStart.addingTimeInterval(-60)
    }

    var closeReceiptText: String {
        let count = appliedReceipt?.movedTaskCount ?? 0
        guard count > 0 else { return String(localized: "Day closed") }
        return String(localized: "Day closed · \(count) moved")
    }
}
