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
    enum Kind: String, CaseIterable {
        case context, readiness, energy, duration, project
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
