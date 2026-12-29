import XCTest
@testable import LifeBoard

final class TrackPinnedReceiptsTests: XCTestCase {
    func testTheNewestReceiptIsTheOneShown() {
        let water = UUID()
        let old: [TrackPinnedReceipts.Kind: UUID] = [.hydration: water]
        let new: [TrackPinnedReceipts.Kind: UUID] = [.hydration: water, .finish: UUID()]
        XCTAssertEqual(TrackPinnedReceipts.newest(old: old, new: new), .finish)
        XCTAssertEqual(TrackPinnedReceipts.shown(live: new, latest: .finish), .finish)
        XCTAssertEqual(TrackPinnedReceipts.shown(live: old, latest: .finish), .hydration)
        XCTAssertNil(TrackPinnedReceipts.shown(live: [:], latest: .finish))
        XCTAssertNil(TrackPinnedReceipts.newest(old: new, new: old))
    }
}
