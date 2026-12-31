import Combine
import CoreData
import LifeBoardDomain
import SwiftUI
import UIKit

/// Only confirmed measurements. Missing dates stay empty throughout the chart,
/// inspection table, source comparison and Home presentation.
struct TrackSignalPoint: Equatable, Sendable {
    let value: Double
    let unit: String
    let source: String
    var goal: Double?
    var word: String?

    var text: String {
        if let word { return word }
        let amount = value.formatted(.number.precision(.fractionLength(0...2)))
        if let goal, goal > 0, unit.isEmpty { return "\(amount) of \(goal.formatted())" }
        return unit.isEmpty ? amount : "\(amount) \(unit)"
    }
}

struct TrackSignalSeries: Equatable, Sendable {
    var points: [Date: TrackSignalPoint] = [:]
    var emptyText = String(localized: "No entry")
    var title: String?
    var isAvailable = true

    static func unavailable(_ reason: String) -> Self {
        .init(emptyText: reason, isAvailable: false)
    }

    static func dates(count: Int, now: Date = Date(), calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<max(1, min(30, count))).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
    }
}

/// Store only a local, store-scoped UUID association. The shared layout
/// carries the signal type, never the associated tracker's ID, name or values.
@MainActor
struct TrackSignalLinks {
    static let changed = Notification.Name("LifeBoardTrackSignalLinksChanged")
    private let defaults: UserDefaults
    private let key: String

    init?(scope: String, defaults: UserDefaults = .standard) {
        guard let uuid = UUID(uuidString: scope) else { return nil }
        self.defaults = defaults
        key = "lifeboard.track.sources.v1.\(uuid.uuidString)"
    }

    private var links: [String: String] { defaults.dictionary(forKey: key) as? [String: String] ?? [:] }

    func source(_ id: String) -> UUID? {
        links[id].flatMap { UUID(uuidString: $0) }
    }

    func set(_ id: String, tracker: UUID?) {
        guard TrackSignalDefinition.unlinked.contains(where: { $0.id == id }) else { return }
        var next = links
        next[id] = tracker?.uuidString
        guard next != links else { return }
        defaults.set(next, forKey: key)
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    /// Prune only after a successful fetch for the same active store.
    func validate(against allowed: Set<UUID>) {
        let current = links
        let valid = current.filter { id, raw in
            TrackSignalDefinition.unlinked.contains { $0.id == id }
                && UUID(uuidString: raw).map { allowed.contains($0) } == true
        }
        guard valid != current else { return }
        defaults.set(valid, forKey: key)
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}

private struct TrackSignalEnvironment: EnvironmentKey {
    static let defaultValue: TrackSignalSources? = nil
}

extension EnvironmentValues {
    var trackSignals: TrackSignalSources? {
        get { self[TrackSignalEnvironment.self] }
        set { self[TrackSignalEnvironment.self] = newValue }
    }
}

/// One cache per scene. Read only the IDs currently displayed. Never put a
/// measurement, tracker title or history in layout preferences.
struct TrackSignalHost: ViewModifier {
    @State private var sources: TrackSignalSources
    @Environment(\.scenePhase) private var phase
    @AppStorage(WaterUnit.defaultsKey) private var waterUnit = ""

    init(track: any TrackFoundationRepository, phaseII: any PhaseIIRepository,
         wellness: any WellnessRepository, planning: CoreDataPlanningRepository,
         habits: any TrackHabitProjectionService) {
        _sources = State(initialValue: TrackSignalSources(
            track: track, phaseII: phaseII, wellness: wellness, planning: planning, habits: habits
        ))
    }

    func body(content: Content) -> some View {
        content
            .environment(\.trackSignals, sources)
            .onChange(of: phase, initial: true) { _, phase in
                sources.invalidate(locked: phase != .active || !UIApplication.shared.isProtectedDataAvailable)
            }
            .onChange(of: waterUnit) { _, _ in sources.invalidate() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
                sources.invalidate(locked: true)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                sources.invalidate(locked: phase != .active)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                sources.invalidate()
            }
            .onReceive(NotificationCenter.default.publisher(for: TrackSignalLinks.changed).receive(on: RunLoop.main)) { _ in sources.invalidate() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in sources.invalidate() }
            .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)
                // Saves arrive on each context’s queue. Discard the notification there.
                .map { @Sendable _ in true }.debounce(for: .milliseconds(220), scheduler: RunLoop.main)) { _ in
                sources.invalidate()
            }
            .task {
                let updates = await HealthSyncInvalidationService.shared.updates()
                for await _ in updates {
                    guard !Task.isCancelled else { return }
                    sources.invalidate()
                }
            }
    }
}

