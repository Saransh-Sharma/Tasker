import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HomeNowActionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let sourceID = UUID()

    // MARK: - What the button does

    func testRunningSessionOpensThatSession() {
        XCTAssertEqual(HomeNowAction.resolve(hero(.activeFocus)), .openFocus(sessionID: sourceID))
    }

    func testTaskHeroesStartFocusOnTheirTask() {
        XCTAssertEqual(HomeNowAction.resolve(hero(.urgentPlannedWork)), .startFocus(taskID: sourceID))
        XCTAssertEqual(HomeNowAction.resolve(hero(.generalFocus)), .startFocus(taskID: sourceID))
    }

    func testRoutineOpensThatRoutineAndDoseKeepsOpeningTrack() {
        XCTAssertEqual(HomeNowAction.resolve(hero(.timedRoutine)), .openRoutine(routineID: sourceID))
        XCTAssertEqual(HomeNowAction.resolve(hero(.safetySensitiveCare)), .openTrack)
    }

    func testMissingHeroAsksForAPick() {
        XCTAssertEqual(HomeNowAction.resolve(nil), .pick)
    }

    func testHeroesWithNothingToStartOpenPlan() {
        XCTAssertEqual(HomeNowAction.resolve(chooseHero), .openPlan)
        XCTAssertEqual(HomeNowAction.resolve(hero(.fixedCommitment, hasSource: false)), .openPlan)
        XCTAssertEqual(HomeNowAction.resolve(hero(.activeFocus, hasSource: false)), .openPlan)
    }

    // MARK: - What the card is

    func testSuggestionsNeverReplaceATaskOrARunningSession() {
        for priority in [AdaptiveHeroPriority.generalFocus, .urgentPlannedWork, .activeFocus] {
            for lowEnergy in [false, true] {
                let presentation = present(hero(priority), ["a", "b"], lowEnergy: lowEnergy)
                XCTAssertEqual(presentation.lead, .focusWidget, "\(priority), low energy \(lowEnergy)")
                XCTAssertTrue(presentation.hasNextStep)
            }
        }
    }

    /// `NowSelector` now applies the sensitive-content rule before a dose can
    /// be the hero, so the Now card shows it and no suggestion stands in for it.
    func testDoseLeadsInTheNowCardAndIsNotSuggestedAgain() {
        for lowEnergy in [false, true] {
            let presentation = present(hero(.safetySensitiveCare), ["care:\(sourceID.uuidString)", "a"], lowEnergy: lowEnergy)
            XCTAssertEqual(presentation.lead, .focusWidget)
            XCTAssertTrue(presentation.hasNextStep)
            XCTAssertEqual(presentation.suggestions.map(\.id), lowEnergy ? [] : ["a"])
        }
    }

    func testLowEnergyKeepsItsSmallStepWhenThereIsNoTask() {
        let presentation = present(chooseHero, ["small-step", "care"], lowEnergy: true)
        XCTAssertEqual(presentation.lead, .contextCard(candidate("small-step")))
        XCTAssertTrue(presentation.suggestions.isEmpty)
    }

    func testEmptyPickCardIsNotANextStepEvenWithSuggestions() {
        let presentation = present(chooseHero, ["a"])
        XCTAssertEqual(presentation.lead, .focusWidget)
        XCTAssertFalse(presentation.hasNextStep)
        XCTAssertFalse(present(nil, []).hasNextStep)
    }

    // MARK: - Suggestions

    func testFirstSuggestionIsKeptAndTheListStopsAtThree() {
        XCTAssertEqual(present(hero(.generalFocus), ["a"]).suggestions.map(\.id), ["a"])
        XCTAssertEqual(present(hero(.generalFocus), ["a", "b", "c", "d"]).suggestions.map(\.id), ["a", "b", "c"])
    }

    func testSuggestionAboutTheHeroIsNotRepeated() {
        let carried = "planning-carry:\(sourceID.uuidString)"
        XCTAssertEqual(present(hero(.generalFocus), [carried, "a"]).suggestions.map(\.id), ["a"])

        let leftover = "low-energy-small-action:\(HomeLifeOSProjectionStore.chooseFocusID)"
        XCTAssertEqual(present(chooseHero, [leftover, "a"]).suggestions.map(\.id), ["a"])

        let commitment = AdaptiveHeroSnapshot(
            id: "commitment:event-1", priority: .fixedCommitment, title: "Call",
            primaryActionTitle: "Open day", generatedAt: now
        )
        XCTAssertEqual(
            present(commitment, ["planning-commitment:event-1", "planning-commitment:event-2"]).suggestions.map(\.id),
            ["planning-commitment:event-2"]
        )
    }

    func testOnlyDoseAndLowEnergyTurnTheHeroIntoACandidate() {
        for priority in AdaptiveHeroPriority.allCases {
            XCTAssertEqual(
                HomeNowPresentation.heroBecomesCandidate(priority, lowEnergy: false),
                priority == .safetySensitiveCare
            )
            XCTAssertTrue(HomeNowPresentation.heroBecomesCandidate(priority, lowEnergy: true))
        }
    }

    // MARK: - Fixtures

    private var chooseHero: AdaptiveHeroSnapshot {
        .init(id: HomeLifeOSProjectionStore.chooseFocusID, priority: .generalFocus,
              title: "Pick", primaryActionTitle: "Choose a focus", generatedAt: now)
    }

    private func hero(_ priority: AdaptiveHeroPriority, hasSource: Bool = true) -> AdaptiveHeroSnapshot {
        .init(id: "hero:\(sourceID.uuidString)", priority: priority, title: "Hero",
              primaryActionTitle: "Start", sourceID: hasSource ? sourceID : nil, generatedAt: now)
    }

    private func candidate(_ id: String) -> HomeContextCandidate {
        .init(id: id, widgetKind: .goals, title: id, reason: .init(message: "Reason", signal: "test"),
              destination: .track, priority: 900, relevantFrom: now)
    }

    private func present(
        _ hero: AdaptiveHeroSnapshot?,
        _ ids: [String],
        lowEnergy: Bool = false
    ) -> HomeNowPresentation {
        HomeNowPresentation(hero: hero, candidates: ids.map(candidate), lowEnergy: lowEnergy)
    }
}
