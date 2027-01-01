import SwiftUI

/// Close the day: the day's facts, what is left, tomorrow's first task, and a
/// line if there is one to write.
extension DayCloseRoute {
    @ViewBuilder
    var eveningContent: some View {
        if store.alreadyClosed { DayClosedReceiptView(store: store) }
        facts
        if store.alreadyClosed == false {
            leftovers
            if store.anchorCandidates.isEmpty == false { firstTomorrow }
        }
        if canWriteReflection {
            reflection
        } else {
            Label("Private note locked", systemImage: "lock")
                .lifeboardFont(.support)
                .accessibilityIdentifier("dayClose.reflection.locked")
        }
    }

    // MARK: - Facts

    private var factText: String {
        let tasks = store.taskFacts
        return DayCloseHeader.text(
            done: tasks.done,
            left: tasks.left,
            moved: tasks.moved,
            focusMinutes: store.ribbon?.summary.focusedMinutes,
            habits: habits
        ) ?? String(localized: "Nothing planned")
    }

    private var facts: some View {
        Text(factText)
            .lifeboardFont(.headline)
            .monospacedDigit()
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .fixedSize(horizontal: false, vertical: true)
            .dayCloseCard()
            .accessibilityIdentifier("dayClose.facts")
            .task {
                guard let day = store.day.startDate(calendar: store.calendar) else { return }
                habits = await habitTally?.tally(on: day)
            }
    }

    // MARK: - What is left

    private var carryLabel: String { store.carryLabel(now: HomeReferenceClock.now) }

