import LifeBoardDomain
import LifeBoardUI
import XCTest
@testable import LifeBoard

final class HomeSectionFoldTests: XCTestCase {
    func testFoldStatePersists() throws {
        let suite = "HomeSectionFoldTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        for fold in HomeFold.allCases {
            XCTAssertTrue(fold.state(in: defaults).isExpanded, "Open the first time")
        }
        var steady = HomeFold.keepSteady.state(in: defaults)
        steady.toggle()
        XCTAssertFalse(HomeFold.keepSteady.state(in: defaults).isExpanded)
        XCTAssertTrue(HomeFold.suggestions.state(in: defaults).isExpanded, "Each section remembers its own")
    }

    func testEmptyModulesBecomeRows() {
        let care = placement(.care), routines = placement(.routines), snapshot = placement(.lifeSnapshot)
        var plan = HomeDashboardRenderPlan.empty
        plan.keepSteady = [care, routines, snapshot]
        for (item, kind) in [(care, DashboardWidgetKind.care), (routines, .routines), (snapshot, .lifeSnapshot)] {
            plan.resolvedKinds[item.id] = kind
            plan.effectivePresets[item.id] = .standard
        }

        let split = HomeModuleSplit.make(plan.keepSteady, in: plan) { _, kind, _ in
            switch kind {
            case .care: .shortcut
            case .routines: .hidden
            default: .content
            }
        }
        XCTAssertEqual(split.rows, [care, routines], "Pinned or not, an empty module keeps its row")
        XCTAssertEqual(split.cards, [snapshot])
    }

    private func placement(_ kind: DashboardWidgetKind) -> DashboardWidgetPlacementValue {
        .init(id: UUID(), widgetKind: kind.rawValue, semanticSize: .standard, ordinal: 0)
    }
}
