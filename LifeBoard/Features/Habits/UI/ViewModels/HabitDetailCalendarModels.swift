import Foundation
import LifeBoardDomain

public enum HabitDetailDayCellState: Equatable {
    case empty
    case success
    case skipped
    case lapsed
    case notScheduled
    case future
}

extension HabitDetailDayCellState {
    /// The stored day behind the cell.
    var logged: HabitDayState {
        switch self {
        case .success: .success
        case .skipped: .skipped
        case .lapsed: .failure
        case .empty, .notScheduled: .none
        case .future: .future
        }
    }
}

public struct HabitDetailDayCell: Identifiable, Equatable {
    public let date: Date
    public let state: HabitDetailDayCellState
    public let isToday: Bool
    public let isInteractive: Bool

    public var id: Date { date }

    public var dayNumber: String {
        String(Calendar.current.component(.day, from: date))
    }
}

public struct HabitDetailCalendarWeek: Identifiable, Equatable {
    public let startDate: Date
    public let monthLabel: String?
    public let cells: [HabitDetailDayCell]

    public var id: Date { startDate }
}

public struct HabitDetailCalendarCellViewState: Identifiable, Equatable {
    public let cell: HabitDetailDayCell
    public let streakDepth: Int?
    let mark: HabitDayMarkKind
    let line: HabitDayLine
    public let dayNumber: String
    public let accessibilityLabel: String
    public let accessibilityValue: String
    public let accessibilityHint: String
    public let accessibilityIdentifier: String

    public var id: Date { cell.id }
}

public struct HabitDetailCalendarWeekViewState: Identifiable, Equatable {
    public let startDate: Date
    public let monthLabel: String?
    public let cells: [HabitDetailCalendarCellViewState]

    public var id: Date { startDate }
}

public struct HabitDetailCalendarViewState: Equatable {
    public let helperText: String
    public let weeks: [HabitDetailCalendarWeekViewState]
    public let summaryMetrics: HabitDetailCalendarSummaryMetrics
}

public struct HabitDetailCalendarSummaryMetrics: Equatable {
    public let currentStreak: Int
    public let bestStreak: Int
    public let totalCount: Int
    public let scheduledElapsedCount: Int
    public let completionRate: Double

    public var currentStreakDisplay: String {
        "\(currentStreak)"
    }

    public var bestStreakDisplay: String {
        "\(bestStreak)"
    }

    public var totalCountDisplay: String {
        "\(totalCount)"
    }

    public var completionRateDisplay: String {
        guard scheduledElapsedCount > 0 else { return "0%" }
        return "\(Int((completionRate * 100).rounded()))%"
    }
}

enum HabitDetailDayMutationRequest: Equatable {
    case resolve(HabitOccurrenceAction)
    case reset
}

public enum HabitDetailMutationFeedbackHaptic: Equatable, Sendable {
    case selection
    case success
    case warning
}

public struct HabitDetailMutationFeedback: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let message: String
    public let haptic: HabitDetailMutationFeedbackHaptic

    public init(
        id: UUID = UUID(),
        message: String,
        haptic: HabitDetailMutationFeedbackHaptic
    ) {
        self.id = id
        self.message = message
        self.haptic = haptic
    }
}
