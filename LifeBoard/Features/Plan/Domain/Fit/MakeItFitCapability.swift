import Foundation

/// What Make it fit and the third move need, so they can open over Home as well
/// as Plan. The shell injects it, because files under Features/ may not reach
/// for the composition root.
struct MakeItFitCapability: Sendable {
    let plan: FitPlanUseCase
    let load: @Sendable (_ now: Date) async throws -> FitDay
    /// Only durations and occupied intervals are needed to preview a draft.
    let loadCapacity: @Sendable (_ day: Date, _ now: Date) async throws -> FitCapacity?
    /// Saves how long a task takes.
    let setEstimate: @Sendable (_ taskID: UUID, _ duration: TimeInterval) async throws -> Void
    /// Names for the tasks a third move asks about.
    let titles: @Sendable (_ taskIDs: Set<UUID>) async throws -> [UUID: String]
}

/// Read once per chosen day. Changing the draft duration reuses these facts.
struct FitCapacity: Sendable {
    let day: Date
    private let work: TimeInterval
    private let hours: [DateInterval]
    private let busy: [DateInterval]

    init?(_ input: FitDay, calendar: Calendar = .current) {
        let estimates = input.tasks.compactMap(FitDraft.estimate)
        guard estimates.count == input.tasks.count, input.workingHours.contains(where: { $0.duration > 0 }) else {
            return nil
        }
        day = calendar.startOfDay(for: input.now)
        work = estimates.reduce(0, +)
        hours = input.workingHours
        busy = SlippingDay.busy(blocks: input.blocks, events: input.fixed, tasks: input.tasks)
    }

    static func requestedDay(_ draft: ParsedCapture, now: Date, calendar: Calendar = .current) -> Date? {
        guard let date = draft.plannedDay, let duration = draft.duration, duration.isFinite, duration >= 30,
              date >= calendar.startOfDay(for: now) else { return nil }
        return calendar.startOfDay(for: date)
    }

    func excess(for draft: ParsedCapture, now: Date, calendar: Calendar = .current) -> TimeInterval? {
        guard Self.requestedDay(draft, now: now, calendar: calendar) == day,
              let duration = draft.duration else { return nil }
        let available = HomeDaySize.timeLeft(workingIntervals: hours, busy: busy, now: max(day, now), calendar: calendar)
        let over = work + duration - available
        return over >= 60 ? over : nil
    }
}
