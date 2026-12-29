import XCTest
@testable import LifeBoard

final class JournalDayMenuTests: XCTestCase {
    private let named: [JournalDayMenu.Item] = [.edit, .addPhoto, .addRecording, .keepFromEva, .delete]

    func testMenuOrder() {
        for exclusion in JournalAIExclusion.allCases {
            let items = JournalDayMenu.items(exclusion: exclusion, canSetExclusion: true, canAskEva: true)
            XCTAssertEqual(items.filter(named.contains), named)
            XCTAssertEqual(Array(items.prefix(4)), Array(named.prefix(4)))
            XCTAssertEqual(items.last, .delete)
            XCTAssertTrue(items.contains(.star))
        }
    }

    func testAskEvaIsNotOfferedOnAKeptDay() {
        let kept = JournalDayMenu.items(exclusion: .excludedFromAI, canSetExclusion: true, canAskEva: true)
        XCTAssertFalse(kept.contains(.askEva))
        XCTAssertTrue(kept.contains(.hideFromSummaries))

        let open = JournalDayMenu.items(exclusion: .included, canSetExclusion: true, canAskEva: true)
        XCTAssertTrue(open.contains(.askEva))
        XCTAssertFalse(open.contains(.hideFromSummaries))
    }

    func testKeepFromEvaTurnsOnAndOff() {
        XCTAssertEqual(JournalDayMenu.keepingFromEva(true), .excludedFromAI)
        XCTAssertEqual(JournalDayMenu.keepingFromEva(false), .included)
        XCTAssertEqual(JournalDayMenu.hidingFromSummaries(true), .excludedFromAIAndReflection)
        XCTAssertEqual(JournalDayMenu.hidingFromSummaries(false), .excludedFromAI)
    }

    func testTheLensBarFadesOnlyWhereThereIsMore() {
        XCTAssertEqual(
            JournalLensBarFade(offset: 0, visibleWidth: 300, contentWidth: 380), .init(leading: false, trailing: true)
        )
        XCTAssertEqual(
            JournalLensBarFade(offset: 80, visibleWidth: 300, contentWidth: 380), .init(leading: true, trailing: false)
        )
    }
}
