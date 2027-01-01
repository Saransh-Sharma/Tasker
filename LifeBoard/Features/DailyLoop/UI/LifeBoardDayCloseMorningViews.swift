import SwiftUI

/// Start the day: today's open tasks with the first few picked, and one button.
extension DayCloseRoute {
    private static var collapsedCount: Int { 4 }

    @ViewBuilder
    var morningContent: some View {
        if store.alreadyCommitted {
            started
        } else {
            mustDo
            if store.earlier.isEmpty == false { fromEarlier }
        }
        yesterday
    }

    // MARK: - Must do

    private var visibleTasks: [DayOpenCandidate] {
        // "Show 1 more" costs the row it saves.
        let folds = showsEveryTask == false && store.openProposal.count > Self.collapsedCount + 1
        return folds ? Array(store.openProposal.prefix(Self.collapsedCount)) : store.openProposal
    }

    private var hiddenCount: Int { store.openProposal.count - visibleTasks.count }

    private var mustDo: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(String(localized: "What comes first?")) {
                if store.openProposal.isEmpty == false {
                    Text("\(store.openSelection.count) of \(store.openProposal.count)")
                        .lifeboardFont(.support)
                        .monospacedDigit()
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .accessibilityIdentifier("dayOpen.count")
                }
            }
            if store.openProposal.isEmpty { supportLine(String(localized: "Nothing planned today")) }
            ForEach(visibleTasks) { taskRow($0) }
            if hiddenCount > 0 {
                Button("Show \(hiddenCount) more") {
                    showsEveryTask = true
                    Haptic.pick.play()
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("dayOpen.showMore")
            }
        }
        .dayCloseCard()
        .lifeBoardMotion(.cardReflow, value: store.openProposal.map(\.id))
        .lifeBoardMotion(.controlMorph, value: store.openSelection)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dayOpen.mustDo")
    }

    /// Any row turns on or off; dragging one onto another sets the order.
    private func taskRow(_ candidate: DayOpenCandidate) -> some View {
        toggleRow(
            candidate.task.title, fact: fact(for: candidate),
            isPicked: store.openSelection.contains(candidate.id)
        ) {
            store.toggleOpenSelection(candidate.id)
        }
        .draggable(candidate.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let moved = items.compactMap(UUID.init(uuidString:)).first, moved != candidate.id else { return false }
            store.moveOpenCandidate(moved, to: candidate.id)
            Haptic.settle.play()
            return true
        }
        .accessibilityActions {
            Button("Move up") { store.moveOpenCandidate(candidate.id, by: -1) }
            Button("Move down") { store.moveOpenCandidate(candidate.id, by: 1) }
        }
        .accessibilityIdentifier("dayOpen.proposal.\(candidate.id.uuidString)")
    }

    private func toggleRow(
        _ title: String,
        fact: String?,
        isPicked: Bool,
        toggle: @escaping () -> Void
    ) -> some View {
        Button {
            toggle()
            Haptic.pick.play()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(Color(isPicked ? SemanticColorTokens.foundationSunInk : SemanticColorTokens.inkTertiary))
                AdaptiveStack(spacing: 12, stackedSpacing: 4) {
                    Text(title)
                        .lifeboardFont(.body)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if let fact {
                        Text(fact)
                            .lifeboardFont(.meta)
                            .monospacedDigit()
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    }
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? [.isSelected] : [])
    }

    private func fact(for candidate: DayOpenCandidate) -> String? {
        if candidate.origin == .anchor { return String(localized: "Picked last night") }
        if let fact = RowFact.text(for: candidate.task) { return fact }
        guard let day = store.day.startDate(calendar: store.calendar) else { return nil }
        return DayOpenOrder.isDue(candidate.task, on: day, calendar: store.calendar)
            ? String(localized: "Due today") : nil
    }

    // MARK: - Earlier

    private var fromEarlier: some View {
        CountedDisclosureRow(
            title: String(localized: "From earlier"),
            count: store.earlier.count,
            detail: store.earlier.count == 1
                ? String(localized: "1 task") : String(localized: "\(store.earlier.count) tasks"),
            storageKey: "lifeboard.dayOpen.fromEarlier.expanded",
            isExpandedByDefault: false
        ) {
            ForEach(store.earlier) { task in
                toggleRow(task.title, fact: RowFact.text(for: task), isPicked: false) { store.pickEarlier(task.id) }
                    .accessibilityIdentifier("dayOpen.earlier.\(task.id.uuidString)")
            }
        }
        .dayCloseCard()
    }

    /// "5 done · 2 open". An unread count is left out, never shown as 0.
    private var yesterdayText: String? {
        let done = store.ribbon?.summary.completedCount ?? 0
        let open = store.openFromYesterday.count
        let facts = [
            done > 0 ? String(localized: "\(done) done") : nil,
            open > 0 ? String(localized: "\(open) open") : nil
        ].compactMap { $0 }
        return facts.isEmpty ? nil : facts.joined(separator: RowFact.separator)
    }

    @ViewBuilder
    private var yesterday: some View {
        if let yesterdayText {
            CountedDisclosureRow(
                title: String(localized: "Yesterday"),
                count: 0,
                detail: yesterdayText,
                storageKey: "lifeboard.dayOpen.yesterday.expanded",
                isExpandedByDefault: false
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.ribbon?.completionMarks ?? []) { mark in
                        Label(mark.title, systemImage: "checkmark")
                            .lifeboardFont(.support)
                    }
                    ForEach(store.openFromYesterday) { task in
                        Label(task.title, systemImage: "circle")
                            .lifeboardFont(.support)
                    }
                }
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .dayCloseCard()
        }
    }

    // MARK: - Started

    private var started: some View {
        AdaptiveStack(spacing: 12) {
            Text(store.openReceiptText)
                .lifeboardFont(.headline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer(minLength: 8)
            if store.openReceipt != nil {
                Button("Undo") {
                    Haptic.decline.play()
                    Task { await store.undoOpen() }
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("dayOpen.undo")
            }
        }
        .dayCloseCard()
        // One warm sweep once the day is saved, never on selection.
        .lifeboardFirstLight(
            trigger: firstLightTrigger,
            tint: Color(SemanticColorTokens.foundationSunAccent)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dayOpen.started")
    }

    private var startTitle: String {
        let count = store.openSelection.count
        // The label is one line; at the largest sizes the list says the count.
        guard count > 0, dynamicTypeSize.isAccessibilitySize == false else { return String(localized: "Start the day") }
        return count == 1
            ? String(localized: "Start the day · 1 task") : String(localized: "Start the day · \(count) tasks")
    }

    @ViewBuilder
    var startAction: some View {
        if store.alreadyCommitted || V2FeatureFlags.dayOpenCommitV1Enabled == false {
            Button("Open Plan") { onFinished() }
                .buttonStyle(.lifeBoardPrimary)
                .accessibilityIdentifier("dayOpen.openPlan")
        } else {
            VStack(spacing: 8) {
                if case let .recoverableFailure(failure) = store.openCommitPhase { supportLine(failure.message) }
                CommitControl(
                    title: startTitle,
                    runningTitle: String(localized: "Starting…"),
                    successTitle: String(localized: "Day started"),
                    phase: store.openCommitPhase,
                    action: { Task { await startTheDay() } }
                )
                .accessibilityIdentifier("dayOpen.commit")
            }
        }
    }

    private func startTheDay() async {
        // The same change would conflict again; read what moved first.
        if case .recoverableFailure = store.openCommitPhase { await store.load() }
        await store.commitToday()
        // The sweep and the haptic wait for the saved receipt, not for the tap.
        guard store.alreadyCommitted else { return Haptic.fail.play() }
        firstLightTrigger += 1
        Haptic.commit.play()
        guard let onStarted else { return }
        let store = self.store
        onStarted(ShellReceipt(message: store.openReceiptText) {
            await store.undoOpen()
            return store.alreadyCommitted == false
        })
    }
}
