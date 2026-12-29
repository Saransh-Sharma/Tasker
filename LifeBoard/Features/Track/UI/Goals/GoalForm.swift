import Foundation

/// What the goal composer holds: a name, a target and a date. The type follows
/// from them, so nobody is asked for it.
struct GoalForm: Equatable {
    static let measures: [GoalType] = [.count, .quantity, .duration]

    var title: String
    /// Blank for a goal that is simply done or not.
    var target: String
    var unit: String
    var hasDate: Bool
    var date: Date

    // Under More.
    var measure: GoalType
    var start: String
    var intent: GoalIntent
    var confidence: GoalConfidence?
    var checkInCadence: GoalCheckInCadence
    var whyItMatters: String

    private let areaID: UUID?
    /// A goal made as "By a date" stays one while it has a date and no target.
    private let wasDateGoal: Bool

    init(existing: GoalDefinition? = nil, now: Date = Date()) {
        let draft = existing.map { GoalDraft(goal: $0) }
        let measure = existing.map(\.type).flatMap { Self.measures.contains($0) ? $0 : nil } ?? .count
        let scale = Self.scale(measure)
        title = draft?.title ?? ""
        target = draft?.targetValue.map { GoalNumber.text($0 / scale) } ?? ""
        unit = measure == .duration ? "" : draft?.unitLabel ?? ""
        hasDate = draft?.targetDate != nil
        date = draft?.targetDate ?? Self.defaultDate(now: now)
        self.measure = measure
        start = draft?.baselineValue.map { GoalNumber.text($0 / scale) } ?? ""
        intent = draft?.intent ?? .outcome
        confidence = draft?.confidence
        checkInCadence = draft?.checkInCadence ?? .weekly
        whyItMatters = draft?.whyItMatters ?? ""
        areaID = draft?.areaID
        wasDateGoal = existing?.type == .targetDate
    }

    static func defaultDate(now: Date = Date()) -> Date {
        Calendar.current.date(byAdding: .month, value: 1, to: now) ?? now
    }

    /// Time is typed in minutes and stored in seconds.
    private static func scale(_ measure: GoalType) -> Double { measure == .duration ? 60 : 1 }

    var hasTarget: Bool { Self.isBlank(target) == false }

    var type: GoalType {
        if hasTarget { return measure }
        return wasDateGoal && hasDate ? .targetDate : .completion
    }

    var canCommit: Bool {
        guard Self.isBlank(title) == false else { return false }
        guard hasTarget else { return true }
        guard let target = GoalNumber.value(target), target > 0 else { return false }
        return Self.isBlank(start) || GoalNumber.value(start).map { $0 != target } == true
    }

    var draft: GoalDraft {
        let scale = Self.scale(measure)
        let label = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        let unitLabel: String? = measure == .duration ? "seconds" : (label.isEmpty ? nil : label)
        return GoalDraft(
            areaID: areaID,
            title: title,
            type: type,
            intent: intent,
            targetValue: hasTarget ? GoalNumber.value(target).map { $0 * scale } : nil,
            baselineValue: hasTarget ? GoalNumber.value(start).map { $0 * scale } : nil,
            unitLabel: hasTarget ? unitLabel : nil,
            targetDate: hasDate ? date : nil,
            confidence: confidence,
            whyItMatters: whyItMatters,
            checkInCadence: checkInCadence
        )
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
