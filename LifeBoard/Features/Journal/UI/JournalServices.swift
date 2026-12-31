import AVFAudio
import CoreSpotlight
import Foundation
import LifeBoardDomain
import LocalAuthentication
import LifeBoardPersistence
import Observation
import PhotosUI
import LifeBoardDomain
import Speech
import SwiftUI
import LifeBoardTranscription
import UIKit
import UniformTypeIdentifiers
import LifeBoardContracts

enum JournalInsightService {
    static func makeSnapshot(days: [JournalDayValue], now: Date = Date(), calendar: Calendar = .current) -> JournalInsightSnapshot {
        let written = days.filter { !$0.blocks.isEmpty }
        guard !written.isEmpty else { return .empty }
        let words = written.reduce(0) { partial, day in
            partial + day.displayText.split(whereSeparator: \.isWhitespace).count
        }
        let moods = written.flatMap(\.blocks).compactMap(\.mood).filter { $0 != .none }
        let dominant = Dictionary(grouping: moods, by: { $0 }).max { $0.value.count < $1.value.count }?.key
        let energies = written.flatMap(\.blocks).compactMap(\.energy)
        let averageEnergy = energies.isEmpty ? nil : Double(energies.reduce(0, +)) / Double(energies.count)
        // No streak: a journal is not a chain to keep unbroken (PRD: no
        // pressure, no shame). Days and words are the honest measures.
        return .init(
            daysWritten: written.count,
            totalWords: words,
            dominantMood: dominant,
            averageEnergy: averageEnergy,
            evidenceDayIDs: Array(written.prefix(7).map(\.id))
        )
    }
}

/// Spotlight only needs cleanup instructions. Keep entry contents in the app.
protocol JournalSpotlightCleaning: Sendable {
    func clearLegacyDomain() async
    func remove(dayID: UUID) async
}

struct JournalIndexingService: Sendable {
    private let spotlight: any JournalSpotlightCleaning
    private let derivedIndex: (any JournalDerivedIndexRepository)?
    private let derivedPipeline: JournalDerivedPipelineCoordinator?

    init(
        repository: any PhaseIIRepository,
        derivedIndex: (any JournalDerivedIndexRepository)? = nil,
        derivedPipeline: JournalDerivedPipelineCoordinator? = nil,
        spotlight: any JournalSpotlightCleaning = JournalSpotlightIndexer()
    ) {
        self.spotlight = spotlight
        if let derivedIndex {
            self.derivedIndex = derivedIndex
            self.derivedPipeline = derivedPipeline
            return
        }
        let semantic = SemanticJournalDerivedIndexRepository(
            snapshotProvider: {
                try await repository
                    .fetchJournalDays(search: nil, starredOnly: false, mood: nil)
                    .map(JournalEntrySnapshot.init(day:))
            }
        )
        self.derivedIndex = semantic
        self.derivedPipeline = (repository as? CoreDataLifeBoardPhaseIIRepository)?
            .makeJournalDerivedPipeline(derivedIndex: semantic)
    }

    func upsert(_ day: JournalDayValue) async throws {
        let snapshot = JournalEntrySnapshot(day: day)
        if let derivedPipeline {
            try await derivedPipeline.processCommitted(snapshot)
        } else if let derivedIndex {
            try await derivedIndex.upsert(entry: snapshot)
        }
        await spotlight.clearLegacyDomain()
    }

    func remove(dayID: UUID) async throws {
        if let derivedPipeline {
            try await derivedPipeline.processDeletion(entryID: dayID)
        } else if let derivedIndex {
            try await derivedIndex.remove(entryID: dayID)
        }
        await spotlight.remove(dayID: dayID)
    }
}

/// Journal days are not in Spotlight.
///
/// Each day used to be indexed as "Journal — <date>" with the description
/// "Private journal day": no words to find it by, a result that only said a
/// private journal exists, and one that showed on the lock-screen search of
/// anyone holding the phone. Saving a day now clears whatever an earlier
/// build indexed instead of adding to it.
struct JournalSpotlightIndexer: JournalSpotlightCleaning {
    static let legacyDomainIdentifier = "com.lifeboard.private-journal"

