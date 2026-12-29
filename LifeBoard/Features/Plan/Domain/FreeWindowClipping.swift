import Foundation

/// What is left of a day's free time, for actions that place work in it.
///
/// `FreeWindowService` describes the whole working day and capacity depends on
/// that, so it has no notion of now. Anything that *schedules* into a window
/// goes through here first, or a 9:00 to 12:00 opening tapped at 10:07 creates
/// a block at 9:00.
///
/// A clipped window has different times and therefore a different `id`. Match a
/// stored choice against the original windows, then clip the match.
extension FreeWindow {
    /// The part of this window still ahead, or `nil` when it has ended or what
    /// remains is shorter than `minimum`. A window already under way starts at
    /// the next quarter hour; a future one is returned unchanged.
    func upcoming(now: Date, minimum: TimeInterval) -> FreeWindow? {
        guard endAt > now else { return nil }
        let start = startAt < now ? Self.quarterHour(atOrAfter: now) : startAt
        guard start < endAt, endAt.timeIntervalSince(start) >= minimum else { return nil }
        return FreeWindow(startAt: start, endAt: endAt)
    }

    /// Every time zone's offset is a multiple of 15 minutes, so rounding
    /// absolute time lands on the wall clock's quarter hour too.
    static func quarterHour(atOrAfter date: Date) -> Date {
        let quarter: TimeInterval = 15 * 60
        return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / quarter).rounded(.up) * quarter)
    }
}

extension Array where Element == FreeWindow {
    /// The windows work can still be placed in, in their existing order.
    func upcoming(now: Date, minimum: TimeInterval) -> [FreeWindow] {
        compactMap { $0.upcoming(now: now, minimum: minimum) }
    }
}

extension TaskFreeWindowCandidate {
    /// Where to place the task when the suggestion is taken. The suggestion may
    /// have been on screen for a while, so its window's start can have passed.
    func startAt(notBefore now: Date) -> Date {
        window.startAt < now ? FreeWindow.quarterHour(atOrAfter: now) : window.startAt
    }
}

extension PlanCanvasDropResolver {
    /// Where a drop lands once the present is taken into account: a time that
    /// has already gone by today becomes the next quarter hour. Other days are
    /// left alone. In the day's last minutes the next quarter hour is tomorrow,
    /// so the drop lands on now instead.
    static func notBeforeNow(_ start: Date, now: Date, calendar: Calendar = .current) -> Date {
        guard start < now, calendar.isDate(start, inSameDayAs: now) else { return start }
        let next = FreeWindow.quarterHour(atOrAfter: now)
        return calendar.isDate(next, inSameDayAs: now) ? next : now
    }

    /// The same rule for a dragged block, in minutes from where it started. No
    /// movement stays no movement, so holding a block that is already under way
    /// and letting go does not shift it.
    static func minutesNotBeforeNow(
        _ minutes: Int,
        from blockStart: Date,
        now: Date,
        calendar: Calendar = .current
    ) -> Int {
        guard minutes != 0 else { return 0 }
        let target = blockStart.addingTimeInterval(TimeInterval(minutes * 60))
        let landed = notBeforeNow(target, now: now, calendar: calendar)
        guard landed != target else { return minutes }
        return Int((landed.timeIntervalSince(blockStart) / 60).rounded(.up))
    }
}

/// Where "Later today" puts a time block.
enum PlanLaterToday {
    /// The first free window that holds the block, else shortly after now when
    /// the block still ends today. `nil` means today has no room left, and the
    /// choice is not offered.
    static func start(
        for block: InternalTimeBlock,
        windows: [FreeWindow],
        now: Date,
        calendar: Calendar = .current
    ) -> Date? {
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return nil }
        let afterNow = max(now, block.endAt).addingTimeInterval(15 * 60)
        let starts = windows.upcoming(now: now, minimum: block.duration).map(\.startAt) + [afterNow]
        return starts.first { $0.addingTimeInterval(block.duration) <= endOfDay }
    }
}
