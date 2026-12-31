import SwiftUI
import UIKit

/// The staged-scenario surface. Despite the name it renders every
/// `PlanningScenarioSource` Plan can be handed, not just Minimum Viable Day —
/// the copy switches, the shape does not.
struct PlanMinimumViableDayCard: View {
    let store: PlanStore
    @Environment(\.homeStartFocus) private var startFocus
    /// Set when applying would move the task for the third time.
    @State private var question: ThirdMoveQuestion?
    @State private var isAnswering = false
    @State private var picksDay = false

    var body: some View {
        if let scenario = store.pendingScenario {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    Self.title(scenario.source),
                    systemImage: Self.symbol(scenario.source)
                )
                    .font(.headline)
                if let refresh = store.scenarioRefreshResult {
                    Label(
                        "Plan changed · Preview updated",
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                    .accessibilityIdentifier("plan.minimumViableDay.refreshed")
                    DisclosureGroup("What changed") {
                        ForEach(refresh.previousDiff) { change in
                            Text("\(change.title): \(change.after ?? String(localized: "None"))")
                                .font(.caption)
                                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        }
                    }
                    .font(.caption)
                }
                ForEach(scenario.diff) { change in
                    PlanScenarioDiffRow(change: change, isResolved: false)
                }
                ForEach(scenario.validationIssues, id: \.self) { issue in
                    Label(issue, systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                if scenario.source == .minimumViableDay,
                   scenario.isReadyToApply == false,
                   let snapshot = store.daySnapshot {
                    chooser(snapshot)
                }
                if let question {
                    thirdMove(question)
                } else {
                    buttons(scenario)
                }
            }
            .foundationClayCard()
            .accessibilityIdentifier("plan.minimumViableDay.preview")
            .onChange(of: scenario.id) { if isAnswering == false { question = nil } }
            .sheet(isPresented: $picksDay) {
                ThirdMoveDaySheet { day in answer(.day(day)) }
            }
        }
        // No entry of its own: a lighter day adds tasks. Make it fit takes them
        // away, and "Keep 1 instead" is there.
    }

    private func buttons(_ scenario: PlanningScenario) -> some View {
        HStack {
            // "Not now", the proposal contract's own words: nothing has
            // changed, and the choice can come back later.
            Button("Not now") {
                Haptic.pick.play()
                store.dismissScenario()
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityHint(
                scenario.source == .minimumViableDay ? "Keeps the current day" : "Keeps the current plan"
            )
            Button(store.isApplyingScenario ? "Applying…" : Self.applyTitle(scenario.source), action: apply)
                .buttonStyle(.lifeBoardPrimaryCompact)
                // Busy while applying, so a second tap cannot apply twice.
                .disabled(scenario.isReadyToApply == false || store.isApplyingScenario || isAnswering)
        }
    }

    private func thirdMove(_ question: ThirdMoveQuestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ThirdMoveCard(
                title: store.task(for: question.taskID)?.title ?? "",
                moveCount: question.moveCount,
                since: question.since,
                offersFocus: startFocus != nil,
                onPickDay: { picksDay = true },
                onChoose: answer
            )
            Button("Not now") {
                Haptic.pick.play()
                self.question = nil
                store.dismissScenario()
            }
            .buttonStyle(.lifeBoardChip)
        }
        .disabled(isAnswering)
    }

    private func apply() {
        guard isAnswering == false else { return }
        isAnswering = true
        Task {
            defer { isAnswering = false }
            store.errorMessage = nil
            question = await store.thirdMoveQuestion()
            // Asked, or the count could not be read: nothing moves silently.
            guard question == nil, store.errorMessage == nil else { return }
            await store.applyPendingScenario()
            // Persistence first: the haptic follows a change that actually
            // landed.
            if store.pendingScenario == nil, store.errorMessage == nil {
                Haptic.commit.play()
            }
        }
    }

    private func answer(_ choice: ThirdMoveChoice) {
        guard isAnswering == false, let taskID = question?.taskID else { return }
        isAnswering = true
        // The card is gone once the answer is saved.
        let startFocus = startFocus
        Task {
            defer { isAnswering = false }
            guard await store.answerThirdMove(choice, taskID: taskID) else {
                Haptic.fail.play()
                return
            }
            question = nil
            Haptic.commit.play()
            guard choice == .firstTenMinutes else { return }
            _ = await startFocus?.start(taskID, .init(timeBlockID: nil, duration: ThirdMoveChoice.focusDuration))
        }
    }

    private static func title(_ source: PlanningScenarioSource) -> String {
        switch source {
        case .minimumViableDay: String(localized: "Lighter day")
        case .repair: String(localized: "Repair preview")
        case .multiItemReschedule: String(localized: "Reschedule preview")
        case .manual: String(localized: "Plan preview")
        // Plan can render a day-close scenario if one is ever handed to it, but
        // it never builds one — Close the Day owns that surface.
        case .dayClose: String(localized: "Close the day")
        case .dayOpen: String(localized: "Start the day")
        }
    }

    private static func symbol(_ source: PlanningScenarioSource) -> String {
        switch source {
        case .minimumViableDay: "leaf.fill"
        case .repair: "wand.and.stars"
        case .multiItemReschedule: "calendar.badge.clock"
        case .manual: "list.bullet.clipboard"
        case .dayClose: "moon.stars"
        case .dayOpen: "sunrise"
        }
    }

    private static func applyTitle(_ source: PlanningScenarioSource) -> String {
        switch source {
        case .minimumViableDay: String(localized: "Apply lighter day")
        case .repair: String(localized: "Apply repair")
        case .multiItemReschedule: String(localized: "Apply reschedule")
        case .manual: String(localized: "Apply changes")
        case .dayClose: String(localized: "Close the day")
        case .dayOpen: String(localized: "Start the day")
        }
    }

    private func chooser(_ snapshot: PlanDaySnapshot) -> some View {
        let readyTasks = snapshot.unscheduledTasks.filter(\.dependenciesReady)
        let selected = store.minimumViableDaySelection
        return VStack(alignment: .leading, spacing: 8) {
            Text("Pick 3 parts")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            HStack(spacing: 8) {
                Menu {
                    ForEach(readyTasks) { task in
                        Button(task.title) {
                            var next = selected
                            next.careTaskID = task.id
                            if next.outcomeTaskID == task.id {
                                next.outcomeTaskID = nil
                            }
                            store.previewMinimumViableDay(selection: next)
                        }
                    }
                } label: {
                    Label("Care", systemImage: "heart")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.lifeBoardChip)

                Menu {
                    ForEach(readyTasks.filter { $0.id != selected.careTaskID }) { task in
                        Button(task.title) {
                            var next = selected
                            next.outcomeTaskID = task.id
                            store.previewMinimumViableDay(selection: next)
                        }
                    }
                } label: {
                    Label("Outcome", systemImage: "scope")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.lifeBoardChip)
            }
            Menu {
                ForEach(snapshot.freeWindows) { window in
                    // Shows what is left of the window; stores the original's
                    // id, because a clipped window has a different one.
                    if let open = window.upcoming(now: Date(), minimum: 15 * 60) {
                        Button("\(PlanSectionCopy.time(open.startAt))–\(PlanSectionCopy.time(open.endAt))") {
                            var next = selected
                            next.restWindowID = window.id
                            store.previewMinimumViableDay(selection: next)
                        }
                    }
                }
            } label: {
                Label("Rest", systemImage: "moon.zzz")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.lifeBoardChip)
        }
        .accessibilityIdentifier("plan.minimumViableDay.chooser")
    }
}

/// One proposed change: what it is, what it was, what it becomes.
///
/// Shared by Plan's staged scenario and Home's in-place repair. `isResolved`
/// is the after-apply state: the old value fades and is struck through while
/// the new one settles in, so "what changed" is shown rather than asserted.
struct PlanScenarioDiffRow: View {
    let change: PlanningScenarioDiff
    let isResolved: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(change.title)
                .lifeboardFont(.support)
                .fontWeight(.semibold)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            // Side by side when both fit; otherwise the new time takes its own
            // line and wraps. It is the fact being decided on.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { movement }
                VStack(alignment: .leading, spacing: 4) { movement }
            }
            .lifeboardFont(.caption1)
            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(PlanScenarioDiffRow.accessibilityText(change, isResolved: isResolved))
    }

    @ViewBuilder
    private var movement: some View {
        if let before = change.before {
            Text(before)
                .fixedSize(horizontal: false, vertical: true)
                .strikethrough(isResolved)
                .opacity(isResolved ? 0.5 : 1)
            Image(systemName: "arrow.right")
                .lifeboardFont(.caption2)
                .accessibilityHidden(true)
        }
        if let after = change.after {
            Text(after)
                .fixedSize(horizontal: false, vertical: true)
                .fontWeight(isResolved ? .semibold : .regular)
                .foregroundStyle(Color(isResolved ? SemanticColorTokens.inkPrimary : SemanticColorTokens.inkSecondary))
                .contentTransition(.opacity)
        }
    }

    static func accessibilityText(_ change: PlanningScenarioDiff, isResolved: Bool) -> String {
        let movement: String
        switch (change.before, change.after) {
        case let (before?, after?): movement = isResolved ? "moved from \(before) to \(after)" : "from \(before) to \(after)"
        case let (nil, after?): movement = after
        case let (before?, nil): movement = isResolved ? "removed from \(before)" : "remove from \(before)"
        case (nil, nil): movement = ""
        }
        return movement.isEmpty ? change.title : "\(change.title), \(movement)"
    }
}