@Observable @MainActor
final class TrackSignalSources {
    let track: any TrackFoundationRepository
    let phaseII: any PhaseIIRepository
    let wellness: any WellnessRepository
    let planning: CoreDataPlanningRepository
    let habits: any TrackHabitProjectionService
    var scope: String {
        let coordinator = planning.container.persistentStoreCoordinator
        guard let store = coordinator.persistentStores.first else { return "local" }
        return coordinator.metadata(for: store)[NSStoreUUIDKey] as? String ?? "local"
    }
    private(set) var revision = 0
    private(set) var locked = true
    private var series: [String: TrackSignalSeries] = [:]
    @ObservationIgnored private var loading: Set<String> = []

    init(track: any TrackFoundationRepository, phaseII: any PhaseIIRepository,
         wellness: any WellnessRepository, planning: CoreDataPlanningRepository, habits: any TrackHabitProjectionService) {
        self.track = track
        self.phaseII = phaseII
        self.wellness = wellness
        self.planning = planning
        self.habits = habits
    }

    func invalidate(locked: Bool? = nil) {
        if let locked { self.locked = locked }
        loading.removeAll()
        series.removeAll()
        revision &+= 1
    }

    func value(_ id: String) -> TrackSignalSeries {
        if locked { return .unavailable(String(localized: "Locked")) }
        return series[id] ?? TrackSignalSeries(emptyText: "…")
    }

    func request(_ id: String) async {
        guard !locked, series[id] == nil, loading.insert(id).inserted else { return }
        let token = revision
        // A disappearing cell must not cancel a read also needed by the other tab.
        let result = await Task { @MainActor in
            do { return try await self.read(id, now: Date(), calendar: .current) }
            catch { return TrackSignalSeries.unavailable(String(localized: "Unavailable")) }
        }.value
        guard token == revision, !locked else { return }
        loading.remove(id)
        series[id] = result
    }

    var links: TrackSignalLinks? { locked ? nil : TrackSignalLinks(scope: scope) }

    func availableTrackers() async -> [TrackerDefinitionValue] {
        let scopeAtStart = scope
        guard !locked, let items = try? await phaseII.fetchTrackers(),
              !locked, !Task.isCancelled, scopeAtStart == scope else { return [] }
        let allowed = items.filter {
            !$0.isArchived && $0.permitsHomeProjection &&
                [.quantity, .duration, .rating, .count].contains($0.effectiveValueType)
        }
        links?.validate(against: Set(allowed.map(\.id)))
        return allowed
    }

