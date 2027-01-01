import Foundation

/// One module's line on Track › Today: its name and one fact, or its one
/// action when nothing is recorded. An absent value is never drawn as 0 or "—".
struct TrackTodayRow: Identifiable, Equatable {
    enum Module: String {
        case water, medication, routines, fasting, mood, health
    }

    enum Value: Equatable {
        case fact(String)
        case action(String)

        var text: String {
            switch self {
            case let .fact(text), let .action(text): text
            }
        }
    }

    let module: Module
    let value: Value

    var id: Module { module }

    var title: String {
        switch module {
        case .water: String(localized: "Water")
        case .medication: String(localized: "Medication")
        case .routines: String(localized: "Routines")
        case .fasting: String(localized: "Fasting")
        case .mood: String(localized: "Mood")
        case .health: String(localized: "Apple Health")
        }
    }

    var symbol: String {
        switch module {
        case .water: "drop.fill"
        case .medication: "pills"
        case .routines: "list.bullet.rectangle"
        case .fasting: "timer"
        case .mood: "face.smiling"
        case .health: "heart.text.clipboard"
        }
    }

    var identifier: String {
        module == .health ? "track.healthSummary" : "track.today.\(module.rawValue)"
    }
}

@MainActor
enum TrackTodayRows {
    static func water(
        amount: Double?, target: Double?, unit: HydrationUnit = WaterUnit.load()
    ) -> TrackTodayRow {
        let amount = amount.flatMap { $0 > 0 ? $0 : nil }
        let target = target.flatMap { $0 > 0 ? $0 : nil }
        let value: TrackTodayRow.Value = switch (amount, target) {
        case let (amount?, target?):
            .fact(String(localized: "\(WaterAmounts.number(milliliters: amount, in: unit)) of \(WaterAmounts.text(milliliters: target, in: unit))"))
        case let (amount?, nil):
            .fact(String(localized: "\(WaterAmounts.text(milliliters: amount, in: unit)) · no target"))
        case let (nil, target?):
            .fact(String(localized: "Target \(WaterAmounts.text(milliliters: target, in: unit))"))
        case (nil, nil):
            .action(String(localized: "Set target"))
        }
        return .init(module: .water, value: value)
    }

    /// `openDoses` are today's doses still to log, including later ones.
    static func medication(
        medications: [MedicationDefinitionValue],
        schedules: [MedicationScheduleValue],
        openDoses: [MedicationEventValue],
        now: Date,
        calendar: Calendar = .current
    ) -> TrackTodayRow {
        let active = medications.filter { $0.isArchived == false }
        let due = dueDoses(openDoses, now: now)
        if due.isEmpty == false {
            return .init(module: .medication, value: .fact(String(localized: "\(due.count) due")))
        }
        guard active.isEmpty == false else {
            return .init(module: .medication, value: .action(String(localized: "Add")))
        }
        // Today's doses are already in `openDoses`. Asking a schedule about
        // today would bring back a dose that was taken early.
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let scheduled = schedules.compactMap { schedule in
            active.first { $0.id == schedule.medicationID }.flatMap { medication in
                MedicationDoseSchedule.nextDose(for: schedule, of: medication, after: tomorrow, calendar: calendar)
            }
        }
        if let next = (openDoses + scheduled).map(\.scheduledAt).min() {
            let text = MedicationDoseSchedule.nextDoseText(next, now: now, calendar: calendar)
            return .init(module: .medication, value: .fact(text))
        }
        let count = active.count
        return .init(module: .medication, value: .fact(
            count == 1 ? String(localized: "1 medication") : String(localized: "\(count) medications")
        ))
    }

    static func medication(store: TrackFoundationStore, now: Date) -> TrackTodayRow {
        medication(
            medications: store.medications,
            schedules: store.medicationSchedules,
            openDoses: store.snapshot.unresolvedMedicationEvents,
            now: now
        )
    }

    static func dueDoses(_ openDoses: [MedicationEventValue], now: Date) -> [MedicationEventValue] {
        openDoses.filter { $0.scheduledAt <= now }
    }

    static func routines(due: [RoutineDefinition], all: [RoutineDefinition]) -> TrackTodayRow {
        let active = all.filter { $0.isArchived == false }
        let value: TrackTodayRow.Value = if let only = due.first, due.count == 1 {
            .fact("\(only.title) · \(only.factLine)")
        } else if due.isEmpty == false {
            .fact(String(localized: "\(due.count) due now"))
        } else if active.isEmpty {
            .action(String(localized: "New routine"))
        } else if let only = active.first, active.count == 1 {
            .fact("\(only.title) · \(only.factLine)")
        } else {
            .fact(String(localized: "\(active.count) routines"))
        }
        return .init(module: .routines, value: value)
    }

    /// With nothing running, the row starts `last` again, or the first fast.
    static func fasting(
        active: FastingSessionValue?, last: FastingRepeat? = nil, now: Date, calendar: Calendar = .current
    ) -> TrackTodayRow {
        guard let active else {
            return .init(module: .fasting, value: .action(last?.title ?? String(localized: "Start fast")))
        }
        guard let target = active.targetDuration, target > 0 else {
            let start = timeText(active.startedAt, now: now, calendar: calendar)
            return .init(module: .fasting, value: .fact(String(localized: "Since \(start)")))
        }
        let end = active.startedAt.addingTimeInterval(target)
        let time = timeText(end, now: now, calendar: calendar)
        return .init(module: .fasting, value: .fact(
            end > now ? String(localized: "\(LifeBoardDuration.text(seconds: active.elapsed(at: now))) · Ends \(time)") : String(localized: "Target met \(time)")
        ))
    }

    /// Only once a mood is logged today; the Log grid holds the action.
    static func mood(checkIns: [MoodEnergyCheckInValue], now: Date, calendar: Calendar = .current) -> TrackTodayRow? {
        guard let latest = checkIns.max(by: { $0.createdAt < $1.createdAt }),
              calendar.isDate(latest.createdAt, inSameDayAs: now) else { return nil }
        let time = timeText(latest.createdAt, now: now, calendar: calendar)
        return .init(module: .mood, value: .fact("\(FolioFeeling.word(for: latest.mood)) · \(time)"))
    }

    static func health(_ outcome: HealthFirstSyncOutcome, now: Date, calendar: Calendar = .current) -> TrackTodayRow {
        let value: TrackTodayRow.Value = switch outcome {
        case .notRequested, .authorizationFailed: .action(String(localized: "Connect"))
        case .requesting: .fact(String(localized: "Connecting…"))
        case .syncing: .fact(String(localized: "Syncing…"))
        case let .ready(_, lastSync):
            .fact(lastSync.map { String(localized: "Synced \(timeText($0, now: now, calendar: calendar))") }
                ?? String(localized: "Synced"))
        case .reviewedNoDataYet: .fact(String(localized: "No data yet"))
        case .partial: .fact(String(localized: "Partly synced"))
        case .protectedDataLocked: .fact(String(localized: "Paused while locked"))
        case .unavailable: .fact(String(localized: "Not available"))
        }
        return .init(module: .health, value: value)
    }

    /// "9:38 AM" today, "Mon 9:38 AM" within a week, else "Dec 3".
    static func timeText(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        return abs(days) < 7
            ? date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
            : date.formatted(.dateTime.month(.abbreviated).day())
    }
}
