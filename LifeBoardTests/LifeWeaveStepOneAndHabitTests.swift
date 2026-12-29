import Foundation
import XCTest
import LifeBoardDomain
@testable import LifeBoard

/// M33: the first question moves on when it is answered, and Ready adds one
/// habit in one tap.
@MainActor
final class LifeWeaveStepOneAndHabitTests: XCTestCase {
    private final class HabitLog {
        var created: [CreateHabitRequest] = []
        var deleted: [UUID] = []
        var refuses = false
    }

    private var suites: [String] = []

    override func tearDown() async throws {
        suites.forEach { UserDefaults().removePersistentDomain(forName: $0) }
        suites = []
        try await super.tearDown()
    }

    func testChoosingAdvances() async {
        let model = makeModel(HabitLog())
        XCTAssertEqual(model.step, .arrival)

        await model.chooseIntent(.steadyRoutines)

        XCTAssertEqual(model.step, .lifeAreas)
        XCTAssertEqual(model.draft.intent, .steadyRoutines)
        XCTAssertEqual(model.previousStep, .arrival, "Back is still there")

        model.goBack()
        XCTAssertEqual(model.step, .arrival)
        XCTAssertEqual(model.draft.intent, .steadyRoutines, "Back keeps the answer")

        await model.chooseIntent(.clarityToday)
        XCTAssertEqual(model.step, .lifeAreas)
        XCTAssertEqual(model.draft.intent, .clarityToday)
    }

    /// A second tap can land while the next screen is arriving.
    func testASecondTapDoesNotChangeALaterScreen() async {
        let model = makeModel(HabitLog())
        await model.chooseIntent(.steadyRoutines)
        await model.chooseIntent(.clarityToday)

        XCTAssertEqual(model.step, .lifeAreas)
        XCTAssertEqual(model.draft.intent, .steadyRoutines)
    }

    func testHabitChipAddsOneHabit() async {
        let log = HabitLog()
        let model = makeModel(log)
        let area = UUID()
        ready(model, areas: ["work-career": UUID(), "health-self": area])
        XCTAssertTrue(model.offersStarterHabits)

        await model.addStarterHabit(.walk)
        await model.addStarterHabit(.walk)
        await model.addStarterHabit(.read)

        XCTAssertEqual(log.created.map(\.title), ["Walk"])
        XCTAssertEqual(log.created.first?.lifeAreaID, area, "Walk goes in the area it fits")
        XCTAssertEqual(log.created.first?.kind, .positive)
        XCTAssertEqual(model.draft.addedHabit?.habit, .walk)
        XCTAssertEqual(model.draft.addedHabit?.id, log.created.first?.id)
    }

    func testUndoRemovesThatHabitAndOffersTheChipsAgain() async {
        let log = HabitLog()
        let model = makeModel(log)
        ready(model, areas: ["work-career": UUID(), "life-admin": UUID()])
        await model.addStarterHabit(.planTomorrow)

        await model.undoStarterHabit()

        XCTAssertEqual(log.deleted, log.created.map(\.id))
        XCTAssertNil(model.draft.addedHabit)
    }

    func testAHabitThatWasNotSavedIsNotShownAsAdded() async {
        let log = HabitLog()
        log.refuses = true
        let model = makeModel(log)
        ready(model, areas: ["work-career": UUID(), "life-admin": UUID()])

        await model.addStarterHabit(.read)
        XCTAssertNil(model.draft.addedHabit)
        XCTAssertEqual(model.habitFailure, .read)

        log.refuses = false
        await model.addStarterHabit(.read)
        XCTAssertEqual(model.draft.addedHabit?.habit, .read)
        XCTAssertNil(model.habitFailure)
    }

    /// The habit is optional: a draft without one still decodes and finishes.
    func testADraftWithoutAHabitStillDecodes() throws {
        let data = try JSONEncoder().encode(LifeWeaveDraft())
        XCTAssertNil(try JSONDecoder().decode(LifeWeaveDraft.self, from: data).addedHabit)
    }

    private func ready(_ model: LifeWeaveOnboardingModel, areas: [String: UUID]) {
        model.mutateDraft {
            $0.orderedLifeAreaTemplateIDs = areas.keys.sorted()
            $0.resolvedLifeAreaIDsByTemplate = areas
            $0.step = .reveal
            $0.lifecyclePhase = .revealReady
        }
    }

    private func makeModel(_ log: HabitLog) -> LifeWeaveOnboardingModel {
        let suite = "life.weave.habit.\(UUID().uuidString)"
        suites.append(suite)
        let defaults = UserDefaults(suiteName: suite)!
        let store = AppOnboardingStateStore(userDefaults: defaults)
        let commit = LifeMapCommitCoordinator(
            dependencies: .init(
                fetchLifeAreas: { [] },
                createLifeArea: { LifeArea(name: $0.name, color: $0.colorHex, icon: $0.icon) },
                updateLifeArea: { $0 },
                fetchTask: { _ in nil },
                createTask: { $0.toTaskDefinition(projectName: $0.projectName) },
                appendJournalEntry: { _, _ in },
                saveWorkingHours: { _ in },
                fetchHomeLayout: { nil },
                saveHomeLayout: { _ in }
            ),
            stateStore: store,
            profileStore: LifeMapProfileStore(defaults: defaults),
            preferencesStore: WorkspacePreferencesStore(defaults: defaults)
        )
        let model = LifeWeaveOnboardingModel(
            stateStore: store,
            commitCoordinator: commit,
            feedback: OnboardingFeedbackController(),
            habitWriter: LifeWeaveHabitWriter(
                create: { request in
                    if log.refuses { throw CocoaError(.fileWriteUnknown) }
                    log.created.append(request)
                },
                delete: { log.deleted.append($0) }
            )
        )
        model.prepareForPresentation(snapshot: nil, legacySnapshot: nil)
        return model
    }
}
