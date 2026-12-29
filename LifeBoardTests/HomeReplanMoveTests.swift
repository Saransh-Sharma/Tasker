import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HomeReplanMoveTests: XCTestCase {
    private var store: MoveTestStore!

    override func setUpWithError() throws { store = try MoveTestStore() }

    func testHomeReplanKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: -1, due: store.day(5), start: store.time(9, on: -1))
        let start = store.time(15, on: 1)
        _ = try await store.run(HomeReplanCommands.place(try await store.definition(id), at: start, duration: 45 * 60))
        let placed = try await store.stored(id)
        XCTAssertEqual(placed.state.dueDate, store.day(5))
        XCTAssertEqual(placed.state.scheduledStartAt, start)
        XCTAssertEqual(placed.state.scheduledEndAt, start.addingTimeInterval(45 * 60))
        XCTAssertEqual(placed.planning.planningDay?.startDate(), store.day(1), "The plan used to stay on the old day")
    }

    func testHomeReplanMovesAnArrivedDeadline() async throws {
        let id = try await store.makeTask(planned: -1, due: store.day(-1))
        let start = store.time(15, on: 1)
        _ = try await store.run(HomeReplanCommands.place(try await store.definition(id), at: start, duration: 30 * 60))
        let placed = try await store.stored(id)
        XCTAssertEqual(placed.state.dueDate, start)
    }

    func testHomeReplanAllDayKeepsAFutureDeadlineAndDropsTheTime() async throws {
        let id = try await store.makeTask(planned: -1, due: store.day(5), start: store.time(9, on: -1))
        let before = try await store.stored(id)
        let run = try await store.run(HomeReplanCommands.placeAllDay(try await store.definition(id), on: store.day(1)))
        let placed = try await store.stored(id)
        XCTAssertEqual(placed.state.dueDate, store.day(5))
        XCTAssertNil(placed.state.scheduledStartAt)
        XCTAssertTrue(placed.state.isAllDay)
        XCTAssertEqual(placed.planning.planningDay?.startDate(), store.day(1))

        try await store.undoRun(run)
        let restored = try await store.stored(id)
        XCTAssertEqual(restored.state, before.state)
        XCTAssertEqual(restored.planning.planningDay, before.planning.planningDay)
    }

    func testHomeReplanToInboxKeepsAFutureDeadlineAndClearsAnArrivedOne() async throws {
        let ahead = try await store.makeTask(planned: -1, due: store.day(5))
        let arrived = try await store.makeTask(planned: -1, due: store.day(-1))
        for id in [ahead, arrived] {
            _ = try await store.run(HomeReplanCommands.moveToInbox(try await store.definition(id)))
        }
        let filed = [try await store.stored(ahead), try await store.stored(arrived)]
        XCTAssertEqual(filed.map(\.state.dueDate), [store.day(5), nil])
        XCTAssertEqual(filed.map(\.planning.planningDay), [nil, nil])
        let row = try await store.definition(arrived)
        XCTAssertEqual(row.projectID, ProjectConstants.inboxProjectID)
    }
}
