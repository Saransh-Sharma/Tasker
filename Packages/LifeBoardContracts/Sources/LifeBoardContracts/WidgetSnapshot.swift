import Foundation

/// Data snapshot written by the app and read by widgets.
/// Serialized as JSON to the App Group container.
public struct GamificationWidgetSnapshot: Codable {
    public var dailyXP: Int
    public var level: Int
    public var totalXP: Int64
    public var nextLevelXP: Int64
    public var currentLevelThreshold: Int64
    public var streakDays: Int
    public var bestStreak: Int
    public var tasksCompletedToday: Int
    public var focusMinutesToday: Int

    // Weekly bars (7 entries, Mon-Sun)
    public var weeklyXP: [Int]  // 7 elements
    public var weeklyTotalXP: Int

    // Next milestone
    public var nextMilestoneName: String?
    public var nextMilestoneXP: Int64?
    public var milestoneProgress: Double  // 0.0-1.0

    public var updatedAt: Date

    public init(
        dailyXP: Int = 0,
        level: Int = 1,
        totalXP: Int64 = 0,
        nextLevelXP: Int64 = 0,
        currentLevelThreshold: Int64 = 0,
        streakDays: Int = 0,
        bestStreak: Int = 0,
        tasksCompletedToday: Int = 0,
        focusMinutesToday: Int = 0,
        weeklyXP: [Int] = Array(repeating: 0, count: 7),
        weeklyTotalXP: Int = 0,
        nextMilestoneName: String? = nil,
        nextMilestoneXP: Int64? = nil,
        milestoneProgress: Double = 0,
        updatedAt: Date = Date()
    ) {
        self.dailyXP = dailyXP
        self.level = level
        self.totalXP = totalXP
        self.nextLevelXP = nextLevelXP
        self.currentLevelThreshold = currentLevelThreshold
        self.streakDays = streakDays
        self.bestStreak = bestStreak
        self.tasksCompletedToday = tasksCompletedToday
        self.focusMinutesToday = focusMinutesToday
        self.weeklyXP = weeklyXP
        self.weeklyTotalXP = weeklyTotalXP
        self.nextMilestoneName = nextMilestoneName
        self.nextMilestoneXP = nextMilestoneXP
        self.milestoneProgress = milestoneProgress
        self.updatedAt = updatedAt
    }

    // MARK: - Read / Write

    public static func load() -> GamificationWidgetSnapshot {
        guard let url = AppGroupConstants.snapshotURL,
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(GamificationWidgetSnapshot.self, from: data) else {
            return GamificationWidgetSnapshot()
        }
        return snapshot
    }

    public func save() {
        guard let url = AppGroupConstants.snapshotURL,
              let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// A compact task row projection consumed by task-list widgets.
public struct TaskListWidgetTask: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var projectID: UUID?
    public var projectName: String?
    public var priorityCode: String
    public var dueDate: Date?
    public var isOverdue: Bool
    public var estimatedDurationMinutes: Int?
    public var energy: String
    public var context: String
    public var isComplete: Bool
    public var hasDependencies: Bool

    public init(
        id: UUID,
        title: String,
        projectID: UUID? = nil,
        projectName: String? = nil,
        priorityCode: String = "P1",
        dueDate: Date? = nil,
        isOverdue: Bool = false,
        estimatedDurationMinutes: Int? = nil,
        energy: String = "medium",
        context: String = "anywhere",
        isComplete: Bool = false,
        hasDependencies: Bool = false
    ) {
        self.id = id
        self.title = title
        self.projectID = projectID
        self.projectName = projectName
        self.priorityCode = priorityCode
        self.dueDate = dueDate
        self.isOverdue = isOverdue
        self.estimatedDurationMinutes = estimatedDurationMinutes
        self.energy = energy
        self.context = context
        self.isComplete = isComplete
        self.hasDependencies = hasDependencies
    }
}

public struct TaskListWidgetProjectSlice: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String {
        projectID?.uuidString ?? projectName.lowercased()
    }

    public var projectID: UUID?
    public var projectName: String
    public var openCount: Int
    public var overdueCount: Int

    public init(
        projectID: UUID? = nil,
        projectName: String,
        openCount: Int,
        overdueCount: Int
    ) {
        self.projectID = projectID
        self.projectName = projectName
        self.openCount = openCount
        self.overdueCount = overdueCount
    }
}

public struct TaskListWidgetEnergyBucket: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { energy }

    public var energy: String
    public var count: Int

    public init(energy: String, count: Int) {
        self.energy = energy
        self.count = count
    }
}

public struct TaskListWidgetSnapshotHealth: Codable, Equatable, Sendable {
    public var source: String
    public var generatedAt: Date
    public var isStale: Bool
    public var hasCorruptionFallback: Bool

