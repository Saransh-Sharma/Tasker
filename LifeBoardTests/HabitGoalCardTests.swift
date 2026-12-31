import XCTest
@testable import LifeBoard

/// Habit cards saved in a chat before goals were kept still open.
final class HabitGoalCardTests: XCTestCase {
    func testSavedCardsDecodeWithAndWithoutAGoal() throws {
        let card = EvaDayHabitCard(
            habitID: UUID(), title: "Run", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaName: "Health",
            projectName: nil, iconSymbolName: "figure.run", accentHex: nil, cadence: .daily(), cadenceLabel: "Every day",
            dueAt: nil, dueLabel: nil, currentStreak: 0, bestStreak: 0, riskState: .stable, last14Days: [],
            statusChips: [], actions: [.done], targetConfig: HabitTargetConfig(target: .quota(count: 3, period: .week))
        )
        let data = try JSONEncoder().encode(card)
        XCTAssertEqual(try JSONDecoder().decode(EvaDayHabitCard.self, from: data), card)

        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["targetConfig"] = nil
        let decoded = try JSONDecoder().decode(EvaDayHabitCard.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(decoded.habitID, card.habitID)
        XCTAssertNil(decoded.targetConfig)
    }
}
