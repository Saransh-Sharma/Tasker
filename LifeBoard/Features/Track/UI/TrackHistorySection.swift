import LifeBoardUI
import SwiftUI

extension EnvironmentValues {
    /// Finished tasks for History. The shell injects it: files under Features/
    /// may not reach for the composition root.
    @Entry var finishedTaskReader: (any DayCloseCompletionReading)? = nil
}

/// Everything logged or finished, one list, newest day first.
struct TrackHistorySection: View {
    let store: TrackFoundationStore
    let fastingSessions: [FastingSessionValue]
    let sourcePickerRepository: any TypedSourcePickerRepository
    @Binding var historyDays: Int
    @Binding var showsSleep: Bool
    @Binding var editingSleep: SleepContextRecord?
    let onOpenRoute: ((AppRoute) -> Void)?

    @State private var filter: TrackTimelineFilter = .all
    /// The records Track's store does not hold.
    @State private var loaded = TrackTimelineSources()
    @State private var hasLoaded = false
    @State private var loadFailed = false
    @State private var reloadCount = 0
    @State private var logRevision = 0
    /// The last log revision Track's store was read for. It starts behind, so
    /// opening History after logging in another lens reads the store again.
    @State private var storeRevision = -1
    @Environment(\.lifeBoardRootActivity) private var rootActivity
    @Environment(\.finishedTaskReader) private var finishedTaskReader

    private struct LoadKey: Equatable {
        let activity: RootActivityState
        let storeUpdatedAt: Date
        let reloadCount: Int
        let logRevision: Int
    }

