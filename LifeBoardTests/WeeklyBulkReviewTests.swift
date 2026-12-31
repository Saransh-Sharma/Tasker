import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class WeeklyBulkReviewTests: XCTestCase {
    func testLegacyWeeklyLinkPreservesOneWorkspaceAndItsCivilDate() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let router = AppRouter(defaults: defaults)
        let url = try XCTUnwrap(URL(string: "lifeboard://weekly?date=2027-01-01"))
        XCTAssertTrue(router.handle(url: url))
        XCTAssertTrue(router.handle(url: url))
        XCTAssertEqual(router.path(for: .plan), [.weeklyPlanner])
        let selected = try XCTUnwrap(router.weeklyLinkDay)
        XCTAssertEqual([selected.year, selected.month, selected.day], [2027, 1, 1])
        XCTAssertNil(WeeklyLinkDate.resolve(try XCTUnwrap(URL(string: "tasker://weekly/2027-02-30"))))
    }

    func testEachBulkChoicePreviewsOneExceptionAndUndoesTheWholeSet() async throws {
        for destination in WeeklyReviewTaskDisposition.allCases {
            let suite = UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let fixture = try WeeklyFlowTestStore(defaults: defaults)
            let future = fixture.weeks.planned.end
            let first = try await fixture.makeTask("Print", due: future)
            let second = try await fixture.makeTask("Call")
            let third = try await fixture.makeTask("Write")
            let held = try await fixture.makeTask("Read")
            let ids = [first, second, third, held]
            let day = fixture.weeks.reviewed.start
            let next = try XCTUnwrap(fixture.calendar.date(byAdding: .day, value: 1, to: day))
            _ = try await fixture.moves.move(taskIDs: [held], to: .day(next))
            _ = try await fixture.moves.move(taskIDs: [held], to: .day(day))
            let before = try await fixture.moves.tasks(ids: ids)
            let count = try await fixture.appliedReceipts().count
            let store = WeeklyFlowStore(repository: fixture.repository, weeks: fixture.weeks)
            await store.load()
            store.next()
            store.all(destination)
            XCTAssertEqual(store.flow.exceptions, [held])
            XCTAssertEqual(store.flow.toMove, 3)
            XCTAssertNil(store.decision(for: held))
            let preview = try await fixture.moves.tasks(ids: ids)
            XCTAssertEqual(preview, before)
            let saved = await store.commit()
            XCTAssertTrue(saved)
            XCTAssertEqual(store.flow.reviewReceipt, "3 moved · 1 needs a choice")
            let moved = try await fixture.moves.tasks(ids: ids)
            XCTAssertEqual(moved[0].state.dueDate, future)
            XCTAssertEqual(moved[3], before[3])
            for task in moved.prefix(3) {
                XCTAssertEqual(task.planning.unscheduledDisposition, destination == .drop ? .someday : .inbox)
                if destination == .carry {
                    XCTAssertEqual(task.planning.planningDay?.startDate(), fixture.weeks.planned.start)
                } else {
                    XCTAssertNil(task.planning.planningDay)
                    XCTAssertNil(task.state.scheduledStartAt)
                }
            }
            let applied = try await fixture.appliedReceipts().count
            XCTAssertEqual(applied, count + 1)
            let undone = await store.undoReview()
            XCTAssertTrue(undone)
            let restored = try await fixture.moves.tasks(ids: ids)
            XCTAssertEqual(restored, before)
        }
    }

    func testArrivedDeadlineNeedsAnIndividualChoiceBeforeRemoval() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = try WeeklyFlowTestStore(defaults: defaults)
        let deadline = fixture.weeks.reviewed.start
        let id = try await fixture.makeTask("Pay", due: deadline)
        let store = WeeklyFlowStore(repository: fixture.repository, weeks: fixture.weeks)
        await store.load()
        store.next()
        store.all(.later)
        XCTAssertNil(store.decision(for: id))
        store.all(.drop)
        XCTAssertNil(store.decision(for: id))
        XCTAssertEqual(store.flow.exceptions, [id])
        store.choose(.drop, for: id)
        XCTAssertTrue(store.flow.exceptions.isEmpty)
        XCTAssertEqual(store.notice(for: id), "Deadline clears")
        let saved = await store.commit()
        XCTAssertTrue(saved)
        let moved = try await fixture.moves.tasks(ids: [id])
        XCTAssertNil(moved.first?.state.dueDate)
        let undone = await store.undoReview()
        XCTAssertTrue(undone)
        let restored = try await fixture.moves.tasks(ids: [id])
        XCTAssertEqual(restored.first?.state.dueDate, deadline)
    }

    func testChangesSincePreviewDoNotGetOverwritten() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = try WeeklyFlowTestStore(defaults: defaults)
        let id = try await fixture.makeTask("Call")
        let store = WeeklyFlowStore(repository: fixture.repository, weeks: fixture.weeks)
        await store.load()
        store.next()
        store.all(.later)
        store.wins = "Sent the final draft"
        store.focus = "Proofread"
        _ = try await fixture.moves.move(taskIDs: [id], to: .day(fixture.weeks.planned.start))
        let before = try await fixture.moves.tasks(ids: [id])
        let saved = await store.commit()
        XCTAssertFalse(saved)
        XCTAssertEqual(store.flow.step, .sort)
        XCTAssertTrue(store.refreshedTasks)
        XCTAssertEqual(store.wins, "Sent the final draft")
        XCTAssertEqual(store.focus, "Proofread")
        XCTAssertNil(store.decision(for: id))
        let after = try await fixture.moves.tasks(ids: [id])
        XCTAssertEqual(after, before)
    }
}