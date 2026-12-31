import Foundation

/// What History shows: everything, or one kind.
enum TrackTimelineFilter: String, CaseIterable, Hashable, Sendable {
    case all, habits, tasks, care

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .habits: String(localized: "Habits")
        case .tasks: String(localized: "Tasks")
        case .care: String(localized: "Care")
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: String(localized: "No history yet")
        case .habits: String(localized: "No habits logged")
        case .tasks: String(localized: "No tasks finished")
        case .care: String(localized: "No care logs")
        }
    }

    func includes(_ content: TrackTimelineEntry.Content) -> Bool {
        switch self {
        case .all: true
        case .habits: content.kind == .habits
        case .tasks: content.kind == .tasks
        case .care: content.kind == .care
        }
    }
}

/// One thing that happened, placed when it happened.
struct TrackTimelineEntry: Equatable, Identifiable, Sendable {
    enum Content: Equatable, Sendable {
        case habit(id: UUID, title: String, wasSkipped: Bool)
        case routine(id: UUID, title: String)
        case task(id: UUID, title: String)
        case water(HydrationLog)
        case sleep(SleepContextRecord)
        case mood(MoodEnergyCheckInValue)
        case fast(duration: TimeInterval)
        case medication(title: String, wasTaken: Bool)
        case tracker(title: String, entry: TrackerEntryValue, unit: String?)

        var kind: TrackTimelineFilter {
            switch self {
            case .habit, .routine: .habits
            case .task: .tasks
            case .water, .sleep, .mood, .fast, .medication, .tracker: .care
            }
        }
    }

    let id: String
    let date: Date
    /// A habit log is kept by day; it has no time to show or sort by.
    var hasTime = true
    let content: Content
}

struct TrackTimelineDay: Equatable, Identifiable, Sendable {
    let day: Date
    let entries: [TrackTimelineEntry]
    var id: Date { day }
}

/// The records History mixes, as their stores return them.
struct TrackTimelineSources: Sendable {
    var habits: [UUID: [HabitOccurrenceEvidence]] = [:]
    var habitTitles: [UUID: String] = [:]
    var tasks: [DayCloseCompletionMark] = []
    var routineRuns: [RoutineRun] = []
    var water: [HydrationLog] = []
    var sleep: [SleepContextRecord] = []
    var moods: [MoodEnergyCheckInValue] = []
    var fasts: [FastingSessionValue] = []
    var medicationEvents: [MedicationEventValue] = []
    var medicationNames: [UUID: String] = [:]
    var trackerEntries: [TrackerEntryValue] = []
    var trackers: [TrackerDefinitionValue] = []
}

enum TrackTimeline {
    /// Newest day first, and newest first inside a day. Logs without a time
    /// follow the timed ones.
    static func days(
        _ sources: TrackTimelineSources,
        filter: TrackTimelineFilter,
        since start: Date,
        calendar: Calendar = .current
    ) -> [TrackTimelineDay] {
        let shown = entries(sources, calendar: calendar).filter {
            $0.date >= start && filter.includes($0.content)
        }
        return Dictionary(grouping: shown) { calendar.startOfDay(for: $0.date) }
            .map { day, entries in
                TrackTimelineDay(day: day, entries: entries.sorted(by: precedes))
            }
            .sorted { $0.day > $1.day }
    }

    private static func precedes(_ lhs: TrackTimelineEntry, _ rhs: TrackTimelineEntry) -> Bool {
        if lhs.hasTime != rhs.hasTime { return lhs.hasTime }
        return lhs.date != rhs.date ? lhs.date > rhs.date : lhs.id < rhs.id
    }

    private static func entries(_ sources: TrackTimelineSources, calendar: Calendar) -> [TrackTimelineEntry] {
        habitEntries(sources, calendar: calendar) + careEntries(sources)
            + sources.tasks.map {
                .init(id: "task:\($0.id.uuidString)", date: $0.completedAt, content: .task(id: $0.id, title: $0.title))
            }
            + sources.routineRuns.compactMap { run in
                run.endedAt.map {
                    .init(
                        id: "routine:\(run.id.uuidString)",
                        date: $0,
                        content: .routine(id: run.routineID, title: run.versionSnapshot.title)
                    )
                }
            }
    }

    private static func habitEntries(_ sources: TrackTimelineSources, calendar: Calendar) -> [TrackTimelineEntry] {
        sources.habits.values.joined().compactMap { occurrence in
            let wasSkipped = occurrence.resolution == .manuallySkipped
            guard occurrence.resolution.isDone || wasSkipped,
                  let day = occurrence.day.startDate(calendar: calendar) else { return nil }
            return TrackTimelineEntry(
                id: "habit:\(occurrence.id)",
                date: day,
                hasTime: false,
                content: .habit(
                    id: occurrence.habitID,
                    title: sources.habitTitles[occurrence.habitID] ?? String(localized: "Habit"),
                    wasSkipped: wasSkipped
                )
            )
        }
    }

    private static func careEntries(_ sources: TrackTimelineSources) -> [TrackTimelineEntry] {
        var entries: [TrackTimelineEntry] = []
        entries += sources.water.map {
            .init(id: "water:\($0.id.uuidString)", date: $0.timestamp, content: .water($0))
        }
        // A night belongs to the morning it ended.
        entries += sources.sleep.map {
            .init(id: "sleep:\($0.id.uuidString)", date: $0.wakeTime, content: .sleep($0))
        }
        entries += sources.moods.map {
            .init(id: "mood:\($0.id.uuidString)", date: $0.createdAt, content: .mood($0))
        }
        for fast in sources.fasts where fast.completionKind != .cancelled {
            guard let endedAt = fast.endedAt else { continue }
            entries.append(.init(
                id: "fast:\(fast.id.uuidString)",
                date: endedAt,
                content: .fast(duration: fast.elapsed(at: endedAt))
            ))
        }
        // Only doses someone answered; a scheduled one has not happened.
        for event in sources.medicationEvents where event.status.contributesToAdherence {
            entries.append(.init(
                id: "medication:\(event.id.uuidString)",
                date: event.resolvedAt ?? event.scheduledAt,
                content: .medication(
                    title: sources.medicationNames[event.medicationID] ?? String(localized: "Medication"),
                    wasTaken: event.status == .taken
                )
            ))
        }
        let trackers = Dictionary(sources.trackers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in sources.trackerEntries where GoalManualProgress.isGoalEntry(entry) == false {
            let tracker = trackers[entry.trackerID]
            entries.append(.init(
                id: "tracker:\(entry.id.uuidString)",
                date: entry.timestamp,
                content: .tracker(
                    title: tracker?.title ?? String(localized: "Tracker"),
                    entry: entry,
                    unit: tracker?.unitLabel
                )
            ))
        }
        return entries
    }
}
