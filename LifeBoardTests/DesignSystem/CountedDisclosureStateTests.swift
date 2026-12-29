import LifeBoardUI
import XCTest

final class CountedDisclosureStateTests: XCTestCase {
    private let suiteName = "CountedDisclosureStateTests"

    private func makeDefaults() throws -> UserDefaults {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    override func tearDown() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testStatePersistsPerKey() throws {
        let defaults = try makeDefaults()
        var suggestions = CountedDisclosureState(key: "suggestions", isExpandedByDefault: false, defaults: defaults)
        suggestions.toggle()
        XCTAssertTrue(suggestions.isExpanded)

        XCTAssertTrue(
            CountedDisclosureState(key: "suggestions", isExpandedByDefault: false, defaults: defaults).isExpanded
        )
        XCTAssertFalse(
            CountedDisclosureState(key: "later", isExpandedByDefault: false, defaults: defaults).isExpanded
        )
    }

    func testDetailReplacesTheCountForEyesAndEars() {
        let counted = CountedDisclosureLabel(title: "Suggestions", count: 2)
        XCTAssertEqual(counted.visible, "Suggestions · 2")
        XCTAssertEqual(counted.spoken, "Suggestions, 2")
        let detailed = CountedDisclosureLabel(title: "Keep steady", count: 4, detail: "2 of 4")
        XCTAssertEqual(detailed.visible, "Keep steady · 2 of 4")
        XCTAssertEqual(detailed.spoken, "Keep steady, 2 of 4")
    }

    func testDefaultAppliesOnce() throws {
        let defaults = try makeDefaults()
        var state = CountedDisclosureState(key: "suggestions", isExpandedByDefault: true, defaults: defaults)
        XCTAssertTrue(state.isExpanded)
        XCTAssertNil(defaults.object(forKey: "suggestions"), "A default is not a choice")
        state.toggle()

        // The stored choice wins over the default from now on.
        XCTAssertFalse(
            CountedDisclosureState(key: "suggestions", isExpandedByDefault: true, defaults: defaults).isExpanded
        )
    }
}
