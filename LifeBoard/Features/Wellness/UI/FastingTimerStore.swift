import Foundation
import UserNotifications

public protocol FastingSessionRepository: Sendable {
    func fetchFastingSessions(limit: Int) async throws -> [FastingSessionValue]
    func saveFastingSession(_ value: FastingSessionValue) async throws
    func fetchFastingTemplates(includeArchived: Bool) async throws -> [FastingTemplateValue]
    func saveFastingTemplate(_ value: FastingTemplateValue) async throws
}

public extension FastingSessionRepository {
    func fetchFastingTemplates(includeArchived: Bool) async throws -> [FastingTemplateValue] { [] }

    func saveFastingTemplate(_ value: FastingTemplateValue) async throws {
        throw FastingTimerStoreError.invalidTarget
    }
}

public struct FastingRepositoryAdapter: FastingSessionRepository, Sendable {
    private let fetch: @Sendable (Int) async throws -> [FastingSessionValue]
    private let save: @Sendable (FastingSessionValue) async throws -> Void
    private let fetchTemplates: @Sendable (Bool) async throws -> [FastingTemplateValue]
    private let saveTemplate: @Sendable (FastingTemplateValue) async throws -> Void

    public init(repository: any PhaseIIRepository) {
        fetch = { limit in try await repository.fetchFastingSessions(limit: limit) }
        save = { value in try await repository.saveFastingSession(value) }
        fetchTemplates = { includeArchived in
            try await repository.fetchFastingTemplates(includeArchived: includeArchived)
        }
        saveTemplate = { value in try await repository.saveFastingTemplate(value) }
    }

    public func fetchFastingSessions(limit: Int) async throws -> [FastingSessionValue] {
        try await fetch(limit)
    }

    public func saveFastingSession(_ value: FastingSessionValue) async throws {
        try await save(value)
    }

    public func fetchFastingTemplates(includeArchived: Bool) async throws -> [FastingTemplateValue] {
        try await fetchTemplates(includeArchived)
    }

    public func saveFastingTemplate(_ value: FastingTemplateValue) async throws {
        try await saveTemplate(value)
    }
}

public enum FastingTimerStoreError: LocalizedError, Equatable {
    case alreadyActive
    case noActiveSession
    case invalidTarget
    case invalidInterval
    case sessionNotFound

    public var errorDescription: String? {
        switch self {
        case .alreadyActive:
            String(localized: "A fast is already running. End it first.")
        case .noActiveSession:
            String(localized: "No fast is running.")
        case .invalidTarget:
            String(localized: "Choose a goal above 0.")
        case .invalidInterval:
            String(localized: "End time must be after start time.")
        case .sessionNotFound:
            String(localized: "Fast not found.")
        }
    }
}

