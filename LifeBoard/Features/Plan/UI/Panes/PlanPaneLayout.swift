import CoreGraphics
import Foundation

/// What Plan shows beside the day or the week when the window has room.
enum PlanSidePane: Equatable {
    case unscheduled
    case task(UUID)
    case backlog

    static func resolve(lens: PlanLens, fits: Bool, selectedTaskID: UUID?) -> PlanSidePane? {
        guard fits else { return nil }
        switch lens {
        case .day: return selectedTaskID.map(PlanSidePane.task) ?? .unscheduled
        case .week: return .backlog
        case .inbox, .backlog: return nil
        }
    }
}

enum PlanPaneLayout {
    static let sideWidth: CGFloat = 320
    static let spacing: CGFloat = 16
    /// The day or week never gets narrower than this to make room for a pane.
    static let minimumMainWidth: CGFloat = 480

    /// - Parameter contentWidth: Plan's own width inside its margins, so Split
    ///   View and a small Mac window are judged by the room they really have.
    static func sidePaneFits(contentWidth: CGFloat, isRegular: Bool, isAccessibilitySize: Bool) -> Bool {
        isRegular && isAccessibilitySize == false
            && contentWidth >= minimumMainWidth + spacing + sideWidth
    }

    /// What ⇧⌘M moves: the task on screen beside the day, else the row the
    /// keyboard is on, else the rows checked in Backlog.
    static func moveTargets(
        lens: PlanLens,
        sidePane: PlanSidePane?,
        focusedTaskID: UUID?,
        selectedTaskIDs: Set<UUID>
    ) -> [UUID] {
        switch lens {
        case .day:
            if case .task(let id) = sidePane { return [id] }
            return focusedTaskID.map { [$0] } ?? []
        case .week: return focusedTaskID.map { [$0] } ?? []
        case .backlog: return Array(selectedTaskIDs)
        case .inbox: return []
        }
    }

    /// Days in a row of the board beside the backlog. Seven across would leave
    /// each under 100 points, and a scrolling board hides the day to drop on.
    static let boardColumns = 4

    static func boardRows<Day>(_ days: [Day]) -> [[Day]] {
        stride(from: 0, to: days.count, by: boardColumns).map {
            Array(days[$0..<min($0 + boardColumns, days.count)])
        }
    }
}
