import Foundation

/// Everything Track holds, one tile each on the Areas lens.
enum TrackArea: String, CaseIterable, Identifiable {
    case water, nutrition, fasting, sleep, mood, wellness, behavior, health
    case habits, habitSettings, routines, goals
    case notes, lifeMoments, starterPacks

    var id: String { rawValue }

    var title: String {
        switch self {
        case .water: String(localized: "Water")
        case .nutrition: String(localized: "Nutrition")
        case .fasting: String(localized: "Fasting")
        case .sleep: String(localized: "Sleep")
        case .mood: String(localized: "Mood")
        // Named for what it opens.
        case .wellness: String(localized: "Weight")
        case .behavior: String(localized: "Trackers & medication")
        case .health: String(localized: "Apple Health")
        case .habits: String(localized: "Habits")
        case .habitSettings: String(localized: "Habit settings")
        case .routines: String(localized: "Routines")
        case .goals: String(localized: "Goals")
        case .notes: String(localized: "Notes")
        case .lifeMoments: String(localized: "Life moments")
        case .starterPacks: String(localized: "Starter packs")
        }
    }

    var symbol: String {
        switch self {
        case .water: "drop.fill"
        case .nutrition: "fork.knife"
        case .fasting: "timer"
        case .sleep: "moon.zzz"
        case .mood: "face.smiling"
        case .wellness: "heart.text.square"
        case .behavior: "square.grid.3x3"
        case .health: "heart.text.clipboard"
        case .habits: "repeat.circle"
        case .habitSettings: "shield.lefthalf.filled"
        case .routines: "list.bullet.rectangle"
        case .goals: "target"
        case .notes: "note.text"
        case .lifeMoments: "calendar.badge.clock"
        case .starterPacks: "shippingbox"
        }
    }

    /// Nil for an area that opens as a sheet, or as Sleep does, by feature.
    var route: AppRoute? {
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
        case .health: .health
        case .water, .sleep, .mood, .habitSettings, .starterPacks: nil
        }
    }

    var identifier: String {
        switch self {
        // The names these had before they were tiles.
        case .behavior: "track.module.behavior"
        case .water: "track.hydration"
        case .habits: "track.habits"
        case .habitSettings: "track.habits.resilience"
        default: "track.areas.\(rawValue)"
        }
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
        case .water, .nutrition, .fasting, .sleep, .mood, .wellness, .behavior, .health: .body
        case .habits, .habitSettings, .routines, .goals: .doing
        case .notes, .lifeMoments, .starterPacks: .keeping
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
    /// "Best streak · 14 days" for the longest one running, else a count.
    /// "All paused" when no habit asks for anything.
    static func habits(activeCount: Int, pausedCount: Int = 0, bestCurrentStreak: Int = 0) -> String? {
        if activeCount == 0, pausedCount > 0 { return String(localized: "All paused") }
        if bestCurrentStreak > 0 {
            return String(localized: "Best streak · \(TrackSectionCopy.dayCount(bestCurrentStreak))")
        }
        return activeCount > 0 ? String(localized: "\(activeCount) active") : nil
    }

    /// "Read 12 books · 5 of 12" for the goal worked on last, else a count.
    static func goals(_ goals: [GoalDefinition], progress: [GoalProgressSnapshot] = []) -> String? {
        let measured = goals.filter { $0.effectiveStatus == .active || $0.effectiveStatus == .revised }
            .sorted { $0.updatedAt > $1.updatedAt }
            .lazy.compactMap { goal in
                GoalFact.amount(goal, progress: progress.first { $0.goalID == goal.id }).map { "\(goal.title) · \($0)" }
            }.first
        if let measured { return measured }
        let count = goals.filter { $0.effectiveStatus == .active || $0.effectiveStatus == .revised }.count
        return count > 0 ? String(localized: "\(count) active") : nil
    }

    /// What was set there: "2 paused", else "3 days off set", else nothing.
    static func habitSettings(paused: Int, daysOff: Int) -> String? {
        if paused > 0 { return String(localized: "\(paused) paused") }
        guard daysOff > 0 else { return nil }
        return daysOff == 1 ? String(localized: "1 day off set") : String(localized: "\(daysOff) days off set")
    }

    /// "Caffeine · 2 cups today" for the last one logged today, else a count.
    /// A sensitive tracker is never named here.
    static func trackers(_ trackers: [TrackerDefinitionValue], entries: [TrackerEntryValue], now: Date) -> String? {
        let active = trackers.filter { $0.isArchived == false }
        let named = active.filter { $0.privacyClass != .sensitive }
        let latest = entries.sorted { $0.timestamp > $1.timestamp }.lazy.compactMap { entry in
            named.first { $0.id == entry.trackerID }.flatMap { tracker in
                TrackerDay.fact(for: tracker, in: entries, now: now).map { "\(tracker.title) · \($0)" }
            }
        }.first
        if let latest { return latest }
        guard active.isEmpty == false else { return nil }
        return active.count == 1 ? String(localized: "1 tracker") : String(localized: "\(active.count) trackers")
    }

    static func starterPacks(installed count: Int) -> String? {
        count > 0 ? String(localized: "\(count) added") : nil
    }

    static func row(_ row: TrackTodayRow) -> String? {
        if case let .fact(text) = row.value { return text }
        return nil
    }

    /// "943 kcal · of 2,150". A partial sum is not held against the target.
    static func nutrition(logs: [NutritionLogEntry], target: Double? = nil, hidesCalories: Bool) -> String? {
        guard logs.isEmpty == false else { return nil }
        if hidesCalories { return String(localized: "\(logs.count) logged today") }
        let total = NutritionTotal(logs)
        // Blank fields used to be stored as 0, so a zero total is not a known one.
        guard let calories = total.value(.calories), calories > 0, let energy = total.energyText else {
            return String(localized: "\(logs.count) logged today")
        }
        guard let target, target > 0, total.partialFields.contains(.calories) == false else { return energy }
        return String(localized: "\(energy) · of \(target.formatted(.number.precision(.fractionLength(0))))")
    }

    /// "71.2 kg · Today".
    static func wellness(weights: [BodyMetricSample], now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let latest = weights.max(by: { $0.observedAt < $1.observedAt }),
              let value = try? latest.value(in: latest.displayUnit) else { return nil }
        let unit: UnitMass = latest.displayUnit == .pounds ? .pounds : .kilograms
        let weight = Measurement(value: value, unit: unit).formatted(.measurement(
            width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))
        ))
        return "\(weight) · \(day(latest.observedAt, now: now, calendar: calendar))"
    }

    private static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
        ).day ?? 0
        switch days {
        case 0: return String(localized: "Today")
        case 1: return String(localized: "Yesterday")
        default: return date.formatted(.dateTime.month(.abbreviated).day())
        }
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