    public init(
        source: String = "full_query",
        generatedAt: Date = Date(),
        isStale: Bool = false,
        hasCorruptionFallback: Bool = false
    ) {
        self.source = source
        self.generatedAt = generatedAt
        self.isStale = isStale
        self.hasCorruptionFallback = hasCorruptionFallback
    }
}

public enum TaskListWidgetCalendarStatus: String, Codable, Equatable, Hashable, Sendable {
    case permissionRequired
    case noCalendarsSelected
    case empty
    case allDayOnly
    case error
    case active
}

public struct TaskListWidgetCalendarEvent: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var calendarTitle: String
    public var calendarColorHex: String?
    public var startDate: Date
    public var endDate: Date
    public var isAllDay: Bool
    public var isBusy: Bool
    public var isCanceled: Bool
    public var isTentative: Bool

    public init(
        id: String,
        title: String,
        calendarTitle: String,
        calendarColorHex: String? = nil,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        isBusy: Bool,
        isCanceled: Bool = false,
        isTentative: Bool = false
    ) {
        self.id = id
        self.title = title
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.startDate = startDate
        self.endDate = max(endDate, startDate)
        self.isAllDay = isAllDay
        self.isBusy = isBusy
        self.isCanceled = isCanceled
        self.isTentative = isTentative
    }
}

public struct TaskListWidgetCalendarNextMeeting: Codable, Equatable, Hashable, Sendable {
    public var event: TaskListWidgetCalendarEvent
    public var isInProgress: Bool
    public var minutesUntilStart: Int

    public init(
        event: TaskListWidgetCalendarEvent,
        isInProgress: Bool,
        minutesUntilStart: Int
    ) {
        self.event = event
        self.isInProgress = isInProgress
        self.minutesUntilStart = minutesUntilStart
    }
}

public struct TaskListWidgetCalendarDay: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var date: Date
    public var eventCount: Int
    public var timedEventCount: Int
    public var allDayEventCount: Int
    public var timedEvents: [TaskListWidgetCalendarEvent]
    public var allDayEvents: [TaskListWidgetCalendarEvent]

    public init(
        date: Date,
        eventCount: Int,
        timedEventCount: Int? = nil,
        allDayEventCount: Int? = nil,
        timedEvents: [TaskListWidgetCalendarEvent] = [],
        allDayEvents: [TaskListWidgetCalendarEvent] = []
    ) {
        self.id = TaskListWidgetCalendarDay.id(for: date)
        self.date = date
        self.eventCount = eventCount
        self.timedEventCount = timedEventCount ?? max(0, eventCount - allDayEvents.count)
        self.allDayEventCount = allDayEventCount ?? allDayEvents.count
        self.timedEvents = timedEvents
        self.allDayEvents = allDayEvents
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case date
        case eventCount
        case timedEventCount
        case allDayEventCount
        case timedEvents
        case allDayEvents
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(Date.self, forKey: .date)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? Self.id(for: date)
        eventCount = try container.decode(Int.self, forKey: .eventCount)
        timedEvents = try container.decodeIfPresent([TaskListWidgetCalendarEvent].self, forKey: .timedEvents) ?? []
        allDayEvents = try container.decodeIfPresent([TaskListWidgetCalendarEvent].self, forKey: .allDayEvents) ?? []
        timedEventCount = try container.decodeIfPresent(Int.self, forKey: .timedEventCount) ?? max(0, eventCount - allDayEvents.count)
        allDayEventCount = try container.decodeIfPresent(Int.self, forKey: .allDayEventCount) ?? allDayEvents.count
    }

    private static func id(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.current.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

public struct TaskListWidgetCalendarSnapshot: Codable, Equatable, Sendable {
    public var status: TaskListWidgetCalendarStatus
    public var date: Date
    public var updatedAt: Date
    public var selectedCalendarCount: Int
    public var availableCalendarCount: Int
    public var eventsTodayCount: Int
    public var nextMeeting: TaskListWidgetCalendarNextMeeting?
    public var freeUntil: Date?
    public var timedEvents: [TaskListWidgetCalendarEvent]
    public var allDayEvents: [TaskListWidgetCalendarEvent]
    public var weekDays: [TaskListWidgetCalendarDay]
    public var isLoading: Bool
    public var errorMessage: String?

    public init(
        status: TaskListWidgetCalendarStatus = .empty,
        date: Date = Date(),
        updatedAt: Date = Date(),
        selectedCalendarCount: Int = 0,
        availableCalendarCount: Int = 0,
        eventsTodayCount: Int = 0,
        nextMeeting: TaskListWidgetCalendarNextMeeting? = nil,
        freeUntil: Date? = nil,
        timedEvents: [TaskListWidgetCalendarEvent] = [],
        allDayEvents: [TaskListWidgetCalendarEvent] = [],
        weekDays: [TaskListWidgetCalendarDay] = [],
        isLoading: Bool = false,
        errorMessage: String? = nil
    ) {
        self.status = status
        self.date = date
        self.updatedAt = updatedAt
        self.selectedCalendarCount = selectedCalendarCount
        self.availableCalendarCount = availableCalendarCount
        self.eventsTodayCount = eventsTodayCount
        self.nextMeeting = nextMeeting
        self.freeUntil = freeUntil
        self.timedEvents = timedEvents
        self.allDayEvents = allDayEvents
        self.weekDays = weekDays
        self.isLoading = isLoading
        self.errorMessage = errorMessage
    }

    /// The neutral placeholder: a calendar with nothing on it.
    ///
    /// Distinct from `.unavailable` below. Use this only where the calendar was
    /// genuinely consulted and found empty.
    public static let empty = TaskListWidgetCalendarSnapshot()

    /// A snapshot carrying *no calendar information at all*.
    ///
    /// `.empty` is a positive claim — the widget renders "nothing scheduled
    /// today". A payload written before the calendar field existed carries no
    /// calendar data whatsoever, so decoding it as `.empty` told the user their
    /// day was clear when the truth was that we had no idea. That is the one
    /// direction this error can cause a missed meeting, so absent data degrades
    /// to "calendar unavailable" instead.
    public static let unavailable = TaskListWidgetCalendarSnapshot(status: .permissionRequired)
}

public enum TaskListWidgetTimelineItemSource: String, Codable, Equatable, Hashable, Sendable {
    case task
    case calendarEvent
}

public enum TaskListWidgetTimelineLoadLevel: String, Codable, Equatable, Hashable, Sendable {
    case light
    case balanced
    case busy
}

public struct TaskListWidgetTimelineItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var source: TaskListWidgetTimelineItemSource
    public var taskID: UUID?
    public var eventID: String?
    public var title: String
    public var subtitle: String?
    public var startDate: Date?
    public var endDate: Date?
    public var isAllDay: Bool
    public var isComplete: Bool
    public var tintHex: String?
    public var systemImageName: String
    public var accessoryText: String?
    public var isCurrent: Bool

    public init(
        id: String,
        source: TaskListWidgetTimelineItemSource,
        taskID: UUID? = nil,
        eventID: String? = nil,
        title: String,
        subtitle: String? = nil,
        startDate: Date? = nil,
        endDate: Date? = nil,
        isAllDay: Bool = false,
        isComplete: Bool = false,
        tintHex: String? = nil,
        systemImageName: String = "calendar",
        accessoryText: String? = nil,
        isCurrent: Bool = false
    ) {
        self.id = id
        self.source = source
        self.taskID = taskID
        self.eventID = eventID
        self.title = title
        self.subtitle = subtitle
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.isComplete = isComplete
        self.tintHex = tintHex
        self.systemImageName = systemImageName
        self.accessoryText = accessoryText
        self.isCurrent = isCurrent
    }
}

