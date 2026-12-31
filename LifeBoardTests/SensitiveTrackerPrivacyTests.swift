import UserNotifications
import XCTest
@testable import LifeBoard

final class SensitiveTrackerPrivacyTests: XCTestCase {
    func testSensitiveReminderHasNoName() {
        let sensitive = TrackerDefinitionValue(title: "Panic attacks", kind: .count, reminderMinutes: 540, privacyClass: .sensitive)
        let content = TrackReminderContent.tracker(sensitive)
        XCTAssertEqual(content.title, "Tracker reminder")
        XCTAssertEqual(content.threadIdentifier, "lifeboard.trackers")
        XCTAssertFalse("\(content.title) \(content.subtitle) \(content.body) \(content.userInfo)".contains(sensitive.title))

        let standard = TrackerDefinitionValue(title: "Reading", kind: .count, reminderMinutes: 540, privacyClass: .standard)
        XCTAssertEqual(TrackReminderContent.tracker(standard).title, "Reading")
    }

    @MainActor
    func testExportLeavesSensitiveTrackersOut() async throws {
        let repository = try await TrackTestRepository.make()
        let sensitive = TrackerDefinitionValue(title: "Panic attacks", kind: .count, privacyClass: .sensitive)
        let standard = TrackerDefinitionValue(title: "Reading", kind: .count, privacyClass: .standard)
        let service = TrackerDefinitionService(repository: repository)
        for tracker in [sensitive, standard] {
            try await service.saveDefinition(tracker)
            try await service.saveEntry(.init(trackerID: tracker.id, value: .count(1)))
        }

        for format in [TrackerExportFormat.json, .csv] {
            let data = try await service.export(trackerIDs: [sensitive.id, standard.id], format: format)
            let text = try XCTUnwrap(String(data: data, encoding: .utf8))
            XCTAssertTrue(text.contains("Reading"))
            XCTAssertFalse(text.contains("Panic attacks"))
            XCTAssertFalse(text.contains(sensitive.id.uuidString))
        }

        let store = TrackStore(repository: repository, correctionReceiptRepository: TrackTestRepository.makeReceipts())
        await store.prepareTrackerExport(sensitive, format: .csv)
        XCTAssertNil(store.trackerExportURLs[sensitive.id])
        XCTAssertNotNil(store.errorMessage)
        await store.prepareTrackerExport(standard, format: .csv)
        XCTAssertNotNil(store.trackerExportURLs[standard.id])
    }
}
