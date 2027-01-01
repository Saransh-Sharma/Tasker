import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The first thing a new person types is written as the preview showed it.
@MainActor
final class OnboardingCaptureCommitTests: XCTestCase {
    private struct WriteRefused: Error {}

    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "onboarding.capture.commit.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeCoordinator(
        retention: RetentionPilot = .shared,
        fetchTask: @escaping (UUID) async throws -> TaskDefinition? = { _ in nil },
        didWriteLayout: @escaping () -> Void = {},
        createTask: @escaping (CreateTaskDefinitionRequest) async throws -> Void = { _ in },
        appendJournalEntry: @escaping (UUID, String) async throws -> Void = { _, _ in }
    ) -> LifeMapCommitCoordinator {
        LifeMapCommitCoordinator(
            dependencies: .init(
                fetchLifeAreas: { [] },
                createLifeArea: { LifeArea(name: $0.name, color: $0.colorHex, icon: $0.icon) },
                updateLifeArea: { $0 },
                fetchTask: fetchTask,
                createTask: { request in
                    try await createTask(request)
                    return request.toTaskDefinition(projectName: request.projectName)
                },
                appendJournalEntry: appendJournalEntry,
                saveWorkingHours: { _ in },
                fetchHomeLayout: { nil },
                saveHomeLayout: { _ in didWriteLayout() }
            ),
            stateStore: AppOnboardingStateStore(userDefaults: defaults),
            profileStore: LifeMapProfileStore(defaults: defaults),
            preferencesStore: WorkspacePreferencesStore(defaults: defaults),
            retention: retention
        )
    }

    private func makeDraft(_ capture: LifeMapStagedCapture) -> LifeWeaveDraft {
        var draft = LifeWeaveDraft()
        draft.orderedLifeAreaTemplateIDs = ["work-career", "life-admin"]
        draft.stagedCapture = capture
        return draft
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: day, hour: hour, minute: minute)))
    }

    func testOnboardingRetryPreservesTaskEditsAndExistingPins() async throws {
        let capture = LifeMapStagedCapture(text: "First draft", kind: .task, isReviewed: true)
        let draft = makeDraft(capture).makeCommitDraft(moduleIDs: [])
        var tasks: [UUID: TaskDefinition] = [:]
        var creates = 0
        var layouts = 0
        let pins = FolioPins(defaults: defaults, isolated: true)
        pins.unpin("habits")
        pins.unpin("sleep")
        pins.resize("water", to: "wide", in: "H01")
        pins.resize("focus", to: "large", in: "H09")
        let scopes = [FolioPins.base, "H01", "H09"]
        let arrangement = scopes.map { pins.visible($0) }
        XCTAssertEqual(arrangement.first?.count, 3)
        func freshCoordinator() -> LifeMapCommitCoordinator {
            makeCoordinator(fetchTask: { tasks[$0] }, didWriteLayout: { layouts += 1 }, createTask: {
                creates += 1
                tasks[$0.id] = $0.toTaskDefinition(projectName: $0.projectName)
            })
        }
        let completed = try await freshCoordinator().commit(draft)
        tasks[capture.id]?.title = "Edited after setup"
        for snapshot in [draft, draft, completed] {
            let restored = try await freshCoordinator().commit(snapshot)
            XCTAssertEqual(restored.commitPhase, .captureWritten)
        }
        XCTAssertEqual(creates, 1)
        XCTAssertEqual(tasks[capture.id]?.title, "Edited after setup")
        XCTAssertEqual(layouts, 1)
        let restoredPins = FolioPins(defaults: defaults, isolated: true)
        XCTAssertEqual(scopes.map { restoredPins.visible($0) }, arrangement)
    }

    func testRetentionCountsOnlyReviewedAndDurablySavedCaptures() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let pilot = RetentionPilot(directory: folder, enabled: true, consent: { true }, now: { start })
        pilot.begin(eligible: true, build: "12", platform: .iPhone)
        var draft = makeDraft(LifeMapStagedCapture(text: "Synthetic", kind: .journal, isReviewed: false))
            .makeCommitDraft(moduleIDs: [])
        let coordinator = makeCoordinator(retention: pilot)
        _ = try await coordinator.commit(draft)
        let unreviewed = draft.stagedCapture
        draft.stagedCapture = nil
        _ = try await coordinator.commit(draft)
        XCTAssertEqual(pilot.snapshot().map(\.name), [.start])
        draft.stagedCapture = unreviewed
        draft.stagedCapture?.isReviewed = true
        let refusing = makeCoordinator(retention: pilot, createTask: { _ in throw WriteRefused() },
                                       appendJournalEntry: { _, _ in throw WriteRefused() })
        do {
            _ = try await refusing.commit(draft)
            XCTFail("Expected failure")
        } catch is WriteRefused {}
        XCTAssertEqual(pilot.snapshot().map(\.name), [.start])
        _ = try await coordinator.commit(draft)
        XCTAssertEqual(Set(pilot.snapshot().map(\.name)), [.start, .activated, .firstMinute, .dayZero])
        let tomorrow = RetentionPilot(directory: folder, enabled: true, consent: { true },
                                      now: { start.addingTimeInterval(86_400) })
        _ = try await makeCoordinator(retention: tomorrow).commit(draft)
        XCTAssertEqual(pilot.snapshot(), tomorrow.snapshot(), "Replayed commit must not count as a return")
    }

    func testDateAndTimeReachTheTask() async throws {
        // Tuesday, so "Friday" is January 4.
        let now = try date(1, 9)
        let text = "Send the launch handoff Friday 3pm"
        let capture = LifeMapStagedCapture(
            text: text, kind: .task, isReviewed: true, parsed: OnboardingCapturePlan.parse(text, now: now)
        )
        var created: [CreateTaskDefinitionRequest] = []
        let coordinator = makeCoordinator(createTask: { created.append($0) })

        _ = try await coordinator.commit(makeDraft(capture).makeCommitDraft(moduleIDs: []))

        let request = try XCTUnwrap(created.first)
        let start = try date(4, 15)
        XCTAssertEqual(request.id, capture.id)
        XCTAssertEqual(request.title, "Send the launch handoff")
        XCTAssertEqual(request.plannedDate, start)
        XCTAssertEqual(request.scheduledStartAt, start)
        XCTAssertFalse(request.isAllDay)
        XCTAssertNil(request.alertReminderTime, "Nobody asked for a reminder")
        XCTAssertEqual(
            OnboardingCapturePlan.facts(for: capture, now: now),
            [InterpretationChip.whenLabel(start, isAllDay: false, now: now, calendar: .current)],
            "The preview names the same day and time"
        )
    }

    /// Ready names the task that was saved, not the sentence that was typed.
    func testReadyShowsTheSavedTitleAndTime() throws {
        let text = "Send the launch handoff Friday 3pm"
        let parsed = OnboardingCapturePlan.parse(text)
        let when = InterpretationChip.whenLabel(
            try XCTUnwrap(parsed.dueDate), isAllDay: false, now: Date(), calendar: .current
        )
        var draft = makeDraft(LifeMapStagedCapture(text: text, isReviewed: true, parsed: parsed))
        XCTAssertEqual(LifeWeaveRevealCopy.receipt(for: draft).first, "Send the launch handoff · \(when)")

        draft.stagedCapture?.kind = .journal
        XCTAssertEqual(
            LifeWeaveRevealCopy.receipt(for: draft).first, "\(text) · \(LifeWeaveCopy.Capture.journal)"
        )
    }

    func testADayAloneIsPlannedWithoutATime() throws {
        let now = try date(1, 9)
        let request = OnboardingCapturePlan.task(
            for: LifeMapStagedCapture(text: "Call Mum Friday"), lifeAreaID: nil, now: now
        )
        XCTAssertEqual(request.plannedDate, try date(4, 0))
        XCTAssertNil(request.scheduledStartAt)
        XCTAssertTrue(request.isAllDay)
    }

    func testAReminderIsSetOnlyWhenAsked() throws {
        let now = try date(1, 9)
        let request = OnboardingCapturePlan.task(
            for: LifeMapStagedCapture(text: "Remind me to call Mum Friday 3pm"), lifeAreaID: nil, now: now
        )
        XCTAssertEqual(request.alertReminderTime, try date(4, 15))
    }

    /// A new workspace has no tags or projects to match, so the words stay.
    func testTokensThatCannotBeFiledStayInTheTitle() throws {
        let now = try date(1, 9)
        let request = OnboardingCapturePlan.task(
            for: LifeMapStagedCapture(text: "Book dentist #health"), lifeAreaID: nil, now: now
        )
        XCTAssertEqual(request.title, "Book dentist #health")
    }

    func testJournalPickReachesTheJournal() async throws {
        let repository = try await TrackTestRepository.make()
        let now = Date()
        let existing = JournalDayValue(day: now)
        var day = existing
        day.blocks = [JournalBlockValue(dayID: existing.id, kind: .text, text: "Already here", ordinal: 0)]
        try await repository.saveJournalDay(day)

        let capture = LifeMapStagedCapture(text: "Lunch with Sam ran long", kind: .journal, isReviewed: true)
        var created: [CreateTaskDefinitionRequest] = []
        let coordinator = makeCoordinator(
            createTask: { created.append($0) },
            appendJournalEntry: { id, text in
                try await OnboardingJournalEntry.append(id: id, text: text, to: repository, now: now)
            }
        )
        let commitDraft = makeDraft(capture).makeCommitDraft(moduleIDs: [])
        _ = try await coordinator.commit(commitDraft)
        // A replay of the same capture adds nothing.
        _ = try await coordinator.commit(commitDraft)

        let fetched = try await repository.fetchJournalDay(containing: now)
        let today = try XCTUnwrap(fetched)
        XCTAssertEqual(today.id, existing.id, "The entry joins the existing page")
        XCTAssertEqual(today.blocks.map(\.text), ["Already here", "Lunch with Sam ran long"])
        XCTAssertEqual(today.blocks.last?.kind, .text)
        XCTAssertTrue(created.isEmpty)
    }

    func testFailedJournalWriteKeepsTheText() async throws {
        let text = "Lunch with Sam on Friday 3pm ran long"
        let capture = LifeMapStagedCapture(
            text: text, kind: .journal, isReviewed: true, parsed: OnboardingCapturePlan.parse(text)
        )
        var created: [CreateTaskDefinitionRequest] = []
        let coordinator = makeCoordinator(
            createTask: { created.append($0) },
            appendJournalEntry: { _, _ in throw WriteRefused() }
        )
        var draft = makeDraft(capture)

        let committed = try await coordinator.commit(draft.makeCommitDraft(moduleIDs: []))
        draft.absorbCommitResult(committed)

        XCTAssertEqual(committed.commitPhase, .captureWritten, "The first run still finishes")
        XCTAssertEqual(created.map(\.title), [text], "Every word is kept")
        XCTAssertNil(created.first?.plannedDate, "A diary line is not scheduled")
        XCTAssertEqual(draft.stagedCapture?.kind, .task)
        XCTAssertEqual(LifeWeaveRevealCopy.receipt(for: draft).first, "\(text) · \(LifeWeaveCopy.Capture.task)")
    }

    func testBothWritesFailingLeavesTheDraftForARetry() async {
        let capture = LifeMapStagedCapture(text: "Lunch with Sam", kind: .journal, isReviewed: true)
        let coordinator = makeCoordinator(
            createTask: { _ in throw WriteRefused() },
            appendJournalEntry: { _, _ in throw WriteRefused() }
        )
        var partial: LifeMapDraft?
        do {
            _ = try await coordinator.commit(makeDraft(capture).makeCommitDraft(moduleIDs: [])) { partial = $0 }
            XCTFail("The commit must report that nothing was kept")
        } catch {
            XCTAssertEqual(partial?.commitPhase, .profileWritten)
            XCTAssertEqual(partial?.stagedCapture, capture)
        }
    }
}
