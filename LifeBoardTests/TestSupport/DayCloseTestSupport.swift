import Foundation
@testable import LifeBoard

/// A reader backed by receipt records, so "is this day closed" and "which
/// receipt closed it" can only ever agree, as they do in the real store.
actor RecordedDayCloseReader: DayCloseReading {
    private var receipts: [PlanningReceiptRecord]
    private let tasks: [PlanningTaskSummary]
    private(set) var undoneReceipts: [UUID] = []

    init(receipts: [PlanningReceiptRecord] = [], tasks: [PlanningTaskSummary] = []) {
        self.receipts = receipts
        self.tasks = tasks
    }

    func add(_ record: PlanningReceiptRecord) { receipts.append(record) }

    func fetchOpenPlanningTasks() async throws -> [PlanningTaskSummary] { tasks }
    func fetchTimeBlocks(from: Date, to: Date) async throws -> [InternalTimeBlock] { [] }
    func sessions(since: Date?) async throws -> [FocusSessionV2] { [] }

    func hasAppliedReceipt(source: String) async throws -> Bool {
        receipts.contains { $0.state == .applied && $0.receipt.source == source }
    }

    func fetchMutationReceipts(since: Date?) async throws -> [PlanningReceiptRecord] {
        guard let since else { return receipts }
        return receipts.filter { $0.receipt.createdAt >= since }
    }

    func undo(receiptID: UUID) async throws {
        undoneReceipts.append(receiptID)
        guard let index = receipts.firstIndex(where: { $0.id == receiptID }) else { return }
        receipts[index].state = .undone
        receipts[index].undoneAt = Date()
    }
}

/// Applies a scenario by recording its receipt in the reader, the way the
/// planning repository does.
actor RecordingScenarioCoordinator: PlanningScenarioCoordinating {
    private let reader: RecordedDayCloseReader
    private let appliedAt: Date
    private(set) var appliedCount = 0

    init(reader: RecordedDayCloseReader, appliedAt: Date) {
        self.reader = reader
        self.appliedAt = appliedAt
    }

    func apply(_ scenario: PlanningScenario) async throws -> PlanMutationReceipt {
        appliedCount += 1
        let record = DayCloseTestSupport.appliedRecord(
            source: scenario.receiptSource ?? "test",
            appliedAt: appliedAt
        )
        await reader.add(record)
        return record.receipt
    }
}

actor SilentProposalSignalStore: DayOpenProposalSignalStoring {
    func record(_ signal: DayOpenProposalSignal) async throws {}
    func signals() async throws -> [DayOpenProposalSignal] { [] }
}

struct StubDayCalendarRepository: PlanningCalendarContextRepository {
    var access: PlanningCalendarAuthorization = .authorized
    var commitments: [CalendarCommitment] = []

    func authorization() async -> PlanningCalendarAuthorization { access }
    func requestAccess() async -> PlanningCalendarAuthorization { access }
    func fetchCommitments(from: Date, to: Date) async throws -> PlanningCalendarContext {
        PlanningCalendarContext(authorization: access, commitments: commitments)
    }
}

enum DayCloseTestSupport {
    static let timeZoneIdentifier = "Asia/Kolkata"
    static let day = PlanningDay(year: 2026, month: 7, day: 31, timeZoneIdentifier: timeZoneIdentifier)
    static let yesterday = PlanningDay(year: 2026, month: 7, day: 30, timeZoneIdentifier: timeZoneIdentifier)

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        return calendar
    }

    /// A moment on 31 July 2026, in the test day's own time zone.
    static func time(hour: Int, minute: Int = 0) -> Date {
        let parts = DateComponents(year: 2026, month: 7, day: 31, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? .distantPast
    }

    static func appliedRecord(source: String, appliedAt: Date) -> PlanningReceiptRecord {
        PlanningReceiptRecord(
            receipt: PlanMutationReceipt(
                id: UUID(),
                source: source,
                summary: "test",
                forwardData: Data(),
                undoData: Data(),
                createdAt: appliedAt
            ),
            state: .applied,
            appliedAt: appliedAt
        )
    }

    /// Fourteen closed days and no morning ever started, which is what turns
    /// the automatic start on.
    static func lowMorningUseRecords() -> [PlanningReceiptRecord] {
        (1...14).map { index in
            appliedRecord(
                source: String(format: "planning.scenario.dayClose.2026-07-%02d", index),
                appliedAt: Date(timeIntervalSince1970: Double(index))
            )
        }
    }
}
