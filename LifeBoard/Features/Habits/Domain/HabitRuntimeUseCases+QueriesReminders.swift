import Foundation
import UserNotifications

public final class GetDueHabitsForDateUseCase: @unchecked Sendable {
    private let readRepository: HabitRuntimeReadRepositoryProtocol

    public init(readRepository: HabitRuntimeReadRepositoryProtocol) {
        self.readRepository = readRepository
    }

    public func execute(
        date: Date,
        completion: @escaping @Sendable (Result<[HabitOccurrenceSummary], Error>) -> Void
    ) {
        readRepository.fetchAgendaHabits(for: date, completion: completion)
    }

    public func execute(
        date: Date,
        habitID: UUID,
        completion: @escaping @Sendable (Result<HabitOccurrenceSummary?, Error>) -> Void
    ) {
        readRepository.fetchAgendaHabit(habitID: habitID, for: date, completion: completion)
    }
}

public final class GetHabitHistoryUseCase: @unchecked Sendable {
    private let readRepository: HabitRuntimeReadRepositoryProtocol

    public init(readRepository: HabitRuntimeReadRepositoryProtocol) {
        self.readRepository = readRepository
    }

    public func execute(
        habitIDs: [UUID],
        endingOn date: Date = Date(),
        dayCount: Int = 14,
        completion: @escaping @Sendable (Result<[HabitHistoryWindow], Error>) -> Void
    ) {
        readRepository.fetchHistory(habitIDs: habitIDs, endingOn: date, dayCount: dayCount, completion: completion)
    }
}

public final class GetHabitSignalsInRangeUseCase: @unchecked Sendable {
    private let readRepository: HabitRuntimeReadRepositoryProtocol

    public init(readRepository: HabitRuntimeReadRepositoryProtocol) {
        self.readRepository = readRepository
    }

    public func execute(
        start: Date,
        end: Date,
        completion: @escaping @Sendable (Result<[HabitOccurrenceSummary], Error>) -> Void
    ) {
        readRepository.fetchSignals(start: start, end: end, completion: completion)
    }
}

public final class GetHabitLibraryUseCase: @unchecked Sendable {
    private let readRepository: HabitRuntimeReadRepositoryProtocol
    private let policies: RecomputeHabitStreaksUseCase.PolicyReader?

    public init(
        readRepository: HabitRuntimeReadRepositoryProtocol,
        policies: RecomputeHabitStreaksUseCase.PolicyReader? = nil
    ) {
        self.readRepository = readRepository
        self.policies = policies
    }

    /// The habits that ask for something: not archived, not paused, and not in
    /// a pause that ends by itself.
    func executeActive(
        now: Date = Date(),
        completion: @escaping @Sendable (Result<[HabitLibraryRow], Error>) -> Void
    ) {
        executeSplit(now: now) { completion($0.map(\.active)) }
    }

    /// The same habits, with the paused ones beside them.
    func executeSplit(
        includeArchived: Bool = false,
        now: Date = Date(),
        completion: @escaping @Sendable (Result<HabitLibrarySplit, Error>) -> Void
    ) {
        let policies = policies
        readRepository.fetchHabitLibrary(includeArchived: includeArchived) { result in
            guard let policies, case .success(let rows) = result else {
                completion(result.map { HabitLibrarySplit(rows: $0, policies: [], now: now) })
                return
            }
            Task {
                // Unread pauses show a habit too many, which beats an empty list.
                let stored = (try? await policies()) ?? []
                completion(.success(HabitLibrarySplit(rows: rows, policies: stored, now: now)))
            }
        }
    }

    public func execute(
        includeArchived: Bool = true,
        completion: @escaping @Sendable (Result<[HabitLibraryRow], Error>) -> Void
    ) {
        readRepository.fetchHabitLibrary(includeArchived: includeArchived, completion: completion)
    }

    public func execute(
        habitIDs: [UUID]?,
        includeArchived: Bool = true,
        completion: @escaping @Sendable (Result<[HabitLibraryRow], Error>) -> Void
    ) {
        readRepository.fetchHabitLibrary(
            habitIDs: habitIDs,
            includeArchived: includeArchived,
            completion: completion
        )
    }

    public func execute(
        habitID: UUID,
        includeArchived: Bool = true,
        completion: @escaping @Sendable (Result<HabitLibraryRow?, Error>) -> Void
    ) {
        readRepository.fetchHabitDetailSummary(
            habitID: habitID,
            includeArchived: includeArchived,
            completion: completion
        )
    }
}

public final class BuildHabitHomeProjectionUseCase: @unchecked Sendable {
    private let getDueHabitsForDateUseCase: GetDueHabitsForDateUseCase

    public init(
        getDueHabitsForDateUseCase: GetDueHabitsForDateUseCase
    ) {
        self.getDueHabitsForDateUseCase = getDueHabitsForDateUseCase
    }

