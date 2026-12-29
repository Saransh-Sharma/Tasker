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
        let ranToday = Set(runs.filter { $0.counts(on: date, calendar: calendar) }.map(\.routineID))
        return routines.filter { routine in
            routine.isArchived == false
                && scheduledIDs.contains(routine.id)
                && ranToday.contains(routine.id) == false
        }
    }
}

struct TrackAnyTimeRoutinesSection: View {
    let store: TrackFoundationStore
    let onOpen: (UUID) -> Void

    var body: some View {
        let routines = store.anyTimeRoutinesToday
        if routines.isEmpty == false {
            VStack(spacing: 16) {
                SectionHeader("Any time", symbol: "clock")
                ForEach(routines) { routine in
                    RoutineRow(store: store, routine: routine) { onOpen(routine.id) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("track.today.anyTime")
        }
    }
}
