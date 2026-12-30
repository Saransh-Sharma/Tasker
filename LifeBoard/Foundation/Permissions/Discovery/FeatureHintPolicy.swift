import Foundation
import Observation

/// One decision for every scene. Persist only feature keys, times and dismissal
/// counts. The UI may check eligibility many times before it is actually visible.
@MainActor @Observable
final class FeatureHintPolicy {
    static let shared = FeatureHintPolicy(defaults: .standard)
    struct Ticket: Equatable {
        let id = UUID()
        let key: String
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var foreground = Set<String>()
    @ObservationIgnored private var backgroundedAt: Date?
    private(set) var current: Ticket?
    private var dismissed = false
    private let prefix = "discovery.v1."
    private let day: TimeInterval = 86_400

    init(defaults: UserDefaults) { self.defaults = defaults }

    func enter(_ scene: String, now: Date = Date()) {
        if foreground.isEmpty, let time = backgroundedAt, now.timeIntervalSince(time) >= 1800 {
            current = nil
            dismissed = false
        }
        backgroundedAt = nil
        foreground.insert(scene)
    }

    func leave(_ scene: String, now: Date = Date()) {
        if foreground.remove(scene) != nil, foreground.isEmpty { backgroundedAt = now }
    }

    func allows(_ key: String, now: Date = Date()) -> Bool {
        guard current == nil else { return false }
        let count = defaults.integer(forKey: prefix + key + ".dismissals")
        guard count < 3 else { return false }
        if let latest = defaults.object(forKey: prefix + "latest") as? Date,
           now.timeIntervalSince(latest) < 3 * day { return false }
        if let shown = defaults.object(forKey: prefix + key + ".shown") as? Date,
           now.timeIntervalSince(shown) < (count >= 2 ? 30 : 14) * day { return false }
        return true
    }

    func show(_ key: String, now: Date = Date()) -> Ticket? {
        guard allows(key, now: now) else { return nil }
        let ticket = Ticket(key: key)
        current = ticket
        defaults.set(now, forKey: prefix + "latest")
        defaults.set(now, forKey: prefix + key + ".shown")
        return ticket
    }

    @discardableResult func dismiss(_ ticket: Ticket) -> Bool {
        guard current == ticket, !dismissed else { return false }
        dismissed = true
        let key = prefix + ticket.key + ".dismissals"
        defaults.set(defaults.integer(forKey: key) + 1, forKey: key)
        return true
    }

    @discardableResult func undo(_ ticket: Ticket) -> Bool {
        guard current == ticket, dismissed else { return false }
        dismissed = false
        let key = prefix + ticket.key + ".dismissals"
        defaults.set(max(0, defaults.integer(forKey: key) - 1), forKey: key)
        return true
    }
}