    private func read(_ id: String, now: Date, calendar: Calendar) async throws -> TrackSignalSeries {
        let dates = TrackSignalSeries.dates(count: 30, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let start = dates.first ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        var result = TrackSignalSeries()
        func day(_ date: Date) -> Date { calendar.startOfDay(for: date) }
        switch id {
        case "water":
            let unit = WaterUnit.load()
            let goal = try await track.fetchHydrationTarget()
            let history = try await track.fetchHydrationLogs(from: start, to: end)
            for (date, logs) in Dictionary(grouping: history, by: { day($0.timestamp) }) {
                let total = logs.reduce(0) { $0 + HydrationMeasurementService.convert($1.amount, from: $1.unit, to: unit) }
                let target = goal.flatMap { goal in
                    date >= day(goal.updatedAt) ? HydrationMeasurementService.convert(goal.amount, from: goal.unit, to: unit) : nil
                }
                result.points[date] = .init(value: total, unit: WaterUnit.symbol(unit), source: origin(logs.map(\.source)), goal: target)
            }
        case "mood", "energy":
            let history = try await phaseII.fetchMoodCheckIns(from: start, to: end)
            for (date, checks) in Dictionary(grouping: history, by: { day($0.representativeDay ?? $0.createdAt) }) {
                guard let check = checks.max(by: {
                    $0.isRepresentative == $1.isRepresentative ? $0.createdAt < $1.createdAt : $1.isRepresentative
                }) else { continue }
                if id == "mood", let rank = JournalMood.dialOrder.firstIndex(of: check.mood) {
                    result.points[date] = .init(value: Double(rank + 1), unit: "", source: "Check-in", word: FolioFeeling.word(for: check.mood))
                } else if id == "energy", let level = check.energy {
                    result.points[date] = .init(value: Double(level), unit: "", source: "Check-in", goal: 5)
                }
            }
        case "habits":
            let evidence = try await habits.occurrenceEvidence(from: start, to: end, now: now, calendar: calendar)
            let due = evidence.values.flatMap { $0 }.filter { $0.isDue && $0.resolution != .paused && $0.resolution != .offDay }
            result.emptyText = String(localized: "None due")
            for (key, rows) in Dictionary(grouping: due, by: \.day) {
                guard let date = key.startDate(calendar: calendar) else { continue }
                let done = rows.filter { [.completed, .abstained, .recovered].contains($0.resolution) }.count
                result.points[day(date)] = .init(value: Double(done), unit: "", source: "Due habits", goal: Double(rows.count))
            }
        case "focus":
            let sessions = try await planning.sessions(since: calendar.date(byAdding: .day, value: -1, to: start))
            var seen: Set<UUID> = []
            for session in sessions where session.state == .ended && seen.insert(session.id).inserted {
                guard let stop = session.endedAt else { continue }
                let finish = session.startedAt.addingTimeInterval(session.focusedDuration(at: stop))
                for date in dates where date < finish {
                    guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { continue }
                    let seconds = min(next, finish).timeIntervalSince(max(date, session.startedAt))
                    guard seconds > 0 else { continue }
                    let total = (result.points[date]?.value ?? 0) + seconds / 60
                    result.points[date] = .init(value: total, unit: "min", source: "Finished sessions")
                }
            }
        case "tasks":
            let tasks = try await planning.fetchPlanningTasks(includeCompleted: true)
            let open = Set(try await planning.fetchOpenPlanningTasks().map(\.id))
            let byDay = Dictionary(grouping: tasks) {
                $0.metadata.planningDay?.startDate(calendar: calendar) ?? $0.scheduledStartAt ?? $0.dueDate
            }
            for (date, items) in byDay {
                guard let date, date >= start, date < end else { continue }
                let key = day(date)
                let previous = result.points[key]
                let done = items.filter { !open.contains($0.id) }.count
                result.points[key] = .init(value: (previous?.value ?? 0) + Double(done), unit: "", source: "Plan",
                                           goal: (previous?.goal ?? 0) + Double(items.count))
            }
        case "routine":
            let runs = try await track.fetchRoutineRuns(routineID: nil)
            for (date, items) in Dictionary(grouping: runs.filter { $0.startedAt >= start }, by: { day($0.startedAt) }) {
                let done = items.filter { $0.status == .completed }.count
                result.points[date] = .init(value: Double(done), unit: "", source: "Runs started", goal: Double(items.count))
            }
        case "sleep":
            let notes = try await wellness.sleepNotes()
            let nights = HealthSleepPresentation.nightlySummaries(notes: notes.filter { $0.endedAt >= start }, calendar: calendar)
            for night in nights {
                result.points[night.night] = .init(value: night.totalDuration / 3600, unit: "h",
                                                    source: origin(night.samples.map(\.source)))
            }
        case "minutes":
            let workouts = try await wellness.workoutRecords()
            for (date, records) in Dictionary(grouping: workouts.filter { $0.startedAt >= start }, by: { day($0.startedAt) }) {
                let minutes = records.reduce(0.0) { $0 + max(0, $1.duration) / 60 }
                result.points[date] = .init(value: minutes, unit: "min", source: origin(records.map(\.source)))
            }
        case "weight", "pulse":
            let kind: BodyMetricKind = id == "weight" ? .bodyMass : .restingHeartRate
            let preferences = UserDefaultsWellnessPreferenceStore().load()
            guard preferences.enabledMetrics.contains(kind) else { return .unavailable(String(localized: "Hidden")) }
            let unit = preferences.preferredUnit(for: kind)
            let samples = try await wellness.bodyMetricSamples(kind: kind)
            for (date, items) in Dictionary(grouping: samples.filter { $0.observedAt >= start }, by: { day($0.observedAt) }) {
                guard let latest = items.max(by: { $0.observedAt < $1.observedAt }) else { continue }
                result.points[date] = .init(value: try latest.value(in: unit), unit: unit.symbol, source: origin([latest.source]))
            }
        case "steps", "distance":
            return try await movement(id, dates: dates, now: now, calendar: calendar)
        default:
            let direct = id.hasPrefix("tracker.")
            let sourceID = direct ? UUID(uuidString: String(id.dropFirst(8))) : links?.source(id)
            guard let key = sourceID else {
                return .unavailable(String(localized: "No source"))
            }
            guard let definition = await availableTrackers().first(where: { $0.id == key }) else {
                return .unavailable(String(localized: "Unavailable"))
            }
            let history = try await phaseII.fetchTrackerEntries(trackerID: key, from: start, to: end)
            if direct { result.title = definition.title }
            let counted = definition.effectiveAggregation == .count
            let timed = definition.effectiveValueType == .duration && !counted
            let divisor = timed ? 60.0 : 1.0
            let unit = counted ? String(localized: "logs") : timed ? "min" : (definition.unitLabel ?? "")
            for date in dates {
                let rows = TrackerDay.logs(of: definition, in: history, now: date, calendar: calendar)
                guard let total = TrackerDay.total(definition, rows), total.isFinite else { continue }
                let goal = definition.targetValue.flatMap { $0 > 0 && $0.isFinite ? $0 / divisor : nil }
                result.points[date] = .init(value: total / divisor, unit: unit,
                                            source: direct ? "Tracker" : definition.title, goal: goal)
            }
        }
        result.points = result.points.filter { $0.value.value.isFinite && $0.key >= start && $0.key < end }
        return result
    }

    private func movement(_ id: String, dates: [Date], now: Date, calendar: Calendar) async throws -> TrackSignalSeries {
        let reader = HealthCoordinator.shared.metricsReader
        let snapshot = await reader.currentSnapshot(now: now)
        if snapshot.statuses.values.contains(where: { $0.signal == .protectedDataLocked }) {
            return .unavailable(String(localized: "Locked"))
        }
        let useHealth = Self.canReadMovement(snapshot.statuses[.activity]?.signal)
        let history = useHealth ? await reader.cachedHistory(domain: .activity, range: .thirtyDays, now: now) : [:]
        let records = try await wellness.movementRecords()
        return Self.movementSeries(id, dates: dates, snapshot: snapshot, history: history,
                                   records: records, calendar: calendar)
    }

    private static func canReadMovement(_ signal: HealthSignalState?) -> Bool {
        signal == .recorded || signal == .explicitZero || signal == .partial || signal == .writeDenied
    }

    static func movementSeries(
        _ id: String, dates: [Date], snapshot: HealthMetricsSnapshot,
        history: [HealthMetric: [HealthAggregateValue]], records: [MovementContextRecord],
        calendar: Calendar
    ) -> TrackSignalSeries {
        if snapshot.statuses.values.contains(where: { $0.signal == .protectedDataLocked }) {
            return .unavailable(String(localized: "Locked"))
        }
        let metric: HealthMetric = id == "steps" ? .steps : .walkingRunningDistance
        let signal = snapshot.statuses[.activity]?.signal
        let useHealth = canReadMovement(signal)
        let miles = Locale.current.measurementSystem == .us
        var result = TrackSignalSeries()
        for date in dates {
            // A new empty reading must not resurrect an old history value for that day.
            let current = snapshot.aggregates[metric].flatMap {
                calendar.isDate($0.start, inSameDayAs: date) ? $0 : nil
            }
            let candidate = current ?? history[metric]?.filter {
                calendar.isDate($0.start, inSameDayAs: date)
            }.max(by: { $0.end < $1.end })
            let imported = candidate.flatMap {
                useHealth && $0.metric == metric && $0.hasReading ? $0 : nil
            }
            let manual = HealthFirstMovementSummaryResolver.resolve(health: nil, manual: records, now: date, calendar: calendar)
            let fallback = id == "steps" ? manual.steps.map { Double($0) } : manual.distanceMeters
            guard let value = imported?.value ?? fallback, value.isFinite, value >= 0 else { continue }
            result.points[date] = .init(value: id == "steps" ? value : value / (miles ? 1609.344 : 1000),
                                        unit: id == "steps" ? "" : (miles ? "mi" : "km"),
                                        source: imported?.sourceLabel ?? String(localized: "Manual"))
        }
        if signal == .stale || signal == .offline { result.emptyText = String(localized: "Out of date") }
        return result
    }

    private func origin(_ sources: [WellnessCaptureSource]) -> String {
        guard Set(sources).count == 1, let source = sources.first else { return String(localized: "Combined") }
        switch source {
        case .manual: return String(localized: "Manual")
        case .healthKit: return String(localized: "Apple Health")
        case .watch: return String(localized: "Watch")
        case .imported: return String(localized: "Imported")
        }
    }
}
