import SwiftUI
import XCTest
@testable import LifeBoard

/// Each care module says one fact, or offers its one action.
@MainActor
final class TrackTodayRowsTests: XCTestCase {
    private let calendar = Calendar.current
    private lazy var now = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: Date()) ?? Date()

    // MARK: Water

    func testWaterFacts() {
        XCTAssertEqual(
            TrackTodayRows.water(amount: 750, target: 2_000, unit: .milliliters).value,
            .fact("750 of \(TrackSectionCopy.milliliters(2_000))")
        )
        XCTAssertEqual(
            TrackTodayRows.water(amount: 750, target: nil, unit: .milliliters).value,
            .fact("\(TrackSectionCopy.milliliters(750)) · no target")
        )
    }

    func testWaterWithNothingLoggedIsNeverZero() {
        XCTAssertEqual(TrackTodayRows.water(amount: nil, target: nil).value, .action("Set target"))
        XCTAssertEqual(TrackTodayRows.water(amount: 0, target: nil).value, .action("Set target"))
        XCTAssertEqual(
            TrackTodayRows.water(amount: 0, target: 2_000, unit: .milliliters).value,
            .fact("Target \(TrackSectionCopy.milliliters(2_000))")
        )
    }

    // MARK: Medication

    func testMedicationCountsDueDosesBeforeTheNextOne() {
        let medication = makeMedication()
        let row = medicationRow([medication], doses: [
            dose(of: medication, hoursFromNow: -2),
            dose(of: medication, hoursFromNow: 7)
        ])
        XCTAssertEqual(row.value, .fact("1 due"))
    }

    func testMedicationShowsTodaysNextDose() {
        let medication = makeMedication()
        let next = dose(of: medication, hoursFromNow: 7)
        XCTAssertEqual(
            medicationRow([medication], doses: [next]).value,
            .fact(MedicationDoseSchedule.nextDoseText(next.scheduledAt, now: now, calendar: calendar))
        )
    }

    /// The 8:00 PM dose taken at 2:00 PM leaves no open dose today, and the
    /// schedule must not offer it again.
    func testADoseTakenEarlyIsNotNext() throws {
        let medication = makeMedication()
        let schedule = MedicationScheduleValue(
            medicationID: medication.id, windowStartMinutes: 20 * 60, windowEndMinutes: 21 * 60
        )
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: now))
        let next = try XCTUnwrap(calendar.date(bySettingHour: 20, minute: 0, second: 0, of: tomorrow))
        XCTAssertEqual(
            medicationRow([medication], schedules: [schedule], doses: []).value,
            .fact(MedicationDoseSchedule.nextDoseText(next, now: now, calendar: calendar))
        )
    }

    func testMedicationWithoutASchedule() {
        XCTAssertEqual(medicationRow([], doses: []).value, .action("Add"))
        XCTAssertEqual(medicationRow([makeMedication()], doses: []).value, .fact("1 medication"))
    }

    func testOnlyDosesWhoseTimeHasComeAreDue() {
        let medication = makeMedication()
        let past = dose(of: medication, hoursFromNow: -1)
        XCTAssertEqual(
            TrackTodayRows.dueDoses([past, dose(of: medication, hoursFromNow: 1)], now: now).map(\.id),
            [past.id]
        )
    }

    // MARK: Routines, fasting, mood

    func testRoutineFacts() {
        let morning = RoutineDefinition(title: "Morning", steps: [])
        let evening = RoutineDefinition(title: "Evening", steps: [])
        XCTAssertEqual(TrackTodayRows.routines(due: [], all: []).value, .action("New routine"))
        XCTAssertEqual(TrackTodayRows.routines(due: [], all: [morning, evening]).value, .fact("2 routines"))
        XCTAssertEqual(TrackTodayRows.routines(due: [morning, evening], all: [morning, evening]).value, .fact("2 due now"))
        XCTAssertEqual(
            TrackTodayRows.routines(due: [morning], all: [morning, evening]).value,
            .fact("Morning · \(TrackSectionCopy.stepCount(0))")
        )
    }

    func testFastingFacts() {
        func fast(hours: Double, target: Double?) -> TrackTodayRow.Value {
            let session = FastingSessionValue(
                startedAt: now.addingTimeInterval(-hours * 3_600), targetDuration: target.map { $0 * 3_600 }
            )
            return TrackTodayRows.fasting(active: session, now: now, calendar: calendar).value
        }
        func time(_ hours: Double) -> String {
            TrackTodayRows.timeText(now.addingTimeInterval(hours * 3_600), now: now, calendar: calendar)
        }
        XCTAssertEqual(TrackTodayRows.fasting(active: nil, now: now).value, .action("Start fast"))
        // Once there is a last target, the row repeats it (T30).
        let last = FastingRepeat(target: 16 * 3_600, reminderOffsets: [])
        XCTAssertEqual(TrackTodayRows.fasting(active: nil, last: last, now: now).value, .action(last.title))
        // The running time leads its end time (T30).
        XCTAssertEqual(
            fast(hours: 4, target: 6),
            .fact("\(LifeBoardDuration.text(minutes: 240)) · Ends \(time(2))")
        )
        XCTAssertEqual(fast(hours: 8, target: 6), .fact("Target met \(time(-2))"))
        XCTAssertEqual(fast(hours: 4, target: nil), .fact("Since \(time(-4))"))
    }

    func testMoodShowsOnlyWhenLoggedToday() throws {
        let today = MoodEnergyCheckInValue(mood: .tired, energy: 2, createdAt: now)
        let row = try XCTUnwrap(TrackTodayRows.mood(checkIns: [today], now: now, calendar: calendar))
        XCTAssertEqual(row.value, .fact("Tired · \(TrackTodayRows.timeText(now, now: now, calendar: calendar))"))

        let old = MoodEnergyCheckInValue(mood: .tired, energy: 2, createdAt: now.addingTimeInterval(-2 * 86_400))
        XCTAssertNil(TrackTodayRows.mood(checkIns: [old], now: now, calendar: calendar))
    }

    // MARK: Apple Health

    func testHealthRowFollowsTheConnection() {
        XCTAssertEqual(health(.notRequested), .action("Connect"))
        XCTAssertEqual(health(.authorizationFailed), .action("Connect"))
        XCTAssertEqual(health(.syncing), .fact("Syncing…"))
        XCTAssertEqual(health(.reviewedNoDataYet), .fact("No data yet"))
        let time = TrackTodayRows.timeText(now, now: now, calendar: calendar)
        XCTAssertEqual(health(.ready(metricCount: 3, lastSync: now)), .fact("Synced \(time)"))
        XCTAssertEqual(health(.ready(metricCount: 3, lastSync: nil)), .fact("Synced"))
    }

    // MARK: Habits

    func testNoHabitsIsShownOnlyOnceLoaded() {
        func state(rows: Int = 0, habits: Int = 0, loaded: Bool = true, loading: Bool = false, error: Bool = false) -> TrackHabitsTodayState {
            .resolve(rowCount: rows, habitCount: habits, hasLoaded: loaded, isLoading: loading, hasError: error)
        }
        XCTAssertEqual(state(), TrackHabitsTodayState.none)
        XCTAssertEqual(state(loaded: false), .loading)
        XCTAssertEqual(state(loading: true), .loading)
        XCTAssertEqual(state(error: true), .failed)
        XCTAssertEqual(state(habits: 2), .list)
        XCTAssertEqual(
            TrackHabitsTodayState.resolve(
                rowCount: 0, habitCount: 0, pausedCount: 2, hasLoaded: true, isLoading: false, hasError: false
            ),
            .allPaused
        )
        XCTAssertEqual(state(rows: 2, habits: 2, loading: true), .list)
    }

    func testHabitsTitleCountsOnlyWhatAsksToday() {
        let progress = TrackHabitsTodayProgress([
            .init(isDone: true, asksToday: true),
            .init(isDone: false, asksToday: true),
            .init(isDone: false, asksToday: false)
        ])
        XCTAssertEqual(progress.title, "Habits · 1 of 2")
        XCTAssertEqual(TrackHabitsTodayProgress([]).title, "Habits")
    }

    // MARK: Log grid

    func testLogGridNeverSqueezesLargeText() {
        XCTAssertEqual(TrackLogSection.columnCount(for: .large), 4)
        XCTAssertEqual(TrackLogSection.columnCount(for: .xxLarge), 2)
        XCTAssertEqual(TrackLogSection.columnCount(for: .accessibility3), 2)
        XCTAssertEqual(TrackLogSection.columnCount(for: .accessibility5), 1)
    }

    // MARK: Helpers

    private func health(_ outcome: HealthFirstSyncOutcome) -> TrackTodayRow.Value {
        TrackTodayRows.health(outcome, now: now, calendar: calendar).value
    }

    private func makeMedication() -> MedicationDefinitionValue {
        MedicationDefinitionValue(name: "Sample", createdAt: now.addingTimeInterval(-10 * 86_400))
    }

    private func dose(of medication: MedicationDefinitionValue, hoursFromNow hours: Double) -> MedicationEventValue {
        MedicationEventValue(medicationID: medication.id, scheduledAt: now.addingTimeInterval(hours * 3_600))
    }

    private func medicationRow(
        _ medications: [MedicationDefinitionValue],
        schedules: [MedicationScheduleValue] = [],
        doses: [MedicationEventValue]
    ) -> TrackTodayRow {
        TrackTodayRows.medication(
            medications: medications, schedules: schedules, openDoses: doses, now: now, calendar: calendar
        )
    }
}
