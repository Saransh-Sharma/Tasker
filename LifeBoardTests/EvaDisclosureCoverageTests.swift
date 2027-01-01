import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Nothing leaves the phone that the consent sheet does not name.
@MainActor
final class EvaDisclosureCoverageTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    func testEveryRouteCategoryIsDisclosed() throws {
        let listed = Dictionary(uniqueKeysWithValues: EvaDisclosure.categories.map { ($0.id, $0) })
        for route in EvaCloudRoute.allCases {
            let sent = EvaDisclosure.categoryIDs(for: route)
            XCTAssertFalse(sent.isEmpty, "\(route.rawValue) sends text, so it needs a category")
            for id in sent {
                XCTAssertNotNil(listed[id], "\(route.rawValue) sends \(id.rawValue), which the sheet does not list")
            }
        }
        // Callers can add a section their route's manifest leaves out, so every
        // section that can be encoded is checked too, switch included.
        for section in EvaCloudContextSection.Category.allCases {
            let category = try XCTUnwrap(listed[EvaDisclosure.categoryID(for: section)], section.rawValue)
            XCTAssertEqual(category.grant, section.requiredGrant, section.rawValue)
        }
    }

    /// The real builder and projections, with something in every section.
    func testEverySectionTheBuilderEmitsIsDisclosed() {
        let sections = fullRequest()
        let emitted = Set(sections.map(\.category))
        let listed = Set(EvaDisclosure.categories.map(\.id))

        XCTAssertEqual(emitted, Set(EvaCloudContextSection.Category.allCases).subtracting([.journal]))
        XCTAssertTrue(emitted.map(EvaDisclosure.categoryID(for:)).allSatisfy(listed.contains))
    }

    func testTheListReadsAsPlanned() {
        XCTAssertEqual(EvaDisclosure.alwaysIncluded.map(\.title), [
            "Your questions and recent chat",
            "Life areas, projects and tasks",
            "Plans, goals and working hours",
            "Habits",
            "Calendar, next 8 days",
            "Matching notes",
            "Notes you open with Eva",
            "Weekly reviews and day closes"
        ])
        XCTAssertEqual(EvaDisclosure.choices.map(\.title), [
            "Health, daily summaries", "Life moments", "Memories"
        ])
        XCTAssertEqual(Set(EvaDisclosure.choices.compactMap(\.grant)), Set(EvaConsentPolicy.Grant.selectable))
    }

    func testALockedJournalHasNoSwitchAndGivesNoGrant() {
        XCTAssertTrue(EvaDisclosure.isJournalLocked(policy: .init(requiresAuthentication: true)))
        XCTAssertFalse(EvaDisclosure.isJournalLocked(policy: .init()))

        let all = Set(EvaConsentPolicy.Grant.allCases)
        XCTAssertFalse(EvaDisclosure.grantsToConfirm(all, isJournalLocked: true).contains(.journal))
        XCTAssertEqual(EvaDisclosure.grantsToConfirm(all, isJournalLocked: false), all.subtracting([.journal]))
    }

    func testEvenAnOpenLegacyJournalGateKeepsEvidenceOut() {
        let sections = fullRequest() + [EvaCloudContextSection(category: .journal, payload: .string("old context"))]
        for gate in [JournalEvaGate.locked, .switchOff, .cloudGrantOff] {
            let sent = EvaTurnContextAssembler.permitted(sections, route: .chat, journalGate: gate)
            XCTAssertFalse(sent.contains { $0.category == .journal }, gate.rawValue)
        }
        XCTAssertFalse(EvaTurnContextAssembler.permitted(sections, route: .chat, journalGate: .open)
            .contains { $0.category == .journal })
        XCTAssertTrue(EvaTurnContextAssembler.permitted(sections, route: .debugSmoke, journalGate: nil).isEmpty)
    }

    /// People who agreed to the shorter list see the fuller one once.
    func testTheShorterListMustBeConfirmedAgain() async throws {
        let name = "eva.disclosure.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        EvaCloudActivationRecordStore.save(grants: [.lifeMoments], origin: .userSelection, defaults: defaults)
        var activations = 0
        var ready = false
        let coordinator = EvaCloudAccessCoordinator(
            account: EvaCloudAccountState(), defaults: defaults,
            sessionStore: EvaCloudSessionStore(inMemory: true),
            refreshAccount: {},
            readinessError: { ready ? nil : .authenticationRequired },
            activateAccount: { _, _ in
                activations += 1
                ready = true
            }
        )

        XCTAssertFalse(coordinator.hasConfirmedCloudConsent)
        XCTAssertEqual(coordinator.selectedGrants, [.lifeMoments], "The switches stay as they were left")
        let before = await coordinator.ensureActivated(source: .appLaunch)
        XCTAssertFalse(before)
        XCTAssertEqual(activations, 0)

        let after = await coordinator.confirmCloudConsent(grants: [.lifeMoments], source: .chatInlineAction)
        XCTAssertTrue(after)
        XCTAssertTrue(coordinator.hasConfirmedCloudConsent)

        // Later saves keep the answer: the sheet is shown once, not each time.
        EvaCloudActivationRecordStore.setExplicitOffline(true, defaults: defaults)
        EvaCloudActivationRecordStore.save(grants: [], origin: .userSelection, defaults: defaults)
        XCTAssertTrue(coordinator.hasConfirmedCloudConsent)
    }

    // MARK: - Fixture

    private func fullRequest() -> [EvaCloudContextSection] {
        let consent = EvaConsentPolicy(
            schemaVersion: 2, revision: 1, grants: EvaConsentPolicy.Grant.allCases, updatedAt: now
        )
        let evidence = EvaAuthorizedEvidenceContext(availability: .ready, events: [
            event("journal", "entry"), event("mood", "good"), event("lifeMoment", "countdown")
        ])
        let built = EvaContextEnvelopeBuilder(budget: .cloud(inputTokenCap: 64_000, outputTokenCap: 1_000)).build(
            compactProjection: "Planning context:", tasks: [],
            summary: .init(overdue: 0, today: 0, tomorrow: 0, thisWeek: 0, unscheduled: 0, completedToday: 0),
            projects: [], lifeAreas: [],
            habits: [EvaHabitRecord(signal: LifeBoardHabitSignal(
                summary: HabitOccurrenceSummary(
                    habitID: UUID(), occurrenceID: nil, title: "Read", kind: .positive,
                    trackingMode: .dailyCheckIn, lifeAreaID: UUID(), lifeAreaName: "Home"
                ),
                referenceDate: now
            ))],
            partialSections: [], personalMemory: nil, evidence: evidence, consent: consent, now: now,
            knowledge: [.init(
                id: UUID(), title: "Note", matchedExcerpt: "Text", modifiedAt: now, matchReason: .semanticMatch
            )],
            goals: [.init(
                id: UUID(), title: "Goal", whyItMatters: nil, status: "active", confidence: nil,
                targetDate: nil, progressFraction: nil, riskReason: nil
            )],
            calendar: [.init(title: "Event", start: now, end: now, isAllDay: false, isBusy: true)],
            capacity: .init(
                day: now, workingMinutes: 480, fixedCalendarMinutes: 0, bufferMinutes: 0, usableMinutes: 480,
                plannedMinutes: 0, overloadMinutes: 0, confidence: "high", freeWindows: []
            ),
            dayLoop: .init(
                eligibleDays: 14, closedDays: 1, openedDays: 0, currentRunLength: 1, reversals: 0, lastClose: nil
            ),
            retrospective: .init(
                weekStart: now, focusStatement: nil, outcomes: [], wins: nil, blockers: nil, lessons: nil,
                perceivedWeekRating: nil
            )
        )
        // The builder reads saved memories from the keychain; the projection
        // takes them as text, so the section does not depend on this device.
        let memory = EvaCloudContextProjection.sections(
            taskProjection: "", executiveState: nil, slashCommandState: nil, personalMemory: "Plans on Sundays",
            evidence: .notProvided, consent: consent
        ).filter { $0.category == .personalMemory }
        return built.sections.filter { $0.category != .personalMemory } + memory
    }

    private func event(_ domain: String, _ kind: String) -> NormalizedLifeEvent {
        var event = NormalizedLifeEventProjector().event(
            sourceID: UUID(), domain: domain, kind: kind, occurredAt: now,
            sensitivity: .privateSensitive, provenance: "Test", evidenceDisplay: "Test", now: now
        )
        event.allowedDestinations.insert(.eva)
        event.redaction = .sensitiveSummary
        return event
    }
}