public struct TaskListWidgetTimelineGap: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var startDate: Date
    public var endDate: Date
    public var suggestedTaskCount: Int
    public var headline: String
    public var supportingText: String

    public init(
        startDate: Date,
        endDate: Date,
        suggestedTaskCount: Int,
        headline: String = String(localized: "Open time"),
        supportingText: String = String(localized: "Add a task or pick one from Inbox.")
    ) {
        self.id = "\(startDate.timeIntervalSince1970)-\(endDate.timeIntervalSince1970)"
        self.startDate = startDate
        self.endDate = max(endDate, startDate)
        self.suggestedTaskCount = suggestedTaskCount
        self.headline = headline
        self.supportingText = supportingText
    }

    public var duration: TimeInterval {
        max(0, endDate.timeIntervalSince(startDate))
    }
}

public struct TaskListWidgetTimelineWeekDay: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { dayKey }

    public var date: Date
    public var dayKey: String
    public var allDayCount: Int
    public var timedCount: Int
    public var tintHexes: [String]
    public var loadLevel: TaskListWidgetTimelineLoadLevel

    public init(
        date: Date,
        dayKey: String,
        allDayCount: Int,
        timedCount: Int,
        tintHexes: [String] = [],
        loadLevel: TaskListWidgetTimelineLoadLevel = .light
    ) {
        self.date = date
        self.dayKey = dayKey
        self.allDayCount = allDayCount
        self.timedCount = timedCount
        self.tintHexes = tintHexes
        self.loadLevel = loadLevel
    }
}

public struct TaskListWidgetTimelineDay: Codable, Equatable, Hashable, Sendable {
    public var date: Date
    public var wakeAnchor: Date
    public var sleepAnchor: Date
    public var currentTime: Date
    public var allDayItems: [TaskListWidgetTimelineItem]
    public var inboxItems: [TaskListWidgetTimelineItem]
    public var timedItems: [TaskListWidgetTimelineItem]
    public var gaps: [TaskListWidgetTimelineGap]
    public var currentItemID: String?

