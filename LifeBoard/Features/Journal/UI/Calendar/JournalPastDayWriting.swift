import Foundation
import LifeBoardDomain
import LifeBoardPersistence

/// Unsaved words for days other than today, one draft per day.
///
/// The stored `JournalDraft` belongs to Today's page. These sit beside it as
/// protected files on this device, so starting an entry for one day never
/// replaces the words waiting on another.
struct JournalDayDrafts: Sendable {
    let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("LifeBoardJournalDrafts", isDirectory: true)
    }

    func text(for day: Date) -> String {
        guard let data = try? Data(contentsOf: url(for: day)) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Blank words clear the draft.
    @discardableResult
    func save(_ text: String, for day: Date) -> Bool {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else { return clear(for: day) }
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            try Data(text.utf8).write(to: url(for: day), options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func clear(for day: Date) -> Bool {
        let url = url(for: day)
        try? FileManager.default.removeItem(at: url)
        return FileManager.default.fileExists(atPath: url.path) == false
    }

    func eraseAll() { try? FileManager.default.removeItem(at: directory) }

    private func url(for day: Date) -> URL {
        // Gregorian whatever the device shows, so a changed setting finds it.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let stamp = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return directory.appendingPathComponent(stamp).appendingPathExtension("txt")
    }
}

/// Which days can be written: today and before.
enum JournalWritableDay {
    static func contains(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        calendar.startOfDay(for: date) <= calendar.startOfDay(for: now)
    }

    /// An entry for an earlier day carries that date and the time it was
    /// written at.
    static func timestamp(on date: Date, now: Date, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second], from: now)
        let start = calendar.startOfDay(for: date)
        return calendar.date(
            bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: time.second ?? 0, of: start
        ) ?? start.addingTimeInterval(12 * 3_600)
    }
}

extension JournalStore {
    /// Saves words on `date`. A future day is refused; today is the usual save.
    func saveEntry(
        _ text: String, promptID: String?, on date: Date, receipts: DurableReceiptStore,
        now: Date = Date(), fromTodayPage: Bool = false
    ) async -> Bool {
        let calendar = Calendar.current
        guard JournalWritableDay.contains(date, now: now, calendar: calendar) else { return false }
        if calendar.isDate(date, inSameDayAs: now) {
            return await saveEntry(text, promptID: promptID, receipts: receipts)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return false }

        let revision = fromTodayPage ? draft : nil
        let earlierDraft = dayDrafts.text(for: date)
        let stored: JournalDayValue?
        do {
            stored = try await repository.fetchJournalDay(containing: date)
        } catch {
            // The composer says it and keeps the draft.
            return false
        }
        var day = stored ?? JournalDayValue(day: calendar.startOfDay(for: date))
        let writtenAt = JournalWritableDay.timestamp(on: date, now: now, calendar: calendar)
        let block = JournalBlockValue(
            dayID: day.id, kind: .text, text: trimmed,
            promptID: day.blocks.isEmpty ? promptID : JournalEntryGrouping.breakMarker,
            createdAt: writtenAt, updatedAt: writtenAt, ordinal: day.blocks.count
        )
        day.blocks.append(block)
        day.updatedAt = now
        guard await commitText(day, clearing: revision) else {
            // The composer says it.
            errorMessage = nil
            errorRetry = nil
            return false
        }
        if !fromTodayPage, dayDrafts.text(for: date) == earlierDraft {
            dayDrafts.clear(for: date)
        }
        leaveSavedReceipt(
            for: JournalTextEntry(dayID: day.id, blockID: block.id, createdDay: stored == nil, isPastDay: true),
            in: receipts
        )
        return true
    }
}
