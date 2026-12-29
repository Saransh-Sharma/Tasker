import XCTest
@testable import LifeBoard

@MainActor
final class EvaReturnTests: XCTestCase {
    private var flagBefore = true

    override func setUp() async throws {
        flagBefore = V2FeatureFlags.evaContextSheetV1Enabled
        V2FeatureFlags.evaContextSheetV1Enabled = true
    }

    override func tearDown() async throws {
        V2FeatureFlags.evaContextSheetV1Enabled = flagBefore
    }

    private func makeRouter() -> AppRouter {
        AppRouter(defaults: UserDefaults(suiteName: "EvaReturnTests.\(UUID().uuidString)")!)
    }

    func testLeavingEvaRestoresOrigin() {
        let router = makeRouter()
        router.select(.track)
        router.setPath([.habitBoard], for: .track)

        router.openEva()
        XCTAssertNotNil(router.evaSheetRequest)
        XCTAssertEqual(router.evaOrigin, .track, "The back control names the screen underneath")

        router.closeEva()
        XCTAssertNil(router.evaSheetRequest)
        XCTAssertEqual(router.selectedDestination, .track)
        XCTAssertEqual(router.path(for: .track), [.habitBoard], "Same depth, so the same scroll position")
    }

    func testARecordOpensOnTheScreenUnderEva() {
        let router = makeRouter()
        router.select(.plan)
        router.openEva()
        let task = UUID()

        router.pushFromEva(.taskDetail(task))

        XCTAssertNil(router.evaSheetRequest, "The sheet would cover the record")
        XCTAssertEqual(router.selectedDestination, .plan)
        XCTAssertEqual(router.path(for: .plan).last, .taskDetail(task))
    }

    func testEvaRootStaysInPlace() {
        let router = makeRouter()
        router.select(.eva)
        router.openEva()
        XCTAssertNil(router.evaSheetRequest)
        XCTAssertEqual(router.selectedDestination, .eva)
    }
}
