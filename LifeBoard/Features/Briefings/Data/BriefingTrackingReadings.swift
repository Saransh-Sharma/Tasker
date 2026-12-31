import Combine
import CoreData
import Foundation
import LifeBoardDomain

extension BriefingSource {
    /// Check entity names on the saving context’s queue. Nothing from
    /// managed objects is retained or sent across that queue.
    static var dataChanges: AnyPublisher<Void, Never> {
        NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)
            .filter { note in
                let keys = [NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey]
                let tracked = Set([
                    "NutritionPreference", "NutritionGoal", "NutritionLogEntry", "JournalDay", "JournalBlock",
                    "HabitDefinition", CoreDataOccurrenceRepository.entityName, "FocusSession", "InternalTimeBlock", "TaskDefinition"
                ])
                return keys.contains { key in
                    let objects = note.userInfo?[key] as? Set<NSManagedObject> ?? []
                    return objects.contains { tracked.contains($0.entity.name ?? "") }
                }
            }
            .map { _ in () }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    func addTracking(to paper: inout BriefingPaper, labels: BriefingLabels, allowsWriting: Bool) async {
        var groups: [BriefingPaper.Group] = []
        for section in BriefingTracking.allCases {
            let choice = section.choice()
            guard choice != .hide, !Task.isCancelled else { continue }
            do {
                let group: BriefingPaper.Group?
                switch section {
                case .habits:
                    let readings = try await habitGroup(labels: labels, pinned: choice == .pin)
                    group = readings.group
                    if readings.partial { paper.unavailable.append(String(localized: "Habit history")) }
                case .writing:
                    guard allowsWriting else { continue }
                    group = try await writingGroup(labels: labels, pinned: choice == .pin, tonight: paper.kind == .night)
                case .energy:
                    group = try await energyGroup(labels: labels, pinned: choice == .pin)
                }
                if let group, section.choice() != .hide { groups.append(group) }
            } catch {
                paper.unavailable.append(section.title)
            }
        }
        let position = paper.groups.firstIndex { [.earlier, .open, .tomorrow].contains($0.id) } ?? paper.groups.endIndex
        paper.groups.insert(contentsOf: groups, at: position)
    }

    private func habitGroup(
        labels: BriefingLabels, pinned: Bool
    ) async throws -> (group: BriefingPaper.Group?, partial: Bool) {
        let day = labels.reference
        let records = try await habitsDue(on: day)
        let due = records.filter { DayHabitTallyReader.tally([$0], on: day, calendar: calendar).due > 0 }
        let title = String(localized: "Habits")
        if due.isEmpty {
            let quiet = BriefingPaper.Group(id: .habits, title: title, fact: String(localized: "No habits due"))
            return (pinned ? quiet : nil, false)
        }
        let readings = try? await streaks.readings(for: due.map(\.habitID), now: day)
        let tally = DayHabitTallyReader.tally(due, on: day, calendar: calendar)
        let fact = String(localized: "\(tally.kept) of \(tally.due) done")
        let rows = due.map { habit -> BriefingPaper.Row in
            let reading = readings?[habit.habitID]
            let dates = reading.map { $0.run.marks(last: 7, endingOn: $0.today) } ?? []
            let marks = dates.map(\.mark)
            let done = marks.count { $0.isShownUp }
            let goal = HabitPeriodGoal(habit.targetConfig)
            let count = BriefingHabit.eligible(marks, goal: goal)
            let streak = reading?.run.current ?? habit.currentStreak
            let subtitle: String
            if goal != nil {
                subtitle = HabitFact.schedule(cadence: habit.cadence, config: habit.targetConfig)
            } else if streak > 1 {
                subtitle = String(localized: "\(streak)-day streak")
            } else if let count {
                subtitle = BriefingHabit.tally(done: done, due: count)
            } else {
                subtitle = habit.state == .completed ? String(localized: "Done") : String(localized: "Open today")
            }
            var details = [HabitFact.schedule(cadence: habit.cadence, config: habit.targetConfig)]
            if let reading {
                details += dates.filter { $0.mark != .notStarted }.map {
                    "\(labels.date(reading.date(of: $0.number))) · \($0.mark.accessibilityText)"
                }
            }
            return .init(
                id: "habit.\(habit.habitID.uuidString)", title: habit.title, subtitle: subtitle, details: details,
                route: .habitDetail(habit.habitID), speech: .init(name: .init(kind: .habit, title: habit.title), fact: subtitle),
                marks: marks
            )
        }
        return (.init(id: .habits, title: title, fact: fact, summary: .init(String(localized: "Habits, \(fact)")), rows: rows),
                readings == nil)
    }

    /// Match JournalInsightService's saved-block rule in the database. No
    /// managed object, block, mood, attachment or text enters the briefing.
    private func writingGroup(
        labels: BriefingLabels, pinned: Bool, tonight: Bool
    ) async throws -> BriefingPaper.Group? {
        guard let end = calendar.date(byAdding: .day, value: 1, to: labels.reference) else { throw Unreadable() }
        let saved: [Date] = try await planning.container.performBackgroundTask { context in
            let query = NSFetchRequest<NSDictionary>(entityName: "JournalDay")
            query.resultType = .dictionaryResultType
            query.propertiesToFetch = ["day"]
            query.predicate = NSPredicate(format: "day < %@ AND blocks.@count > 0", end as NSDate)
            query.sortDescriptors = [NSSortDescriptor(key: "day", ascending: false)]
            query.returnsDistinctResults = true
            query.fetchLimit = 8
            return try context.fetch(query).compactMap { $0["day"] as? Date }
        }
        try Task.checkCancellation()
        return BriefingBuilder.writingGroup(saved: saved, labels: labels, pinned: pinned, tonight: tonight)
    }

