import SwiftUI

extension TrackFoundationStore {
    /// Routines for today with no time of day, until they have been run.
    var anyTimeRoutinesToday: [RoutineDefinition] {
        let dueNow = Set(snapshot.dueRoutines.map(\.id))
        return Self.anyTimeRoutines(
            routines: routines,
            schedules: routineSchedules,
            runs: routineRuns,
            at: Date(),
            calendar: .current
        )
        .filter { dueNow.contains($0.id) == false }
    }

    /// A run ended before its first step did nothing, so it does not count.
    nonisolated static func anyTimeRoutines(
        routines: [RoutineDefinition],
        schedules: [RoutineSchedule],
        runs: [RoutineRun],
        at date: Date,
        calendar: Calendar
    ) -> [RoutineDefinition] {
        let weekday = calendar.component(.weekday, from: date)
        let scheduledIDs = Set(schedules.filter { schedule in
            schedule.isEnabled && schedule.daypart == nil && schedule.weekdays.contains(weekday)
        }.map(\.routineID))
        let ranToday = Set(runs.filter { run in
            run.status != .abandoned && calendar.isDate(run.startedAt, inSameDayAs: date)
        }.map(\.routineID))
        return routines.filter { routine in
            routine.isArchived == false
                && scheduledIDs.contains(routine.id)
                && ranToday.contains(routine.id) == false
        }
    }
}

struct TrackAnyTimeRoutinesSection: View {
    let store: TrackFoundationStore

    var body: some View {
        let routines = store.anyTimeRoutinesToday
        if routines.isEmpty == false {
            VStack(spacing: 16) {
                SectionHeader("Any time", symbol: "clock")
                ForEach(routines) { routine in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(routine.title).font(.lifeboard(.headline))
                            Text(TrackSectionCopy.stepCount(routine.steps.count))
                                .font(.lifeboard(.caption1))
                                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        Button("Start") { Task { await store.startRoutine(routine) } }
                            .buttonStyle(.lifeBoardPrimaryCompact)
                            .fixedSize()
                            .frame(minHeight: 44)
                            // One run at a time; the Resume row holds the open one.
                            .disabled(store.activeRoutineRun != nil)
                            .accessibilityLabel("Start \(routine.title)")
                            .accessibilityIdentifier("track.routine.start.\(routine.id.uuidString)")
                    }
                    .padding(16)
                    .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("track.today.anyTime")
        }
    }
}
