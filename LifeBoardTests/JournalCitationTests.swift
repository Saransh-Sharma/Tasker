import XCTest
@testable import LifeBoard

final class JournalCitationTests: XCTestCase {
    private let dayID = UUID(uuidString: "AB12CD34-2222-3333-4444-555555555555")!
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    private var match: EvaJournalEvidence.Match {
        .init(dayID: dayID, date: date, snippet: "private sentence", score: 0.8)
    }

    func testSemanticMatchResolves() throws {
        let section = try XCTUnwrap(EvaJournalEvidence.section(for: [match]))
        guard case .array(let records) = section.payload,
              case .object(let record)? = records.first,
              case .string(let reference)? = record["reference"] else {
            return XCTFail("The journal section should be a list of referenced records")
        }

        // The day is older than anything in the evidence on screen.
        let evidence = EvaJournalEvidence.merging(
            EvaJournalEvidence.citationDays(for: [match, match]),
            into: EvaAuthorizedEvidenceContext(availability: .ready)
        )
        let citations = evidence.citations(in: "You slept badly that week [\(reference)].")

        XCTAssertEqual(citations.count, 1)
        XCTAssertEqual(citations.first?.reference.kind, "journal")
        XCTAssertEqual(citations.first?.reference.sourceID, dayID)
        XCTAssertEqual(citations.first?.label, "Journal evidence")
    }

    func testCitedDaysAreStoredWithTheAnswerWithoutText() throws {
        let context = EvaAssembledContext(
            sections: [try XCTUnwrap(EvaJournalEvidence.section(for: [match]))],
            journalGate: .open,
            journalDays: EvaJournalEvidence.citationDays(for: [match])
        )
        let receipt = try XCTUnwrap(EvaContextReceiptSnapshot.make(
            runtime: cloudRuntime, context: context, question: "What did my journal say?"
        ))
        let data = try XCTUnwrap(receipt.encodedData)
        let decoded = try JSONDecoder.evaCloud.decode(EvaContextReceiptSnapshot.self, from: data)

        XCTAssertEqual(decoded.journalDays, [.init(dayID: dayID, date: date)])
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("private sentence"))
    }

    /// Days were sent as `J-…` before. A "Don't use" from then still holds.
    func testAnOlderExclusionStillKeepsTheDayOut() throws {
        let suite = "JournalCitationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        for reference in ["J-AB12CD34", "LB-AB12CD34"] {
            var exclusions = EvaContextExclusionStore()
            exclusions.exclude(category: "journal", sourceID: reference, defaults: defaults)
            XCTAssertTrue(EvaJournalEvidence.permitted([match], exclusions: exclusions).isEmpty, reference)
        }
        XCTAssertEqual(EvaJournalEvidence.permitted([match], exclusions: EvaContextExclusionStore()), [match])
    }

    private var cloudRuntime: EvaTurnRuntime {
        EvaTurnRuntime(
            provider: .cloud,
            modelName: EvaModelSelection.cloudSentinel,
            route: .chat,
            configurationVersion: 8,
            contractVersion: 3,
            consentRevision: 4,
            grants: [.journal],
            creditReady: true,
            contextBudget: .cloud(inputTokenCap: 4_000, outputTokenCap: 500),
            contextRenderMode: .richCloud,
            outputProcessingPolicy: .cloudValidated,
            timeoutPolicy: .init(firstByteSeconds: 20, inactivitySeconds: 25, resourceSeconds: 75)
        )
    }
}