    /// No outer card: the deck's own card is the raised object here.
    @ViewBuilder
    private var leftovers: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let card = store.currentCard {
                deck(front: card)
                if store.isAskingThirdMove(card.id) == false {
                    DayCloseDirectionPad(carryLabel: carryLabel) { decide($0, for: card.id) }
                }
            }
            DayCloseThirdMove(store: store, onOpenFocus: onOpenFocus)
            if store.remainingCount > 0 || store.decidedCount > 0 { deckLine }
            if needsReview { staleNotice }
        }
        .lifeBoardMotion(.cardReflow, value: store.decidedCount)
    }

    private func deck(front: PlanningTaskSummary) -> some View {
        DirectionalDeck(
            // The whole remaining queue, not just the front card: the deck
            // draws one card but sizes its stack from the count.
            items: store.remainingCards,
            candidates: { _ in DayCloseDirection.allCases },
            actionLabel: { direction in
                direction == .tomorrow
                    ? String(localized: "Move \(front.title) to \(carryLabel)")
                    : direction.accessibilityLabel(for: front.title)
            },
            onCommit: { task, direction in decide(direction, for: task.id) },
            card: { task, armed in DayCloseCard(task: task, armedDirection: armed, carryLabel: carryLabel) }
        )
        .accessibilityIdentifier("dayClose.deck")
    }

    /// A selection haptic, not success: nothing is saved until the day closes.
    private func decide(_ direction: DayCloseDirection, for taskID: UUID) {
        store.decide(direction, for: taskID)
        Haptic.pick.play()
    }

    /// "4 left · Undo · All to Tomorrow", or what was decided once none are left.
    private var deckLine: some View {
        AdaptiveStack(spacing: 12, stackedSpacing: 8) {
            Text(deckText)
                .lifeboardFont(.support)
                .monospacedDigit()
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(store.remainingCount > 0 ? "dayClose.deck.left" : "dayClose.deck.settled")
            Spacer(minLength: 8)
            if store.decisionOrder.isEmpty == false {
                Button("Undo") {
                    store.bringBackLastCard()
                    Haptic.decline.play()
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("dayClose.deck.bringBack")
            }
            if store.canMoveAllToTomorrow {
                Button("All to \(carryLabel)") {
                    store.moveAllToTomorrow()
                    Haptic.pick.play()
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("dayClose.deck.allToTomorrow")
            }
        }
    }

    private var deckText: String {
        guard store.remainingCount == 0 else { return String(localized: "\(store.remainingCount) left") }
        return store.summary.map { row in
            guard row.direction == .tomorrow else { return row.text }
            let count = store.decisions.values.filter { $0 == .tomorrow }.count
            return String(localized: "\(count) moved to \(carryLabel)")
        }.joined(separator: RowFact.separator)
    }

    /// A close was refused because tasks changed elsewhere, and nobody has
    /// looked at them yet.
    private var needsReview: Bool {
        guard case .recoverableFailure = store.applyPhase else { return false }
        return store.staleTaskIDs.isEmpty == false
    }

    private var staleNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            supportLine(String(localized: "Your plan changed."))
            Button("Review again") { Task { await store.reviewAfterConflict() } }
                .buttonStyle(.lifeBoardChip)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dayClose.conflict")
    }

    // MARK: - First tomorrow

    private var firstTomorrow: some View {
        AdaptiveStack(spacing: 12, stackedSpacing: 4) {
            Text("First \(carryLabel.lowercased())")
                .lifeboardFont(.body)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer(minLength: 8)
            Menu {
                firstTomorrowTasks
                if store.anchorTaskID != nil { firstTomorrowTimes }
            } label: {
                HStack(spacing: 8) {
                    Text(firstTomorrowText)
                        .lifeboardFont(.support)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.down")
                        .lifeboardFont(.caption2)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("First \(carryLabel.lowercased())")
            .accessibilityValue(firstTomorrowText)
            .accessibilityIdentifier("dayClose.anchor")
        }
        .dayCloseCard()
    }

    private var firstTomorrowText: String {
        guard let id = store.anchorTaskID, let task = store.unfinished.first(where: { $0.id == id }) else {
            return String(localized: "Not set")
        }
        guard let start = store.anchorStart else { return task.title }
        return task.title + RowFact.separator + start.formatted(date: .omitted, time: .shortened)
    }

    private var firstTomorrowTasks: some View {
        Section("Task") {
            ForEach(store.anchorCandidates) { task in
                choice(task.title, isChosen: store.anchorTaskID == task.id) { store.setAnchor(task.id) }
                    .accessibilityIdentifier("dayClose.anchor.\(task.id.uuidString)")
            }
            if store.anchorTaskID != nil {
                choice(String(localized: "Not set"), isChosen: false) { store.setAnchor(nil) }
            }
        }
    }

    private var firstTomorrowTimes: some View {
        Section("Time") {
            ForEach(store.anchorStartTimes, id: \.self) { start in
                choice(
                    start.formatted(date: .omitted, time: .shortened),
                    isChosen: store.anchorStart == start
                ) { store.setAnchorStart(start) }
            }
            choice(String(localized: "No time"), isChosen: store.anchorStart == nil) { store.setAnchorStart(nil) }
        }
    }

    private func choice(_ title: String, isChosen: Bool, pick: @escaping () -> Void) -> some View {
        Button {
            pick()
            Haptic.pick.play()
        } label: {
            if isChosen { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    // MARK: - Energy and a line

    private var reflection: some View {
        VStack(alignment: .leading, spacing: 12) {
            DayCloseEnergyRow(energy: $energy)
            if showsNote || note.isEmpty == false {
                noteField
            } else {
                Button("Add a line") {
                    showsNote = true
                    noteIsFocused = true
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("dayClose.reflection.add")
            }
            reflectionStatus
        }
        .disabled(reflections == nil || savingReflection || reflectionSaved)
        .dayCloseCard()
    }

    private var noteField: some View {
        TextField(
            "Note",
            text: $note,
            prompt: Text("Note").foregroundColor(Color(SemanticColorTokens.inkSecondary)),
            axis: .vertical
        )
        .lineLimit(2...4)
        .textFieldStyle(.plain)
        .focused($noteIsFocused)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { noteIsFocused = false }
            }
        }
        .accessibilityIdentifier("dayClose.reflection.note")
    }

    /// Closing the day saves the line with it. A separate Save is only offered
    /// once the day is already closed, or after a save did not take.
    @ViewBuilder
    private var reflectionStatus: some View {
        if case .recoverableFailure = reflectionPhase {
            supportLine(String(localized: "Couldn’t save note."))
            saveNote
        } else if store.alreadyClosed && needsReflectionSave {
            saveNote
        } else if reflectionSaved {
            supportLine(String(localized: "Note saved"))
        }
        if journalMirrorFailed {
            supportLine(String(localized: "Couldn’t add note to your journal."))
                .accessibilityIdentifier("dayClose.reflection.journalFailed")
        }
        if reflections == nil {
            supportLine(String(localized: "Couldn’t load notes. You can still close the day."))
        }
    }

    private var saveNote: some View {
        CommitControl(
            title: String(localized: "Save note"),
            runningTitle: String(localized: "Saving…"),
            successTitle: String(localized: "Saved"),
            phase: reflectionPhase
        ) {
            Task {
                await saveReflection()
                if reflectionSaved { Haptic.commit.play() } else { Haptic.fail.play() }
            }
        }
        .accessibilityIdentifier("dayClose.reflection.commit")
    }

    // MARK: - Close

    @ViewBuilder
    var closeAction: some View {
        if store.alreadyClosed {
            Button("Done") { onFinished() }
                .buttonStyle(.lifeBoardPrimary)
                .accessibilityIdentifier("dayClose.done")
        } else {
            VStack(spacing: 8) {
                if case let .recoverableFailure(failure) = store.applyPhase { supportLine(failure.message) }
                CommitControl(
                    title: store.closeTitle,
                    runningTitle: String(localized: "Closing…"),
                    successTitle: String(localized: "Day closed"),
                    phase: store.applyPhase,
                    action: { Task { await closeTheDay() } }
                )
                .accessibilityIdentifier("dayClose.commit")
            }
        }
    }

    private func closeTheDay() async {
        // Saving the line is part of closing. If it does not take, the day stays
        // open and the card says why, with the words still in the field.
        guard !savingReflection else { return }
        if needsReflectionSave && canWriteReflection {
            await saveReflection()
            guard reflectionSaved else { return Haptic.fail.play() }
        }
        // The same change would conflict again. The tasks that moved go back on
        // the deck, and the next tap closes.
        if needsReview { return await store.reviewAfterConflict() }
        await store.close()
        guard store.alreadyClosed else { return Haptic.fail.play() }
        closeTrigger += 1
        Haptic.commit.play()
    }
}
