import XCTest
@testable import LifeBoard

final class JournalEvaGateTests: XCTestCase {
    private func policy(locked: Bool = false, permits: Bool = true, confirmed: Bool? = true) -> JournalPrivacyPolicy {
        JournalPrivacyPolicy(
            requiresAuthentication: locked,
            permitsJournalEvidenceForEva: permits,
            confirmedCloudForEva: confirmed
        )
    }

    func testEachClosedGateNamesItsReason() {
        XCTAssertEqual(JournalEvaGate.resolve(policy: policy(locked: true), hasCloudJournalGrant: true), .locked)
        XCTAssertEqual(JournalEvaGate.resolve(policy: policy(permits: false), hasCloudJournalGrant: true), .switchOff)
        XCTAssertEqual(
            JournalEvaGate.resolve(policy: policy(confirmed: nil), hasCloudJournalGrant: true), .switchOff,
            "An older \"on\" that never explained the cloud does not count"
        )
        XCTAssertEqual(JournalEvaGate.resolve(policy: policy(), hasCloudJournalGrant: false), .cloudGrantOff)
    }

    func testTheFirstThingToChangeWins() {
        XCTAssertEqual(
            JournalEvaGate.resolve(policy: policy(locked: true, permits: false), hasCloudJournalGrant: false), .locked
        )
        XCTAssertEqual(
            JournalEvaGate.resolve(policy: policy(permits: false), hasCloudJournalGrant: false), .switchOff
        )
    }

    func testOpenWhenAllThreeHold() {
        XCTAssertEqual(JournalEvaGate.resolve(policy: policy(), hasCloudJournalGrant: true), .open)
    }

    @MainActor
    func testEachClosedGateOffersItsOwnAction() {
        let gates: [JournalEvaGate] = [.open, .locked, .switchOff, .cloudGrantOff]
        XCTAssertEqual(
            gates.compactMap { EvaJournalGateNotice.Copy(gate: $0)?.action },
            ["Open Journal privacy", "Let Eva read", "Turn on Journal"]
        )
    }

    @MainActor
    func testTheAnswerKeepsTheGateOnlyForJournalQuestions() throws {
        func stored(_ gate: JournalEvaGate, _ question: String) throws -> JournalEvaGate? {
            let receipt = try XCTUnwrap(EvaContextReceiptSnapshot.make(
                runtime: cloudRuntime, context: EvaAssembledContext(sections: [], journalGate: gate), question: question
            ))
            let message = Message(role: .assistant, content: "Answer", contextReceiptData: receipt.encodedData)
            return ChatMessageRenderModel(message: message).contextReceipt?.closedJournalGate
        }
        XCTAssertEqual(try stored(.locked, "What did my journal say last week?"), .locked)
        XCTAssertNil(try stored(.locked, "What is due today?"))
        XCTAssertNil(try stored(.open, "What did my journal say last week?"))
    }

    func testReceiptsStoredBeforeTheJournalFieldsStillDecode() throws {
        let old = #"{"categories":[],"configurationVersion":8,"consentRevision":4,"provider":"cloud","route":"chat","timestamp":"2026-09-01T10:00:00Z"}"#
        let receipt = try JSONDecoder.evaCloud.decode(EvaContextReceiptSnapshot.self, from: Data(old.utf8))
        XCTAssertEqual(receipt.consentRevision, 4)
        XCTAssertNil(receipt.closedJournalGate)
        XCTAssertNil(receipt.journalDays)
    }

    private var cloudRuntime: EvaTurnRuntime {
        EvaTurnRuntime(
            provider: .cloud,
            modelName: EvaModelSelection.cloudSentinel,
            route: .chat,
            configurationVersion: 8,
            contractVersion: 3,
            consentRevision: 4,
            grants: [],
            creditReady: true,
            contextBudget: .cloud(inputTokenCap: 4_000, outputTokenCap: 500),
            contextRenderMode: .richCloud,
            outputProcessingPolicy: .cloudValidated,
            timeoutPolicy: .init(firstByteSeconds: 20, inactivitySeconds: 25, resourceSeconds: 75)
        )
    }
}
