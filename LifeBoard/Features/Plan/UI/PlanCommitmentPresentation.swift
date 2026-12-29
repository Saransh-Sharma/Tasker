import Foundation

/// What a commitment on the day canvas is, read from its id and source.
///
/// Three things share `PlanningFixedCommitment`: calendar events, fixed time
/// blocks (id is the block's UUID), and timed tasks with no block of their own,
/// which the canvas adds with a `task:` id.
extension PlanningFixedCommitment {
    static let taskIDPrefix = "task:"

    /// The task this card opens, or `nil` when it does not stand for one.
    var taskID: UUID? {
        guard source == .internalBlock, id.hasPrefix(Self.taskIDPrefix) else { return nil }
        return UUID(uuidString: String(id.dropFirst(Self.taskIDPrefix.count)))
    }

    /// Where it came from, said only for events the person's calendar owns.
    var detail: String? {
        switch source {
        case .externalCalendar: String(localized: "from Calendar")
        case .internalBlock: nil
        }
    }

    /// "9:00 AM–10:00 AM", then the origin when there is one.
    @MainActor var timeLine: String {
        let time = "\(PlanSectionCopy.time(startAt))–\(PlanSectionCopy.time(endAt))"
        return [time, detail].compactMap { $0 }.joined(separator: " · ")
    }

    var symbolName: String {
        switch source {
        case .externalCalendar: "calendar"
        // A lock says "cannot be changed", which is not true of a task.
        case .internalBlock: taskID == nil ? "lock.fill" : "circle"
        }
    }
}

extension InternalTimeBlock {
    /// Opens the task the block was made for. A block's own id is never a task
    /// id, so a plain focus block opens nothing.
    func openTaskAction(_ open: @escaping (UUID) -> Void) -> (() -> Void)? {
        guard let taskID else { return nil }
        return { open(taskID) }
    }
}

/// Tells a tap on a block from the release that ends a hold: both reach the
/// tap handler, and only the first may open the task.
struct PlanBlockTouch: Equatable {
    private(set) var isHolding = false
    private var releasedAt: Date?

    mutating func held() { isHolding = true }

    mutating func released(at now: Date) {
        isHolding = false
        releasedAt = now
    }

    /// A tap while still "holding" means the release was never reported. It is
    /// that release, so it opens nothing, and the next tap works.
    mutating func takesTap(at now: Date) -> Bool {
        guard isHolding == false else {
            released(at: now)
            return false
        }
        return releasedAt.map { now.timeIntervalSince($0) > 0.3 } ?? true
    }

    /// Below the minimum touch size, two grips and a title cannot share a block.
    static func showsGrips(height: Double) -> Bool { height >= 44 }
}

/// A block drawn away from where the store has it, in minutes per edge.
///
/// It remembers the times it was measured from: once the store publishes new
/// ones it no longer applies, so the change is never drawn twice.
struct PlanBlockEdit: Equatable {
    let startMinutes: Int
    let endMinutes: Int
    private let startAt: Date
    private let endAt: Date

    init(_ block: InternalTimeBlock, startMinutes: Int, endMinutes: Int) {
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        startAt = block.startAt
        endAt = block.endAt
    }

    func applies(to block: InternalTimeBlock) -> Bool {
        block.startAt == startAt && block.endAt == endAt
    }
}

extension PlanDaySnapshot {
    /// A fixed block is listed both as a commitment and as a block. Drawing both
    /// put it on the day twice, side by side with itself.
    var commitmentsWithoutBlocks: [PlanningFixedCommitment] {
        let blockIDs = Set(blocks.map(\.id.uuidString))
        return commitments.filter { $0.source != .internalBlock || blockIDs.contains($0.id) == false }
    }
}
