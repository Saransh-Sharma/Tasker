import SwiftUI

/// Which end of the day this surface is for.
public enum DayCloseMode: String, Sendable {
    /// The evening: decide what is left, name tomorrow's first task, close.
    case close
    /// The morning: agree on today's must-do tasks.
    case open
}

/// Close the day and Start the day.
///
/// One screen each rather than a wizard: a person ending their day should be
/// able to see the whole thing at once and stop wherever they like. The one
/// button that finishes it stays pinned, so it is never under the dock.
struct DayCloseRoute: View {
    let mode: DayCloseMode
    @State var store: DayCloseStore
    let reflections: (any ReflectionNoteRepositoryProtocol)?
    /// The journal the close is mirrored into (see `JournalDayCloseWriter`).
    private let journal: (any PhaseIIRepository)?
    /// Hands "Day started · 3 tasks" and its Undo to the shell and leaves the
    /// screen. Without it the receipt is shown here.
    let onStarted: ((ShellReceipt) -> Void)?
    /// Opens the session a third move's "First 10 minutes" started.
    let onOpenFocus: ((UUID) -> Void)?
    let onFinished: () -> Void

    /// Unset until the person picks one: a preset 3 was recorded as a real
    /// rating for everyone who never touched it.
    @State var energy: Int?
    @State var note = ""
    @State private var reflectionID = UUID()
    @Environment(\.scenePhase) private var phase
    @Environment(\.briefingRouter) private var router
    @AppStorage(JournalPrivacyPolicyPersistence.defaultsKey, store: JournalPrivacyPolicyPersistence.sharedDefaults)
    private var journalPolicy: Data?

    var canWriteReflection: Bool {
        let policy = JournalPrivacyPolicyPersistence.load(from: JournalPrivacyPolicyPersistence.sharedDefaults)
        return phase == .active && (!policy.requiresAuthentication || router?.isJournalAccessUnlocked == true)
    }

    var savingReflection: Bool {
        if case .running = reflectionPhase { return true }
        return false
    }
    @State var showsNote = false
    @Environment(\.insideNightBriefing) private var insideNightBriefing
    @State private var briefing: BriefingKind?
    @State private var restoreNoteFocus = false
    @FocusState var noteIsFocused: Bool
    /// The note saved but its journal copy did not; said once, in the card.
    @State var journalMirrorFailed = false
    @State var reflectionPhase: AsyncActionPhase<UUID> = .idle
    @State var closeTrigger = 0
    @State var habits: DayHabitTally?
    @Environment(\.dayHabitTally) var habitTally

    /// Advanced once when the morning commit lands, driving the light sweep.
    @State var firstLightTrigger = 0
    @State var showsEveryTask = false
    @Environment(\.dynamicTypeSize) var dynamicTypeSize

    init(
        store: DayCloseStore,
        mode: DayCloseMode,
        reflections: (any ReflectionNoteRepositoryProtocol)?,
        journal: (any PhaseIIRepository)? = nil,
        onStarted: ((ShellReceipt) -> Void)? = nil,
        onOpenFocus: ((UUID) -> Void)? = nil,
        onFinished: @escaping () -> Void
    ) {
        _store = State(initialValue: store)
        self.mode = mode
        self.reflections = reflections
        self.journal = journal
        self.onStarted = onStarted
        self.onOpenFocus = onOpenFocus
        self.onFinished = onFinished
    }

    var body: some View {
        scroll
            .background(alignment: .top) { backdrop }
            // One name for each ritual, the same one Home's row uses.
            .navigationTitle(mode == .close ? store.closeTitle : String(localized: "Start the day"))
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("dayClose.root")
            .modifier(DayCloseLoading(store: store))
            .toolbar { briefingControls }
            .onChange(of: journalPolicy) { _, _ in noteIsFocused = false }
            .onChange(of: canWriteReflection) { _, allowed in
                if !allowed { noteIsFocused = false }
            }
            .sheet(item: $briefing, onDismiss: {
                if restoreNoteFocus { noteIsFocused = true }
                restoreNoteFocus = false
            }) { kind in
                BriefingCard(kind: kind, ritual: store)
            }
            // The one-shot night handoff once the day has closed.
            .lifeboardDaypartCrossDissolve(trigger: closeTrigger, daypart: .night)
    }

