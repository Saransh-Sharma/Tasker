import Foundation

/// One log made in a tracker's row, and what that log said before it.
struct TrackerRowReceipt: Identifiable, Equatable {
    let id = UUID()
    let entry: TrackerEntryValue
    let previous: TrackerEntryValue?

    var trackerID: UUID { entry.trackerID }
}

/// Logging in the row. Each saves first, then updates the row and offers Undo.
extension TrackStore {
    func trackerFact(_ tracker: TrackerDefinitionValue, now: Date = Date()) -> String? {
        TrackerDay.fact(for: tracker, in: trackerEntries, now: now)
    }

    func logPlusOne(_ tracker: TrackerDefinitionValue, now: Date = Date()) async {
        guard let count = TrackerDay.nextCount(for: tracker, in: trackerEntries, now: now) else { return }
        await saveInRow(.count(count), tracker: tracker, replacing: nil, now: now)
    }

    func logAnswer(_ answer: Bool, for tracker: TrackerDefinitionValue, now: Date = Date()) async {
        let given = TrackerDay.answerJustGiven(for: tracker, in: trackerEntries, now: now)
        guard given.flatMap(TrackerDay.boolean) != answer else { return }
        await saveInRow(.boolean(answer), tracker: tracker, replacing: given, now: now)
    }

    func stepRating(_ tracker: TrackerDefinitionValue, by step: Double, now: Date = Date()) async {
        guard let value = TrackerDay.nextRating(for: tracker, in: trackerEntries, step: step, now: now) else { return }
        let given = TrackerDay.answerJustGiven(for: tracker, in: trackerEntries, now: now)
        await saveInRow(.rating(value), tracker: tracker, replacing: given, now: now)
    }

    func undoRowLog(_ receipt: TrackerRowReceipt) async {
        guard isLoggingInRow == false else { return }
        isLoggingInRow = true
        defer { isLoggingInRow = false }
        do {
            if let previous = receipt.previous {
                try await trackerService.saveEntry(previous)
                adoptEntry(previous)
            } else {
                try await repository.deleteTrackerEntry(id: receipt.entry.id)
                dropEntry(id: receipt.entry.id)
            }
        } catch {
            Haptic.fail.play()
            trackerRowReceipt = receipt
            errorMessage = String(localized: "Couldn’t undo. Try again.")
        }
    }

    private func saveInRow(
        _ value: TrackerValue,
        tracker: TrackerDefinitionValue,
        replacing previous: TrackerEntryValue?,
        now: Date
    ) async {
        // The next value is read from the last, so one save at a time.
        guard isLoggingInRow == false else { return }
        isLoggingInRow = true
        defer { isLoggingInRow = false }
        var entry = previous ?? TrackerEntryValue(trackerID: tracker.id, timestamp: now)
        Self.apply(value, to: &entry, tracker: tracker)
        do {
            try await trackerService.saveEntry(entry)
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t log value. Try again.")
            return
        }
        Haptic.commit.play()
        adoptEntry(entry)
        // Steps on one answer undo together, back to before the first.
        let before = trackerRowReceipt.flatMap { $0.entry.id == entry.id ? $0 : nil }
        trackerRowReceipt = TrackerRowReceipt(entry: entry, previous: before.map(\.previous) ?? previous)
    }
}
