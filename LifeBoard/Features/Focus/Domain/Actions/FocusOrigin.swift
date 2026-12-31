import Foundation
import LifeBoardDomain

/// The root a session was started from, which is where leaving it goes. Kept
/// for the latest session only, and across a relaunch.
enum FocusOrigin {
    private static let key = "lifeboard.focus.origin.v1"

    static func remember(_ origin: Destination, for sessionID: UUID, defaults: UserDefaults = .standard) {
        defaults.set([sessionID.uuidString: origin.rawValue], forKey: key)
    }

    /// Plan, where Focus lives, unless the session was started elsewhere.
    static func origin(of sessionID: UUID, defaults: UserDefaults = .standard) -> Destination {
        let stored = defaults.dictionary(forKey: key)?[sessionID.uuidString] as? String
        return stored.flatMap(Destination.init(rawValue:)) ?? .plan
    }

    /// "Back to Home"
    static func returnTitle(_ origin: Destination) -> String {
        String(localized: "Back to \(origin.title)")
    }
}
