import Foundation
import LifeBoardDomain

public enum AddHabitKind: String, CaseIterable, Identifiable, Sendable {
    case positive
    case negative

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .positive: return String(localized: "Build")
        case .negative: return String(localized: "Quit")
        }
    }

    var iconSupportKey: String {
        switch self {
        case .positive: return "positive"
        case .negative: return "negative"
        }
    }
}

public enum AddHabitTrackingMode: String, CaseIterable, Identifiable {
    case dailyCheckIn
    case lapseOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dailyCheckIn: return String(localized: "Daily check-in")
        case .lapseOnly: return String(localized: "Log slips only")
        }
    }
}

public struct AddHabitPrefillTemplate: Equatable {
    public let title: String
    public let notes: String?
    public let lifeAreaID: UUID?
    public let projectID: UUID?
    public let kind: AddHabitKind
    public let trackingMode: AddHabitTrackingMode
    public let cadence: HabitCadenceDraft
    public let iconSymbolName: String?
    public let reminderWindowStart: String?
    public let reminderWindowEnd: String?
    /// A colour seed; `nil` keeps whatever the form has (or draws one).
    public let colorHex: String?
    /// The real target ("8 glasses", "20 min"); `nil` falls back to the
    /// kind's default, a check-in for build habits and avoidance for quit ones.
    public let target: HabitTarget?
    /// "3 a week", beside the day's own target. `nil` counts single days.
    public let timesAWeek: Int?

    public init(
        title: String,
        notes: String? = nil,
        lifeAreaID: UUID? = nil,
        projectID: UUID? = nil,
        kind: AddHabitKind = .positive,
        trackingMode: AddHabitTrackingMode = .dailyCheckIn,
        cadence: HabitCadenceDraft = .daily(),
        iconSymbolName: String? = nil,
        reminderWindowStart: String? = nil,
        reminderWindowEnd: String? = nil,
        colorHex: String? = nil,
        target: HabitTarget? = nil,
        timesAWeek: Int? = nil
    ) {
        self.title = title
        self.notes = notes
        self.lifeAreaID = lifeAreaID
        self.projectID = projectID
        self.kind = kind
        self.trackingMode = trackingMode
        self.cadence = cadence
        self.colorHex = colorHex
        self.target = target
        self.timesAWeek = timesAWeek
        self.iconSymbolName = iconSymbolName
        self.reminderWindowStart = reminderWindowStart
        self.reminderWindowEnd = reminderWindowEnd
    }
}
