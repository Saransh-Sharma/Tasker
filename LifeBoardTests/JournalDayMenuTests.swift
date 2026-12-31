import XCTest
@testable import LifeBoard

final class JournalDayMenuTests: XCTestCase {
    func testMenuOrder() {
        XCTAssertEqual(
            items(.included, evaCanRead: true),
            [.edit, .addPhoto, .addRecording, .keepFromEva, .star, .askEva, .delete]
        )
    }

    func testAClosedJournalHasOneRowAboutAccess() {
        XCTAssertEqual(
            items(.included, evaCanRead: false),
            [.edit, .addPhoto, .addRecording, .evaCannotRead, .hideFromSummaries, .star, .delete]
        )
        for exclusion in JournalAIExclusion.allCases {
            for canRead in [true, false] {
                let rows = items(exclusion, evaCanRead: canRead).filter { [.keepFromEva, .evaCannotRead].contains($0) }
                XCTAssertEqual(rows, [canRead ? .keepFromEva : .evaCannotRead])
            }
        }
    }

    func testAskEvaIsNotOfferedOnAKeptDay() {
        XCTAssertEqual(
            items(.excludedFromAI, evaCanRead: true),
            [.edit, .addPhoto, .addRecording, .keepFromEva, .hideFromSummaries, .star, .delete]
        )
    }

    func testTheReceiptNamesTheChange() {
        XCTAssertEqual(JournalDayMenu.receipt(from: .included, to: .excludedFromAI), "Kept from Eva")
        XCTAssertEqual(JournalDayMenu.receipt(from: .excludedFromAI, to: .included), "Visible to Eva")
        XCTAssertEqual(
            JournalDayMenu.receipt(from: .excludedFromAIAndReflection, to: .excludedFromAI), "Shown in summaries"
        )
    }

    private func items(_ exclusion: JournalAIExclusion, evaCanRead: Bool) -> [JournalDayMenu.Item] {
        JournalDayMenu.items(exclusion: exclusion, evaCanRead: evaCanRead, canSetExclusion: true, canAskEva: true)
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
