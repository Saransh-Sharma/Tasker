import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// What a new person's first Home shows, decided when the first run ends.
@MainActor
final class FirstHomeTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "FirstHomeTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    /// Tuesday, January 1, 2030 is day 1.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: day, hour: hour, minute: minute)))
    }

    private func makeDraft(_ text: String, now: Date) -> LifeWeaveDraft {
        var draft = LifeWeaveDraft()
        draft.stagedCapture = LifeMapStagedCapture(
            text: text, kind: .task, isReviewed: true, parsed: OnboardingCapturePlan.parse(text, now: now)
        )
        return draft
    }

    private func saved() throws -> OnboardingFirstAction {
        let data = try XCTUnwrap(defaults.data(forKey: OnboardingFirstAction.key))
        return try JSONDecoder().decode(OnboardingFirstAction.self, from: data)
    }

    private func offersClose(at now: Date) -> Bool {
        let isSnoozed = DayCompassSnoozeStore(userDefaults: defaults).load(now: now).isSnoozed(.eveningReview, at: now)
        return HomeDayLoopResolution.ritual(
            for: .close, marks: HomeDayMarks(), pickedCount: 0, openCount: 1, closeIsSnoozed: isSnoozed, now: now
        ) != nil
    }

    func testFirstCardShowsTheSavedTask() throws {
        let now = try at(1, 9)
        let draft = makeDraft("Send the launch handoff Friday 3pm", now: now)

        OnboardingFirstAction.save(from: draft, now: now, defaults: defaults)

        let action = try saved()
        XCTAssertEqual(action.taskID, draft.stagedCapture?.id)
        XCTAssertEqual(action.title, "Send the launch handoff")
        XCTAssertEqual(
            action.when(now: now),
            InterpretationChip.whenLabel(try at(4, 15), isAllDay: false, now: now, calendar: .current)
        )
        XCTAssertEqual(action.firstDay, try at(1, 0))
        XCTAssertTrue(offersClose(at: try at(1, 19)), "A day that was started can be closed")
    }

    func testEveningFinishLandsOnTomorrow() throws {
        let now = try at(1, 19, 30)
        let draft = makeDraft("Call Mum", now: now)

        OnboardingFirstAction.save(from: draft, now: now, defaults: defaults)

        let capture = try XCTUnwrap(draft.stagedCapture)
        let request = OnboardingCapturePlan.task(for: capture, lifeAreaID: nil, now: now)
        XCTAssertEqual(request.plannedDate, try at(2, 0), "The saved task")
        XCTAssertNil(request.scheduledStartAt)
        XCTAssertEqual(OnboardingCapturePlan.when(for: capture, now: now), "Tomorrow", "Ready")
        let action = try saved()
        XCTAssertEqual(action.when(now: now), "Tomorrow", "Home")
        XCTAssertEqual(action.when(now: try at(2, 8)), "Today", "Home the next morning")
        XCTAssertEqual(action.firstDay, try at(2, 0))
        XCTAssertFalse(offersClose(at: now), "Nobody is asked to close a day they did not have")
        XCTAssertTrue(offersClose(at: try at(2, 19)))
    }

    func testADayThatWasTypedWinsInTheEvening() throws {
        let now = try at(1, 19)
        XCTAssertEqual(OnboardingCapturePlan.parse("Call Mum today", now: now).dueDate.map(Calendar.current.startOfDay), try at(1, 0))
        XCTAssertEqual(OnboardingCapturePlan.parse("Call Mum Friday", now: now).dueDate.map(Calendar.current.startOfDay), try at(4, 0))
        XCTAssertNil(OnboardingCapturePlan.parse("Call Mum", now: try at(1, 17, 59)).dueDate, "Before 6 PM nothing is added")
        XCTAssertNil(OnboardingCapturePlan.parse("Remind me to call Mum", now: now).dueDate, "Tonight, in an hour")
    }

    func testTwoAnchorsFrameTheFirstDay() throws {
        let preferences = NotificationPreferences(morningHour: 7, morningMinute: 30, nightlyHour: 21, nightlyMinute: 30)
        let day = try at(2, 0)
        func anchors(_ now: Date) -> [String] { FirstDay.anchors(on: day, preferences: preferences, now: now) }

        let start = MoveDestination.time(try at(2, 7, 30)), close = MoveDestination.time(try at(2, 21, 30))
        XCTAssertEqual(anchors(try at(2, 9)), ["Start · \(start)", "Close the day · \(close)"])
        let evening = anchors(try at(1, 20))
        XCTAssertEqual(evening.count, 2)
        XCTAssertTrue(evening.allSatisfy { $0.contains("Tomorrow") })
        XCTAssertEqual(anchors(try at(3, 9)), [])
    }

    /// A hand-off stored by the version before still opens.
    func testAnOlderHandOffStillDecodes() throws {
        let id = UUID()
        let data = Data(#"{"taskID":"\#(id.uuidString)","title":"Call Mum"}"#.utf8)
        let action = try JSONDecoder().decode(OnboardingFirstAction.self, from: data)
        XCTAssertEqual(action, OnboardingFirstAction(taskID: id, title: "Call Mum"))
        XCTAssertNil(action.when())
    }
}