    public init(
        date: Date = Date(),
        wakeAnchor: Date = Date(),
        sleepAnchor: Date = Date(),
        currentTime: Date = Date(),
        allDayItems: [TaskListWidgetTimelineItem] = [],
        inboxItems: [TaskListWidgetTimelineItem] = [],
        timedItems: [TaskListWidgetTimelineItem] = [],
        gaps: [TaskListWidgetTimelineGap] = [],
        currentItemID: String? = nil
    ) {
        self.date = date
        self.wakeAnchor = wakeAnchor
        self.sleepAnchor = sleepAnchor
        self.currentTime = currentTime
        self.allDayItems = allDayItems
        self.inboxItems = inboxItems
        self.timedItems = timedItems
        self.gaps = gaps
        self.currentItemID = currentItemID
    }
}

public struct TaskListWidgetTimelineSnapshot: Codable, Equatable, Hashable, Sendable {
    public var date: Date
    public var updatedAt: Date
    public var day: TaskListWidgetTimelineDay
    public var weekDays: [TaskListWidgetTimelineWeekDay]
    public var calendarPlottingEnabled: Bool

    public init(
        date: Date = Date(),
        updatedAt: Date = Date(),
        day: TaskListWidgetTimelineDay = TaskListWidgetTimelineDay(),
        weekDays: [TaskListWidgetTimelineWeekDay] = [],
        calendarPlottingEnabled: Bool = false
    ) {
        self.date = date
        self.updatedAt = updatedAt
        self.day = day
        self.weekDays = weekDays
        self.calendarPlottingEnabled = calendarPlottingEnabled
    }

    public static let empty = TaskListWidgetTimelineSnapshot()
}

public enum TaskListWidgetHabitDayState: String, Codable, Equatable, Hashable, Sendable {
    case success
    case failure
    case skipped
    case none
    case future
}

public enum TaskListWidgetHabitTodayState: String, Codable, Equatable, Hashable, Sendable {
    case due
    case overdue
    case completedToday
    case lapsedToday
    case skippedToday
    case tracking
    case empty
}

public struct TaskListWidgetHabitDay: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { dayKey }

    public var date: Date
    public var dayKey: String
    public var state: TaskListWidgetHabitDayState
    /// What the app draws for the day. Nil in snapshots saved before it.
    public var mark: TaskListWidgetHabitDayMark?

    public init(
        date: Date,
        dayKey: String,
        state: TaskListWidgetHabitDayState,
        mark: TaskListWidgetHabitDayMark? = nil
    ) {
        self.date = date
        self.dayKey = dayKey
        self.state = state
        self.mark = mark
    }
}

public struct TaskListWidgetHabitPrimary: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID { habitID }

    public var habitID: UUID
    public var title: String
    public var iconSymbolName: String
    public var accentHex: String?
    public var currentStreak: Int
    public var bestStreak: Int
    public var todayState: TaskListWidgetHabitTodayState
    public var dueAt: Date?
    public var week: [TaskListWidgetHabitDay]
    /// Amount habits: what is recorded today, the target, its unit and step.
    /// Optional so snapshots written before amounts existed still decode.
    public var currentAmount: Double?
    public var targetValue: Double?
    public var targetUnit: String?
    public var targetIsTimed: Bool?
    public var stepValue: Double?
    /// A quit habit records a clean day rather than a completion.
    public var isQuitHabit: Bool?

    public init(
        habitID: UUID,
        title: String,
        iconSymbolName: String = "repeat",
        accentHex: String? = nil,
        currentStreak: Int = 0,
        bestStreak: Int = 0,
        todayState: TaskListWidgetHabitTodayState = .empty,
        dueAt: Date? = nil,
        week: [TaskListWidgetHabitDay] = [],
        currentAmount: Double? = nil,
        targetValue: Double? = nil,
        targetUnit: String? = nil,
        targetIsTimed: Bool? = nil,
        stepValue: Double? = nil,
        isQuitHabit: Bool? = nil
    ) {
        self.habitID = habitID
        self.title = title
        self.iconSymbolName = iconSymbolName
        self.accentHex = accentHex
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.todayState = todayState
        self.dueAt = dueAt
        self.week = week
        self.currentAmount = currentAmount
        self.targetValue = targetValue
        self.targetUnit = targetUnit
        self.targetIsTimed = targetIsTimed
        self.stepValue = stepValue
        self.isQuitHabit = isQuitHabit
    }
}

public struct TaskListWidgetHabitSnapshot: Codable, Equatable, Hashable, Sendable {
    public var date: Date
    public var updatedAt: Date
    public var primaryHabit: TaskListWidgetHabitPrimary?
    public var dueCount: Int
    public var completedTodayCount: Int
    public var atRiskCount: Int
    /// Today's habits in board order, for the medium widget's rings.
    /// Optional so older snapshot files still decode.
    public var today: [TaskListWidgetHabitPrimary]?

