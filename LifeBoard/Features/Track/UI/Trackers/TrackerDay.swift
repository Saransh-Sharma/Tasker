import Foundation

/// What a tracker says about today, and what one tap in its row logs.
enum TrackerDay {
    /// A second tap this soon changes the answer just given, not adds another.
    static let sameAnswerWindow: TimeInterval = 10 * 60

    enum Control: Equatable {
        /// "+1"
        case plusOne
        case yesNo
        case scale(ClosedRange<Double>)
        /// Amounts, words and choices open the form.
        case form
    }

    static func control(for tracker: TrackerDefinitionValue) -> Control {
        switch tracker.effectiveValueType {
        case .count: return .plusOne
        case .boolean: return .yesNo
        case .rating:
            let low = tracker.rangeMin ?? 1
            return .scale(low...max(low, tracker.rangeMax ?? max(5, low + 1)))
        case .quantity, .duration, .text, .choice, .timestamp: return .form
        }
    }

    /// Today's logs, newest first.
    static func logs(
        of tracker: TrackerDefinitionValue,
        in entries: [TrackerEntryValue],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [TrackerEntryValue] {
        entries.filter { $0.trackerID == tracker.id && calendar.isDate($0.timestamp, inSameDayAs: now) }
            .sorted { $0.timestamp > $1.timestamp }
    }

    /// "2 cups today", "Yes today", "4 of 5 today". Nil on a day with no log:
    /// nothing recorded is unknown, never 0.
    static func fact(
        for tracker: TrackerDefinitionValue,
        in entries: [TrackerEntryValue],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        let today = logs(of: tracker, in: entries, now: now, calendar: calendar)
        guard let latest = today.first else { return nil }
        switch tracker.effectiveValueType {
        case .boolean:
            guard let answer = boolean(latest) else { return nil }
            return answer ? String(localized: "Yes today") : String(localized: "No today")
        case .rating:
            guard let value = total(tracker, today) else { return nil }
            let shown = value.formatted(.number.precision(.fractionLength(0...1)))
            guard case let .scale(range) = control(for: tracker) else { return nil }
            return String(localized: "\(shown) of \(range.upperBound.formatted()) today")
        case .duration:
            return total(tracker, today).map { String(localized: "\(LifeBoardDuration.text(seconds: $0)) today") }
        case .count, .quantity:
            guard let value = total(tracker, today) else { return nil }
            let shown = value.formatted(.number.precision(.fractionLength(0...1)))
            guard let unit = tracker.unitLabel, unit.isEmpty == false else {
                return String(localized: "\(shown) today")
            }
            return String(localized: "\(shown) \(unit) today")
        case .choice:
            if case let .choice(choice) = latest.value { return String(localized: "\(choice) today") }
            return nil
        case .text, .timestamp:
            return String(localized: "Logged \(latest.timestamp.formatted(date: .omitted, time: .shortened))")
        }
    }

    /// One more than today's count. A tracker that adds its logs up gets a log
    /// of 1; one that keeps its latest value gets the next value.
    static func nextCount(
        for tracker: TrackerDefinitionValue,
        in entries: [TrackerEntryValue],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Int? {
        let next: Double = switch tracker.effectiveAggregation {
        case .sum, .count: 1
        case .latest, .average, .minimum, .maximum:
            1 + (logs(of: tracker, in: entries, now: now, calendar: calendar).first.flatMap(number) ?? 0)
        }
        guard next >= tracker.rangeMin ?? 0, next <= tracker.rangeMax ?? .greatestFiniteMagnitude else { return nil }
        return Int(next)
    }

    /// Where a scale goes from here. With nothing logged today, the first tap
    /// records the last value given on any day, or the end of the scale.
    static func nextRating(
        for tracker: TrackerDefinitionValue,
        in entries: [TrackerEntryValue],
        step: Double,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Double? {
        guard case let .scale(range) = control(for: tracker) else { return nil }
        if let current = logs(of: tracker, in: entries, now: now, calendar: calendar).first.flatMap(number) {
            let next = current + step
            return range.contains(next) ? next : nil
        }
        let last = entries.filter { $0.trackerID == tracker.id }
            .max { $0.timestamp < $1.timestamp }
            .flatMap(number)
        return min(range.upperBound, max(range.lowerBound, last ?? range.lowerBound))
    }

    /// The log a second tap changes, if the first was just now.
    static func answerJustGiven(
        for tracker: TrackerDefinitionValue,
        in entries: [TrackerEntryValue],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TrackerEntryValue? {
        logs(of: tracker, in: entries, now: now, calendar: calendar).first {
            (0...sameAnswerWindow).contains(now.timeIntervalSince($0.timestamp))
        }
    }

    static func boolean(_ entry: TrackerEntryValue) -> Bool? {
        if case let .boolean(answer) = entry.value { return answer }
        return entry.booleanValue
    }

    static func number(_ entry: TrackerEntryValue) -> Double? {
        switch entry.value {
        case let .count(value): Double(value)
        case let .quantity(value, _), let .rating(value), let .duration(value): value
        default: entry.numericValue
        }
    }

    /// Today's value the way the tracker combines its logs.
    private static func total(_ tracker: TrackerDefinitionValue, _ today: [TrackerEntryValue]) -> Double? {
        let numbers = today.compactMap(number)
        guard let latest = numbers.first else { return nil }
        return switch tracker.effectiveAggregation {
        case .latest: latest
        case .sum: numbers.reduce(0, +)
        case .average: numbers.reduce(0, +) / Double(numbers.count)
        case .minimum: numbers.min()
        case .maximum: numbers.max()
        case .count: Double(today.count)
        }
    }
}
