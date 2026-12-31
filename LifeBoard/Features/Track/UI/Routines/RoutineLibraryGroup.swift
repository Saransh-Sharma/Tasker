import Foundation

/// The library's rows under Now, Later and Any time. Later holds every routine
/// with a time of day that is not due now: later today or on another day.
struct RoutineLibraryGroup: Identifiable, Equatable {
    enum Kind: CaseIterable {
        case now, later, anyTime

        var title: String {
            switch self {
            case .now: String(localized: "Now")
            case .later: String(localized: "Later")
            case .anyTime: String(localized: "Any time")
            }
        }
    }

    let kind: Kind
    let routines: [RoutineDefinition]

    var id: Kind { kind }

    static func groups(
        _ routines: [RoutineDefinition],
        dueNow: [RoutineDefinition],
        schedules: [RoutineSchedule]
    ) -> [RoutineLibraryGroup] {
        let dueIDs = Set(dueNow.map(\.id))
        let kinds = Dictionary(grouping: routines) { routine -> Kind in
            if dueIDs.contains(routine.id) { return .now }
            let daypart = schedules.first { $0.routineID == routine.id }?.daypart
            return daypart == nil ? .anyTime : .later
        }
        return Kind.allCases.compactMap { kind in
            kinds[kind].map { RoutineLibraryGroup(kind: kind, routines: $0) }
        }
    }
}