    public func execute(
        date: Date,
        completion: @escaping @Sendable (Result<[HomeHabitRow], Error>) -> Void
    ) {
        getDueHabitsForDateUseCase.execute(date: date) { fetchResult in
            switch fetchResult {
            case .failure(let error):
                completion(.failure(error))
            case .success(let summaries):
                let rows = summaries.map { Self.makeHomeRow(summary: $0, date: date) }
                completion(.success(rows))
            }
        }
    }

    public func execute(
        date: Date,
        habitID: UUID,
        completion: @escaping @Sendable (Result<HomeHabitRow?, Error>) -> Void
    ) {
        getDueHabitsForDateUseCase.execute(date: date, habitID: habitID) { result in
            completion(result.map { summary in
                summary.map { Self.makeHomeRow(summary: $0, date: date) }
            })
        }
    }

    private static func makeHomeRow(
        summary: HabitOccurrenceSummary,
        date: Date
    ) -> HomeHabitRow {
        let periodGoal = HabitPeriodGoal(summary.targetConfig)
        func cells(dayCount: Int) -> [HabitBoardCell] {
            HabitBoardPresentationBuilder.buildCells(
                marks: summary.last14Days,
                cadence: summary.cadence,
                referenceDate: date,
                dayCount: dayCount,
                periodGoal: periodGoal,
                scheduleAnchor: summary.scheduleAnchor,
                createdAt: summary.createdAt
            )
        }
        let rowState = HabitRuntimeSupport.homeState(for: summary, on: date)
        let calendar = Calendar.current
        let todayMark = summary.last14Days.first { mark in
            calendar.isDate(mark.date, inSameDayAs: date)
        }
        let riskState = todayMark?.state == .failure ? HabitRiskState.broken : summary.riskState
        return HomeHabitRow(
            habitID: summary.habitID,
            occurrenceID: summary.occurrenceID,
            title: summary.title,
            kind: summary.kind,
            trackingMode: summary.trackingMode,
            lifeAreaID: summary.lifeAreaID,
            lifeAreaName: summary.lifeAreaName,
            projectID: summary.projectID,
            projectName: summary.projectName,
            iconSymbolName: summary.icon?.symbolName ?? "circle.dashed",
            accentHex: summary.colorHex,
            cadence: summary.cadence,
            cadenceLabel: HabitBoardPresentationBuilder.cadenceLabel(for: summary.cadence),
            dueAt: summary.dueAt,
            state: rowState,
            currentStreak: summary.currentStreak,
            bestStreak: summary.bestStreak,
            last14Days: summary.last14Days,
            boardCellsCompact: cells(dayCount: 7),
            boardCellsExpanded: cells(dayCount: 30),
            riskState: riskState,
            helperText: nil,
            scheduleAnchor: summary.scheduleAnchor,
            periodGoal: periodGoal,
            createdAt: summary.createdAt
        )
    }
}

// MARK: - Habit reminders

/// One local notification for a habit's reminder time: repeating, or for one
/// date when the schedule has no repeating form.
public struct HabitReminderRequest: Equatable, Sendable {
    public let identifier: String
    /// Calendar weekday (1 = Sunday); nil repeats every day.
    public let weekday: Int?
    public let hour: Int
    public let minute: Int
    /// The one day to remind on; nil repeats.
    public var date: Date?

    func trigger(calendar: Calendar) -> UNCalendarNotificationTrigger {
        var components = date.map { calendar.dateComponents([.year, .month, .day], from: $0) } ?? DateComponents()
        components.hour = hour
        components.minute = minute
        components.weekday = weekday
        return UNCalendarNotificationTrigger(dateMatching: components, repeats: date == nil)
    }
}

/// Which reminders a habit should have.
///
/// A habit's reminder time was saved with its schedule and shown in its editor,
/// but nothing ever turned it into a notification, so "Remind me at 9:00" did
/// nothing. Trackers and medications already schedule theirs; this is the same
/// shape for habits.
public enum HabitReminderPolicy {
    /// "Every N days" has no repeating trigger, so its next dates are planned
    /// one by one and planned again whenever a habit changes or is logged. So
    /// are the reminders around a pause or a day off, which a repeating
    /// trigger would fire through.
    static let datedReminderCount = 4
    /// A day off nearer than this makes the reminders dated.
    static let timeOffLookahead = 14
    /// How far a dated reminder can be, so a long pause still has its first.
    private static let furthestDay = 400