    public init(
        date: Date = Date(),
        updatedAt: Date = Date(),
        primaryHabit: TaskListWidgetHabitPrimary? = nil,
        dueCount: Int = 0,
        completedTodayCount: Int = 0,
        atRiskCount: Int = 0,
        today: [TaskListWidgetHabitPrimary]? = nil
    ) {
        self.date = date
        self.updatedAt = updatedAt
        self.primaryHabit = primaryHabit
        self.dueCount = dueCount
        self.completedTodayCount = completedTodayCount
        self.atRiskCount = atRiskCount
        self.today = today
    }

    public static let empty = TaskListWidgetHabitSnapshot()
}

public enum BehaviorSurfaceDomain: String, Codable, Equatable, Hashable, Sendable {
    case habit
    case tracker
}

public enum BehaviorSurfaceResultState: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case missing
    case explicitZero
    case completed
    case skipped
    case offDay
    case paused
    case failed
    case unresolved
}

/// The exact occurrence payload shared by app, widgets, Watch, reminders, and
/// history. Consumers render this value; they do not regenerate schedules or
/// derive a new identifier.
public struct BehaviorOccurrenceSurfaceSnapshot: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID { occurrenceID }
    public var occurrenceID: UUID
    public var behaviorID: UUID
    public var scheduleTemplateID: UUID
    public var canonicalOccurrenceKey: String
    public var domain: BehaviorSurfaceDomain
    public var scheduledAt: Date
    public var dueAt: Date?
    public var timezoneID: String
    public var sequence: Int
    public var result: BehaviorSurfaceResultState

    public init(
        occurrenceID: UUID,
        behaviorID: UUID,
        scheduleTemplateID: UUID,
        canonicalOccurrenceKey: String,
        domain: BehaviorSurfaceDomain,
        scheduledAt: Date,
        dueAt: Date? = nil,
        timezoneID: String,
        sequence: Int = 0,
        result: BehaviorSurfaceResultState
    ) {
        self.occurrenceID = occurrenceID
        self.behaviorID = behaviorID
        self.scheduleTemplateID = scheduleTemplateID
        self.canonicalOccurrenceKey = canonicalOccurrenceKey
        self.domain = domain
        self.scheduledAt = scheduledAt
        self.dueAt = dueAt
        self.timezoneID = timezoneID
        self.sequence = max(0, sequence)
        self.result = result
    }
}

public struct FastingSessionSurfaceSnapshot: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID { sessionID }
    public var sessionID: UUID
    public var startedAt: Date
    public var targetEndAt: Date?
    public var updatedAt: Date

    public init(
        sessionID: UUID,
        startedAt: Date,
        targetEndAt: Date?,
        updatedAt: Date
    ) {
        self.sessionID = sessionID
        self.startedAt = startedAt
        self.targetEndAt = targetEndAt
        self.updatedAt = updatedAt
    }
}

public enum RoutineRunSurfaceStatus: String, Codable, Equatable, Hashable, Sendable {
    case running
    case paused
    case interrupted
}

public struct RoutineRunSurfaceSnapshot: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID { runID }
    public var runID: UUID
    public var routineID: UUID
    public var title: String
    public var status: RoutineRunSurfaceStatus
    public var currentStepTitle: String?
    public var completedStepCount: Int
    public var totalStepCount: Int
    public var updatedAt: Date

    public init(
        runID: UUID,
        routineID: UUID,
        title: String,
        status: RoutineRunSurfaceStatus,
        currentStepTitle: String?,
        completedStepCount: Int,
        totalStepCount: Int,
        updatedAt: Date
    ) {
        self.runID = runID
        self.routineID = routineID
        self.title = title
        self.status = status
        self.currentStepTitle = currentStepTitle
        self.completedStepCount = max(0, completedStepCount)
        self.totalStepCount = max(0, totalStepCount)
        self.updatedAt = updatedAt
    }
}

