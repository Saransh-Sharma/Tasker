import SwiftUI
import UIKit
import LifeBoardUI

extension EnvironmentValues {
    @Entry var makeItFit: MakeItFitCapability? = nil
}

extension View {
    /// Counts the times a slipping day is brought up. `nil` while the day is
    /// not known.
    func notesSlippingDay(isOver: Bool?, now: Date = Date()) -> some View {
        onChange(of: isOver, initial: true) { _, isOver in
            if let isOver { SlippingDayLog.shared.note(isOver: isOver, now: now) }
        }
    }

    /// Opens Make it fit. `onApplied` runs only when something was saved; hand
    /// its result to a receipt with Undo. `onOpenFocus` opens the session that
    /// "First 10 minutes" started, and `focusOrigin` is where it returns to.
    func makeItFitSheet(
        isPresented: Binding<Bool>,
        focusOrigin: Destination = .plan,
        onOpenFocus: @escaping @MainActor (UUID) -> Void,
        onApplied: @escaping @MainActor (MoveResult) -> Void
    ) -> some View {
        sheet(isPresented: isPresented) {
            PresentationScaffold(mode: .utility, readableWidth: 560) {
                MakeItFitView(focusOrigin: focusOrigin, onOpenFocus: onOpenFocus, onApplied: onApplied) {
                    isPresented.wrappedValue = false
                }
            }
            .presentationDetents([.large])
        }
    }
}

/// How far over today is, one destination per task, one button.
struct MakeItFitView: View {
    private struct ChangedDay: Error { let day: FitDay }

    private enum Failure: Equatable {
        case load, save, focus, refreshed
        case estimate(UUID, TimeInterval)

        var message: LocalizedStringKey {
            switch self {
            case .load: "Couldn’t load today."
            case .save: "Couldn’t move tasks."
            case .focus: "Couldn’t start focus."
            case .refreshed: "Today changed. Check the plan."
            case .estimate: "Couldn’t save time."
            }
        }
    }

    let focusOrigin: Destination
    let onOpenFocus: @MainActor (UUID) -> Void
    let onApplied: @MainActor (MoveResult) -> Void
    let onClose: @MainActor () -> Void

