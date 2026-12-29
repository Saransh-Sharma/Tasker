import Foundation

/// Dated Track records for Insights.
///
/// Track's own snapshot is about today: its water and tracker events stop at
/// midnight, and habits and goals arrive as one summary stamped with the time
/// of the read. Counted by day, those said a habit kept all week was on one
/// day. This swaps them for the logs themselves, over the days Track holds.
enum InsightsRecordHistory {
    static let daysRead = 30

    /// Domains in the snapshot that are today only, or not dated at all.
    private static let replacedDomains: Set<String> = ["habit", "hydration", "tracker", "goal"]

    static func events(
        snapshot: [NormalizedLifeEvent],
        water: [HydrationLog],
        habits: [UUID: [HabitOccurrenceEvidence]],
        habitTitles: [UUID: String],
        trackers: [TrackerDefinitionValue],
        trackerEntries: [TrackerEntryValue],
        finishedTasks: [DayCloseCompletionMark] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [NormalizedLifeEvent] {
        let projector = NormalizedLifeEventProjector(timeZone: calendar.timeZone)
        var events = snapshot.filter { replacedDomains.contains($0.domain) == false }

        events += water.map { log in
            projector.event(
                sourceID: log.id, domain: "hydration", kind: "recorded", occurredAt: log.timestamp,
                numericValue: HydrationMeasurementService.milliliters(log.amount, unit: log.unit),
                provenance: String(localized: "Water"), evidenceDisplay: String(localized: "Water"), now: now
            )
        }

        for (habitID, occurrences) in habits {
            let title = habitTitles[habitID] ?? String(localized: "Habit")
            for occurrence in occurrences where occurrence.resolution.isDone {
                guard let day = occurrence.day.startDate(calendar: calendar) else { continue }
                events.append(projector.event(
                    sourceID: habitID, domain: "habit", kind: "done", occurredAt: day,
                    provenance: String(localized: "Habit"), evidenceDisplay: title, now: now
                ))
            }
        }

        events += finishedTasks.map { task in
            projector.event(
                sourceID: task.id, domain: "task", kind: "done", occurredAt: task.completedAt,
                provenance: String(localized: "Task"), evidenceDisplay: task.title, now: now
            )
        }

        // A sensitive tracker stays in Track.
        let shown = Dictionary(
            trackers.filter { $0.effectivePrivacyClass != .sensitive }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for entry in trackerEntries {
            guard let tracker = shown[entry.trackerID] else { continue }
            events.append(projector.event(
                sourceID: entry.id, domain: "tracker", kind: tracker.kind.rawValue, occurredAt: entry.timestamp,
                numericValue: entry.numericValue ?? entry.booleanValue.map { $0 ? 1 : 0 },
                provenance: String(localized: "Tracker"), evidenceDisplay: tracker.title,
                evidenceRouteID: entry.trackerID, now: now
            ))
        }
        return events
    }

    /// Reads what the store does not hold, then builds the events.
    @MainActor
    static func load(
        from store: TrackFoundationStore,
        habitTitles: [UUID: String],
        taskReader: (any DayCloseCompletionReading)? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async -> [NormalizedLifeEvent] {
        let today = calendar.startOfDay(for: now)
        let from = calendar.date(byAdding: .day, value: -(daysRead - 1), to: today) ?? today
        let to = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let trackers = (try? await store.phaseIIRepository.fetchTrackers()) ?? []
        let entries = (try? await store.phaseIIRepository.fetchTrackerEntries(trackerID: nil, from: from, to: to)) ?? []
        let finished = (try? await taskReader?.completions(on: DateInterval(start: from, end: to))) ?? []
        return events(
            snapshot: store.snapshot.normalizedEvents,
            water: store.hydrationHistory,
            habits: store.habitOccurrenceHistory,
            habitTitles: habitTitles,
            trackers: trackers,
            trackerEntries: entries,
            finishedTasks: finished,
            now: now,
            calendar: calendar
        )
    }
}

extension HabitOccurrenceResolution {
    /// The day counts as done, in full or in part.
    var isDone: Bool {
        switch self {
        case .completed, .partial, .recovered, .abstained: true
        case .due, .missing, .explicitZero, .lapsed, .manuallySkipped, .offDay, .paused, .failed, .unresolved: false
        }
    }
}
