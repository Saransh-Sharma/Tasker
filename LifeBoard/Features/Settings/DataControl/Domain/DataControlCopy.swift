import Foundation

/// The words of both screens, kept apart from the views so tests can hold them.
enum DataControlCopy {
    // MARK: Delete

    /// "Delete 412 tasks, 38 notes and 120 entries?"
    static func question(_ inventory: DataInventory) -> String {
        var parts: [String] = []
        if inventory.tasks > 0 {
            parts.append(inventory.tasks == 1
                ? String(localized: "1 task") : String(localized: "\(inventory.tasks) tasks"))
        }
        if inventory.notes > 0 {
            parts.append(inventory.notes == 1
                ? String(localized: "1 note") : String(localized: "\(inventory.notes) notes"))
        }
        if inventory.entries > 0 {
            parts.append(inventory.entries == 1
                ? String(localized: "1 entry") : String(localized: "\(inventory.entries) entries"))
        }
        switch parts.count {
        case 0: return String(localized: "Delete everything?")
        case 1: return String(localized: "Delete \(parts[0])?")
        case 2: return String(localized: "Delete \(parts[0]) and \(parts[1])?")
        default: return String(localized: "Delete \(parts[0]), \(parts[1]) and \(parts[2])?")
        }
    }

    static func consequence(_ cloud: CloudCopyState) -> String {
        cloud == .synced
            ? String(localized: "Removed from every device on this iCloud account. This can’t be undone.")
            : String(localized: "This can’t be undone.")
    }

    static func deviceFact(_ inventory: DataInventory) -> String {
        let total = inventory.tasks + inventory.notes + inventory.entries
        return total == 1 ? String(localized: "1 record") : String(localized: "\(total) records")
    }

    static func cloudFact(_ cloud: CloudCopyState) -> String {
        cloud == .synced
            ? String(localized: "Synced copy")
            : String(localized: "Not connected. The copy there stays.")
    }

    /// Where an iCloud copy this app cannot reach is removed.
    static var cloudRemedy: String {
        String(localized: "Settings › Apple Account › iCloud › Storage › LifeBoard")
    }

    /// From `Services/EVACloud/src/durable-objects/EvaAccountDO.ts`: consent,
    /// answer counts, sessions and device keys. Requests go out with
    /// `store: false`, so no chat text is kept.
    static var evaFact: String {
        String(localized: "Sign-in, sharing choices and answer counts")
    }

    static func title(of step: WipeStepID) -> String {
        switch step {
        case .evaAccount: String(localized: "Eva cloud account")
        case .iCloud: String(localized: "iCloud")
        case .chats: String(localized: "Eva chats")
        case .records: String(localized: "Tasks, notes and entries")
        case .reminders: String(localized: "Reminders and search results")
        case .files: String(localized: "Photos, recordings and widgets")
        case .signIns: String(localized: "Sign-ins")
        case .settings: String(localized: "Settings")
        }
    }

    static func outcome(of step: WipeStepID, in report: WipeReport) -> String {
        if report.removed.contains(step) { return String(localized: "Deleted") }
        if let left = report.left[step] { return String(localized: "\(left) left") }
        return String(localized: "Not deleted")
    }

    // MARK: Export

    static func exported(leftOutJournal: Bool) -> String {
        leftOutJournal ? String(localized: "Exported · journal left out") : String(localized: "Exported")
    }

    static var exportFailure: String { String(localized: "Couldn’t export. Try again.") }

    /// The neutral name a sensitive tracker has in an export.
    static func privateTracker(_ number: Int) -> String { String(localized: "Private tracker \(number)") }
}