    public static func requests(
        for row: HabitLibraryRow,
        policy: HabitResiliencePolicy? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [HabitReminderRequest] {
        guard row.isPaused == false, row.isArchived == false,
              let time = parseTime(row.reminderWindowStart) else { return [] }
        let prefix = "lifeboard.habit.\(row.habitID.uuidString)"
        func dated(anchor: Date?) -> [HabitReminderRequest] {
            dueDates(anchor: anchor, row: row, policy: policy, time: time, now: now, calendar: calendar)
                .enumerated().map { index, date in
                    .init(identifier: "\(prefix).next.\(index)", weekday: nil, hour: time.hour, minute: time.minute, date: date)
                }
        }
        switch row.cadence {
        case .daily, .weekly:
            // If today's reminder is still ahead, a repeating trigger would
            // alert again even after Done or Skip. Resume repeating tomorrow.
            if hasTimeOffSoon(row, policy: policy, now: now, calendar: calendar)
                || (answered(row, on: now, calendar: calendar)
                    && HabitBoardPresentationBuilder.shouldOccur(on: now, cadence: row.cadence, calendar: calendar)
                    && (calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: now) ?? now) > now) {
                return dated(anchor: nil)
            }
        case .interval:
            // Without its anchor the due days are a guess, and a guess nags.
            return row.scheduleAnchor.map { dated(anchor: $0) } ?? []
        }
        switch row.cadence {
        case .daily:
            return [.init(identifier: "\(prefix).daily", weekday: nil, hour: time.hour, minute: time.minute)]
        case let .weekly(daysOfWeek, _, _):
            return Set(daysOfWeek).filter { (1...7).contains($0) }.sorted().map {
                .init(identifier: "\(prefix).\($0)", weekday: $0, hour: time.hour, minute: time.minute)
            }
        case .interval:
            return []
        }
    }

    private static func answered(_ row: HabitLibraryRow, on day: Date, calendar: Calendar) -> Bool {
        row.last14Days.contains {
            calendar.isDate($0.date, inSameDayAs: day) && $0.state != .none && $0.state != .future
        }
    }

    private static func hasTimeOffSoon(
        _ row: HabitLibraryRow, policy: HabitResiliencePolicy?, now: Date, calendar: Calendar
    ) -> Bool {
        guard let policy else { return false }
        let today = calendar.startOfDay(for: now)
        return (0..<timeOffLookahead).contains { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return false }
            return HabitBoardPresentationBuilder.shouldOccur(on: day, cadence: row.cadence, calendar: calendar)
                && isOff(day, policy: policy, calendar: calendar)
        }
    }

    private static func isOff(_ day: Date, policy: HabitResiliencePolicy?, calendar: Calendar) -> Bool {
        policy?.isDayOff(PlanningDay(date: day, timeZone: calendar.timeZone, calendar: calendar)) ?? false
    }

    /// The next due days still worth a reminder. Days off are left out, and so
    /// is today once its time has passed or the habit has been logged.
    private static func dueDates(
        anchor: Date?,
        row: HabitLibraryRow,
        policy: HabitResiliencePolicy?,
        time: (hour: Int, minute: Int),
        now: Date,
        calendar: Calendar
    ) -> [Date] {
        let today = calendar.startOfDay(for: now)
        let isLoggedToday = answered(row, on: today, calendar: calendar)
        var dates: [Date] = []
        for offset in 0..<furthestDay where dates.count < datedReminderCount {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  HabitBoardPresentationBuilder.shouldOccur(on: day, cadence: row.cadence, anchor: anchor, calendar: calendar),
                  offset > 0 || isLoggedToday == false,
                  isOff(day, policy: policy, calendar: calendar) == false,
                  let fireDate = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day),
                  fireDate > now else { continue }
            dates.append(fireDate)
        }
        return dates
    }

    public static func identifiers(for habitID: UUID) -> [String] {
        let prefix = "lifeboard.habit.\(habitID.uuidString)"
        return ["\(prefix).daily"] + (1...7).map { "\(prefix).\($0)" }
            + (0..<datedReminderCount).map { "\(prefix).next.\($0)" }
    }

    /// "HH:mm" → hour and minute; nil for anything else.
    public static func parseTime(_ raw: String?) -> (hour: Int, minute: Int)? {
        guard let raw else { return nil }
        let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return (hour, minute)
    }
}

