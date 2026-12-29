import Foundation

/// What the budget needs to know about one notification. It holds no title or
/// body, so it is also what is stored for a deferred one.
struct NotificationBudgetRequest: Codable, Equatable, Sendable {
    let id: String
    let owner: NotificationOwner
    /// The next time it fires; nil when that cannot be known.
    let fireDate: Date?
    let repeats: Bool
}

/// Chooses which notifications stay pending. iOS keeps 64 per app and drops
/// the rest without saying so.
enum NotificationBudgetPlanner {
    /// Four fewer than the system's limit, for adds that cannot wait for a plan.
    static let limit = 60

    private static let hour: TimeInterval = 3_600
    private static let day: TimeInterval = 86_400

    /// A repeating trigger holds one place however often it fires. Both lists
    /// are in rank order, and the order of `requests` never matters unless an
    /// identifier appears twice, when the last one counts.
    static func plan(
        requests: [NotificationBudgetRequest],
        now: Date,
        limit: Int = limit
    ) -> (keep: [NotificationBudgetRequest], drop: [NotificationBudgetRequest]) {
        let unique = requests.reduce(into: [String: NotificationBudgetRequest]()) { $0[$1.id] = $1 }
        let ranked = unique.values.sorted { lhs, rhs in
            let left = tier(of: lhs, now: now)
            let right = tier(of: rhs, now: now)
            if left != right { return left < right }
            let leftDate = lhs.fireDate ?? .distantFuture
            let rightDate = rhs.fireDate ?? .distantFuture
            if leftDate != rightDate { return leftDate < rightDate }
            return lhs.id < rhs.id
        }
        let places = max(0, limit)
        return (Array(ranked.prefix(places)), Array(ranked.dropFirst(places)))
    }

    /// Lower stays. The next hour comes before everything, so nothing about to
    /// fire is given up for something days away.
    private static func tier(of request: NotificationBudgetRequest, now: Date) -> Int {
        let wait = (request.fireDate ?? .distantFuture).timeIntervalSince(now)
        if wait <= hour { return 0 }
        if request.owner == .medication || request.owner == .focus { return 1 }
        if wait <= day { return 2 }
        switch request.owner {
        case .medication, .focus: return 1
        case .tasks, .fasting: return 3
        case .habits: return 4
        case .rituals: return 5
        case .routines: return 6
        case .trackers: return 7
        case .weekly: return 8
        case .other: return 9
        }
    }
}
