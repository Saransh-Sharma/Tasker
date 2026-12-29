import Foundation

/// The nine areas on Track › Areas.
enum TrackArea: String, CaseIterable, Identifiable {
    case nutrition, fasting, wellness, behavior
    case habits, routines, goals
    case notes, lifeMoments

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nutrition: String(localized: "Nutrition")
        case .fasting: String(localized: "Fasting")
        case .wellness: String(localized: "Wellness")
        case .behavior: String(localized: "Trackers & medication")
        case .habits: String(localized: "Habits")
        case .routines: String(localized: "Routines")
        case .goals: String(localized: "Goals")
        case .notes: String(localized: "Notes")
        case .lifeMoments: String(localized: "Life moments")
        }
    }

    var symbol: String {
        switch self {
        case .nutrition: "fork.knife"
        case .fasting: "timer"
        case .wellness: "heart.text.square"
        case .behavior: "square.grid.3x3"
        case .habits: "repeat.circle"
        case .routines: "list.bullet.rectangle"
        case .goals: "target"
        case .notes: "note.text"
        case .lifeMoments: "calendar.badge.clock"
        }
    }

    var route: AppRoute {
        switch self {
        case .nutrition: .nutrition(.dailySummary)
        case .fasting: .fasting
        case .wellness: .wellness(.bodyMetric(.bodyMass))
        case .behavior: .careLibrary
        case .habits: .habitBoard
        case .routines: .routines(.library)
        case .goals: .goals
        case .notes: .notesLibrary(.library(.init()))
        case .lifeMoments: .lifeMoments(.overview)
        }
    }

    var identifier: String {
        self == .behavior ? "track.module.behavior" : "track.areas.\(rawValue)"
    }
}

enum TrackAreaGroup: String, CaseIterable, Identifiable {
    case body, doing, keeping

    var id: String { rawValue }

    var title: String {
        switch self {
        case .body: String(localized: "Body")
        case .doing: String(localized: "Doing")
        case .keeping: String(localized: "Keeping")
        }
    }

    static func containing(_ area: TrackArea) -> TrackAreaGroup {
        switch area {
        case .nutrition, .fasting, .wellness, .behavior: .body
        case .habits, .routines, .goals: .doing
        case .notes, .lifeMoments: .keeping
        }
    }
}

struct TrackAreaGroupSection: Identifiable, Equatable {
    let group: TrackAreaGroup
    let areas: [TrackArea]
    var id: TrackAreaGroup { group }
}

enum TrackAreaGroups {
    /// The available areas under their headings; a heading with none is left out.
    static func sections(_ areas: [TrackArea]) -> [TrackAreaGroupSection] {
        TrackAreaGroup.allCases.compactMap { group in
            let members = areas.filter { TrackAreaGroup.containing($0) == group }
            return members.isEmpty ? nil : TrackAreaGroupSection(group: group, areas: members)
        }
    }
}

/// One fact per area. A missing entry means nothing to say, so the tile shows
/// its name only.
@MainActor
enum TrackAreaFacts {
    static func habits(activeCount: Int) -> String? {
        activeCount > 0 ? String(localized: "\(activeCount) active") : nil
    }

    static func goals(_ goals: [GoalDefinition]) -> String? {
        let count = goals.filter { $0.effectiveStatus == .active || $0.effectiveStatus == .revised }.count
        return count > 0 ? String(localized: "\(count) active") : nil
    }

    static func row(_ row: TrackTodayRow) -> String? {
        if case let .fact(text) = row.value { return text }
        return nil
    }

    static func nutrition(logs: [NutritionLogEntry], hidesCalories: Bool) -> String? {
        guard logs.isEmpty == false else { return nil }
        if hidesCalories { return String(localized: "\(logs.count) logged today") }
        let calories = logs.reduce(0) { $0 + $1.resolvedMacrosSnapshot.calories }
        // Blank fields are stored as 0, so a zero total is not a known one.
        guard calories > 0 else { return String(localized: "\(logs.count) logged today") }
        return String(localized: "\(calories.formatted(.number.precision(.fractionLength(0)))) kcal")
    }

    static func wellness(weights: [BodyMetricSample]) -> String? {
        guard let latest = weights.max(by: { $0.observedAt < $1.observedAt }),
              let value = try? latest.value(in: latest.displayUnit) else { return nil }
        let unit: UnitMass = latest.displayUnit == .pounds ? .pounds : .kilograms
        let weight = Measurement(value: value, unit: unit).formatted(.measurement(
            width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))
        ))
        return String(localized: "Weight \(weight)")
    }

    static func lifeMoments(_ moments: [LifeMoment], now: Date, calendar: Calendar = .current) -> String? {
        // From the start of today, so a moment dated earlier today still counts.
        let today = calendar.startOfDay(for: now)
        let days = moments.filter { $0.isArchived == false }
            .compactMap { $0.calendarDaysUntilNextOccurrence(from: today) }
            .min()
        guard let days else { return nil }
        switch days {
        case 0: return String(localized: "Next today")
        case 1: return String(localized: "Next tomorrow")
        default: return String(localized: "Next in \(days) days")
        }
    }

    static func notes(lastEdited: Date?, now: Date, calendar: Calendar = .current) -> String? {
        lastEdited.map { String(localized: "Edited \(TrackTodayRows.timeText($0, now: now, calendar: calendar))") }
    }
}
