import XCTest
@testable import LifeBoard

final class EvaMemoryExpiryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private let day: TimeInterval = 86_400

    private func statement(_ text: String) -> EvaMemoryStatement {
        EvaMemoryStatement(section: .preferences, text: text, provenance: .userStated, effectiveFrom: now)
    }

    func testExpiredStatementIsNotSent() {
        var kept = statement("Plans on Sundays")
        kept.setForgetAfter(.ninetyDays, now: now)
        var short = statement("Moving house")
        short.setForgetAfter(.thirtyDays, now: now)
        var store = EvaMemoryStoreV3(statements: [kept, short, statement("No calls before 10")])

        XCTAssertEqual(store.contextPayload(now: now.addingTimeInterval(29 * day)).count, 3)
        let later = now.addingTimeInterval(32 * day)
        XCTAssertEqual(
            Set(store.contextPayload(now: later).map(\.text)), ["Plans on Sundays", "No calls before 10"]
        )

        store.removeExpired(now: later)
        XCTAssertFalse(store.statements.contains { $0.id == short.id })
        XCTAssertEqual(store.statements.count, 2)
    }

    func testEditingKeepsItsId() throws {
        var original = statement("Plans on Sundays")
        original.setForgetAfter(.oneYear, now: now)
        var store = EvaMemoryStoreV3(statements: [original, statement("No calls before 10")])

        store.edit(id: original.id, text: "Plans on Saturdays")

        let edited = try XCTUnwrap(store.statements.first { $0.id == original.id })
        XCTAssertEqual(edited.text, "Plans on Saturdays")
        XCTAssertEqual(edited.effectiveFrom, original.effectiveFrom)
        XCTAssertEqual(edited.expiresAt, original.expiresAt)
        XCTAssertEqual(store.statements.count, 2)

        store.remove(id: original.id)
        XCTAssertEqual(store.statements.map(\.text), ["No calls before 10"])
    }

    /// "30 days" counts from the choice, so an old memory is not lost at once.
    func testForgetAfterCountsFromTheChoiceAndNeverClearsIt() {
        var store = EvaMemoryStoreV3(statements: [statement("Plans on Sundays")])
        let id = store.statements[0].id
        let muchLater = now.addingTimeInterval(200 * day)

        store.setForgetAfter(.thirtyDays, id: id, now: muchLater)
        XCTAssertFalse(store.statements[0].isExpired(at: muchLater))
        XCTAssertEqual(store.statements[0].forgetAfter, .thirtyDays)

        store.setForgetAfter(.never, id: id, now: muchLater)
        XCTAssertNil(store.statements[0].expiresAt)
        XCTAssertNil(store.statements[0].forgetAfter)
    }

    func testSayingItAgainKeepsTheExpiry() {
        var original = statement("Plans on Sundays")
        original.setForgetAfter(.thirtyDays, now: now)
        var store = EvaMemoryStoreV3(statements: [original])

        store.upsert(statement("plans on sundays"))

        XCTAssertEqual(store.statements.count, 1)
        XCTAssertEqual(store.statements[0].expiresAt, original.expiresAt)
    }

    /// The expiry stays on the device, and memories saved before have none.
    func testExpiryIsStoredButNotSent() throws {
        var timed = statement("Moving house")
        timed.setForgetAfter(.thirtyDays, now: now)
        let store = EvaMemoryStoreV3(statements: [timed])

        let restored = try JSONDecoder().decode(EvaMemoryStoreV3.self, from: JSONEncoder().encode(store))
        XCTAssertEqual(restored.statements.first?.expiresAt, timed.expiresAt)
        let sent = String(decoding: try JSONEncoder.evaCloud.encode(store.contextPayload(now: now)), as: UTF8.self)
        XCTAssertFalse(sent.contains("expiresAt"))
        XCTAssertFalse(sent.contains("forgetAfter"))

        let old = #"{"schemaVersion":3,"statements":[{"id":"AB12CD34-2222-3333-4444-555555555555","section":"preferences","text":"Mornings","provenance":"userStated","effectiveFrom":0,"revision":1}]}"#
        let decoded = try JSONDecoder().decode(EvaMemoryStoreV3.self, from: Data(old.utf8))
        XCTAssertNil(decoded.statements.first?.expiresAt)
    }
}
