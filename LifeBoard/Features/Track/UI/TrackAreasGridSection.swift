import LifeBoardDomain
import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// The areas Track holds, under three headings: the whole of the Areas lens.
struct TrackAreasGridSection: View {
    let store: TrackFoundationStore
    let activeFast: FastingSessionValue?
    let nutritionRepository: any NutritionRepository
    let wellnessRepository: any WellnessRepository
    let lifeMomentRepository: any LifeMomentRepository
    let healthStore: HealthConnectionStore
    let onOpen: (TrackArea) -> Void

    /// Facts whose records Track's own store does not hold.
    @State private var loadedFacts: [TrackArea: String] = [:]
    @Environment(\.habitTimeOff) private var habitTimeOff
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var areas: [TrackArea] {
        TrackArea.allCases.filter { area in
            switch area {
            case .nutrition: V2FeatureFlags.nutritionV1Enabled
            case .wellness: V2FeatureFlags.wellnessCoreV1Enabled
            case .lifeMoments: V2FeatureFlags.lifeMomentsV1Enabled
            default: true
            }
        }
    }

    /// One column once "medication" no longer fits half the width on one line.
    private var columns: [GridItem] {
        dynamicTypeSize >= .xxLarge
            ? [GridItem(.flexible(), spacing: 12)]
            : [GridItem(.adaptive(minimum: 150), spacing: 12)]
    }

    var body: some View {
        let areaFacts = facts(at: Date())
        VStack(spacing: 12) {
            ForEach(TrackAreaGroups.sections(areas)) { section in
                SectionHeader(section.group.title)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(section.areas) { area in
                        TrackAreaTile(area: area, fact: areaFacts[area]) {
                            onOpen(area)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("track.areas")
        .task(id: store.snapshot.generatedAt) { await loadFacts() }
        .onReceive(NotificationCenter.default.publisher(for: .homeHabitMutation)) { _ in Task { await loadFacts() } }
    }

    private func facts(at now: Date) -> [TrackArea: String] {
        var facts = loadedFacts
        facts[.fasting] = TrackAreaFacts.row(TrackTodayRows.fasting(active: activeFast, now: now))
        // A dose outranks a tracker's log; `loadedFacts` holds the tracker's.
        if let dose = TrackAreaFacts.row(TrackTodayRows.medication(store: store, now: now)) { facts[.behavior] = dose }
        facts[.water] = TrackAreaFacts.row(TrackTodayRows.water(
            amount: store.snapshot.hydrationAmountMilliliters, target: store.snapshot.hydrationTargetMilliliters
        ))
        facts[.mood] = store.checkIns.first.map { MoodStore.fact($0, now: now) }
        facts[.health] = TrackAreaFacts.row(TrackTodayRows.health(healthStore, now: now))
        facts[.starterPacks] = TrackAreaFacts.starterPacks(
            installed: store.starterPackInstallations.filter { $0.removedAt == nil }.count
        )
        facts[.routines] = TrackAreaFacts.row(
            TrackTodayRows.routines(due: store.snapshot.dueRoutines, all: store.routines)
        )
        facts[.goals] = TrackAreaFacts.goals(store.definitions, progress: store.snapshot.goals)
        return facts
    }

    /// A read that does not come back leaves its tile with a name only.
    private func loadFacts() async {
        let now = Date()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let available = Set(areas)
        var loaded: [TrackArea: String] = [:]
        // Pauses are kept with the days off, not on the habits, so the grades
        // count a paused habit like any other.
        let habitGrades = store.snapshot.habitGrades
        let timeOff = try? await habitTimeOff?.summary(now: now, calendar: calendar)
        loaded[.habits] = TrackAreaFacts.habits(
            activeCount: timeOff.map { $0.habits - $0.paused } ?? habitGrades.count,
            pausedCount: timeOff?.paused ?? 0,
            bestCurrentStreak: habitGrades.map(\.streak).max() ?? 0
        )
        loaded[.habitSettings] = timeOff.flatMap { TrackAreaFacts.habitSettings(paused: $0.paused, daysOff: $0.daysOff) }
        if available.contains(.nutrition),
           let logs = try? await nutritionRepository.logs(
               from: today, to: calendar.date(byAdding: .day, value: 1, to: today)
           ),
           let preferences = try? await nutritionRepository.preferences() {
            let goals = (try? await nutritionRepository.goals()) ?? []
            loaded[.nutrition] = TrackAreaFacts.nutrition(
                logs: logs, target: goals.first?.targetMacros.value(.calories), hidesCalories: preferences.caloriesHidden
            )
        }
        if available.contains(.wellness),
           let weights = try? await wellnessRepository.bodyMetricSamples(kind: .bodyMass) {
            loaded[.wellness] = TrackAreaFacts.wellness(weights: weights, now: now)
        }
        if available.contains(.wellness), let nights = try? await wellnessRepository.sleepNotes() {
            loaded[.sleep] = SleepNights.lastNight(in: nights).map(SleepFact.text)
        }
        if let trackers = try? await store.phaseIIRepository.fetchTrackers(),
           let entries = try? await store.phaseIIRepository.fetchTrackerEntries(trackerID: nil, from: today, to: now) {
            loaded[.behavior] = TrackAreaFacts.trackers(trackers, entries: entries, now: now)
        }
        if available.contains(.lifeMoments),
           let moments = try? await lifeMomentRepository.moments(includeArchived: false) {
            loaded[.lifeMoments] = TrackAreaFacts.lifeMoments(moments, now: now)
        }
        if let latest = try? await store.phaseIIRepository.fetchKnowledgeNotes(query: KnowledgeNoteQuery(limit: 1)) {
            loaded[.notes] = TrackAreaFacts.notes(lastEdited: latest.first?.updatedAt, now: now)
        }
        guard Task.isCancelled == false else { return }
        loadedFacts = loaded
    }
}

private struct TrackAreaTile: View {
    let area: TrackArea
    let fact: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: area.symbol)
                    .lifeboardFont(.headline)
                    .frame(minWidth: 24)
                    .foregroundStyle(Color(SemanticColorTokens.foundationFocusRing))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(area.title)
                        .lifeboardFont(.headline)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    if let fact {
                        Text(fact)
                            .lifeboardFont(.caption1)
                            .monospacedDigit()
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            .privacySensitive()
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56, maxHeight: .infinity, alignment: .leading)
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
            .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .hoverableCard(cornerRadius: Radius.card)
        .lifeBoardTransitionSource("track.module.\(area.title)")
        .accessibilityIdentifier(area.identifier)
    }
}
