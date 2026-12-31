import Foundation

/// What a screen says about Apple Health, in one line.
///
/// HealthKit tells an app when it may not write, and never whether it may read.
/// So only writing is ever described as off; missing readings are "no data".
enum HealthConnectionState: Equatable {
    case connect
    case synced(Date?)
    /// The person turned saving on here and off in the Health app.
    case sharingOff
    /// Still working, or stopped for a reason the outcome names.
    case other(HealthFirstSyncOutcome)

    init(_ outcome: HealthFirstSyncOutcome, statuses: [HealthDomain: HealthDomainStatus] = [:]) {
        let isSharingOff = statuses.values.contains {
            $0.writeEnabled && $0.writeAuthorizations.values.contains(.denied)
        }
        switch outcome {
        case .notRequested, .authorizationFailed:
            self = .connect
        case .ready, .reviewedNoDataYet, .partial:
            if isSharingOff {
                self = .sharingOff
            } else if case let .ready(_, lastSync) = outcome {
                self = .synced(lastSync)
            } else {
                self = .other(outcome)
            }
        case .unavailable, .requesting, .syncing, .protectedDataLocked:
            self = .other(outcome)
        }
    }

    @MainActor
    init(_ store: HealthConnectionStore) {
        self.init(store.presentation, statuses: store.statuses)
    }

    @MainActor
    func text(now: Date = Date(), calendar: Calendar = .current) -> String {
        switch self {
        case .connect: String(localized: "Connect")
        case let .synced(date):
            date.map { String(localized: "Synced \(TrackTodayRows.timeText($0, now: now, calendar: calendar))") }
                ?? String(localized: "Synced")
        case .sharingOff: String(localized: "Sharing off in Settings")
        case let .other(outcome): outcome.summary
        }
    }
}

extension TrackTodayRows {
    /// The Apple Health row, which also knows when saving is off.
    static func health(_ store: HealthConnectionStore, now: Date) -> TrackTodayRow {
        let state = HealthConnectionState(store)
        guard state == .sharingOff else { return health(store.presentation, now: now) }
        return .init(module: .health, value: .fact(state.text(now: now)))
    }
}

/// Today's movement as recorded. No goal is drawn, because nobody set one.
enum HealthMovementFacts {
    struct Fact: Equatable, Identifiable {
        let metric: HealthMetric
        let label: String
        let value: String
        var id: HealthMetric { metric }
    }

    /// Only what Health holds. An absent metric is left out, not dashed.
    static func today(_ aggregates: [HealthMetric: HealthAggregateValue]) -> [Fact] {
        let metrics: [(HealthMetric, String)] = [
            (.steps, String(localized: "Steps")),
            (.activeEnergy, String(localized: "Active kcal")),
            (.walkingRunningDistance, String(localized: "Distance"))
        ]
        return metrics.compactMap { metric, label in
            aggregates[metric].flatMap { aggregate -> Fact? in
                guard aggregate.hasReading else { return nil }
                let value = metric == .walkingRunningDistance
                    ? HealthHubFormat.value(aggregate.value, metric: metric)
                    : aggregate.value.formatted(.number.precision(.fractionLength(0)))
                return Fact(metric: metric, label: label, value: value)
            }
        }
    }
}