/// The canonical fasting lifecycle. The actor serializes every transition so
/// cards, the app, Watch, widgets, and Live Activities cannot create two active
/// sessions even when commands arrive at nearly the same time.
public actor FastingTimerStore {
    private let repository: any FastingSessionRepository
    private let now: @Sendable () -> Date

    public init(
        repository: any FastingSessionRepository,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.repository = repository
        self.now = now
    }

    public func sessions(limit: Int = 30) async throws -> [FastingSessionValue] {
        try await recover(limit: limit)
    }

    public func activeSession() async throws -> FastingSessionValue? {
        try await recover(limit: 100).first(where: { $0.endedAt == nil })
    }

    public func templates(includeArchived: Bool = false) async throws -> [FastingTemplateValue] {
        try await repository.fetchFastingTemplates(includeArchived: includeArchived)
    }

    public func saveTemplate(_ value: FastingTemplateValue) async throws {
        try await repository.saveFastingTemplate(value)
        SystemSurfaceRefresher.requestRefreshSoon()
    }

    @discardableResult
    public func start(
        template: FastingTemplateValue,
        note: String? = nil,
        at startDate: Date? = nil
    ) async throws -> FastingSessionValue {
        guard !template.isArchived else { throw FastingTimerStoreError.invalidTarget }
        return try await start(
            templateID: template.id,
            targetDuration: template.targetDuration,
            reminderOffsets: template.reminderOffsets,
            note: note,
            at: startDate
        )
    }

    @discardableResult
    public func start(
        targetDuration: TimeInterval?,
        reminderOffsets: [TimeInterval] = [],
        note: String? = nil,
        at startDate: Date? = nil
    ) async throws -> FastingSessionValue {
        try await start(
            templateID: nil,
            targetDuration: targetDuration,
            reminderOffsets: reminderOffsets,
            note: note,
            at: startDate
        )
    }

    private func start(
        templateID: UUID?,
        targetDuration: TimeInterval?,
        reminderOffsets: [TimeInterval],
        note: String?,
        at startDate: Date?
    ) async throws -> FastingSessionValue {
        if let targetDuration, targetDuration <= 0 {
            throw FastingTimerStoreError.invalidTarget
        }
        guard try await activeSession() == nil else {
            throw FastingTimerStoreError.alreadyActive
        }

        let startDate = startDate ?? now()
        let validReminders = reminderOffsets
            .filter { offset in
                guard offset >= 0 else { return false }
                return targetDuration.map { offset <= $0 } ?? true
            }
            .sorted()
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let session = FastingSessionValue(
            templateID: templateID,
            startedAt: startDate,
            targetDuration: targetDuration,
            reminderOffsets: Array(Set(validReminders)).sorted(),
            note: trimmedNote?.isEmpty == true ? nil : trimmedNote,
            updatedAt: startDate
        )
        try await repository.saveFastingSession(session)
        await FastingLiveActivityCoordinator.shared.synchronize(session: session)
        await FastingReminderScheduler.synchronize(session)
        SystemSurfaceRefresher.requestRefreshSoon()
        return session
    }

    @discardableResult
    public func finish(at endDate: Date? = nil) async throws -> FastingSessionValue {
        guard var session = try await activeSession() else {
            throw FastingTimerStoreError.noActiveSession
        }
        let endDate = endDate ?? now()
        guard endDate > session.startedAt else {
            throw FastingTimerStoreError.invalidInterval
        }
        session.endedAt = endDate
        session.completionKind = session.targetEnd.map { endDate >= $0 ? .planned : .early } ?? .planned
        session.updatedAt = endDate
        try await repository.saveFastingSession(session)
        await FastingLiveActivityCoordinator.shared.synchronize(session: session)
        await FastingReminderScheduler.synchronize(session)
        SystemSurfaceRefresher.requestRefreshSoon()
        return session
    }

    @discardableResult
    public func cancel(at endDate: Date? = nil) async throws -> FastingSessionValue {
        guard var session = try await activeSession() else {
            throw FastingTimerStoreError.noActiveSession
        }
        let endDate = endDate ?? now()
        guard endDate > session.startedAt else {
            throw FastingTimerStoreError.invalidInterval
        }
        session.endedAt = endDate
        session.completionKind = .cancelled
        session.updatedAt = endDate
        try await repository.saveFastingSession(session)
        await FastingLiveActivityCoordinator.shared.synchronize(session: session)
        await FastingReminderScheduler.synchronize(session)
        SystemSurfaceRefresher.requestRefreshSoon()
        return session
    }

    @discardableResult
    public func correct(
        sessionID: UUID,
        startedAt: Date,
        endedAt: Date?,
        targetDuration: TimeInterval?,
        note: String?
    ) async throws -> FastingSessionValue {
        if let targetDuration, targetDuration <= 0 {
            throw FastingTimerStoreError.invalidTarget
        }
        if let endedAt, endedAt <= startedAt {
            throw FastingTimerStoreError.invalidInterval
        }

        let all = try await recover(limit: 100)
        guard var session = all.first(where: { $0.id == sessionID }) else {
            throw FastingTimerStoreError.sessionNotFound
        }
        if endedAt == nil, all.contains(where: { $0.id != sessionID && $0.endedAt == nil }) {
            throw FastingTimerStoreError.alreadyActive
        }

        session.startedAt = startedAt
        session.endedAt = endedAt
        session.targetDuration = targetDuration
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        session.note = trimmedNote?.isEmpty == true ? nil : trimmedNote
        // A running fast has no outcome yet; moving its start gives it none.
        session.completionKind = endedAt == nil ? nil : .corrected
        session.updatedAt = now()
        try await repository.saveFastingSession(session)
        await FastingLiveActivityCoordinator.shared.synchronize(session: session)
        await FastingReminderScheduler.synchronize(session)
        SystemSurfaceRefresher.requestRefreshSoon()
        return session
    }

    public func correctWithReceipt(
        sessionID: UUID,
        startedAt: Date,
        endedAt: Date?,
        targetDuration: TimeInterval?,
        note: String?
    ) async throws -> FastingSessionMutationReceipt {
        guard let before = try await recover(limit: 100).first(where: { $0.id == sessionID }) else {
            throw FastingTimerStoreError.sessionNotFound
        }
        let after = try await correct(
            sessionID: sessionID,
            startedAt: startedAt,
            endedAt: endedAt,
            targetDuration: targetDuration,
            note: note
        )
        return .init(before: before, after: after, createdAt: now())
    }

    public func undo(_ receipt: FastingSessionMutationReceipt) async throws {
        try await repository.saveFastingSession(receipt.before)
        await FastingLiveActivityCoordinator.shared.synchronize(session: receipt.before)
        await FastingReminderScheduler.synchronize(receipt.before)
        SystemSurfaceRefresher.requestRefreshSoon()
    }

    /// Repairs legacy duplicate-active states deterministically. The newest
    /// session remains active; earlier sessions close just before it began and
    /// are marked cancelled so no elapsed time is fabricated after recovery.
    private func recover(limit: Int) async throws -> [FastingSessionValue] {
        var values = try await repository.fetchFastingSessions(limit: max(1, limit))
            .sorted { lhs, rhs in
                if lhs.startedAt != rhs.startedAt { return lhs.startedAt > rhs.startedAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        let activeIndices = values.indices.filter { values[$0].endedAt == nil }
        guard activeIndices.count > 1, let keeperIndex = activeIndices.first else { return values }

        let keeperStart = values[keeperIndex].startedAt
        for index in activeIndices.dropFirst() {
            let minimumEnd = values[index].startedAt.addingTimeInterval(0.001)
            values[index].endedAt = max(minimumEnd, keeperStart)
            values[index].completionKind = .cancelled
            values[index].updatedAt = now()
            try await repository.saveFastingSession(values[index])
        }
        return values
    }
}

/// Local reminders for a running fast — "Remind one hour before target" was
/// saved on the session and never scheduled. Every lifecycle write passes
/// through `synchronize`, so a finished, cancelled or corrected fast never
/// leaves a stale reminder behind, and Undo finish brings it back.
enum FastingReminderScheduler {
    static let identifierPrefix = "fasting.reminder."

    static func identifier(sessionID: UUID, offset: TimeInterval) -> String {
        "\(identifierPrefix)\(sessionID.uuidString).\(Int(offset))"
    }

    static func synchronize(_ session: FastingSessionValue, now: Date = Date()) async {
        // A session with no reminder offsets never scheduled anything.
        guard session.reminderOffsets.isEmpty == false else { return }
        let center = UNUserNotificationCenter.current()
        await NotificationGate.shared.remove(
            owner: .fasting,
            ids: session.reminderOffsets.map { identifier(sessionID: session.id, offset: $0) }
        )
        guard session.endedAt == nil else { return }

        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        case .notDetermined:
            // The person just asked for this reminder, so this is the moment
            // the permission request makes sense. A unit-test host has nobody to
            // answer the prompt, and on a fresh simulator the await never returns.
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
                  (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        default:
            return
        }

        for offset in session.reminderOffsets {
            let fireDate = session.startedAt.addingTimeInterval(offset)
            let interval = fireDate.timeIntervalSince(now)
            guard interval > 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Fasting"
            content.body = body(for: session, offset: offset)
            content.sound = .default
            content.threadIdentifier = "fasting"
            content.userInfo = ["fastingSessionID": session.id.uuidString]
            let request = UNNotificationRequest(
                identifier: identifier(sessionID: session.id, offset: offset),
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            )
            await NotificationGate.shared.replace(owner: .fasting, ids: [request.identifier], with: [.init(request)])
        }
    }

    private static func body(for session: FastingSessionValue, offset: TimeInterval) -> String {
        guard let target = session.targetDuration else { return String(localized: "Timer still running") }
        let minutesLeft = Int(((target - offset) / 60).rounded())
        guard minutesLeft > 0 else { return String(localized: "Goal reached") }
        return String(localized: "\(LifeBoardDuration.text(minutes: minutesLeft)) to go")
    }
}

public enum FastingLiveActivityAction: String, Codable, Hashable, Sendable {
    case finish
    case cancel
}

public struct FastingLiveActivityCommand: Codable, Hashable, Sendable {
    public var id: UUID
    public var sessionID: UUID
    public var action: FastingLiveActivityAction

    public init(id: UUID, sessionID: UUID, action: FastingLiveActivityAction) {
        self.id = id
        self.sessionID = sessionID
        self.action = action
    }
}

#if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
import ActivityKit
import OSLog

actor FastingLiveActivityCoordinator {
    static let shared = FastingLiveActivityCoordinator()
    private let logger = Logger(
        subsystem: "com.saransh1337.To-Do-List",
        category: "FastingLiveActivity"
    )

    @discardableResult
    func synchronize(
        session: FastingSessionValue,
        title: String = "Fasting",
        now: Date = Date()
    ) async -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        let phase = session.endedAt == nil ? "active" : "ended"
        let state = FastingActivityAttributes.ContentState(
            phase: phase,
            startedAt: session.startedAt,
            targetEndAt: session.endedAt == nil ? session.targetEnd : nil,
            elapsedDuration: session.elapsed(at: now),
            updatedAt: session.updatedAt ?? now
        )
        let content = ActivityContent(
            state: state,
            staleDate: session.endedAt == nil ? session.targetEnd : nil
        )
        let existing = Activity<FastingActivityAttributes>.activities.first {
            $0.attributes.sessionID == session.id
        }

        if session.endedAt != nil {
            if let existing {
                await existing.end(content, dismissalPolicy: .immediate)
            }
            return true
        }
        if let existing {
            await existing.update(content)
            return true
        }
        do {
            _ = try Activity.request(
                attributes: FastingActivityAttributes(
                    sessionID: session.id,
                    title: title
                ),
                content: content,
                pushType: nil
            )
            return true
        } catch {
            logger.error(
                "Live Activity start failed; canonical fasting state is unchanged: \(String(describing: error), privacy: .public)"
            )
            return false
        }
    }

    func endOrphanedActivities(except sessionID: UUID?) async {
        for activity in Activity<FastingActivityAttributes>.activities
        where activity.attributes.sessionID != sessionID {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

enum FastingLiveActivityDeepLink {
    static func command(from url: URL) -> FastingLiveActivityCommand? {
        guard
            url.scheme?.lowercased() == "lifeboard",
            url.host?.lowercased() == "fasting",
            let sessionID = url.pathComponents.last.flatMap(UUID.init(uuidString:)),
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let rawAction = components.queryItems?.first(where: { $0.name == "command" })?.value,
            let action = FastingLiveActivityAction(rawValue: rawAction),
            let token = components.queryItems?.first(where: { $0.name == "token" })?.value
                .flatMap(UUID.init(uuidString:))
        else { return nil }
        return FastingLiveActivityCommand(id: token, sessionID: sessionID, action: action)
    }
}
#else
actor FastingLiveActivityCoordinator {
    static let shared = FastingLiveActivityCoordinator()
    @discardableResult
    func synchronize(
        session: FastingSessionValue,
        title: String = "Fasting",
        now: Date = Date()
    ) async -> Bool { false }
    func endOrphanedActivities(except sessionID: UUID?) async {}
}

enum FastingLiveActivityDeepLink {
    static func command(from url: URL) -> FastingLiveActivityCommand? { nil }
}
#endif

public struct FastingSessionMutationReceipt: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let before: FastingSessionValue
    public let after: FastingSessionValue
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        before: FastingSessionValue,
        after: FastingSessionValue,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.before = before
        self.after = after
        self.createdAt = createdAt
    }
}