    var body: some View {
        let days = TrackTimeline.days(
            sources,
            filter: filter,
            since: TrackSectionCopy.careHistoryCutoff(days: historyDays)
        )
        LazyVStack(alignment: .leading, spacing: 12) {
            OptionRail(
                "History type",
                selection: $filter,
                values: TrackTimelineFilter.allCases,
                identifierPrefix: "track.history.filter",
                title: { $0.title },
                showsLabel: false
            )
            OptionRail(
                "History range",
                selection: $historyDays,
                values: [7, 30],
                identifierPrefix: "track.history.range",
                title: { TrackSectionCopy.dayCount($0) },
                showsLabel: false
            )
            TrackDeletionReceiptBar(store: store, domains: [.hydration, .sleep, .mood])
            if loadFailed { failureRow }
            // A list with a part it couldn’t read is not an empty one.
            if days.isEmpty, hasLoaded, loadFailed == false {
                TrackEmptyStateRow(filter.emptyTitle, symbol: "clock.arrow.circlepath")
            }
            ForEach(days) { day in
                SectionHeader(Self.title(for: day.day))
                // On clay, so the rows read the same over every sky.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(day.entries) { row(for: $0) }
                }
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .trackClayCard()
            }
        }
        .task(id: LoadKey(
            activity: rootActivity,
            storeUpdatedAt: store.snapshot.generatedAt,
            reloadCount: reloadCount,
            logRevision: logRevision
        )) {
            guard rootActivity.performsContinuousWork else { return }
            if storeRevision != logRevision {
                storeRevision = logRevision
                await store.load()
            }
            await load()
        }
        .onRecordedLogs(in: store.repository) { logRevision &+= 1 }
        .accessibilityIdentifier("track.history")
    }

    private var failureRow: some View {
        AdaptiveStack(spacing: 12) {
            Label("Couldn’t load all history.", systemImage: "exclamationmark.triangle")
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
            Spacer(minLength: 0)
            Button("Try again") { reloadCount += 1 }
                .lifeboardFont(.button)
                .minimumHitTarget()
        }
        .foregroundStyle(Color.lifeboard(.textPrimary))
        .trackClayCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("track.history.error")
    }

    @ViewBuilder
    private func row(for entry: TrackTimelineEntry) -> some View {
        switch entry.content {
        case .water(let log):
            TrackHydrationHistoryRow(store: store, log: log)
        case .sleep(let record):
            TrackSleepHistoryRow(
                store: store,
                record: record,
                showsSleep: $showsSleep,
                editingSleep: $editingSleep
            )
        case .habit(let id, _, _):
            TrackTimelineRow(entry: entry, open: opener(.habitDetail(id)))
        case .task(let id, _):
            TrackTimelineRow(entry: entry, open: opener(.taskDetail(id)))
        case .routine, .mood, .fast, .medication, .tracker:
            TrackTimelineRow(entry: entry, open: nil)
        }
    }

    private func opener(_ route: AppRoute) -> (() -> Void)? {
        onOpenRoute.map { open in { open(route) } }
    }

    private var sources: TrackTimelineSources {
        var sources = loaded
        sources.habits = store.habitOccurrenceHistory
        sources.routineRuns = store.routineRuns
        sources.water = store.hydrationHistory
        sources.sleep = store.sleepRecords
        sources.moods = store.checkIns
        sources.fasts = fastingSessions
        sources.medicationNames = Dictionary(
            store.medications.map { ($0.id, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
        return sources
    }

    /// The longest range at once, so changing it does not read again.
    private func load() async {
        let calendar = Calendar.current
        let start = TrackSectionCopy.careHistoryCutoff(days: 30)
        let today = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? Date()
        let repository = store.phaseIIRepository

        let titles = try? await sourcePickerRepository.candidates(for: .habit, query: "")
        var tasks: [DayCloseCompletionMark]?
        if let finishedTaskReader {
            // Close the day's reader; it takes any span of time.
            tasks = try? await finishedTaskReader.completions(on: DateInterval(start: start, end: end))
        }
        let doses = try? await repository.fetchMedicationEvents(from: start, to: end)
        let trackers = try? await repository.fetchTrackers()
        let entries = try? await repository.fetchTrackerEntries(trackerID: nil, from: start, to: end)
        guard _Concurrency.Task.isCancelled == false else { return }

        // What could not be read keeps its last good value.
        if let titles {
            loaded.habitTitles = Dictionary(titles.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        }
        if let tasks { loaded.tasks = tasks }
        if let doses { loaded.medicationEvents = doses }
        if let trackers { loaded.trackers = trackers }
        if let entries { loaded.trackerEntries = entries }
        hasLoaded = true
        loadFailed = tasks == nil || doses == nil || trackers == nil || entries == nil
    }

    static func title(for day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// A name, its kind, and when.
private struct TrackTimelineRow: View {
    let entry: TrackTimelineEntry
    let open: (() -> Void)?

    var body: some View {
        if let open {
            Button {
                Haptic.pick.play()
                open()
            } label: { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .lifeboardFont(.bodyEmphasis)
                    .fixedSize(horizontal: false, vertical: true)
                Text(facts)
                    .lifeboardFont(.caption1)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .privacySensitive(isPrivate)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("track.history.\(entry.id)")
    }

    private var isPrivate: Bool {
        switch entry.content {
        case .medication, .tracker, .mood: true
        case .habit, .routine, .task, .water, .sleep, .fast: false
        }
    }

    private var symbol: String {
        switch entry.content {
        case .habit, .routine: "repeat"
        case .task: "checkmark.circle"
        case .water: "drop"
        case .sleep: "moon.zzz"
        case .mood: "face.smiling"
        case .fast: "timer"
        case .medication: "pills"
        case .tracker: "chart.bar"
        }
    }

    private var title: String {
        switch entry.content {
        case .habit(_, let title, _), .routine(_, let title), .task(_, let title),
             .medication(let title, _), .tracker(let title, _, _):
            title
        case .mood(let checkIn): FolioFeeling.word(for: checkIn.mood)
        case .fast(let duration): LifeBoardDuration.text(seconds: duration)
        // Drawn by their own rows, which can also edit them.
        case .water: String(localized: "Water")
        case .sleep: String(localized: "Sleep")
        }
    }

    private var facts: String {
        let kind: String = switch entry.content {
        case .habit(_, _, let wasSkipped):
            wasSkipped ? String(localized: "Habit · Skipped") : String(localized: "Habit · Done")
        case .routine: String(localized: "Routine")
        case .task: String(localized: "Task")
        case .water: String(localized: "Water")
        case .sleep: String(localized: "Sleep")
        case .mood(let checkIn):
            checkIn.energy.map { String(localized: "Energy \($0)/5") } ?? String(localized: "Mood")
        case .fast: String(localized: "Fasting")
        case .medication(_, let wasTaken): wasTaken ? String(localized: "Taken") : String(localized: "Skipped")
        case .tracker(_, let log, let unit): Self.value(of: log, unit: unit) ?? String(localized: "Tracker")
        }
        guard entry.hasTime else { return kind }
        return "\(kind) · \(entry.date.formatted(date: .omitted, time: .shortened))"
    }

    private static func value(of log: TrackerEntryValue, unit: String?) -> String? {
        if let answer = log.booleanValue { return answer ? String(localized: "Yes") : String(localized: "No") }
        guard let number = log.numericValue else { return nil }
        if case .duration = log.value { return LifeBoardDuration.text(seconds: number) }
        return [number.formatted(), unit].compactMap { $0 }.joined(separator: " ")
    }
}
