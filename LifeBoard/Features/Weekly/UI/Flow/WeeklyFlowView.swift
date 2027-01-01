import LifeBoardDomain
import SwiftUI

/// The week behind its one door: look back, sort, then plan.
///
/// Pushed onto the caller's stack, so it brings no `NavigationStack`.
struct WeeklyFlowView: View {
    let planStore: PlanStore
    let onClose: () -> Void
    let onOpenTask: (UUID) -> Void

    @Environment(\.weeklyFlow) private var weeklyFlow
    @State private var store: WeeklyFlowStore?

    var body: some View {
        Group {
            if let store {
                WeeklyFlowSteps(store: store, planStore: planStore, onClose: onClose, onOpenTask: onOpenTask)
            } else if weeklyFlow == nil {
                // Opened from a screen the shell did not wire.
                StatusSurface(state: .unavailable, title: String(localized: "Couldn’t load week"), message: "")
                    .padding(20)
            } else {
                StatusSurface(state: .loading, title: String(localized: "Loading…"), message: "")
                    .padding(20)
            }
        }
        .accessibilityIdentifier("weekly.flow")
        .task {
            guard store == nil, let weeklyFlow else { return }
            let created = WeeklyFlowStore(repository: weeklyFlow.repository, weeks: weeklyFlow.weeks())
            store = created
            await created.load()
        }
    }
}

/// The workspace on the week being planned. The door opens it directly once the
/// week due is reviewed; the review leads to the same screen.
struct WeeklyPlanWeekView: View {
    let store: PlanStore
    let entry: WeeklyPlanningEntry
    var weeks: WeeklyFlowWeeks?
    var linkDay: PlanningDay?
    @State private var positioned = false
    var review: WeeklyWorkspaceReviewHandoff?
    let onClose: () -> Void

    @Environment(\.weeklyFlow) private var weeklyFlow

    var body: some View {
        WeeklyPlanningWorkspaceView(
            store: store,
            entry: entry,
            plannedWeekStart: planned?.planned.start,
            review: review,
            onClose: onClose
        )
        .task { await openPlannedWeek() }
    }

    /// Work from earlier is placed from today, whatever week is planned next.
    private var planned: WeeklyFlowWeeks? {
        guard entry == .week else { return nil }
        let calendar = store.workspaceCalendar
        if let day = linkDay?.inTimeZone(calendar.timeZone).startDate(calendar: calendar),
           let start = calendar.dateInterval(of: .weekOfYear, for: day)?.start {
            return WeeklyFlowWeeks.planning(from: start, calendar: calendar)
        }
        return weeks ?? weeklyFlow?.weeks()
    }

    private func openPlannedWeek() async {
        await store.load()
        guard !Task.isCancelled, !positioned, let planned else { return }
        let calendar = store.workspaceCalendar
        positioned = true
        if let linkDay {
            await store.select(day: linkDay.inTimeZone(calendar.timeZone))
            return
        }
        await store.select(day: PlanningDay(
            date: planned.firstPlannableDay(now: Date(), calendar: calendar),
            timeZone: calendar.timeZone,
            calendar: calendar
        ))
    }
}

private struct WeeklyFlowSteps: View {
    @Bindable var store: WeeklyFlowStore
    let planStore: PlanStore
    let onClose: () -> Void
    let onOpenTask: (UUID) -> Void

    var body: some View {
        switch store.flow.step {
        case .lookBack, .sort, .commit:
            review
        case .plan, .done:
            WeeklyPlanWeekView(
                store: planStore,
                entry: .week,
                weeks: store.weeks,
                review: WeeklyWorkspaceReviewHandoff(
                    receiptText: store.flow.reviewReceipt,
                    undo: { await store.undoReview() },
                    onPlanned: { store.planned(placed: $0) }
                ),
                onClose: onClose
            )
        }
    }

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { reviewContent }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                // The route is uncapped for the workspace; the review reads as a page.
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .id(store.flow.step == .lookBack)
        .scrollDismissesKeyboard(.interactively)
        .background { Color(SemanticColorTokens.foundationCanvas).ignoresSafeArea() }
        .navigationTitle(store.flow.step == .lookBack ? String(localized: "Look back") : String(localized: "Sort what’s left"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .lifeBoardMotion(.route, value: store.flow.step)
        .task(id: store.draft) {
            // Cancelled by the next keystroke, so only a pause is written.
            try? await _Concurrency.Task.sleep(for: .milliseconds(350))
            if _Concurrency.Task.isCancelled == false { await store.keepDraft() }
        }
        .onDisappear { _Concurrency.Task { await store.keepDraft() } }
    }

    @ViewBuilder
    private var reviewContent: some View {
        switch store.phase {
        case .loading:
            StatusSurface(state: .loading, title: String(localized: "Loading…"), message: "")
        case .failed:
            StatusSurface(
                state: .recoverableError,
                title: String(localized: "Couldn’t load week"),
                message: "",
                actionTitle: String(localized: "Try again"),
                action: { _Concurrency.Task { await store.load() } }
            )
        case .ready:
            if store.flow.step == .lookBack {
                WeeklyLookBackStep(store: store, onOpenTask: onOpenTask)
            } else {
                WeeklySortStep(store: store, onOpenTask: onOpenTask)
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if store.phase == .ready {
            HStack(spacing: 12) {
                if store.flow.step == .lookBack {
                    Button("Next") {
                        Haptic.pick.play()
                        store.next()
                    }
                    .buttonStyle(.lifeBoardPrimary)
                    .accessibilityIdentifier("weekly.flow.next")
                } else {
                    backButton
                    commitButton
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background { Color(SemanticColorTokens.foundationSurfaceRaised).ignoresSafeArea(edges: .bottom) }
        }
    }

    private var backButton: some View {
        Button("Back", systemImage: "chevron.left") {
            Haptic.pick.play()
            store.back()
        }
        .buttonStyle(.lifeBoardChip)
        .frame(minHeight: 44)
        .disabled(store.flow.step == .commit)
        .accessibilityIdentifier("weekly.flow.back")
    }

    private var commitButton: some View {
        Button(store.flow.commitTitle) {
            _Concurrency.Task {
                if await store.commit() { Haptic.commit.play() } else { Haptic.fail.play() }
            }
        }
        .buttonStyle(.lifeBoardPrimary)
        .disabled(store.flow.step == .commit)
        .accessibilityIdentifier("weekly.flow.commit")
    }
}
