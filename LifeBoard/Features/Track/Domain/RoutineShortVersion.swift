import Foundation

/// How much of a routine a run covers.
enum RoutineLength: CaseIterable, Hashable, Sendable {
    case full
    case short
}

extension RoutineStep {
    var isKeptInShort: Bool { keepInShort == true }

    /// The step's own time plus any minutes added while it ran.
    var plannedDuration: TimeInterval {
        max(0, duration ?? 0) + max(0, addedDuration ?? 0)
    }
}

extension RoutineDefinition {
    var totalDuration: TimeInterval {
        steps.reduce(0) { $0 + $1.plannedDuration }
    }

    /// The kept steps with their own times. Nil when nothing is kept, or when
    /// everything is and the two would be the same.
    var shortVersion: RoutineDefinition? {
        let kept = steps.filter(\.isKeptInShort)
        guard kept.isEmpty == false, kept.count < steps.count else { return nil }
        let ids = Set(kept.map(\.id))
        var short = self
        short.steps = kept.map { step in
            var value = step
            // A branch to a step this version leaves out goes to the next one.
            value.branches.removeAll { ids.contains($0.destinationStepID) == false }
            return value
        }
        return short
    }

    func limited(to length: RoutineLength) -> RoutineDefinition {
        switch length {
        case .full: self
        case .short: shortVersion ?? self
        }
    }

    /// "24 min", or "3 steps" when no step has a time.
    var lengthText: String {
        durationText ?? stepCountText
    }

    /// "3 steps · 12 min", or "3 steps" when no step has a time.
    var factLine: String {
        durationText.map { "\(stepCountText) · \($0)" } ?? stepCountText
    }

    private var durationText: String? {
        totalDuration > 0 ? LifeBoardDuration.text(minutes: max(1, Int((totalDuration / 60).rounded()))) : nil
    }

    private var stepCountText: String {
        steps.count == 1 ? String(localized: "1 step") : String(localized: "\(steps.count) steps")
    }
}

public extension RoutineRun {
    var effectivePausedDuration: TimeInterval {
        max(0, accumulatedPausedDuration ?? 0)
    }

    var effectiveCurrentStepPausedDuration: TimeInterval {
        max(0, currentStepPausedDuration ?? 0)
    }
}

extension RoutineRun {
    var currentStep: RoutineStep? {
        versionSnapshot.steps.first { $0.id == currentStepID }
    }

    /// 1 for the first step.
    var currentPosition: Int {
        (versionSnapshot.steps.firstIndex { $0.id == currentStepID } ?? 0) + 1
    }

    /// Whether the run takes its routine off the day's list, whichever length
    /// it was. A run ended before its first step did nothing.
    func counts(on date: Date, calendar: Calendar) -> Bool {
        status != .abandoned && calendar.isDate(startedAt, inSameDayAs: date)
    }

    private func currentStepElapsed(at date: Date) -> TimeInterval {
        let began = events.last?.occurredAt ?? startedAt
        return max(0, (pausedAt ?? date).timeIntervalSince(began) - effectiveCurrentStepPausedDuration)
    }

    func currentStepTimeLeft(at date: Date) -> TimeInterval {
        guard let currentStep else { return 0 }
        return max(0, currentStep.plannedDuration - currentStepElapsed(at: date))
    }

    /// When the run ends if it goes on from now. Steps keep their own times, so
    /// a late start or a pause moves the end. Nil with no timed step left.
    func projectedEnd(at date: Date) -> Date? {
        guard let currentStep else { return nil }
        let later = versionSnapshot.steps
            .filter { ($0.ordinal, $0.id.uuidString) > (currentStep.ordinal, currentStep.id.uuidString) }
            .reduce(0) { $0 + $1.plannedDuration }
        let remaining = currentStepTimeLeft(at: date) + later
        return remaining > 0 ? date.addingTimeInterval(remaining) : nil
    }

    /// The end as a surface that is not updated can show it: only while a
    /// running timer is what decides it.
    func fixedEnd(at date: Date) -> Date? {
        status == .running && currentStepTimeLeft(at: date) > 0 ? projectedEnd(at: date) : nil
    }

    /// Adds time to this run's current step. The routine itself is unchanged.
    func extendingCurrentStep(by seconds: TimeInterval, at date: Date) -> RoutineRun {
        guard let index = versionSnapshot.steps.firstIndex(where: { $0.id == currentStepID }) else { return self }
        let step = versionSnapshot.steps[index]
        // Once the timer has run out, the added minute starts now.
        let overrun = max(0, currentStepElapsed(at: date) - step.plannedDuration)
        var updated = self
        updated.versionSnapshot.steps[index].addedDuration = max(0, step.addedDuration ?? 0) + overrun + seconds
        updated.updatedAt = date
        return updated
    }
}
