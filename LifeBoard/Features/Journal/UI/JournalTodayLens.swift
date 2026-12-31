import LifeBoardDomain
import SwiftUI

/// Today, on one paper card: the date and mood, the day's facts, its entries,
/// and the line to write on.
struct JournalTodayLens: View {
    let store: JournalStore
    let palette: DaypartPalette
    /// The daypart's prompt, shown until something is written.
    let dailyPrompt: JournalPrompt
    let actions: @MainActor (JournalDayValue) -> JournalDayActions
    let onAddPhoto: () -> Void
    let onAddRecording: () -> Void
    let onOpenDay: (JournalDayValue) -> Void
    let showReceipt: @MainActor (JournalReceipt?) -> Void

    // The page being written. It mirrors the stored draft.
    @State private var text = ""
    @State private var selection: TextSelection?
    @State private var chosenPrompt: JournalPrompt?
    @State private var isSaving = false
    /// Locks the line once its last words are in hand.
    @State private var isLocked = false
    @State private var writer = JournalPageWriter()
    @FocusState private var isWriting: Bool

    @State private var facts = JournalDayFacts()
    @State private var usedFacts: Set<JournalDayFactKind> = []
    @State private var isClosed = false

    @State private var isPickingMood = false
    @State private var isSavingMood = false
    @State private var moodSubmission = UUID()
    /// The check-in just saved, while "What’s behind it?" is on offer.
    @State private var moodEntry: JournalStore.MoodEntry?
    @State private var followUp: JournalStore.MoodEntry?

