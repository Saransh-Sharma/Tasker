import Foundation

/// What a planning change says once it is applied, tied to the one change its
/// Undo reverses.
///
/// `id` is the mutation receipt's own id. The words and the id used to be two
/// stored values that were set at different moments, so a receipt could name
/// one change while Undo reversed a newer one.
struct PlanReceipt: Equatable, Identifiable {
    /// The words alone, before the change has an id.
    struct Copy: Equatable {
        let message: String
        let detail: String?

        init(_ message: String, detail: String? = nil) {
            self.message = message
            self.detail = detail
        }
    }

    let id: UUID
    let message: String
    let detail: String?

    init(id: UUID, copy: Copy) {
        self.id = id
        message = copy.message
        detail = copy.detail
    }

    /// "9:00 – 9:45 AM", in the person's 12- or 24-hour setting.
    static func window(_ start: Date, _ end: Date) -> String? {
        guard end > start else { return nil }
        return (start..<end).formatted(.interval.hour().minute())
    }

    /// "Today", "Tomorrow", a weekday this week, else "Fri, Jan 2".
    static func dayName(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        switch days {
        case 0: return DecisionDestination.today.title
        case 1: return DecisionDestination.tomorrow.title
        case 2...6: return date.formatted(.dateTime.weekday(.wide))
        default: return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
    }
}

extension PlanReceipt.Copy {
    // MARK: Time blocks

    static func blockAdded(_ block: InternalTimeBlock) -> Self {
        Self(String(localized: "Block added at \(time(block.startAt))"), detail: block.title)
    }

    static func blockMoved(_ block: InternalTimeBlock) -> Self {
        Self(String(localized: "Moved to \(time(block.startAt))"), detail: block.title)
    }

    static func blockResized(_ block: InternalTimeBlock) -> Self {
        Self(String(localized: "Block resized"), detail: PlanReceipt.window(block.startAt, block.endAt))
    }

    static func blockSplit(_ block: InternalTimeBlock) -> Self {
        Self(String(localized: "Block split in two"), detail: block.title)
    }

    static func blockRemoved(_ block: InternalTimeBlock) -> Self {
        Self(String(localized: "Block removed"), detail: block.title)
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    // MARK: Tasks

    static func taskCompletion(_ title: String, isComplete: Bool) -> Self {
        Self(isComplete ? String(localized: "Task completed") : String(localized: "Task reopened"), detail: title)
    }

    /// Nil when nothing a person would recognise changed.
    static func taskUpdate(_ title: String, before: PlanningTaskMetadata, after: PlanningTaskMetadata) -> Self? {
        let message: String
        if before.planningDay != after.planningDay {
            message = after.planningDay?.startDate().map { String(localized: "Moved to \(PlanReceipt.dayName($0))") }
                ?? String(localized: "Task unscheduled")
        } else if before.commitmentLevel != after.commitmentLevel {
            message = after.commitmentLevel == .mustDo
                ? String(localized: "Marked must do")
                : String(localized: "Marked standard")
        } else if before.availability != after.availability {
            switch after.availability {
            case .actionable: message = String(localized: "Marked ready")
            case .waiting: message = String(localized: "Marked waiting")
            case .paused: message = String(localized: "Task paused")
            }
        } else if before.planningContext != after.planningContext {
            message = String(localized: "Set to \(after.planningContext.displayName)")
        } else {
            return nil
        }
        return Self(message, detail: title)
    }

    static func tasksMoved(_ count: Int, to place: String) -> Self {
        Self(String(localized: "\(tasks(count)) moved to \(place)"))
    }

    static func tasksDeleted(_ count: Int) -> Self {
        Self(String(localized: "\(tasks(count)) deleted"))
    }

    /// Names a bulk change by the one thing it set.
    static func bulkUpdate(
        _ count: Int,
        movesDay: Bool,
        day: PlanningDay?,
        context: PlanningContext?,
        availability: TaskAvailability?,
        disposition: UnscheduledDisposition?
    ) -> Self? {
        let noun = tasks(count)
        if let disposition {
            switch disposition {
            case .inbox: return tasksMoved(count, to: String(localized: "Inbox"))
            case .someday: return tasksMoved(count, to: DecisionDestination.someday.title)
            case .reference: return tasksMoved(count, to: String(localized: "Reference"))
            case .archived: return Self(String(localized: "\(noun) archived"))
            case .deleted: return tasksDeleted(count)
            }
        }
        if let availability {
            switch availability {
            case .actionable: return Self(String(localized: "\(noun) marked ready"))
            case .waiting: return Self(String(localized: "\(noun) marked waiting"))
            case .paused: return Self(String(localized: "\(noun) paused"))
            }
        }
        if let context { return Self(String(localized: "\(noun) set to \(context.displayName)")) }
        guard movesDay else { return nil }
        guard let date = day?.startDate() else { return Self(String(localized: "\(noun) unscheduled")) }
        return tasksMoved(count, to: PlanReceipt.dayName(date))
    }

    private static func tasks(_ count: Int) -> String {
        count == 1 ? String(localized: "1 task") : String(localized: "\(count) tasks")
    }

    // MARK: Previews

    /// One change names itself ("Moved ‘Draft the brief’ to later today");
    /// several are counted.
    static func applied(_ scenario: PlanningScenario) -> Self {
        if scenario.source == .multiItemReschedule,
           case let .saveTaskMetadata(_, after)? = scenario.proposedMutations.first,
           let date = after.planningDay?.startDate() {
            return tasksMoved(scenario.proposedMutations.count, to: PlanReceipt.dayName(date))
        }
        guard let change = scenario.diff.first else { return Self(String(localized: "Plan updated")) }
        guard scenario.diff.count == 1 else {
            return Self(String(localized: "\(scenario.diff.count) changes applied"))
        }
        guard let receipt = change.receipt else {
            return Self(String(localized: "1 change applied"), detail: change.title)
        }
        return Self(receipt, detail: PlanRepairCopy.previousWindowDetail(change.before))
    }
}

extension PlanStore {
    /// Undo from a receipt on screen: reverses the change it names, or nothing.
    @discardableResult
    func undo(_ receipt: PlanReceipt) async -> Bool {
        await undo(receiptID: receipt.id)
    }

    /// Undo from the header, which names no change: reverses the latest one.
    @discardableResult
    func undoLastMutation() async -> Bool {
        guard let lastMutationReceiptID else { return false }
        return await undo(receiptID: lastMutationReceiptID)
    }
}
