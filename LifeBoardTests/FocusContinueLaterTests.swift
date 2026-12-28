import XCTest
@testable import LifeBoard

final class FocusContinueLaterTests: XCTestCase {
    private let task = PlanningTaskSummary(id: UUID(), title: "Write the spec", metadata: PlanningTaskMetadata(taskID: UUID()))

    func testATaskPutDownForLaterIsOfferedUntilPickedUp() throws {
        let defaults = try testDefaults()
        XCTAssertNil(FocusContinueLater.task(in: [task], defaults: defaults))

        FocusContinueLater.sessionEnded(taskID: task.id, outcome: .continueLater, defaults: defaults)
        XCTAssertEqual(FocusContinueLater.task(in: [task], defaults: defaults)?.id, task.id)
        XCTAssertNil(FocusContinueLater.task(in: [], defaults: defaults), "Finished or deleted elsewhere")

        FocusContinueLater.sessionStarted(taskID: UUID(), defaults: defaults)
        XCTAssertNotNil(FocusContinueLater.task(in: [task], defaults: defaults), "Another task leaves it waiting")
        FocusContinueLater.sessionStarted(taskID: task.id, defaults: defaults)
        XCTAssertNil(FocusContinueLater.task(in: [task], defaults: defaults))
    }

    func testFinishingTheTaskClearsIt() throws {
        let defaults = try testDefaults()
        FocusContinueLater.sessionEnded(taskID: task.id, outcome: .continueLater, defaults: defaults)
        FocusContinueLater.sessionEnded(taskID: task.id, outcome: .completed, defaults: defaults)
        XCTAssertNil(FocusContinueLater.task(in: [task], defaults: defaults))
    }

    private func testDefaults() throws -> UserDefaults {
        let suite = "FocusContinueLaterTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }
}
