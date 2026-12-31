import Foundation
import UserNotifications

public protocol FastingSessionWriting: Sendable {
    func fetchFastingSessions(limit: Int) async throws -> [FastingSessionValue]
    func saveFastingSession(_ value: FastingSessionValue) async throws
    /// A nil expectation inserts a new session. An edit must match its full saved snapshot.
    func saveFastingSession(_ value: FastingSessionValue, replacing expected: FastingSessionValue?) async throws
}

public extension FastingSessionWriting {
    /// Compatibility for simple repositories. The Core Data writer checks in its save transaction.
    func saveFastingSession(_ value: FastingSessionValue, replacing expected: FastingSessionValue?) async throws {
        let sessions = try await fetchFastingSessions(limit: Int.max)
        guard sessions.first(where: { $0.id == value.id }) == expected else {
            throw FastingTimerStoreError.changedSinceEdit
        }
        if value.endedAt == nil, sessions.contains(where: { $0.id != value.id && $0.endedAt == nil }) {
            throw FastingTimerStoreError.alreadyActive
        }
        try await saveFastingSession(value)
    }
}

public protocol FastingSessionRepository: FastingSessionWriting {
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
    private let checkedSave: @Sendable (FastingSessionValue, FastingSessionValue?) async throws -> Void
    private let fetchTemplates: @Sendable (Bool) async throws -> [FastingTemplateValue]
    private let saveTemplate: @Sendable (FastingTemplateValue) async throws -> Void

    public init(repository: any PhaseIIRepository) {
        fetch = { limit in try await repository.fetchFastingSessions(limit: limit) }
        save = { value in try await repository.saveFastingSession(value) }
        checkedSave = { value, expected in try await repository.saveFastingSession(value, replacing: expected) }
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

    public func saveFastingSession(_ value: FastingSessionValue, replacing expected: FastingSessionValue?) async throws {
        try await checkedSave(value, expected)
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
    case changedSinceEdit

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
        case .changedSinceEdit:
            String(localized: "This fast has changed. Check its times.")
        }
    }
}

/// Every transition carries the snapshot it started with across suspension points.
/// The repository validates it again before committing changes.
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
        try await repository.saveFastingSession(session, replacing: nil)
        await FastingLiveActivityCoordinator.shared.synchronize(session: session)
        await FastingReminderScheduler.synchronize(session, requestingPermission: true)
        SystemSurfaceRefresher.requestRefreshSoon()
        return session
    }

    @discardableResult
    public func finish(at endDate: Date? = nil, expected: FastingSessionValue? = nil) async throws -> FastingSessionValue {
        guard var session = try await activeSession() else {
            throw FastingTimerStoreError.noActiveSession
        }
        if let expected, expected != session { throw FastingTimerStoreError.changedSinceEdit }
        let endDate = endDate ?? now()
        guard endDate > session.startedAt else {
            throw FastingTimerStoreError.invalidInterval
        }
        let before = session
        session.endedAt = endDate
        session.completionKind = session.targetEnd.map { endDate >= $0 ? .planned : .early } ?? .planned
        session.updatedAt = endDate
        try await replace(session, expected: before)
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
        let before = session
        session.endedAt = endDate
        session.completionKind = .cancelled
        session.updatedAt = endDate
        try await replace(session, expected: before)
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
        note: String?,
        expected: FastingSessionValue? = nil
    ) async throws -> FastingSessionValue {
        if let targetDuration, targetDuration <= 0 {
            throw FastingTimerStoreError.invalidTarget
        }
        if let endedAt, endedAt <= startedAt {
            throw FastingTimerStoreError.invalidInterval
        }

        let all = try await repository.fetchFastingSessions(limit: 100)
        guard var session = all.first(where: { $0.id == sessionID }) else {
            throw FastingTimerStoreError.sessionNotFound
        }
        if let expected, session != expected {
            await FastingReminderScheduler.reconcileStaleEditor(expected, current: session)
            throw FastingTimerStoreError.changedSinceEdit
        }
        if endedAt == nil, all.contains(where: { $0.id != sessionID && $0.endedAt == nil }) {
            throw FastingTimerStoreError.alreadyActive
        }

        let before = session
        session.startedAt = startedAt
        session.endedAt = endedAt
        session.targetDuration = targetDuration
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        session.note = trimmedNote?.isEmpty == true ? nil : trimmedNote
        // A running fast has no outcome yet; moving its start gives it none.
        session.completionKind = endedAt == nil ? nil : .corrected
        session.updatedAt = now()
        try await replace(session, expected: before)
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
        note: String?,
        expected: FastingSessionValue? = nil
    ) async throws -> FastingSessionMutationReceipt {
        guard let before = try await repository.fetchFastingSessions(limit: 100).first(where: { $0.id == sessionID }) else {
            throw FastingTimerStoreError.sessionNotFound
        }
        let after = try await correct(
            sessionID: sessionID,
            startedAt: startedAt,
            endedAt: endedAt,
            targetDuration: targetDuration,
            note: note,
            expected: expected ?? before
        )
        return .init(before: before, after: after, createdAt: now())
    }

    public func undo(_ receipt: FastingSessionMutationReceipt) async throws {
        let sessions = try await repository.fetchFastingSessions(limit: 100)
        guard let current = sessions.first(where: { $0.id == receipt.after.id }) else {
            throw FastingTimerStoreError.sessionNotFound
        }
        if current == receipt.before { return }
        guard current == receipt.after, current.id == receipt.before.id else {
            await FastingReminderScheduler.reconcileStaleEditor(receipt.after, current: current)
            throw FastingTimerStoreError.changedSinceEdit
        }
        if receipt.before.endedAt == nil, sessions.contains(where: { $0.id != current.id && $0.endedAt == nil }) {
            throw FastingTimerStoreError.alreadyActive
        }
        try await replace(receipt.before, expected: current)
        await FastingLiveActivityCoordinator.shared.synchronize(session: receipt.before)
        await FastingReminderScheduler.synchronize(receipt.before)
        SystemSurfaceRefresher.requestRefreshSoon()
    }

    private func replace(_ value: FastingSessionValue, expected: FastingSessionValue) async throws {
        do {
            try await repository.saveFastingSession(value, replacing: expected)
        } catch FastingTimerStoreError.changedSinceEdit {
            if let latest = try? await repository.fetchFastingSessions(limit: 100).first(where: { $0.id == expected.id }) {
                await FastingReminderScheduler.reconcileStaleEditor(expected, current: latest)
            }
            throw FastingTimerStoreError.changedSinceEdit
        }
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
            let before = values[index]
            let minimumEnd = values[index].startedAt.addingTimeInterval(0.001)
            values[index].endedAt = max(minimumEnd, keeperStart)
            values[index].completionKind = .cancelled
            values[index].updatedAt = now()
            try await replace(values[index], expected: before)
            await FastingReminderScheduler.synchronize(values[index])
        }
        return values
    }
}

