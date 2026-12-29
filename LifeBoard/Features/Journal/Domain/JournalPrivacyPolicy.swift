import Foundation
import LifeBoardContracts

public struct JournalPrivacyPolicy: Codable, Hashable, Sendable {
    public var requiresAuthentication: Bool
    public var shieldsAppSwitcher: Bool
    public var excludesSensitiveEntriesFromExport: Bool
    public var permitsJournalEvidenceForEva: Bool
    /// The person was told that matching entries leave the device, and said
    /// yes. Optional so stored policies without it still decode. The switch
    /// existed before that was explained, so an older "on" does not count.
    public var confirmedCloudForEva: Bool?

    /// Everything that has to be true before Eva sees a journal entry. A
    /// locked journal stays locked for Eva too: otherwise anyone holding the
    /// phone could ask Eva what it says.
    public var sharesWithEva: Bool {
        permitsJournalEvidenceForEva && confirmedCloudForEva == true && requiresAuthentication == false
    }

    public init(
        requiresAuthentication: Bool = false,
        shieldsAppSwitcher: Bool = true,
        excludesSensitiveEntriesFromExport: Bool = true,
        permitsJournalEvidenceForEva: Bool = false,
        confirmedCloudForEva: Bool? = nil
    ) {
        self.requiresAuthentication = requiresAuthentication
        self.shieldsAppSwitcher = shieldsAppSwitcher
        self.excludesSensitiveEntriesFromExport = excludesSensitiveEntriesFromExport
        self.permitsJournalEvidenceForEva = permitsJournalEvidenceForEva
        self.confirmedCloudForEva = confirmedCloudForEva
    }
}

/// Whether Eva may read the journal and, if not, the one thing in the way.
///
/// Ordered by what has to change first: a locked journal stays closed whatever
/// the switch says, and the cloud choice means nothing while the switch is off.
enum JournalEvaGate: String, Codable, Equatable, Sendable {
    case open
    case cloudGrantOff
    case switchOff
    case locked

    static func resolve(policy: JournalPrivacyPolicy, hasCloudJournalGrant: Bool) -> JournalEvaGate {
        if policy.requiresAuthentication { return .locked }
        guard policy.sharesWithEva else { return .switchOff }
        return hasCloudJournalGrant ? .open : .cloudGrantOff
    }
}

public enum JournalPrivacyPolicyPersistence {
    public static let defaultsKey = "lifeboard.journal.privacy-policy.v1"

    /// Where the journal's settings live. Settings saved here while Eva read
    /// `.standard`, so "Let Eva read your journal" did nothing.
    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: AppGroupConstants.suiteName) ?? .standard
    }

    public static func load(from defaults: UserDefaults) -> JournalPrivacyPolicy {
        guard let data = defaults.data(forKey: defaultsKey),
              let value = try? JSONDecoder().decode(JournalPrivacyPolicy.self, from: data) else {
            return JournalPrivacyPolicy()
        }
        return value
    }

    public static func save(_ policy: JournalPrivacyPolicy, to defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(policy), forKey: defaultsKey)
    }
}
