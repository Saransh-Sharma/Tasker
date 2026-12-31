import LifeBoardDomain
import SwiftUI
import UIKit

enum BacklogContextFilter: String, CaseIterable, Identifiable {
    case all = "All contexts"
    case work = "Work"
    case personal = "Personal"
    case neutral = "Neutral"
    var id: String { rawValue }
}

enum BacklogReadinessFilter: String, CaseIterable, Identifiable {
    case all = "All readiness"
    case ready = "Ready"
    case blocked = "Blocked"
    case estimateMissing = "Estimate missing"
    case hasDeadline = "Has deadline"
    var id: String { rawValue }
}

enum BacklogEnergyFilter: String, CaseIterable, Identifiable {
    case all = "All energy"
    case low = "Low energy"
    case medium = "Medium energy"
    case high = "High energy"
    case missing = "Energy missing"
    var id: String { rawValue }
}

enum BacklogDurationFilter: String, CaseIterable, Identifiable {
    case all = "All durations"
    case quick = "15 minutes or less"
    case short = "30 minutes or less"
    case hour = "60 minutes or less"
    case long = "More than 60 minutes"
    case missing = "Estimate missing"
    var id: String { rawValue }

    /// Display text. `rawValue` stays as the stable identity.
    var title: String {
        switch self {
        case .all: String(localized: "All durations")
        case .quick: String(localized: "15 min or less")
        case .short: String(localized: "30 min or less")
        case .hour: String(localized: "1 hr or less")
        case .long: String(localized: "Over 1 hr")
        case .missing: String(localized: "Estimate missing")
        }
    }
}

enum BacklogProjectFilter: String, CaseIterable, Identifiable {
    case all = "All projects"
    case assigned = "Has project"
    case unassigned = "No project"
    var id: String { rawValue }
}

/// A filter that is narrowing the list. Defaults ("All …") are not filters.
struct BacklogActiveFilter: Equatable, Identifiable {
    enum Kind: String, CaseIterable, Identifiable {
        case context, readiness, energy, duration, project
        var id: String { rawValue }

        var title: String {
            switch self {
            case .context: String(localized: "Context")
            case .readiness: String(localized: "Readiness")
            case .energy: String(localized: "Energy")
            case .duration: String(localized: "Duration")
            case .project: String(localized: "Project")
            }
        }
    }

    let kind: Kind
    let title: String
    var id: Kind { kind }

    static func active(
        context: BacklogContextFilter,
        readiness: BacklogReadinessFilter,
        energy: BacklogEnergyFilter,
        duration: BacklogDurationFilter,
        project: BacklogProjectFilter
    ) -> [BacklogActiveFilter] {
        [
            context == .all ? nil : BacklogActiveFilter(kind: .context, title: context.rawValue),
            readiness == .all ? nil : BacklogActiveFilter(kind: .readiness, title: readiness.rawValue),
            energy == .all ? nil : BacklogActiveFilter(kind: .energy, title: energy.rawValue),
            duration == .all ? nil : BacklogActiveFilter(kind: .duration, title: duration.title),
            project == .all ? nil : BacklogActiveFilter(kind: .project, title: project.rawValue)
        ].compactMap { $0 }
    }
}

/// The Backlog's five filters as one value, so the menu, the chips and the
/// tests all read and change the same thing.
struct BacklogFilters: Equatable {
    struct Choice: Equatable, Identifiable {
        let kind: BacklogActiveFilter.Kind
        /// The filter case's raw value.
        let id: String
        let title: String
    }

    var context: BacklogContextFilter = .all
    var readiness: BacklogReadinessFilter = .all
    var energy: BacklogEnergyFilter = .all
    var duration: BacklogDurationFilter = .all
    var project: BacklogProjectFilter = .all

    var active: [BacklogActiveFilter] {
        BacklogActiveFilter.active(
            context: context, readiness: readiness, energy: energy, duration: duration, project: project
        )
    }

    static func choices(for kind: BacklogActiveFilter.Kind) -> [Choice] {
        switch kind {
        case .context: BacklogContextFilter.allCases.map { Choice(kind: kind, id: $0.rawValue, title: $0.rawValue) }
        case .readiness: BacklogReadinessFilter.allCases.map { Choice(kind: kind, id: $0.rawValue, title: $0.rawValue) }
        case .energy: BacklogEnergyFilter.allCases.map { Choice(kind: kind, id: $0.rawValue, title: $0.rawValue) }
        case .duration: BacklogDurationFilter.allCases.map { Choice(kind: kind, id: $0.rawValue, title: $0.title) }
        case .project: BacklogProjectFilter.allCases.map { Choice(kind: kind, id: $0.rawValue, title: $0.rawValue) }
        }
    }

