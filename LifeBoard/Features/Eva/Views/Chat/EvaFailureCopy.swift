import Foundation
import LifeBoardDomain
import LifeBoardUI

/// Why a turn got no answer, as far as the app can tell.
enum ChatGenerationFailureKind: Equatable, Sendable {
    case offline
    case noReply(seconds: Int)
    case limit(resetsAt: Date?)
    case noModel
    case other

    /// `terminationReason` is what the evaluator recorded for this turn; `nil`
    /// means the turn stopped before a request was made.
    static func resolve(
        terminationReason: String?,
        usesCloud: Bool,
        hasLocalModel: Bool,
        quota: EvaQuotaState?
    ) -> ChatGenerationFailureKind {
        switch terminationReason.flatMap(EvaCloudFailureReason.init(rawValue:)) {
        case .offline: return .offline
        case .noReply: return .noReply(seconds: EvaCloudFailureReason.replyTimeoutSeconds)
        case .limit: return .limit(resetsAt: quota?.nextAvailableAt)
        case .other: return .other
        case nil: break
        }
        guard terminationReason == nil else { return .other }
        if usesCloud == false { return hasLocalModel ? .other : .noModel }
        if let quota, quota.remaining <= 0 { return .limit(resetsAt: quota.nextAvailableAt) }
        return .other
    }
}

/// The evaluator keeps its reason as text, so the raw values are that text.
enum EvaCloudFailureReason: String, Equatable, Sendable {
    case offline = "cloud_failed_offline"
    case noReply = "cloud_failed_no_reply"
    case limit = "cloud_failed_limit"
    case other = "cloud_failed"

    /// One URLSession timeout covers the first byte and every quiet gap after it.
    static let replyTimeoutSeconds = 20

    init(error: any Error) {
        if let envelope = error as? EvaErrorEnvelope {
            self = envelope.code == "daily_quota_exhausted" ? .limit : .other
            return
        }
        if let provider = error as? EvaProviderError, case .creditsExhausted = provider {
            self = .limit
            return
        }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: self = .offline
        case .timedOut: self = .noReply
        default: self = .other
        }
    }
}

/// A failure as a label and one action. Never a paragraph.
struct EvaFailureCopy: Equatable {
    enum Action: Equatable {
        case tryAgain, runHere, setUpHere, chooseModel, openHealth

        @MainActor
        var title: String {
            switch self {
            case .tryAgain: String(localized: "Try again")
            case .runHere: String(localized: "Run on \(DeviceNoun.this)")
            case .setUpHere: String(localized: "Set up offline")
            case .chooseModel: String(localized: "Choose model")
            case .openHealth: String(localized: "Open Health")
            }
        }
    }

    let label: String
    let action: Action

    /// `message` is the app's own sentence for a failure outside the table.
    static func row(
        for kind: ChatGenerationFailureKind,
        message: String = "",
        canRunHere: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> EvaFailureCopy {
        switch kind {
        case .offline:
            .init(label: String(localized: "Offline · not sent"), action: canRunHere ? .runHere : .tryAgain)
        case .noReply(let seconds):
            .init(label: String(localized: "No reply after \(seconds) s"), action: .tryAgain)
        case .limit(let resetsAt):
            .init(
                label: limitLabel(resetsAt: resetsAt, now: now, calendar: calendar),
                action: canRunHere ? .runHere : .setUpHere
            )
        case .noModel:
            .init(label: String(localized: "No model downloaded"), action: .chooseModel)
        case .other:
            .init(label: shortLabel(message), action: .tryAgain)
        }
    }

    static func limitLabel(resetsAt: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let resetsAt, resetsAt > now else { return String(localized: "Limit reached") }
        let time = EvaEmptyStateFacts.clock(resetsAt, calendar: calendar)
        if calendar.isDate(resetsAt, inSameDayAs: now) { return String(localized: "Limit reached · resets \(time)") }
        let day = resetsAt.formatted(Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ).weekday(.abbreviated))
        return String(localized: "Limit reached · resets \(day) \(time)")
    }

    /// Several records answer to the name; the list under it is the action.
    static func ambiguous(_ candidates: [EvaRecordReference]) -> String {
        let count = candidates.count
        guard let first = candidates.first,
              candidates.allSatisfy({ $0.title == first.title && $0.kind == first.kind }) else {
            return String(localized: "\(count) matches")
        }
        return switch first.kind {
        case .task: String(localized: "\(count) tasks named \(first.title)")
        case .note: String(localized: "\(count) notes named \(first.title)")
        default: String(localized: "\(count) matches for \(first.title)")
        }
    }

    /// `subject` is the record in the person's words: "sleep".
    static func noData(_ subject: String, since date: Date, calendar: Calendar = .current) -> EvaFailureCopy {
        let day = date.formatted(Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ).month(.abbreviated).day())
        return .init(label: String(localized: "No \(subject) data since \(day)"), action: .openHealth)
    }

    /// "Couldn’t save the plan. Try again." → "Couldn’t save the plan": the
    /// fix is the button. Anything longer or worded by a server is not shown.
    private static func shortLabel(_ message: String) -> String {
        let first = message.split(separator: ".", maxSplits: 1).first.map(String.init) ?? ""
        let isShort = first.hasPrefix("Couldn’t") && first.split(separator: " ").count <= 6
        return isShort ? first : String(localized: "Couldn’t get a reply")
    }
}