    @State private var isEditing = false
    @State private var showsPrompts = false
    @State private var writesAfterPrompts = false

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.journalDayFacts) private var factsSource
    @Environment(\.lifeBoardRootActivity) private var rootActivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: JournalDayCardState {
        JournalDayCardState(facts: facts, blocks: store.today?.blocks ?? [], isClosed: isClosed, text: text, usedFacts: usedFacts)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                card(state)
                JournalOnThisDayRow(
                    matches: JournalOnThisDay.matches(in: store.allDays), palette: palette, onOpen: onOpenDay
                )
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        // Loads again when the tab comes back: the day has moved on.
        .task(id: rootActivity) {
            readClosed()
            usedFacts = JournalUsedFacts().load()
            facts = await factsSource?.load() ?? JournalDayFacts()
        }
        // Closing or reopening the day over this screen writes the same log.
        .onReceive(
            NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: DispatchQueue.main)
        ) { _ in readClosed() }
        .onDisappear { writer.flush(text, promptID: chosenPrompt?.id, to: store) }
        .onChange(of: store.draft?.text ?? "", initial: true) { _, incoming in adoptDraft(incoming) }
        .onChange(of: text) { previous, updated in
            writer.schedule(updated, promptID: chosenPrompt?.id, to: store)
            // Erased, not saved: the facts can be added again.
            guard previous.isEmpty == false, updated.isEmpty, state.hasEntry == false else { return }
            usedFacts = []
            JournalUsedFacts().save([])
        }
        .onChange(of: selection) { _, cursor in
            guard let cursor, case .selection(let range) = cursor.indices,
                  let index = range.lowerBound.samePosition(in: text) else { return }
            writer.movedCursor(
                to: text.distance(from: text.startIndex, to: index), text: text,
                promptID: chosenPrompt?.id, store: store
            )
        }
        .onChange(of: store.today?.id) { isEditing = false }
        .sheet(isPresented: $showsPrompts, onDismiss: {
            guard writesAfterPrompts else { return }
            writesAfterPrompts = false
            isWriting = true
        }) {
            JournalPromptsSheet { prompt in
                chosenPrompt = prompt
                writesAfterPrompts = true
            }
        }
        .sheet(item: $followUp) { entry in
            JournalMoodFollowUpSheet { energy, reasons in
                await saveFollowUp(entry, energy: energy, reasons: reasons)
            }
        }
    }

    // MARK: Card

    private func card(_ state: JournalDayCardState) -> some View {
        let rows = state.rows(isEditing: isEditing)
        return VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? 8 : 12) {
            dateLine(state)
            if isPickingMood {
                JournalFeelingPicker(isSaving: isSavingMood, onPick: saveMood)
                    .transition(.opacity)
            }
            if let moodEntry, state.blocks.contains(where: { $0.id == moodEntry.blockID }) {
                Button("What’s behind it?") { followUp = moodEntry }
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityIdentifier("journal.today.mood.followUp")
                    .transition(.opacity)
            }
            if let day = store.today {
                JournalDayTitle(summary: day.summary, isEditing: isEditing, save: actions(day).editTitle)
                JournalDayMarks(day: day)
            }
            if state.hasEntry == false { promptLine(chosenPrompt ?? dailyPrompt) }
            JournalDayFactsBlock(display: state.factsDisplay, used: state.usedFacts, onAdd: add)
            if let day = store.today, rows.isEmpty == false {
                Divider()
                JournalDayEntries(
                    day: day, blocks: rows, palette: palette, actions: actions(day), isEditing: isEditing
                )
            }
            if state.hasEntry, let chosenPrompt { promptLine(chosenPrompt) }
            writingLine(state)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardPaperCard()
        .lifeBoardMotion(.cardReflow, value: rows.count)
        .lifeBoardMotion(.contentInsertion, value: state.factsDisplay)
        .lifeBoardMotion(.contentInsertion, value: isEditing)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.today.card")
    }

    private func dateLine(_ state: JournalDayCardState) -> some View {
        HStack(alignment: .top, spacing: 4) {
            AdaptiveStack(spacing: 8, stackedSpacing: 4) {
                HStack(spacing: 8) {
                    Text(Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.headline)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    JournalDayStar(isStarred: store.today?.isStarred == true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                JournalMoodButton(mood: state.latestMoodBlock?.mood, word: FolioFeeling.read(state.latestMoodBlock?.promptID)?.word, isOpen: isPickingMood) {
                    Haptic.pick.play()
                    withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
                        if !isPickingMood { moodSubmission = UUID() }
                        isPickingMood.toggle()
                    }
                }
            }
            if let day = store.today {
                JournalDayMenuButton(day: day, actions: actions(day), isEditing: $isEditing)
            }
        }
    }

    private func promptLine(_ prompt: JournalPrompt) -> some View {
        Text(prompt.title)
            .font(.headline)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("journal.today.prompt")
    }

    private func writingLine(_ state: JournalDayCardState) -> some View {
        VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? 8 : 12) {
            TextField(
                "Write…",
                text: $text,
                selection: $selection,
                prompt: Text("Write…").foregroundColor(Color(SemanticColorTokens.inkSecondary)),
                axis: .vertical
            )
            .lifeboardFont(.body)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .textFieldStyle(.plain)
            .focused($isWriting)
            .keyboardBar(isFocused: $isWriting)
            .frame(minHeight: 44)
            .disabled(isLocked)
            // Journal prose stays out of the app switcher.
            .privacySensitive()
            .accessibilityLabel("Entry")
            .accessibilityIdentifier("journal.today.write")

            if let day = store.draft?.day, !Calendar.current.isDateInToday(day), state.canSave {
                Text("Writing for \(day.formatted(.dateTime.month().day()))")
                    .font(.subheadline)
            }
            if state.canSave {
                Button("Save entry", action: saveEntry)
                    .buttonStyle(.lifeBoardPrimaryCompact)
                    .disabled(isSaving)
                    .accessibilityIdentifier("journal.today.save")
            }
            // On a written day, photo and recording live in the "…" menu.
            if state.hasEntry == false || isWriting || state.canSave {
                OptionFlow(spacing: typeSize.isAccessibilitySize ? 16 : 8) {
                    if !isWriting {
                        Menu {
                            Button(action: onAddPhoto) { Label("Photo", systemImage: "photo") }
                            Button(action: onAddRecording) { Label("Voice", systemImage: "waveform") }
                        } label: {
                            Label("Add", systemImage: "plus")
                        }
                        .buttonStyle(.lifeBoardChip)
                        .accessibilityIdentifier("journal.today.add")
                    }
                    chip("Prompts", symbol: "text.quote") { showsPrompts = true }
                        .accessibilityIdentifier("journal.prompts.open")
                }
            }
        }
    }

    private func chip(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol) }
            .buttonStyle(.lifeBoardChip)
            .boundedToScrollPort()
    }

    // MARK: Facts

    /// Written when a close lands, with or without a note, and cleared by its
    /// Undo. It knows only the closes made on this device.
    private func readClosed() {
        let closed = DayLoopClosureLog().closedStamps().contains(DayLoopClosureLog.stamp(for: Date()))
        if closed != isClosed { isClosed = closed }
    }

    private func add(_ fact: JournalDayFact) {
        var next = state
        guard next.add(fact) else { return }
        Haptic.pick.play()
        // The old selection points into the old words.
        selection = nil
        withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
            text = next.text
            usedFacts = next.usedFacts
        }
        JournalUsedFacts().save(next.usedFacts)
        selection = TextSelection(insertionPoint: next.text.endIndex)
        isWriting = true
    }

    // MARK: Writing

    private func saveEntry() {
        guard isSaving == false, state.canSave else { return }
        isSaving = true
        // Each save on a written day is its own entry, minutes apart or not.
        let promptID = chosenPrompt?.id ?? (state.hasEntry ? JournalEntryGrouping.breakMarker : dailyPrompt.id)
        // Leaving the field commits a word still being composed or corrected,
        // so the words are read after that and never from the draft.
        isWriting = false
        Task {
            try? await Task.sleep(for: JournalPageWriter.inputSettle)
            let words = text
            isLocked = true
            // Persist first; the receipt comes from the store.
            if await writer.save(words, promptID: promptID, to: store, receipts: .shared) {
                Haptic.commit.play()
                selection = nil
                withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
                    text = ""
                    chosenPrompt = nil
                }
            } else {
                Haptic.fail.play()
            }
            isLocked = false
            isSaving = false
        }
    }

    /// Takes a draft written elsewhere: the first load, the composer, or an
    /// Undo handing back a saved entry's words.
    private func adoptDraft(_ incoming: String) {
        guard isSaving == false, incoming != text, writer.takes(incoming) else { return }
        selection = nil
        if isWriting, text.isEmpty == false, incoming.contains(text) == false {
            // Never drop words under the cursor.
            guard incoming.isEmpty == false else { return }
            text = incoming + "\n\n" + text
        } else {
            text = incoming
            if let offset = store.draft?.editPosition, offset >= 0,
               let cursor = incoming.index(incoming.startIndex, offsetBy: offset, limitedBy: incoming.endIndex) {
                selection = TextSelection(insertionPoint: cursor)
            }
        }
    }

    // MARK: Mood

    private func saveMood(_ mood: JournalMood, feeling: FolioFeeling?) {
        guard isPickingMood, !isSavingMood else { return }
        isSavingMood = true
        let submission = moodSubmission
        Task {
            let saved = await store.appendMood(mood, energy: nil, feeling: feeling, submissionID: submission)
            isSavingMood = false
            guard let saved else {
                Haptic.fail.play()
                return
            }
            Haptic.commit.play()
            withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
                isPickingMood = false
                moodEntry = saved
            }
            showReceipt(JournalReceipt(message: ReceiptCopy.moodSaved) {
                let undone = await store.undoMood(saved)
                if undone, moodEntry == saved { moodEntry = nil }
                return undone
            })
        }
    }

    private func saveFollowUp(_ entry: JournalStore.MoodEntry, energy: Int?, reasons: [String]) async -> Bool {
        guard await store.updateMood(entry, energy: energy, reasons: reasons) else {
            // The sheet says it; the screen's alert would say it twice.
            store.errorMessage = nil
            store.errorRetry = nil
            return false
        }
        Haptic.commit.play()
        moodEntry = nil
        showReceipt(JournalReceipt(message: String(localized: "Check-in updated")) {
            await store.updateMood(entry, energy: nil, reasons: [])
        })
        return true
    }
}