    func isSelected(_ choice: Choice) -> Bool {
        switch choice.kind {
        case .context: context.rawValue == choice.id
        case .readiness: readiness.rawValue == choice.id
        case .energy: energy.rawValue == choice.id
        case .duration: duration.rawValue == choice.id
        case .project: project.rawValue == choice.id
        }
    }

    mutating func select(_ choice: Choice) {
        switch choice.kind {
        case .context: context = BacklogContextFilter(rawValue: choice.id) ?? context
        case .readiness: readiness = BacklogReadinessFilter(rawValue: choice.id) ?? readiness
        case .energy: energy = BacklogEnergyFilter(rawValue: choice.id) ?? energy
        case .duration: duration = BacklogDurationFilter(rawValue: choice.id) ?? duration
        case .project: project = BacklogProjectFilter(rawValue: choice.id) ?? project
        }
    }

    mutating func clear(_ kind: BacklogActiveFilter.Kind) {
        switch kind {
        case .context: context = .all
        case .readiness: readiness = .all
        case .energy: energy = .all
        case .duration: duration = .all
        case .project: project = .all
        }
    }
}

extension BacklogFilters {
    /// Always project the newest tasks through the current search and chips.
    /// A delayed refresh never carries the filters from when it began.
    func results(in tasks: [PlanningTaskSummary], search: String) -> [PlanningTaskSummary] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen: Set<UUID> = []
        return tasks.filter { task in
            (query.isEmpty || task.title.localizedCaseInsensitiveContains(query))
                && matches(task) && seen.insert(task.id).inserted
        }
    }

    func matches(_ task: PlanningTaskSummary) -> Bool {
        matchesContext(task) && matchesReadiness(task) && matchesEnergy(task) && matchesDuration(task) && matchesProject(task)
    }

    /// The Backlog's own Context action first, then the place set in the task
    /// editor or typed as "@office". The filter read only the first, which
    /// nearly every task leaves neutral, so choosing one sorted nothing.
    static func context(of task: PlanningTaskSummary) -> PlanningContext {
        guard task.metadata.planningContext == .neutral else { return task.metadata.planningContext }
        switch task.locationContext.flatMap({ TaskContext(rawValue: $0.lowercased()) }) {
        case .office, .meeting: return .work
        case .home, .errands, .gym: return .personal
        case .anywhere, .computer, .phone, .outdoor, .commute, nil: return .neutral
        }
    }

    private func matchesContext(_ task: PlanningTaskSummary) -> Bool {
        switch context {
        case .all: true
        case .work: Self.context(of: task) == .work
        case .personal: Self.context(of: task) == .personal
        case .neutral: Self.context(of: task) == .neutral
        }
    }

    private func matchesReadiness(_ task: PlanningTaskSummary) -> Bool {
        switch readiness {
        case .all: true
        case .ready: task.dependenciesReady
        case .blocked: task.dependenciesReady == false
        case .estimateMissing: task.estimatedDuration == nil
        case .hasDeadline: task.dueDate != nil
        }
    }

    private func matchesEnergy(_ task: PlanningTaskSummary) -> Bool {
        switch energy {
        case .all: true
        case .low: task.requiredEnergy.map { $0 <= 2 } ?? false
        case .medium: task.requiredEnergy == 3
        case .high: task.requiredEnergy.map { $0 >= 4 } ?? false
        case .missing: task.requiredEnergy == nil
        }
    }

    private func matchesDuration(_ task: PlanningTaskSummary) -> Bool {
        switch duration {
        case .all: true
        case .quick: task.estimatedDuration.map { $0 <= 15 * 60 } ?? false
        case .short: task.estimatedDuration.map { $0 <= 30 * 60 } ?? false
        case .hour: task.estimatedDuration.map { $0 <= 60 * 60 } ?? false
        case .long: task.estimatedDuration.map { $0 > 60 * 60 } ?? false
        case .missing: task.estimatedDuration == nil
        }
    }

    private func matchesProject(_ task: PlanningTaskSummary) -> Bool {
        switch project {
        case .all: true
        case .assigned: task.projectID != nil
        case .unassigned: task.projectID == nil
        }
    }
}
