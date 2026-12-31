import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class BriefingPaperTests: XCTestCase {
    private let calendar = BriefingFixture.calendar

    func testOverviewAndSpeechUseSameFactsWhileNamesStayOptIn() throws {
        let now = BriefingFixture.at(8), start = BriefingFixture.at(9)
        let id = UUID()
        let task = PlanningTaskSummary(
            id: id, title: "Call Nia", dueDate: BriefingFixture.at(16), estimatedDuration: 1_200,
            metadata: PlanningTaskMetadata(taskID: id), scheduledStartAt: start
        )
        let facts = BriefingDay(
            tasks: [task, task], events: [], blocks: [], working: [], status: .noneSelected, now: now, calendar: calendar
        )
        let labels = BriefingLabels(calendar: calendar, reference: now)
        let paper = BriefingBuilder.morningPaper(facts, labels: labels)
        XCTAssertEqual(paper.groups.map(\.id), [.plan, .deadlines])
        XCTAssertEqual(paper.groups.first?.all?.map(\.route), [.taskDetail(id)])
        XCTAssertEqual(paper.groups.last?.rows.first?.route, .taskDetail(id))
        XCTAssertFalse(paper.sentences(names: false).contains { $0.text.contains("Nia") })
        XCTAssertTrue(paper.sentences(names: true).contains { $0.text.contains("Nia") })
        XCTAssertEqual(facts.estimate, 1_200)
    }

    func testCalendarFailureIsNotAnEmptyDay() {
        let now = BriefingFixture.at(8)
        let labels = BriefingLabels(calendar: calendar, reference: now)
        func card(_ status: BriefingCalendarStatus) -> BriefingPaper {
            let facts = BriefingDay(
                tasks: [], events: [], blocks: [], working: [], status: status, now: now, calendar: calendar
            )
            return BriefingBuilder.morningPaper(facts, labels: labels)
        }
        XCTAssertFalse(card(.failed).isEmpty)
        XCTAssertEqual(card(.failed).sentences(names: true), [])
        XCTAssertTrue(card(.noneSelected).isEmpty)
        XCTAssertTrue(card(.available).isEmpty)
    }

    func testHeldTaskHasAChoiceWithoutAnEmptyState() {
        let id = UUID()
        var input = NowBriefingInput(now: BriefingFixture.at(8), choice: .nothingPlanned(inboxCount: 0))
        input.held = [.init(
            id: id, title: "Await reply", metadata: .init(taskID: id), dependenciesReady: false
        )]
        let briefing = BriefingBuilder.now(input, calendar: calendar)
        XCTAssertEqual(briefing.lines.first?.label, "Pick what’s next")
        XCTAssertEqual(briefing.lines.first?.opens?.route, .planDay)
        XCTAssertFalse(briefing.lines.contains { $0.content == .nothingPlanned })
    }

    func testWritingUsesDistinctLocalDaysAndNeverShowsAnOlderEntryUnlessPinned() {
        let labels = BriefingLabels(calendar: calendar, reference: BriefingFixture.at(0))
        let monday = BriefingFixture.at(9, day: 29)
        let second = BriefingFixture.at(17, day: 29)
        let friday = BriefingFixture.at(10, day: 26)
        let earlier = BriefingFixture.at(20, day: 20)
        let next = BriefingFixture.at(0, day: 31)
        func writing(_ dates: [Date], pinned: Bool = false) -> BriefingPaper.Group? {
            BriefingBuilder.writingGroup(saved: dates, labels: labels, pinned: pinned, tonight: false)
        }
        let group = writing([monday, second, friday, earlier, next])
        XCTAssertEqual(group?.fact, "2 days written")
        XCTAssertEqual(group?.rows.first?.details.first, "Last entry · Yesterday")
        XCTAssertEqual(group?.rows.first?.marks, [.notLogged, .notLogged, .done, .notLogged, .notLogged, .done, .notLogged])
        XCTAssertEqual(writing([friday])?.fact, "1 day written")
        XCTAssertNil(writing([earlier]))
        XCTAssertEqual(writing([earlier], pinned: true)?.rows.first?.details.first, "Last entry · \(labels.date(earlier))")
        XCTAssertNil(writing([], pinned: true)?.summary)
    }

    func testEnergyUsesOnlyKnownPermittedAmounts() {
        let labels = BriefingLabels(calendar: calendar, reference: BriefingFixture.at(0))
        func energy(
            _ value: Double?, source: NutritionSummarySource = .lifeBoard,
            signal: HealthSignalState? = nil, hidden: Bool = false, partial: Bool = false
        ) -> BriefingPaper.Group? {
            let summary = NutritionSummaryProjection(
                calories: value, proteinGrams: nil, carbohydrateGrams: nil, fatGrams: nil,
                source: source, updatedAt: nil, isPartial: partial, partialFields: partial ? [.calories] : []
            )
            return BriefingBuilder.energyGroup(
                summary: summary, target: 2_000, signal: signal, hidden: hidden, pinned: true, labels: labels
            )
        }
        XCTAssertNil(energy(640, hidden: true))
        XCTAssertNil(energy(640, source: .appleHealth, signal: .protectedDataLocked))
        XCTAssertEqual(energy(640)?.rows.first?.progress, 0.32)
        XCTAssertEqual(energy(720)?.rows.first?.progress, 0.36)
        XCTAssertEqual(energy(0)?.rows.first?.progress, 0)
        XCTAssertTrue(energy(nil)?.rows.isEmpty == true)
        XCTAssertNil(energy(720, partial: true)?.rows.first?.progress)
        XCTAssertNil(energy(720, source: .appleHealth, signal: .stale)?.rows.first?.progress)
        XCTAssertEqual(energy(2_200)?.fact, "")
    }

    func testPinHideAndResetAreIndependent() throws {
        let suite = "BriefingPaperTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(BriefingTracking.Choice.pin.rawValue, forKey: BriefingTracking.writing.storageKey)
        defaults.set(BriefingTracking.Choice.hide.rawValue, forKey: BriefingTracking.energy.storageKey)
        XCTAssertEqual(BriefingTracking.writing.choice(defaults: defaults), .pin)
        XCTAssertEqual(BriefingTracking.habits.choice(defaults: defaults), .automatic)
        XCTAssertEqual(BriefingTracking.energy.choice(defaults: defaults), .hide)
        defaults.removeObject(forKey: BriefingTracking.energy.storageKey)
        XCTAssertEqual(BriefingTracking.energy.choice(defaults: defaults), .automatic)
    }

    func testReadingCapDoesNotRemoveVisualRowsAndPlayFromHereKeepsOrder() {
        let rows = (0..<10).map { BriefingPaper.Row(id: "\($0)", title: "Fact", speech: .init("\($0)")) }
        var paper = BriefingPaper(kind: .night, date: BriefingFixture.at(0))
        paper.groups = [.init(id: .tomorrow, rows: rows)]
        XCTAssertEqual(paper.groups.first?.rows.count, 10)
        XCTAssertEqual(paper.sentences(names: true).count, Briefing.mostLines)
        XCTAssertEqual(paper.sentences(names: false, from: "8").map(\.id), ["8", "9"])
        XCTAssertEqual(paper.sentences(names: false, from: "old"), [])
    }

    @MainActor
    func testMuteCancelsPendingSentencesAndIgnoresLateCallbacks() {
        let driver = DelayedBriefingVoice()
        let player = BriefingPlayer(driver: driver)
        let lines = [BriefingUtterance(id: "a", text: "One"), BriefingUtterance(id: "b", text: "Two")]
        player.play(lines, voice: "", speed: 1, muted: true)
        XCTAssertEqual(driver.requests, [])
        player.play(lines, voice: "", speed: 1, muted: false)
        XCTAssertEqual(player.currentID, "a")
        player.pause()
        driver.completions[0](true)
        XCTAssertEqual(driver.requests, ["One"])
        player.resume(muted: false)
        XCTAssertEqual(driver.requests, ["One", "One"])
        player.stop()
        driver.completions[1](true)
        XCTAssertNil(player.currentID)
        XCTAssertEqual(driver.requests, ["One", "One"])
    }
}

@MainActor
private final class DelayedBriefingVoice: BriefingSpeaking {
    var requests: [String] = []
    var completions: [@MainActor (Bool) -> Void] = []

    func speak(_ text: String, voice: String, speed: Double, finished: @escaping @MainActor (Bool) -> Void) {
        requests.append(text)
        completions.append(finished)
    }

    func stop() {}
}
