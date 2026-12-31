import XCTest
@testable import LifeBoard

final class EvaWriteClaimDetectorTests: XCTestCase {
    private func corrected(_ reply: String, _ applied: [EvaWriteClaimDetector.AppliedChange] = []) -> String {
        EvaWriteClaimDetector.corrected(reply, applied: applied)
    }

    func testClaimsAndNonClaims() {
        for claim in [
            "I moved “Send the lease” to Friday.",
            "I’ve added two tasks for tomorrow.",
            "I have just rescheduled it.",
            "I went ahead and deleted the duplicates.",
            "Your task has been moved to tomorrow.",
            "- Moved “Report” to Friday",
            "Moved Send the lease to tomorrow.",
            "It’s now scheduled for 3 PM.",
            "Done!"
        ] {
            XCTAssertEqual(corrected(claim), "No changes made", claim)
        }
        for statement in [
            "I can move it",
            "You moved it yesterday",
            "Would you like me to move it to Friday?",
            "I haven’t moved anything.",
            "“Report” has been moved 3 times.",
            "If I moved it to 3 PM, you would have an hour free.",
            "3 tasks have been completed today.",
            "Completed 3 tasks today.",
            "Set the timer for 25 min.",
            "I’ve put together a plan.",
            "I created a short plan for the afternoon.",
            "Done: 3 tasks",
            "Send the lease. It is due at noon."
        ] {
            XCTAssertEqual(corrected(statement), statement)
        }
    }

    func testOnlyTheClaimIsReplaced() {
        XCTAssertEqual(
            corrected("Send the lease is due at noon. I moved it to 11:00. I also added a reminder."),
            "Send the lease is due at noon. No changes made."
        )
    }

    func testChangesTheAppMadeStand() {
        let applied = [EvaWriteClaimDetector.AppliedChange(title: "Send the lease", actions: [.move])]
        for reply in ["I moved Send the lease to Friday.", "I moved it to Friday."] {
            XCTAssertEqual(corrected(reply, applied), reply)
        }
        XCTAssertEqual(corrected("I moved “Report” to Friday.", applied), "No changes made")
        XCTAssertEqual(corrected("I deleted it.", applied), "No changes made")
    }
}
