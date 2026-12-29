import Foundation
import LifeBoardUI

/// The one fact a goal shows.
enum GoalFact {
    static func isMeasured(_ goal: GoalDefinition) -> Bool {
        [.count, .quantity, .duration].contains(goal.type)
    }

    /// "5 of 12 books". `nil` while nothing is recorded, never "0%".
    static func amount(_ goal: GoalDefinition, progress: GoalProgressSnapshot?) -> String? {
        guard isMeasured(goal), let current = progress?.currentValue else { return nil }
        guard let target = goal.targetValue else { return value(current, of: goal) }
        // Counting down, "75 of 70" would read as done.
        if let start = goal.baselineValue, start > target {
            return String(localized: "\(value(current, of: goal)) · target \(value(target, of: goal))")
        }
        if goal.type == .duration {
            return String(localized: "\(LifeBoardDuration.text(seconds: current)) of \(LifeBoardDuration.text(seconds: target))")
        }
        return String(localized: "\(current.formatted()) of \(value(target, of: goal))")
    }

    /// "35 pages", or "35 min" for time.
    static func value(_ value: Double, of goal: GoalDefinition) -> String {
        if goal.type == .duration { return LifeBoardDuration.text(seconds: value) }
        return [value.formatted(), goal.unitLabel ?? ""].filter { $0.isEmpty == false }.joined(separator: " ")
    }

    /// Nothing linked and nothing recorded, on a goal still being worked on.
    static func isUnplanned(_ goal: GoalDefinition, links: [GoalLink], progress: GoalProgressSnapshot?) -> Bool {
        guard goal.effectiveStatus == .active || goal.effectiveStatus == .revised else { return false }
        let hasPlan = links.contains { $0.goalID == goal.id && GoalManualProgress.isManual($0) == false }
        return hasPlan == false && amount(goal, progress: progress) == nil
    }

    static func line(_ goal: GoalDefinition, links: [GoalLink], progress: GoalProgressSnapshot?) -> String {
        let fact: String
        if let amount = amount(goal, progress: progress) {
            fact = amount
        } else if isUnplanned(goal, links: links, progress: progress) {
            fact = String(localized: "Nothing planned")
        } else if goal.type == .completion, let done = progress?.currentValue, let total = progress?.targetValue {
            fact = String(localized: "\(done.formatted()) of \(total.formatted()) done")
        } else if goal.type == .targetDate, progress?.currentValue == 1 {
            fact = String(localized: "Done")
        } else {
            fact = String(localized: "Nothing logged")
        }
        guard goal.effectiveStatus != .active, goal.effectiveStatus != .revised else { return fact }
        return String(localized: "\(goal.effectiveStatus.displayName) · \(fact)")
    }

    /// Home's line: the goal's name, then the fact Track shows. With nothing
    /// recorded it is the name and target, or the name alone.
    static func homeLine(_ goal: GoalDefinition, links: [GoalLink], progress: GoalProgressSnapshot?) -> String {
        if let current = progress?.currentValue, isMeasured(goal) || current > 0 {
            return "\(goal.title) · \(line(goal, links: links, progress: progress))"
        }
        guard isMeasured(goal), let target = goal.targetValue else { return goal.title }
        return String(localized: "\(goal.title) · target \(value(target, of: goal))")
    }

    /// The ring is drawn only for recorded progress.
    static func homePayload(_ progress: GoalProgressSnapshot?) -> HomeCardPayload {
        guard let progress, let fraction = progress.progressFraction,
              let current = progress.currentValue, let target = progress.targetValue else { return .none }
        return .progress(fraction: fraction, label: String(localized: "\(current.formatted()) of \(target.formatted())"))
    }

    static func due(_ goal: GoalDefinition) -> String? {
        goal.targetDate.map { String(localized: "Due \($0.formatted(.dateTime.month(.abbreviated).day()))") }
    }
}

extension GoalManualProgress {
    /// The task made while "Plan a task" was open. Two at once is a guess.
    static func plannedTask(before: Set<UUID>, after: [UUID]) -> UUID? {
        let added = after.filter { before.contains($0) == false }
        return added.count == 1 ? added.first : nil
    }
}
