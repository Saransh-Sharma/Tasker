import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class EvaFailureCopyTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private func row(_ kind: ChatGenerationFailureKind, _ message: String = "", canRunHere: Bool = true, now: Date = Date()) -> EvaFailureCopy {
        .row(for: kind, message: message, canRunHere: canRunHere, now: now, calendar: calendar)
    }

    func testEachFailure() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 15))!
        let reset = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 18, minute: 40))!
        let time = EvaEmptyStateFacts.clock(reset, calendar: calendar)

        XCTAssertEqual(row(.offline), .init(label: "Offline · not sent", action: .runHere))
        XCTAssertEqual(row(.offline, canRunHere: false).action, .tryAgain)
        XCTAssertEqual(
            row(.noReply(seconds: EvaCloudFailureReason.replyTimeoutSeconds)),
            .init(label: "No reply after 20 s", action: .tryAgain)
        )
        XCTAssertEqual(
            row(.limit(resetsAt: reset), now: now),
            .init(label: "Limit reached · resets \(time)", action: .runHere)
        )
        XCTAssertEqual(row(.limit(resetsAt: nil), canRunHere: false), .init(label: "Limit reached", action: .setUpHere))
        XCTAssertEqual(row(.noModel).action, .chooseModel)
        XCTAssertEqual(
            EvaFailureCopy.noData("sleep", since: calendar.date(from: DateComponents(year: 2026, month: 12, day: 3))!, calendar: calendar),
            .init(label: "No sleep data since Dec 3", action: .openHealth)
        )
        let reports = (0..<2).map { _ in EvaRecordReference(kind: .task, recordID: UUID(), title: "Report") }
        XCTAssertEqual(EvaFailureCopy.ambiguous(reports), "2 tasks named Report")
    }

    func testOtherFailuresStayALabel() {
        XCTAssertEqual(row(.other, "Couldn’t save the plan. Try again.").label, "Couldn’t save the plan")
        XCTAssertEqual(
            row(.other, "The upstream model returned a response that could not be decoded.").label,
            "Couldn’t get a reply"
        )
    }

    /// The number on screen is the one the transport uses.
    func testReplyTimeoutMatchesTheTransport() {
        XCTAssertEqual(
            EvaCloudTransport.makeInferenceSession().configuration.timeoutIntervalForRequest,
            TimeInterval(EvaCloudFailureReason.replyTimeoutSeconds)
        )
    }

    func testReasonsAreReadFromTheError() {
        XCTAssertEqual(EvaCloudFailureReason(error: URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(EvaCloudFailureReason(error: URLError(.timedOut)), .noReply)
        XCTAssertEqual(EvaCloudFailureReason(error: EvaProviderError.creditsExhausted(nil)), .limit)
        XCTAssertEqual(EvaCloudFailureReason(error: EvaProviderError.invalidResponse), .other)
        XCTAssertEqual(
            ChatGenerationFailureKind.resolve(
                terminationReason: EvaCloudFailureReason.noReply.rawValue,
                usesCloud: true, hasLocalModel: false, quota: nil
            ),
            .noReply(seconds: 20)
        )
    }
}
