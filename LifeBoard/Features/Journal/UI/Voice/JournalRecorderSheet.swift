import SwiftUI

/// The voice composer over the journal: a recording for a day, as its own
/// entry or added to the latest one.
struct JournalRecorderSheet: View {
    let store: JournalStore
    /// `nil` is today.
    let dayID: UUID?
    var date: Date? = nil
    @State private var openedAt = Date()
    /// For a caller outside the journal, whose store may be empty or stale.
    var loadsJournal = false

    /// Fixed when the sheet opens, so saving does not turn the new recording
    /// into the entry to add to.
    @State private var entry: JournalEntryGroup?
    @State private var isReady = false

    var body: some View {
        JournalAudioCapture(
            onSave: { path, duration, _ in
                guard await prepare() else { return false }
                return await store.addRecording(relativePath: path, duration: duration, to: dayID, date: date ?? openedAt, receipts: .shared)
            },
            onTranscription: { path, text in
                await store.updateAudioTranscription(relativePath: path, text: text)
            },
            onDiscard: { path in
                await store.discardAudio(relativePath: path)
                store.settleReceipts(in: .shared)
            },
            joinableEntry: joinableEntry
        )
        .task { _ = await prepare() }
    }

    /// Without today's record in hand, a save would start a second one for the
    /// same date, so nothing is saved until the journal has been read.
    private func prepare() async -> Bool {
        guard isReady == false else { return true }
        if loadsJournal {
            store.errorMessage = nil
            await store.load()
            guard store.errorMessage == nil else { return false }
        }
        if isReady == false {
            entry = store.entryToJoin(on: dayID, date: date ?? openedAt)
            isReady = true
        }
        return true
    }

    private var joinableEntry: JournalAudioCapture.JoinableEntry? {
        guard let entry else { return nil }
        return JournalAudioCapture.JoinableEntry(startedAt: entry.startedAt) { path, duration in
            await store.addRecording(
                relativePath: path, duration: duration, joining: entry.id, to: dayID, date: date ?? openedAt, receipts: .shared
            )
        }
    }
}