    @ToolbarContentBuilder
    private var briefingControls: some ToolbarContent {
        if hasLoaded && !insideNightBriefing {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Briefing") { presentBriefing(mode == .close ? .night : .morning) }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("dayClose.briefing")
            }
            if let gap = BriefingReturn.days(), gap < WelcomeBackPolicy.awayDays {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Catch-up") { presentBriefing(.catchUp) }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("dayClose.catchUp")
                }
            }
        }
    }

    private func presentBriefing(_ kind: BriefingKind) {
        restoreNoteFocus = noteIsFocused
        briefing = kind
    }

    private var scroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch store.loadState {
                case .loading:
                    loadingLanes
                case let .failed(message):
                    failure(message)
                case .ready, .empty:
                    if mode == .close { eveningContent } else { morningContent }
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .dayRitualPinnedAction(isShown: hasLoaded && noteIsFocused == false) {
            if mode == .close { closeAction } else { startAction }
        }
    }

    private var hasLoaded: Bool {
        switch store.loadState {
        case .ready, .empty: true
        case .loading, .failed: false
        }
    }

    // MARK: - Loading and failure

    private var loadingLanes: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .fill(Color(SemanticColorTokens.metricRingTrack))
                    .frame(height: 20)
            }
        }
        .dayCloseCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading…")
    }

    /// Deliberately unlike the empty state: a day we could not read must never
    /// look like a day that was clear.
    private func failure(_ message: String) -> some View {
        StatusSurface(
            state: .recoverableError,
            title: String(localized: "Couldn’t load your day"),
            message: message,
            actionTitle: String(localized: "Try again"),
            action: { Task { await store.load() } }
        )
        .accessibilityIdentifier("dayClose.load.failed")
    }

    // MARK: - The evening's note

    var reflectionSaved: Bool {
        if case .success = reflectionPhase { return true }
        return false
    }

    /// Something was written or rated and has not been saved yet. Closing
    /// the day saves it first.
    var needsReflectionSave: Bool {
        guard reflections != nil, reflectionSaved == false else { return false }
        return note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false || energy != nil
    }

    func saveReflection() async {
        guard let reflections, canWriteReflection, !savingReflection else { return }
        // Energy alone is a valid record. A day someone had no words for is
        // still a day worth keeping, so the text may be empty.
        let entry = ReflectionNote(
            id: reflectionID,
            kind: .dayClose,
            energy: energy,
            noteText: note.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: store.noteDate()
        )
        reflectionPhase = .running(progress: nil)
        let result: Result<ReflectionNote, Error> = await withCheckedContinuation { continuation in
            reflections.saveNote(entry) { continuation.resume(returning: $0) }
        }
        switch result {
        case let .success(saved):
            // No haptic here: closing the day plays the one commit for both.
            reflectionPhase = .success(receipt: saved.id)
            await mirrorToJournal(saved)
        case let .failure(error):
            // Keeps the text mounted. Losing what someone just wrote because a
            // save failed is the worst outcome available here.
            reflectionPhase = .recoverableFailure(
                AsyncActionFailure(message: error.localizedDescription, recovery: .retry)
            )
        }
    }

    /// Mirror the saved note into the closed day's journal. The review keeps
    /// reading `ReflectionNote`; the journal is where the words are read back.
    private func mirrorToJournal(_ saved: ReflectionNote) async {
        guard let journal else { return }
        let day = saved.createdAt
        guard canWriteReflection else { journalMirrorFailed = true; return }
        do {
            let existing = try await journal.fetchJournalDay(containing: day) ?? JournalDayValue(day: day)
            guard canWriteReflection else { journalMirrorFailed = true; return }
            guard let merged = JournalDayCloseWriter.merged(
                day: existing, noteID: saved.id, text: saved.noteText, energy: saved.energy, at: day
            ) else { return }
            try await journal.saveJournalDay(merged)
            journalMirrorFailed = false
        } catch {
            // The line itself is saved; only its copy in the journal is not.
            journalMirrorFailed = true
        }
    }
}
