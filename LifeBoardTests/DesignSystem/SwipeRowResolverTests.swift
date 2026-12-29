import LifeBoardUI
import SwiftUI
import XCTest

final class SwipeRowResolverTests: XCTestCase {
    private func resolver(
        _ direction: LayoutDirection = .leftToRight,
        hasLeading: Bool = true,
        trailing: Int = 2
    ) -> SwipeRowResolver {
        SwipeRowResolver(
            rowWidth: 300,
            containerMaxX: 400,
            layoutDirection: direction,
            hasLeading: hasLeading,
            trailingCount: trailing
        )
    }

    private func released(_ resolver: SwipeRowResolver, dx: CGFloat, dy: CGFloat = 0, startX: CGFloat = 200) -> SwipeRowOutcome {
        resolver.outcome(translation: CGSize(width: dx, height: dy), startX: startX, isReleased: true)
    }

    func testVerticalDragNeverCommits() {
        for dx in [CGFloat(-140), 140] {
            XCTAssertEqual(released(resolver(), dx: dx, dy: 300), .none)
            XCTAssertEqual(released(resolver(), dx: dx, dy: 71), .none, "Just under twice as wide as tall")
            XCTAssertEqual(released(resolver(), dx: dx, dy: 70), dx > 0 ? .commitLeading : .commitTrailing(0))
        }
        XCTAssertFalse(resolver().engages(translation: CGSize(width: 11, height: 0), startX: 200))
        XCTAssertTrue(resolver().engages(translation: CGSize(width: 12, height: 6), startX: 200))
    }

    func testReleasePastThirtyPercentCommits() {
        XCTAssertEqual(released(resolver(), dx: 89), .revealing(.leading))
        XCTAssertEqual(released(resolver(), dx: 90), .commitLeading)
        XCTAssertEqual(released(resolver(), dx: -89), .revealing(.trailing))
        XCTAssertEqual(released(resolver(), dx: -91), .commitTrailing(0))
        XCTAssertEqual(released(resolver(), dx: -181), .commitTrailing(1))
        XCTAssertEqual(released(resolver(trailing: 1), dx: -181), .commitTrailing(0))
    }

    func testHoldingPastThirtyPercentOnlyArms() {
        let resolver = resolver()
        XCTAssertEqual(
            resolver.outcome(translation: CGSize(width: 120, height: 0), startX: 200, isReleased: false),
            .armedLeading
        )
        XCTAssertEqual(
            resolver.outcome(translation: CGSize(width: -120, height: 0), startX: 200, isReleased: false),
            .armedTrailing(0)
        )
    }

    func testSideWithoutActionsDoesNothing() {
        XCTAssertEqual(released(resolver(hasLeading: false), dx: 200), .none)
        XCTAssertEqual(released(resolver(trailing: 0), dx: -200), .none)
        XCTAssertEqual(resolver(hasLeading: false).contentOffset(for: 200), 0)
    }

    func testEdgeStartIsLeftToTheSystem() {
        XCTAssertEqual(released(resolver(), dx: 200, startX: 19), .none)
        XCTAssertEqual(released(resolver(), dx: 200, startX: 20), .commitLeading)
        // The back-swipe starts from the right in right-to-left layouts.
        XCTAssertEqual(released(resolver(.rightToLeft), dx: -200, startX: 381), .none)
        XCTAssertEqual(released(resolver(.rightToLeft), dx: -200, startX: 380), .commitLeading)
    }

    func testRightToLeftMirrors() {
        XCTAssertEqual(released(resolver(.rightToLeft), dx: -100), .commitLeading)
        XCTAssertEqual(released(resolver(.rightToLeft), dx: 100), .commitTrailing(0))
        XCTAssertEqual(released(resolver(.rightToLeft), dx: 200), .commitTrailing(1))
    }

    func testUnmeasuredRowDoesNothing() {
        let unmeasured = SwipeRowResolver(rowWidth: 0, hasLeading: true, trailingCount: 1)
        XCTAssertEqual(released(unmeasured, dx: 200), .none)
    }
}
