import Foundation
import LifeBoardDomain

public enum CalendarAccessAction: Equatable {
    case requestPermission
    case openSystemSettings
    case unavailable(CalendarAuthorizationStatus)
    case noneNeeded
}

public enum CalendarAccessAttemptOutcome: String, Codable, Equatable {
    case started
    case granted
    case denied
    case failed
    case systemRequestFailed
}

public struct CalendarAccessAttemptRecord: Codable, Equatable {
    public let attemptedAt: Date
    public let source: String
    public let statusBefore: CalendarAuthorizationStatus
    public let statusAfter: CalendarAuthorizationStatus?
    public let outcome: CalendarAccessAttemptOutcome
    public let errorDomain: String?
    public let errorCode: Int?
    public let errorMessage: String?
    public let appVersion: String

    public init(
        attemptedAt: Date = Date(),
        source: String,
        statusBefore: CalendarAuthorizationStatus,
        statusAfter: CalendarAuthorizationStatus?,
        outcome: CalendarAccessAttemptOutcome,
        errorDomain: String? = nil,
        errorCode: Int? = nil,
        errorMessage: String? = nil,
        appVersion: String
    ) {
        self.attemptedAt = attemptedAt
        self.source = source
        self.statusBefore = statusBefore
        self.statusAfter = statusAfter
        self.outcome = outcome
        self.errorDomain = errorDomain
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.appVersion = appVersion
    }

    public var countsAsTerminalFullAccessAttempt: Bool {
        switch outcome {
        case .granted, .denied:
            return true
        case .started, .failed, .systemRequestFailed:
            return false
        }
    }

    public var isSystemRequestFailure: Bool {
        if outcome == .systemRequestFailed {
            return true
        }

        return errorDomain == CalendarAccessDiagnostics.eventKitDaemonErrorDomain &&
            errorCode == CalendarAccessDiagnostics.eventKitDaemonXPCErrorCode
    }
}

public protocol CalendarAccessAttemptStore: AnyObject, Sendable {
    var hasAttemptedFullAccessRequest: Bool { get }
    var lastFullAccessAttempt: CalendarAccessAttemptRecord? { get }
    func recordFullAccessAttempt(_ record: CalendarAccessAttemptRecord)
    func reset()
}

public final class UserDefaultsCalendarAccessAttemptStore: CalendarAccessAttemptStore, @unchecked Sendable {
    public static let shared = UserDefaultsCalendarAccessAttemptStore()

    private let defaults: UserDefaults
    private let appVersionProvider: () -> String
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public nonisolated init(
        defaults: UserDefaults = .standard,
        appVersionProvider: @escaping () -> String = UserDefaultsCalendarAccessAttemptStore.defaultAppVersion
    ) {
        self.defaults = defaults
        self.appVersionProvider = appVersionProvider
    }

    public var hasAttemptedFullAccessRequest: Bool {
        lastFullAccessAttempt?.countsAsTerminalFullAccessAttempt == true
    }

    public var lastFullAccessAttempt: CalendarAccessAttemptRecord? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? decoder.decode(CalendarAccessAttemptRecord.self, from: data)
    }

    public func recordFullAccessAttempt(_ record: CalendarAccessAttemptRecord) {
        guard let data = try? encoder.encode(record) else { return }
        defaults.set(data, forKey: storageKey)
    }

    public func reset() {
        defaults.removeObject(forKey: storageKey)
    }

    public static func defaultAppVersion() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        return "\(version)-\(build)"
    }

    private var storageKey: String {
        "calendar.fullAccessAttempt.\(appVersionProvider())"
    }
}