/// Data snapshot for task-list widgets, serialized in the App Group container.
public struct TaskListWidgetSnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 7

    public var schemaVersion: Int
    public var updatedAt: Date
    public var todayTopTasks: [TaskListWidgetTask]
    public var upcomingTasks: [TaskListWidgetTask]
    public var overdueTasks: [TaskListWidgetTask]
    public var quickWins: [TaskListWidgetTask]
    public var projectSlices: [TaskListWidgetProjectSlice]
    public var doneTodayCount: Int
    public var focusNow: [TaskListWidgetTask]
    public var waitingOn: [TaskListWidgetTask]
    public var energyBuckets: [TaskListWidgetEnergyBucket]
    public var openTodayCount: Int
    public var openTaskPool: [TaskListWidgetTask]
    public var completedTodayTasks: [TaskListWidgetTask]
    public var snapshotHealth: TaskListWidgetSnapshotHealth
    public var calendar: TaskListWidgetCalendarSnapshot
    public var timeline: TaskListWidgetTimelineSnapshot
    public var habit: TaskListWidgetHabitSnapshot
    /// Phone store that produced these occurrences. Absent on older clients.
    public var behaviorWorkspaceID: UUID?
    public var behaviorOccurrences: [BehaviorOccurrenceSurfaceSnapshot]
    public var activeFastingSession: FastingSessionSurfaceSnapshot?
    public var activeRoutineRun: RoutineRunSurfaceSnapshot?

    public init(
        schemaVersion: Int = TaskListWidgetSnapshot.currentSchemaVersion,
        updatedAt: Date = Date(),
        todayTopTasks: [TaskListWidgetTask] = [],
        upcomingTasks: [TaskListWidgetTask] = [],
        overdueTasks: [TaskListWidgetTask] = [],
        quickWins: [TaskListWidgetTask] = [],
        projectSlices: [TaskListWidgetProjectSlice] = [],
        doneTodayCount: Int = 0,
        focusNow: [TaskListWidgetTask] = [],
        waitingOn: [TaskListWidgetTask] = [],
        energyBuckets: [TaskListWidgetEnergyBucket] = [],
        openTodayCount: Int = 0,
        openTaskPool: [TaskListWidgetTask] = [],
        completedTodayTasks: [TaskListWidgetTask] = [],
        snapshotHealth: TaskListWidgetSnapshotHealth = TaskListWidgetSnapshotHealth(),
        calendar: TaskListWidgetCalendarSnapshot = .empty,
        timeline: TaskListWidgetTimelineSnapshot = .empty,
        habit: TaskListWidgetHabitSnapshot = .empty,
        behaviorOccurrences: [BehaviorOccurrenceSurfaceSnapshot] = [],
        activeFastingSession: FastingSessionSurfaceSnapshot? = nil,
        activeRoutineRun: RoutineRunSurfaceSnapshot? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.todayTopTasks = todayTopTasks
        self.upcomingTasks = upcomingTasks
        self.overdueTasks = overdueTasks
        self.quickWins = quickWins
        self.projectSlices = projectSlices
        self.doneTodayCount = doneTodayCount
        self.focusNow = focusNow
        self.waitingOn = waitingOn
        self.energyBuckets = energyBuckets
        self.openTodayCount = openTodayCount
        self.openTaskPool = openTaskPool
        self.completedTodayTasks = completedTodayTasks
        self.snapshotHealth = snapshotHealth
        self.calendar = calendar
        self.timeline = timeline
        self.habit = habit
        self.behaviorOccurrences = behaviorOccurrences
        self.activeFastingSession = activeFastingSession
        self.activeRoutineRun = activeRoutineRun
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case updatedAt
        case todayTopTasks
        case upcomingTasks
        case overdueTasks
        case quickWins
        case projectSlices
        case doneTodayCount
        case focusNow
        case waitingOn
        case energyBuckets
        case openTodayCount
        case openTaskPool
        case completedTodayTasks
        case snapshotHealth
        case calendar
        case timeline
        case habit
        case behaviorWorkspaceID
        case behaviorOccurrences
        case activeFastingSession
        case activeRoutineRun
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        self.todayTopTasks = try container.decodeIfPresent([TaskListWidgetTask].self, forKey: .todayTopTasks) ?? []
        self.upcomingTasks = try container.decodeIfPresent([TaskListWidgetTask].self, forKey: .upcomingTasks) ?? []
        self.overdueTasks = try container.decodeIfPresent([TaskListWidgetTask].self, forKey: .overdueTasks) ?? []
        self.quickWins = try container.decodeIfPresent([TaskListWidgetTask].self, forKey: .quickWins) ?? []
        self.projectSlices = try container.decodeIfPresent([TaskListWidgetProjectSlice].self, forKey: .projectSlices) ?? []
        self.doneTodayCount = try container.decodeIfPresent(Int.self, forKey: .doneTodayCount) ?? 0
        self.focusNow = try container.decodeIfPresent([TaskListWidgetTask].self, forKey: .focusNow) ?? []
        self.waitingOn = try container.decodeIfPresent([TaskListWidgetTask].self, forKey: .waitingOn) ?? []
        self.energyBuckets = try container.decodeIfPresent([TaskListWidgetEnergyBucket].self, forKey: .energyBuckets) ?? []
        self.openTodayCount = try container.decodeIfPresent(Int.self, forKey: .openTodayCount) ?? todayTopTasks.count
        self.openTaskPool = try container.decodeIfPresent([TaskListWidgetTask].self, forKey: .openTaskPool) ?? []
        self.completedTodayTasks = try container.decodeIfPresent([TaskListWidgetTask].self, forKey: .completedTodayTasks) ?? []
        self.snapshotHealth = try container.decodeIfPresent(TaskListWidgetSnapshotHealth.self, forKey: .snapshotHealth) ?? TaskListWidgetSnapshotHealth()
        // `.unavailable`, not `.empty`: a payload with no calendar key predates
        // the calendar field and carries no information, so it must not render
        // as "nothing scheduled today".
        self.calendar = try container.decodeIfPresent(TaskListWidgetCalendarSnapshot.self, forKey: .calendar) ?? .unavailable
        self.timeline = try container.decodeIfPresent(TaskListWidgetTimelineSnapshot.self, forKey: .timeline) ?? .empty
        self.habit = try container.decodeIfPresent(TaskListWidgetHabitSnapshot.self, forKey: .habit) ?? .empty
        self.behaviorWorkspaceID = try container.decodeIfPresent(UUID.self, forKey: .behaviorWorkspaceID)
        self.behaviorOccurrences = try container.decodeIfPresent(
            [BehaviorOccurrenceSurfaceSnapshot].self,
            forKey: .behaviorOccurrences
        ) ?? []
        self.activeFastingSession = try container.decodeIfPresent(
            FastingSessionSurfaceSnapshot.self,
            forKey: .activeFastingSession
        )
        self.activeRoutineRun = try container.decodeIfPresent(
            RoutineRunSurfaceSnapshot.self,
            forKey: .activeRoutineRun
        )
    }

    public static func load() -> TaskListWidgetSnapshot {
        let decoder = JSONDecoder()
        if let url = AppGroupConstants.taskListSnapshotURL,
           let data = try? Data(contentsOf: url),
           let snapshot = try? decoder.decode(TaskListWidgetSnapshot.self, from: data) {
            return snapshot
        }

        if let backupURL = AppGroupConstants.taskListSnapshotBackupURL,
           let data = try? Data(contentsOf: backupURL),
           var backup = try? decoder.decode(TaskListWidgetSnapshot.self, from: data) {
            backup.snapshotHealth.hasCorruptionFallback = true
            return backup
        }

        return TaskListWidgetSnapshot(
            snapshotHealth: TaskListWidgetSnapshotHealth(
                source: "empty_default",
                generatedAt: Date(),
                isStale: true,
                hasCorruptionFallback: false
            )
        )
    }

    public func save() {
        guard let url = AppGroupConstants.taskListSnapshotURL,
              let backupURL = AppGroupConstants.taskListSnapshotBackupURL,
              let data = try? JSONEncoder().encode(self) else {
            return
        }
        try? data.write(to: url, options: .atomic)
        try? data.write(to: backupURL, options: .atomic)
    }
}

