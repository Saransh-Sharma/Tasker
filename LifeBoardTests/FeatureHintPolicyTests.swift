import XCTest
@testable import LifeBoard

@MainActor
final class FeatureHintPolicyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    func testDismissalsAreSingleUseAndUndoKeepsSpacing() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let gate = FeatureHintPolicy(defaults: store)
        let ticket = try XCTUnwrap(gate.show("calendar", now: start))
        XCTAssertTrue(gate.dismiss(ticket))
        XCTAssertFalse(gate.dismiss(ticket))
        XCTAssertTrue(gate.undo(ticket))
        XCTAssertFalse(gate.undo(ticket))
        XCTAssertNil(gate.show("focus", now: start + 5 * day))
        let relaunched = FeatureHintPolicy(defaults: store)
        XCTAssertNil(relaunched.show("calendar", now: start + 4 * day))
        XCTAssertNil(relaunched.show("focus", now: start + 3 * day - 1))
        XCTAssertNotNil(relaunched.show("focus", now: start + 3 * day))
    }

    func testThirdDismissalRetiresOnlyThatFeature() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        for offset in [0.0, 14, 44] {
            let gate = FeatureHintPolicy(defaults: store)
            let now = start + offset * day
            if offset > 0 { XCTAssertNil(gate.show("calendar", now: now - 1)) }
            XCTAssertTrue(gate.dismiss(try XCTUnwrap(gate.show("calendar", now: now))))
        }
        let gate = FeatureHintPolicy(defaults: store)
        XCTAssertNil(gate.show("calendar", now: start + 500 * day))
        XCTAssertNotNil(gate.show("notifications", now: start + 500 * day))
    }

    func testOneWindowCannotResetAnotherWindow() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let gate = FeatureHintPolicy(defaults: store)
        gate.enter("a", now: start)
        gate.enter("b", now: start)
        XCTAssertNotNil(gate.show("calendar", now: start))
        gate.leave("a", now: start)
        gate.enter("a", now: start + 4 * day)
        XCTAssertNil(gate.show("focus", now: start + 4 * day))
        gate.leave("a", now: start + 4 * day)
        gate.leave("b", now: start + 4 * day)
        gate.enter("a", now: start + 4 * day + 1800)
        XCTAssertNotNil(gate.show("focus", now: start + 4 * day + 1800))
    }
}
