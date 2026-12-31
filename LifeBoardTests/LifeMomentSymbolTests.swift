import UIKit
import XCTest
@testable import LifeBoard

final class LifeMomentSymbolTests: XCTestCase {
    /// Names already drawn elsewhere in the app.
    private let known: Set<String> = [
        "hourglass", "heart", "flag", "calendar", "calendar.badge.clock", "arrow.triangle.2.circlepath"
    ]

    func testEveryMomentKindHasARealSymbolOfItsOwn() {
        let names = LifeMomentKind.allCases.map(\.symbolName)
        for name in names {
            XCTAssertTrue(known.contains(name), name)
            XCTAssertNotNil(UIImage(systemName: name), name)
        }
        XCTAssertEqual(Set(names).count, names.count)
    }
}