/// Keeps pending habit notifications in step with the habit library: on launch
/// and after every habit mutation (create, edit, pause, archive, delete).
public actor HabitReminderCoordinator {
    public static let shared = HabitReminderCoordinator()

    private let center: UNUserNotificationCenter
    private var readRepository: (any HabitRuntimeReadRepositoryProtocol)?
    private var policies: RecomputeHabitStreaksUseCase.PolicyReader?
    private var observers: [NSObjectProtocol] = []
    private var scheduledHabitIDs: Set<UUID> = []
    private var revision = 0

    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    public func install(
        readRepository: any HabitRuntimeReadRepositoryProtocol,
        policies: RecomputeHabitStreaksUseCase.PolicyReader? = nil
    ) {
        self.readRepository = readRepository
        self.policies = policies
        if observers.isEmpty {
            observers = [
                NotificationCenter.default.addObserver(forName: .homeHabitMutation, object: nil, queue: nil) { [weak self] _ in
                    Task { await self?.reconcile(requestingPermission: true) }
                },
                // Dated reminders run out, and a pause ends, as days go by.
                NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: nil) { [weak self] _ in
                    Task {
                        await self?.reconcile(requestingPermission: false)
                        // Left unopened, reminders keep their three days.
                        await ReminderPause.shared.appStillAway()
                    }
                },
            ]
        }
        Task { await reconcile(requestingPermission: false) }
    }

    /// Asks for permission only when a habit change turns a reminder on — a
    /// launch never asks, and neither does creating or editing a habit with no
    /// reminder. The request is a normal one, never `.provisional`: a
    /// provisional grant made every notification in the app arrive quietly.
    public func reconcile(requestingPermission: Bool) async {
        guard let readRepository else { return }
        revision += 1
        let requestedRevision = revision
        let timeOff: [UUID: HabitResiliencePolicy]
        do {
            timeOff = Dictionary(try await policies?().map { ($0.habitID, $0) } ?? []) { old, new in
                old.updatedAt > new.updatedAt ? old : new
            }
        } catch {
            // Without the pauses a paused habit would speak up. What is
            // pending was right when it was scheduled, so it stays.
            logWarning(
                event: "habit_reminder_policy_read_failed",
                message: "Kept habit reminders because pauses could not be read",
                fields: ["error": error.localizedDescription]
            )
            return
        }
        let library: [HabitLibraryRow]? = await withCheckedContinuation { continuation in
            readRepository.fetchHabitLibrary(includeArchived: true) { result in
                continuation.resume(returning: try? result.get())
            }
        }
        // A failed read is not a deletion. Keep existing reminders on disk.
        guard let rows = library, revision == requestedRevision else { return }
        let now = Date()
        let wanted = rows.flatMap { row in
            HabitReminderPolicy.requests(for: row, policy: timeOff[row.habitID], now: now).map { (row, $0) }
        }
        let active = Set(wanted.map(\.0.habitID))
        let newlyReminded = active.subtracting(scheduledHabitIDs)
        let pending = await center.pendingNotificationRequests()
        guard revision == requestedRevision else { return }
        let staleIDs = Set(rows.map(\.habitID)).union(scheduledHabitIDs)
        // Also clear deleted habits after a cold launch, and snoozes for a
        // reminder that has since been turned off. Keep active snoozes intact.
        let obsolete = pending.compactMap { request -> String? in
            guard NotificationOwner(identifier: request.identifier) == .habits,
                  let raw = request.content.userInfo["habitID"] as? String,
                  let id = UUID(uuidString: raw), !active.contains(id) else { return nil }
            return request.identifier
        }
        let staleRequestIDs = staleIDs.flatMap(HabitReminderPolicy.identifiers(for:))
            + LaterReminder.answeredHabitIDs(in: rows, now: now) + obsolete
        guard wanted.isEmpty == false else {
            scheduledHabitIDs = []
            return await NotificationGate.shared.remove(owner: .habits, ids: staleRequestIDs)
        }

        var status = await center.notificationSettings().authorizationStatus
        guard revision == requestedRevision else { return }
        if status == .notDetermined, requestingPermission, newlyReminded.isEmpty == false {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        guard revision == requestedRevision else { return }
        scheduledHabitIDs = active
        guard [.authorized, .provisional, .ephemeral].contains(status) else {
            return await NotificationGate.shared.remove(owner: .habits, ids: staleRequestIDs)
        }

        var notifications: [GatedNotification] = []
        for (row, request) in wanted {
            let content = UNMutableNotificationContent()
            let title = row.title.trimmingCharacters(in: .whitespacesAndNewlines)
            // Avoidance habit names can disclose private behavior on a locked screen.
            content.title = row.kind == .negative || title.isEmpty ? String(localized: "Habit check-in") : title
            content.body = row.kind == .negative ? String(localized: "Check in today")
                : HabitReminderFacts.body(for: row, isNextOnly: request.date != nil && request.identifier.hasSuffix(".next.0"))
            content.threadIdentifier = "lifeboard.habits"
            content.categoryIdentifier = HabitReminderFacts.category(for: row).identifier
            content.sound = .default
            content.userInfo = ["habitID": row.habitID.uuidString]
            notifications.append(.init(
                identifier: request.identifier,
                content: content,
                trigger: request.trigger(calendar: .current)
            ))
        }
        await NotificationGate.shared.replace(owner: .habits, ids: staleRequestIDs, with: notifications)
    }
}