    func clearLegacyDomain() async {
        try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.legacyDomainIdentifier])
    }

    func remove(dayID: UUID) async {
        try? await CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: ["lifeboard-journal-\(dayID.uuidString)"])
    }
}

/// Rules for correcting a saved journal text block.
enum JournalBlockTextEdit {
    /// Written words and transcripts. A mood's text holds its reasons, and a
    /// day's close belongs to its note.
    static func isEditable(_ block: JournalBlockValue) -> Bool {
        switch block.kind {
        case .text: true
        case .audio, .voice: block.text?.isEmpty == false
        case .mood, .photo, .prompt, .dayClose: false
        }
    }

    /// The block with new text, or nil when there is nothing to save (empty, or
    /// unchanged apart from surrounding whitespace).
    static func apply(_ text: String, to block: JournalBlockValue, now: Date = Date()) -> JournalBlockValue? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isEditable(block), trimmed.isEmpty == false, trimmed != block.text else { return nil }
        var updated = block
        updated.text = trimmed
        updated.updatedAt = now
        return updated
    }

    /// A new entry reads the clock twice, so its two dates differ by a hair.
    static func isEdited(_ block: JournalBlockValue) -> Bool {
        block.kind == .text && block.updatedAt.timeIntervalSince(block.createdAt) > 0.5
    }

    /// "9:41 AM", or "9:41 AM · edited" once the words changed after writing —
    /// a journal should not quietly rewrite its own history.
    static func timestampLabel(for block: JournalBlockValue) -> String {
        let time = block.createdAt.formatted(date: .omitted, time: .shortened)
        return isEdited(block)
            ? "\(time) · edited"
            : time
    }
}

struct JournalBlockTextEditor: View {
    let initialText: String
    let onSave: (String) async -> Bool
    @State private var text: String
    @State private var isSaving = false
    @State private var saveFailed = false
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(initialText: String, onSave: @escaping (String) async -> Bool) {
        self.initialText = initialText
        self.onSave = onSave
        _text = State(initialValue: initialText)
    }

    private var canSave: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty == false && trimmed != initialText
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.body)
                .focused($isFocused)
                .keyboardBar(isFocused: $isFocused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("journal.block.editor")
                .navigationTitle("Edit entry")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }.disabled(isSaving)
                            .keyboardShortcut(.cancelAction)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            isSaving = true
                            Task { @MainActor in
                                let saved = await onSave(text)
                                isSaving = false
                                saveFailed = !saved
                                if saved { dismiss() }
                            }
                        }
                        .disabled(canSave == false || isSaving)
                        .accessibilityIdentifier("journal.block.editor.save")
                    }
                }
                .onAppear { isFocused = true }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(text != initialText || isSaving)
        .alert("Couldn’t save edit", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your words are kept. Try saving again.")
        }
    }
}

@MainActor
enum JournalPDFRenderer {
    static func render(text: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { context in
            let content = text as NSString
            // A fixed paper page needs stable pagination and light-mode
            // ink even when the exporter is running in dark mode.
            let paper = UITraitCollection { traits in
                traits.userInterfaceStyle = .light
                traits.preferredContentSizeCategory = .large
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: paper),
                .foregroundColor: UIColor.label.resolvedColor(with: paper)
            ]
            let inset = page.insetBy(dx: 44, dy: 44)
            let layout = NSLayoutManager()
            let storage = NSTextStorage(string: content as String, attributes: attributes)
            storage.addLayoutManager(layout)
            var glyphIndex = 0
            while glyphIndex < layout.numberOfGlyphs {
                context.beginPage()
                let container = NSTextContainer(size: inset.size)
                container.lineFragmentPadding = 0
                layout.addTextContainer(container)
                let range = layout.glyphRange(for: container)
                layout.drawGlyphs(forGlyphRange: range, at: inset.origin)
                glyphIndex = NSMaxRange(range)
                if range.length == 0 { break }
            }
        }
    }
}