public enum TaskListWidgetActionType: String, Codable, Equatable, Sendable {
    case complete
    case defer15m
    case defer60m
}

public struct TaskListWidgetActionCommand: Codable, Equatable, Sendable {
    public var commandID: UUID
    public var taskID: UUID
    public var action: TaskListWidgetActionType
    public var createdAt: Date
    public var expiresAt: Date

    public init(
        commandID: UUID = UUID(),
        taskID: UUID,
        action: TaskListWidgetActionType,
        createdAt: Date = Date(),
        expiresAt: Date = Date().addingTimeInterval(5 * 60)
    ) {
        self.commandID = commandID
        self.taskID = taskID
        self.action = action
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }

    @discardableResult
    public func savePending() -> Bool {
        guard let url = AppGroupConstants.taskListActionCommandURL,
              let data = try? JSONEncoder().encode(self) else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public static func loadPending() -> TaskListWidgetActionCommand? {
        guard let url = AppGroupConstants.taskListActionCommandURL,
              let data = try? Data(contentsOf: url),
              let command = try? JSONDecoder().decode(TaskListWidgetActionCommand.self, from: data) else {
            return nil
        }
        return command
    }

    public static func clearPending() {
        guard let url = AppGroupConstants.taskListActionCommandURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

public enum BehaviorOccurrenceActionType: String, Codable, Equatable, Sendable {
    case complete
    case skip
}

/// What a habit widget button queues for the app: one step of an amount, or
/// that day's completion. The intent never opens the app; the app applies the
/// whole `HabitAmountActionQueue` the next time it is active.
public struct HabitAmountActionCommand: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case step
        case complete
        case abstain
        /// Back to not done.
        case reset
    }

    /// How long a tap waits for the app. Matches how far back habit days are
    /// generated; past it there is no day left to write to.
    public static let lifetime: TimeInterval = 14 * 24 * 60 * 60

    public var commandID: UUID
    public var habitID: UUID
    public var kind: Kind
    /// The amount to add for `.step`; ignored otherwise.
    public var delta: Double
    /// When this command was issued. Used for expiry and snapshot freshness.
    public var createdAt: Date
    public var expiresAt: Date
    /// The tap this one takes back, when it is the widget's Undo.
    public var undoes: UUID?
    /// An Undo after midnight still belongs to the original tap's day.
    /// Ordinary taps and older queued commands omit this field.
    var originalTapDate: Date?
    public var logDate: Date { originalTapDate ?? createdAt }

    public init(
        commandID: UUID = UUID(),
        habitID: UUID,
        kind: Kind,
        delta: Double = 0,
        createdAt: Date = Date(),
        expiresAt: Date? = nil,
        undoes: UUID? = nil
    ) {
        self.commandID = commandID
        self.habitID = habitID
        self.kind = kind
        self.delta = delta
        self.createdAt = createdAt
        self.expiresAt = expiresAt ?? createdAt.addingTimeInterval(Self.lifetime)
        self.undoes = undoes
    }

    public var isExpired: Bool { expiresAt <= Date() }
}

/// A dated, absolute transition. Retrying the same step after a lost
/// acknowledgement cannot add it a second time.
public struct BehaviorOccurrenceOrigin: Codable, Equatable, Sendable {
    public let workspaceID: UUID
    public let scheduledAt: Date
    public let timezoneID: String
    public let scheduleTemplateID: UUID
    public let amountBefore: Double?
    public let amountAfter: Double?
    public let target: Double?

