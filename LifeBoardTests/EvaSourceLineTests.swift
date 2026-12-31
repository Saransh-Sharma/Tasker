import LifeBoardDomain
import MLXLMCommon
import XCTest
@testable import LifeBoard

/// The line under an answer is counted by the app from what was sent.
@MainActor
final class EvaSourceLineTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private let taskIDs = [UUID(), UUID(), UUID()].map { $0.uuidString.lowercased() }
    private let dayID = UUID(uuidString: "AB12CD34-2222-3333-4444-555555555555")!

    // MARK: - On this device

    func testOfflineTurnHasSources() throws {
        let prompt = """
        You are Eva.

        User-confirmed memory:
        preferences: Plans on Sundays

        Pinned context:
        - Today: 2 open
        Due today:
        - Send the lease | today | Home

        Planning context:
        Summary: 0 overdue, 2 today, 0 tomorrow, 0 this week
        Focus:
        - Send the lease | today | Home
        - Call mom | tomorrow
        Habits:
        - Read | due today
        Projects:
        - Home

        ---
        LIFEBOARD AUTHORIZED EVIDENCE
        [LB-AB12CD34] | journal/entry
        """
        let runtime = EvaTurnRuntime.offline(model: .defaultModel, route: .chat)
        let receipt = try XCTUnwrap(EvaContextReceiptSnapshot.onDevice(
            runtime: runtime,
            systemPrompt: prompt,
            evidence: EvaAuthorizedEvidenceContext(
                availability: .ready, events: [journalEvent(dayID), journalEvent(UUID())]
            ),
            memories: ["Plans on Sundays", "Trimmed out of the prompt"]
        ))

        XCTAssertEqual(
            receipt.sourceItems.filter { $0.kind == .task }.map(\.title), ["Send the lease", "Call mom"]
        )
        XCTAssertEqual(receipt.sourceItems.filter { $0.kind == .journalDay }.count, 1, "Only what the prompt holds")
        XCTAssertEqual(
            EvaSourceLine.text(for: receipt, device: "this iPhone"),
            "On this iPhone · 2 tasks, 1 journal day, 1 memory, +1 more"
        )
        XCTAssertTrue(receipt.sourceItems.allSatisfy { $0.exclusionKey == nil })

        // It travels with the message like a cloud receipt does.
        let message = Message(role: .assistant, content: "Send the lease.", contextReceiptData: receipt.encodedData)
        XCTAssertEqual(ChatMessageRenderModel(message: message).contextReceipt?.items, receipt.items)
    }

    func testAnOfflineTurnWithNothingSaysSo() throws {
        let receipt = try XCTUnwrap(EvaContextReceiptSnapshot.onDevice(
            runtime: .offline(model: .defaultModel, route: .chat),
            systemPrompt: "Planning context:\nStatus: partial", evidence: .notProvided, memories: []
        ))
        XCTAssertEqual(EvaSourceLine.text(for: receipt, device: "this iPhone"), "On this iPhone · Your question")
    }

    // MARK: - Cloud

    func testWhySheetCategoriesEqualTheRequest() throws {
        let sections = request()
        let receipt = try receipt(for: sections)

        let sent = Set(sections.map { EvaDisclosure.categoryID(for: $0.category) }).union([.conversation])
        XCTAssertEqual(Set(receipt.sourceGroups.map(\.id)), sent)
        XCTAssertEqual(receipt.sourceGroups.map(\.id), EvaDisclosure.categories.map(\.id).filter(sent.contains))

        let work = try XCTUnwrap(receipt.sourceGroups.first { $0.id == .work })
        XCTAssertEqual(work.items.compactMap(\.title), ["Task 0", "Task 1", "Task 2"])
        XCTAssertEqual(EvaSourceLine.text(for: receipt, device: "this iPhone"),
                       "Cloud · 3 tasks, 1 event, 1 journal day")
    }

    /// The line in the plan: "Cloud · 3 tasks, 1 event".
    func testTasksAndEventsLeadTheLine() throws {
        let receipt = try receipt(for: request().filter { $0.category != .journal })
        XCTAssertEqual(EvaSourceLine.text(for: receipt, device: "this iPhone"), "Cloud · 3 tasks, 1 event")
    }

    func testTheEventIDStaysOnThisDevice() throws {
        let sections = request()
        let receipt = try receipt(for: sections)
        let event = try XCTUnwrap(receipt.sourceItems.first { $0.kind == .event })

        XCTAssertEqual(event.id, "local-event|1")
        XCTAssertEqual(event.title, "Design review")
        XCTAssertNil(event.exclusionKey, "It cannot be matched in a request, so there is nothing to leave out")
        let sent = String(decoding: try JSONEncoder.evaCloud.encode(sections), as: UTF8.self)
        XCTAssertFalse(sent.contains("local-event"))
    }

    func testTheReceiptKeepsADayAndNoJournalText() throws {
        let receipt = try receipt(for: request())
        let journal = try XCTUnwrap(receipt.sourceItems.first { $0.kind == .journalDay })
        XCTAssertEqual(journal.day?.count, 10)
        XCTAssertNil(journal.title)
        let stored = String(decoding: try XCTUnwrap(receipt.encodedData), as: UTF8.self)
        XCTAssertFalse(stored.contains("private sentence"))
    }

    /// The shared path used to report 0 events beside a list of them.
    func testRowsWithoutIDsKeepTheirCount() {
        let section = EvaCloudContextSection(
            category: .calendar,
            payload: .array([.object(["title": .string("Design review")])]),
            metadata: .init(
                availability: "complete", availableCount: 1, includedCount: 1, partialReasons: [], sourceIDs: []
            )
        )
        XCTAssertEqual(EvaContextExclusionStore().filtering(section).metadata?.includedCount, 1)
    }

    func testReceiptsStoredBeforeStillOpen() throws {
        let old = #"{"categories":[{"availability":"complete","category":"goals","sourceIDs":["a","b"]},{"availability":"complete","category":"planning","sourceIDs":["c"]}],"configurationVersion":8,"consentRevision":4,"provider":"cloud","route":"chat","timestamp":"2026-09-01T10:00:00Z"}"#
        let receipt = try JSONDecoder.evaCloud.decode(EvaContextReceiptSnapshot.self, from: Data(old.utf8))
        XCTAssertEqual(receipt.sourceGroups.map(\.id), [.conversation, .work, .plans])
        XCTAssertEqual(EvaSourceLine.text(for: receipt, device: "this iPhone"), "Cloud · 2 goals")
    }

    // MARK: - Fixtures

    private func receipt(for sections: [EvaCloudContextSection]) throws -> EvaContextReceiptSnapshot {
        try XCTUnwrap(EvaContextReceiptSnapshot.make(
            runtime: cloudRuntime,
            context: EvaAssembledContext(sections: sections, calendarRowIDs: ["local-event|1"]),
            question: "What first?",
            messageCount: 3
        ))
    }

    private func request() -> [EvaCloudContextSection] {
        let tasks = taskIDs.enumerated().map { index, id in
            EvaJSONValue.object(["id": .string(id), "title": .string("Task \(index)")])
        }
        let journal = EvaJournalEvidence.section(for: [
            .init(dayID: dayID, date: now, snippet: "private sentence", score: 0.8)
        ])
        var sections: [EvaCloudContextSection] = [
            .init(category: .planning, payload: .object([
                "tasks": .array(tasks),
                "projects": .array([.object(["id": .string("project-1"), "name": .string("Home")])]),
                "renderedOverview": .string("Planning context:\nFocus:\n- Task 1 | today | Home")
            ])),
            .init(category: .calendar, payload: .array([.object(["title": .string("Design review")])])),
            .init(category: .capacity, payload: .object(["workingMinutes": .number(480)]))
        ]
        if let journal { sections.append(journal) }
        return sections
    }

    private func journalEvent(_ id: UUID) -> NormalizedLifeEvent {
        var event = NormalizedLifeEventProjector().event(
            sourceID: id, domain: "journal", kind: "entry", occurredAt: now,
            sensitivity: .privateSensitive, provenance: "Journal", evidenceDisplay: "Journal entry", now: now
        )
        event.allowedDestinations.insert(.eva)
        event.redaction = .sensitiveSummary
        return event
    }

    private var cloudRuntime: EvaTurnRuntime {
        EvaTurnRuntime(
            provider: .cloud, modelName: EvaModelSelection.cloudSentinel, route: .chat,
            configurationVersion: 8, contractVersion: 4, consentRevision: 4, grants: [.journal], creditReady: true,
            contextBudget: .cloud(inputTokenCap: 4_000, outputTokenCap: 500),
            contextRenderMode: .richCloud, outputProcessingPolicy: .cloudValidated,
            timeoutPolicy: .init(firstByteSeconds: 20, inactivitySeconds: 25, resourceSeconds: 75)
        )
    }
}