    @Environment(\.makeItFit) private var capability
    @Environment(\.focusQuickStart) private var focusQuickStart
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft: FitDraft?
    @State private var failure: Failure?
    @State private var isSaving = false
    @State private var hasSeated = false
    @State private var pickingTaskID: UUID?
    @State private var pickedDay = Date()

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Make today fit")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: onClose)
                            .keyboardShortcut(.cancelAction)
                            .disabled(isSaving)
                            .accessibilityIdentifier("plan.fit.close")
                    }
                }
                .navigationDestination(item: $pickingTaskID) { dayPicker(for: $0) }
        }
        .task { await load() }
        .interactiveDismissDisabled(isSaving)
        .onChange(of: draft?.fit) { _, fit in remainderChanged(to: fit) }
        .accessibilityIdentifier("plan.fit.sheet")
    }

    // MARK: Layout

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                failureNotice
                if let draft {
                    if typeSize.isAccessibilitySize { remainder(draft) }
                    if !draft.day.tasks.isEmpty {
                        FitReasonView(draft: draft) { option in change { $0.preview(option) } }
                            .disabled(isSaving)
                        rows(draft).disabled(isSaving)
                    } else { empty }
                    fixedRow(draft)
                } else if failure == nil {
                    Text("Loading…")
                        .lifeboardFont(.support)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .safeAreaInset(edge: .top, spacing: 0) { pinnedRemainder }
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
    }

    /// Always in sight while rows change, except at accessibility sizes, where
    /// it would take the room the rows need.
    @ViewBuilder
    private var pinnedRemainder: some View {
        if let draft, typeSize.isAccessibilitySize == false {
            remainder(draft)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color.lifeboard(.bgElevated))
        }
    }

    private func remainder(_ draft: FitDraft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FitBar(fit: draft.fit, openingWork: draft.day.tasks.compactMap(FitDraft.estimate).reduce(0, +))
            if draft.freedTime > 0 {
                Text("\(LifeBoardDuration.text(seconds: draft.freedTime)) freed")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .accessibilityIdentifier("plan.fit.relief")
            }
        }
    }

    private var empty: some View {
        Text("No tasks today")
            .lifeboardFont(.body)
            .foregroundStyle(Color.lifeboard(.textSecondary))
            .accessibilityIdentifier("plan.fit.empty")
    }

    private func rows(_ draft: FitDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let fixed = draft.day.tasks.filter { draft.isFixed($0.id) }
            let movable = draft.day.tasks.filter { !draft.isFixed($0.id) }
            let known = movable.filter { !draft.offersEstimate($0) }
            let unknown = movable.filter { draft.offersEstimate($0) }
            ForEach(known + unknown) { task in
                if unknown.first?.id == task.id {
                    Text("Set time")
                        .lifeboardFont(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 8)
                }
                FitTaskRow(
                    task: task,
                    destination: draft.destination(of: task.id),
                    startsFocus: draft.focusTaskID == task.id,
                    firstTomorrow: draft.day.firstTomorrow,
                    offersEstimate: draft.offersEstimate(task),
                    onSetEstimate: { setEstimate($0, for: task.id) },
                    onMove: { place in change { $0.move(task.id, to: place) } },
                    onPickDay: { pickDay(for: task.id) }
                )
                if draft.asks(task.id) { thirdMove(task, in: draft) }
            }
            ForEach(fixed) { task in
                Label(task.title, systemImage: "lock")
                    .lifeboardFont(.body)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .accessibilityLabel("Fixed · \(task.title)")
            }
        }
        .disabled(isSaving)
    }

    private func thirdMove(_ task: PlanningTaskSummary, in draft: FitDraft) -> some View {
        ThirdMoveCard(
            title: task.title,
            moveCount: draft.day.moveCounts[task.id] ?? 0,
            since: draft.day.movedSince[task.id],
            offersFocus: focusQuickStart != nil,
            onPickDay: { pickDay(for: task.id) },
            onChoose: { choice in change { $0.answer(choice, for: task.id) } }
        )
        .padding(12)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
        .transition(.opacity)
    }

    /// Events and fixed blocks do not move, so they are a fact, not a choice.
    @ViewBuilder
    private func fixedRow(_ draft: FitDraft) -> some View {
        if let next = draft.day.fixed.first {
            CountedDisclosureRow(
                title: String(localized: "Fixed: \(FitCopy.fixed(next))"),
                count: draft.day.fixed.count,
                storageKey: "plan.fit.fixed.isExpanded",
                isExpandedByDefault: false
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(draft.day.fixed) { commitment in
                        Text(FitCopy.fixed(commitment))
                            .lifeboardFont(.support)
                            .monospacedDigit()
                            .foregroundStyle(Color.lifeboard(.textSecondary))
                    }
                }
            }
            .accessibilityIdentifier("plan.fit.fixed")
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let draft, draft.day.tasks.isEmpty == false {
            VStack(spacing: 8) {
                Button(FitCopy.primary(moved: draft.movedCount, startsFocus: draft.focusTaskID != nil), action: apply)
                    .buttonStyle(.lifeBoardPrimary)
                    .disabled(draft.canApply == false || isSaving)
                    .accessibilityIdentifier("plan.fit.apply")
                Button("Keep 1 instead") {
                    Haptic.pick.play()
                    change { $0.keepOne() }
                }
                .lifeboardFont(.buttonSmall)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(draft.canKeepOne == false || isSaving)
                .accessibilityIdentifier("plan.fit.keepOne")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color.lifeboard(.bgElevated))
        }
    }

    @ViewBuilder
    private var failureNotice: some View {
        if let failure {
            HStack(spacing: 12) {
                Text(failure.message)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(failure == .refreshed ? "OK" : "Try again") { retry(failure) }
                    .lifeboardFont(.buttonSmall)
                    .frame(minHeight: 44)
                    .disabled(isSaving)
                    .accessibilityIdentifier("plan.fit.retry")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan.fit.error")
        }
    }

    // MARK: A later day

    private var tomorrow: Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? Date()
    }

    private func pickDay(for taskID: UUID) {
        pickedDay = tomorrow
        pickingTaskID = taskID
    }

    private func dayPicker(for taskID: UUID) -> some View {
        ScrollView {
            DatePicker("Day", selection: $pickedDay, in: tomorrow..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(16)
        }
        .navigationTitle("Pick a day")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    Haptic.pick.play()
                    change { $0.answer(.day(pickedDay), for: taskID) }
                    pickingTaskID = nil
                }
                .accessibilityIdentifier("plan.fit.day.confirm")
            }
        }
    }

    // MARK: Actions

    private func change(_ edit: (inout FitDraft) -> Void) {
        guard var next = draft else { return }
        edit(&next)
        withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) {
            draft = next
        }
    }

    /// One tick, the first time the day fits. VoiceOver hears every new sum.
    private func remainderChanged(to fit: SlippingDay.Measure?) {
        guard let draft, let fit, !draft.changes.isEmpty || !draft.estimatedHere.isEmpty else { return }
        UIAccessibility.post(notification: .announcement, argument: FitCopy.spokenHeadline(fit))
        guard fit.fits, hasSeated == false else { return }
        hasSeated = true
        Haptic.threshold.play()
    }

    private func load() async {
        guard draft == nil else { return }
        guard let capability else {
            failure = .load
            return
        }
        do {
            let day = try await capability.load(Date())
            let loaded = FitDraft(day: day)
            // A day that already fits has nothing to seat.
            hasSeated = loaded.fit.fits
            draft = loaded
            failure = nil
        } catch {
            logError(event: "make_it_fit_load_unavailable", message: "Could not load today for Make it fit", fields: ["error": String(describing: error)])
            failure = .load
        }
    }

    private func apply() {
        guard isSaving == false, let capability, let draft, draft.canApply else { return }
        isSaving = true
        _Concurrency.Task {
            defer { isSaving = false }
            do {
                let result = try await capability.plan.apply(draft.changes, recheck: {
                    let latest = try await capability.load(Date())
                    guard draft.matches(latest) else { throw ChangedDay(day: latest) }
                })
                failure = nil
                if result.receiptID != nil {
                    Haptic.commit.play()
                    onApplied(result)
                }
            } catch let changed as ChangedDay {
                self.draft = FitDraft(day: changed.day)
                failure = .refreshed
                return
            } catch {
                Haptic.fail.play()
                logError(event: "make_it_fit_unsaved", message: "Could not save a changed day", fields: ["error": String(describing: error)])
                failure = .save
                return
            }
            await finish(startingFocusOn: draft.focusTaskID)
        }
    }

    /// Saved at once, like an estimate set anywhere else. It is a fact about the
    /// task, not part of the day's change or its Undo.
    private func setEstimate(_ duration: TimeInterval, for taskID: UUID) {
        guard isSaving == false, let capability else { return }
        isSaving = true
        _Concurrency.Task {
            defer { isSaving = false }
            do {
                try await capability.setEstimate(taskID, duration)
                failure = nil
                change { $0.setEstimate(duration, for: taskID) }
                if draft?.fit.fits != true || hasSeated { Haptic.commit.play() }
            } catch {
                Haptic.fail.play()
                logError(event: "make_it_fit_estimate_unsaved", message: "Could not save an estimate", fields: ["error": String(describing: error)])
                failure = .estimate(taskID, duration)
            }
        }
    }

    /// The moves are saved by now; only the session can still go wrong.
    private func finish(startingFocusOn taskID: UUID?) async {
        guard let taskID else {
            onClose()
            return
        }
        let outcome = await focusQuickStart?.start(
            taskID: taskID, estimate: ThirdMoveChoice.focusDuration, origin: focusOrigin
        )
        guard let sessionID = outcome?.sessionID else {
            Haptic.fail.play()
            failure = .focus
            return
        }
        onClose()
        onOpenFocus(sessionID)
    }

    private func retry(_ failure: Failure) {
        switch failure {
        case .load: _Concurrency.Task { await load() }
        case .save: apply()
        case .refreshed: self.failure = nil
        case .estimate(let taskID, let duration): setEstimate(duration, for: taskID)
        case .focus:
            isSaving = true
            _Concurrency.Task {
                defer { isSaving = false }
                await finish(startingFocusOn: draft?.focusTaskID)
            }
        }
    }
}
