import Foundation
@testable import LifeBoard

/// Tasks for the ritual tests, placed around `DayCloseTestSupport.day`.
enum RitualTaskFixture {
    static func task(
        _ title: String,
        planned: PlanningDay? = nil,
        due: Date? = nil,
        start: Date? = nil,
        minutes: Double? = nil,
        mustDo: Bool = false,
        availability: TaskAvailability = .actionable,
        id: UUID = UUID()
    ) -> PlanningTaskSummary {
        PlanningTaskSummary(
            id: id,
            title: title,
            dueDate: due,
            estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(
                taskID: id,
                planningDay: planned,
                commitmentLevel: mustDo ? .mustDo : .standard,
                availability: availability,
                updatedAt: Date(timeIntervalSince1970: 500_000)
            ),
            scheduledStartAt: start
        )
    }

    /// One task open today for each way there is, and three that are not.
    static var mixedDay: [PlanningTaskSummary] {
        let today = DayCloseTestSupport.day
        return [
            task("Planned", planned: today),
            task("Due", due: DayCloseTestSupport.time(hour: 17)),
            task("Timed", start: DayCloseTestSupport.time(hour: 11)),
            task("Waiting", planned: today, availability: .waiting),
            task("From earlier", planned: DayCloseTestSupport.yesterday),
            task("Tomorrow", due: DayCloseTestSupport.time(hour: 9).addingTimeInterval(24 * 3_600)),
            task("Undated")
        ]
    }

    static let openTodayTitles: Set<String> = ["Planned", "Due", "Timed", "Waiting"]
}

/// Keeps the scenario it was given, for tests about what a commit writes.
actor KeepingScenarioCoordinator: PlanningScenarioCoordinating {
    private(set) var scenarios: [PlanningScenario] = []

    func apply(_ scenario: PlanningScenario) async throws -> PlanMutationReceipt {
        scenarios.append(scenario)
        return PlanMutationReceipt(
            id: UUID(),
            source: scenario.receiptSource ?? "test",
            summary: "test",
            forwardData: try JSONEncoder().encode(PlanMutation.batch(scenario.proposedMutations)),
            undoData: Data(),
            createdAt: Date(timeIntervalSince1970: 0)
        )
    }
}

struct StubCompletions: DayCloseCompletionReading {
    var marks: [DayCloseCompletionMark] = []
    func completions(on day: DateInterval) async throws -> [DayCloseCompletionMark] { marks }
}