    private func energyGroup(labels: BriefingLabels, pinned: Bool) async throws -> BriefingPaper.Group? {
        let nutrition = CoreDataNutritionRepository(container: planning.container)
        guard (try await nutrition.preferences()).caloriesHidden == false else { return nil }
        let day = labels.reference
        guard let end = calendar.date(byAdding: .day, value: 1, to: day) else { throw Unreadable() }
        let entries = try await nutrition.logs(from: day, to: end)
        let goals = try await nutrition.goals()
        let goal = goals.filter { $0.effectiveFrom < end }.max { $0.effectiveFrom < $1.effectiveFrom }
        let health = await HealthCoordinator.shared.metricsReader.currentSnapshot(now: day)
        let energy = health.aggregates[.dietaryEnergy]
        let belongs = energy.map { $0.start >= day && $0.start < end && $0.end <= end } ?? false
        let summary = HealthFirstNutritionSummaryResolver.resolve(
            health: belongs ? health : nil, local: NutritionTotal(entries), localUpdatedAt: entries.map(\.updatedAt).max()
        )
        let hidden = (try await nutrition.preferences()).caloriesHidden
        let target = goal?.targetMacros.value(.calories).flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        return BriefingBuilder.energyGroup(
            summary: summary, target: target, signal: health.statuses[.nutrition]?.signal,
            hidden: hidden, pinned: pinned, labels: labels
        )
    }
}

extension BriefingBuilder {
    static func writingGroup(
        saved: [Date], labels: BriefingLabels, pinned: Bool, tonight: Bool
    ) -> BriefingPaper.Group? {
        let calendar = labels.calendar
        let dates = Set(saved.map { calendar.startOfDay(for: $0) }.filter { $0 <= labels.reference })
        let week = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: labels.reference) }
        let days = week.filter(dates.contains)
        if days.isEmpty, !pinned { return nil }
        let fact: String
        if tonight, days.contains(labels.reference) {
            fact = String(localized: "Wrote today")
        } else if days.isEmpty {
            fact = String(localized: "No entries this week")
        } else {
            fact = days.count == 1 ? String(localized: "1 day written") : String(localized: "\(days.count) days written")
        }
        var detail: [String] = []
        if let latest = dates.max() {
            let prior = calendar.date(byAdding: .day, value: -1, to: labels.reference)
            let name = latest == prior ? String(localized: "Yesterday") : labels.date(latest)
            detail.append(String(localized: "Last entry · \(name)"))
        }
        detail += days.map(labels.date)
        let marks: [HabitDayMarkKind] = week.map { dates.contains($0) ? .done : .notLogged }
        let row = BriefingPaper.Row(
            id: "writing", title: String(localized: "Last 7 days"), details: detail,
            speech: days.isEmpty ? nil : .init(fact), marks: marks
        )
        return .init(
            id: .writing, title: String(localized: "Journal"), fact: fact,
            summary: days.isEmpty ? nil : .init(fact), rows: detail.isEmpty ? [] : [row]
        )
    }

    static func energyGroup(
        summary: NutritionSummaryProjection, target: Double?, signal: HealthSignalState?,
        hidden: Bool, pinned: Bool, labels: BriefingLabels
    ) -> BriefingPaper.Group? {
        guard !hidden, signal != .protectedDataLocked else { return nil }
        let title = String(localized: "Calories")
        let source = summary.source == .appleHealth ? String(localized: "Apple Health") : String(localized: "LifeBoard")
        let partial = summary.partialFields.contains(.calories)
            || (summary.source == .appleHealth && signal != .recorded && signal != .explicitZero)
        func amount(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
        guard let value = summary.calories, value.isFinite, value >= 0 else {
            if let target {
                return .init(id: .energy, title: title, fact: String(localized: "\(amount(target)) kcal target"))
            }
            return pinned ? .init(id: .energy, title: title, fact: String(localized: "No energy logged")) : nil
        }
        var details: [String] = []
        var fact = partial ? String(localized: "Partial") : ""
        var text = String(localized: "\(amount(value)) kcal")
        var progress: Double?
        if let target {
            details.append(String(localized: "Target · \(amount(target)) kcal"))
            if !partial {
                text = String(localized: "\(amount(value)) of \(amount(target)) kcal")
                progress = min(1, max(0, value / target))
                if value < target { fact = String(localized: "\(amount(target - value)) kcal left") }
            }
        }
        if let updated = summary.updatedAt { details.append(String(localized: "Updated \(labels.time(updated))")) }
        let row = BriefingPaper.Row(
            id: "energy", title: text, trailing: source, details: details, route: .nutrition(.dailySummary),
            speech: partial ? nil : .init(text), progress: progress
        )
        return .init(id: .energy, title: title, fact: fact, summary: partial ? nil : .init(text), rows: [row])
    }
}