    public init(workspaceID: UUID, occurrence: BehaviorOccurrenceSurfaceSnapshot, habit: TaskListWidgetHabitPrimary) {
        self.workspaceID = workspaceID
        scheduledAt = occurrence.scheduledAt
        timezoneID = occurrence.timezoneID
        scheduleTemplateID = occurrence.scheduleTemplateID
        target = habit.targetValue
        if let target, let step = habit.stepValue {
            let before = habit.currentAmount ?? 0
            amountBefore = before
            amountAfter = min(target, before + step)
        } else {
            amountBefore = nil
            amountAfter = nil
        }
    }
}

public struct BehaviorOccurrenceAcknowledgement: Codable, Sendable {
    public static let key = "lifeboard.behavior_occurrence.receipt.v1"
    public enum State: String, Codable, Sendable { case saved, unavailable }
    public let commandID: UUID
    public let workspaceID: UUID
    public let state: State

    public init(commandID: UUID, workspaceID: UUID, state: State) {
        self.commandID = commandID
        self.workspaceID = workspaceID
        self.state = state
    }
}

public struct BehaviorOccurrenceActionCommand: Codable, Equatable, Sendable {
    public static let transportPayloadKey = "lifeboard.behavior_occurrence.command"
    public static let transportSchemaKey = "lifeboard.behavior_occurrence.schema"
    public static let transportSchemaVersion = 1

    public var origin: BehaviorOccurrenceOrigin?
    public var commandID: UUID
    public var occurrenceID: UUID
    public var behaviorID: UUID
    public var action: BehaviorOccurrenceActionType
    public var createdAt: Date
    public var expiresAt: Date

    public init(
        occurrenceID: UUID,
        behaviorID: UUID,
        action: BehaviorOccurrenceActionType,
        createdAt: Date = Date(),
        expiresAt: Date = Date().addingTimeInterval(15 * 60),
        origin: BehaviorOccurrenceOrigin? = nil
    ) {
        self.origin = origin
        commandID = origin == nil ? occurrenceID : UUID()
        self.occurrenceID = occurrenceID
        self.behaviorID = behaviorID
        self.action = action
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }

    @discardableResult
    public func savePending() -> Bool {
        guard let url = AppGroupConstants.behaviorOccurrenceActionCommandURL,
              let data = try? JSONEncoder().encode(self) else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public static func loadPending() -> BehaviorOccurrenceActionCommand? {
        guard let url = AppGroupConstants.behaviorOccurrenceActionCommandURL,
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(BehaviorOccurrenceActionCommand.self, from: data)
    }

    public static func clearPending() {
        guard let url = AppGroupConstants.behaviorOccurrenceActionCommandURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Cross-device payload used by the Watch app. The same `Codable` command
    /// is also used by widgets, so phone and Watch cannot drift on identity,
    /// expiry, or action meaning.
    public func watchUserInfoPayload() throws -> [String: Any] {
        [
            Self.transportSchemaKey: origin == nil ? Self.transportSchemaVersion : 2,
            Self.transportPayloadKey: try JSONEncoder().encode(self)
        ]
    }

    public static func decodeWatchUserInfo(
        _ userInfo: [String: Any]
    ) -> BehaviorOccurrenceActionCommand? {
        guard
            let version = userInfo[transportSchemaKey] as? Int,
            let data = userInfo[transportPayloadKey] as? Data,
            let command = try? JSONDecoder().decode(Self.self, from: data),
            version == (command.origin == nil ? transportSchemaVersion : 2)
        else { return nil }
        return command
    }
}
