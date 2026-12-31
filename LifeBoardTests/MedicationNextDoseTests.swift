import XCTest
@testable import LifeBoard

@MainActor
final class MedicationNextDoseTests: XCTestCase {
    func testAMedicationAddedAfterItsTimeSaysTheNextDoseIsTomorrow() async throws {
        let now = try date(day: 1, hour: 17, minute: 55)
        let (store, medication) = try await makeStore(added: now)
        XCTAssertTrue(store.openDoses(for: medication.id, now: now).isEmpty)
        XCTAssertEqual(store.nextDoseText(for: medication, now: now), "Next dose \(try eightAM()) tomorrow")
    }

    func testADoseTakenEarlyIsNotTheNextDose() async throws {
        let start = Calendar.current.startOfDay(for: Date())
        let (store, medication) = try await makeStore(added: start.addingTimeInterval(-86_400))
        await store.load()
        let dose = try XCTUnwrap(store.openDoses(for: medication.id).first)
        await store.resolveMedication(medication, event: dose, status: .taken)
        XCTAssertEqual(store.nextDoseText(for: medication, now: start), "Next dose \(try eightAM()) tomorrow")
    }

    func testTheLineNamesTheDay() throws {
        let now = try date(day: 1, hour: 6)
        let time = try eightAM()
        XCTAssertEqual(MedicationDoseSchedule.nextDoseText(try date(day: 1, hour: 8), now: now), "Next dose \(time)")
        let later = try date(day: 4, hour: 8)
        XCTAssertEqual(
            MedicationDoseSchedule.nextDoseText(later, now: now),
            "Next dose \(time) \(later.formatted(.dateTime.weekday(.wide)))"
        )
        let nextWeek = try date(day: 8, hour: 8)
        XCTAssertEqual(
            MedicationDoseSchedule.nextDoseText(nextWeek, now: now),
            "Next dose \(time), \(nextWeek.formatted(.dateTime.day().month(.abbreviated)))"
        )
    }

    private func makeStore(added: Date) async throws -> (TrackStore, MedicationDefinitionValue) {
        let repository = try await TrackTestRepository.make()
        let medication = MedicationDefinitionValue(name: "Personal record", createdAt: added, updatedAt: added)
        try await repository.saveMedication(medication)
        try await repository.saveMedicationSchedule(
            .init(medicationID: medication.id, windowStartMinutes: 8 * 60, windowEndMinutes: 9 * 60)
        )
        let store = TrackStore(repository: repository, correctionReceiptRepository: TrackTestRepository.makeReceipts())
        await store.load()
        return (store, medication)
    }

    private func eightAM() throws -> String {
        try date(day: 1, hour: 8).formatted(date: .omitted, time: .shortened)
    }

    /// Far enough ahead that loading the store today creates no dose.
    private func date(day: Int, hour: Int, minute: Int = 0) throws -> Date {
        try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2040, month: 6, day: day, hour: hour, minute: minute)))
    }
}