/// Local reminders for a running fast — "Remind one hour before target" was
/// saved on the session and never scheduled. Every lifecycle write passes
/// through `synchronize`, so a finished, cancelled or corrected fast never
/// leaves a stale reminder behind, and Undo finish brings it back.
actor FastingReminderScheduler {
    private static let shared = FastingReminderScheduler()
    private var pending: [UUID: UUID] = [:]
    static let identifierPrefix = "fasting.reminder."

    static func identifier(sessionID: UUID, offset: TimeInterval) -> String {
        "\(identifierPrefix)\(sessionID.uuidString).\(Int(offset))"
    }

    /// An editor opened while the fast was running can outlive a remote stop.
    /// Remove the original offsets too, even when the newer record cleared them.
    static func reconcileStaleEditor(_ previous: FastingSessionValue, current: FastingSessionValue) async {
        guard previous.id == current.id, previous.endedAt == nil, current.endedAt != nil else { return }
        var ended = current
        ended.reminderOffsets = Array(Set(previous.reminderOffsets + current.reminderOffsets))
        await synchronize(ended)
    }

    static func synchronize(_ session: FastingSessionValue, requestingPermission: Bool = false) async {
        await shared.replace(session, requestingPermission: requestingPermission)
    }

    private func replace(_ session: FastingSessionValue, requestingPermission: Bool) async {
        let token = UUID()
        pending[session.id] = token
        defer { if pending[session.id] == token { pending[session.id] = nil } }

        let ids = Self.validOffsets(session).map { Self.identifier(sessionID: session.id, offset: $0) }
        guard !ids.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        var allowed = false
        if !Self.notifications(for: session, now: Date()).isEmpty {
            switch await center.notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                allowed = true
            case .notDetermined:
                // Only an explicit start can prompt. Restoring the schedule
                // after a sync, an edit or a budget refill stays silent.
                if requestingPermission, pending[session.id] == token,
                   ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
                    allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) == true
                }
            default:
                break
            }
        }
        // Recalculate after permission returns. A newer finish or cancel
        // takes precedence even if this request was waiting on the dialog.
        guard pending[session.id] == token else { return }
        await NotificationGate.shared.replace(
            owner: .fasting, ids: ids, with: allowed ? Self.notifications(for: session, now: Date()) : []
        )
    }

    private static func validOffsets(_ session: FastingSessionValue) -> [TimeInterval] {
        Set(session.reminderOffsets.compactMap { offset -> Int? in
            guard offset >= 0 else { return nil }
            return Int(exactly: offset.rounded(.down))
        }).sorted().map { TimeInterval($0) }
    }

    static func notifications(for session: FastingSessionValue, now: Date) -> [GatedNotification] {
        guard session.endedAt == nil else { return [] }
        return validOffsets(session).compactMap { offset in
            // A shorter target may leave an old offset beyond the new end.
            if let target = session.targetDuration, offset > target { return nil }
            let interval = session.startedAt.addingTimeInterval(offset).timeIntervalSince(now)
            guard interval > 1 else { return nil }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Fasting timer")
            content.body = body(for: session, offset: offset)
            content.sound = .default
            content.threadIdentifier = "lifeboard.fasting"
            content.userInfo = ["fastingSessionID": session.id.uuidString]
            return GatedNotification(
                identifier: identifier(sessionID: session.id, offset: offset),
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            )
        }
    }

    private static func body(for session: FastingSessionValue, offset: TimeInterval) -> String {
        guard let target = session.targetDuration else {
            return String(localized: "\(LifeBoardDuration.text(seconds: offset)) elapsed")
        }
        let minutesLeft = Int(((target - offset) / 60).rounded(.up))
        guard minutesLeft > 0 else { return String(localized: "Target time reached") }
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
