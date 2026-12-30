import LifeBoardUI
import SwiftUI

extension View {
    /// Lays the proposal being previewed over Plan's day. With none it adds
    /// nothing.
    func planProposalPreview(store: PlanStore, isCanvas: Bool) -> some View {
        modifier(PlanProposalPreviewHost(store: store, isCanvas: isCanvas))
    }
}

/// On the canvas the bar sits under the day, above the dock. The agenda
/// scrolls, so there it leads, with the proposed times as rows below it.
private struct PlanProposalPreviewHost: ViewModifier {
    let store: PlanStore
    let isCanvas: Bool
    @State private var center = PlanProposalPreviewCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct RefreshKey: Equatable {
        let sessionID: UUID?
        let tasks: [PlanningTaskSummary]
    }

    private struct PhaseKey: Equatable {
        let sessionID: UUID?
        let phase: PlanProposalPhase?
    }

    func body(content: Content) -> some View {
        let session = center.session
        VStack(spacing: 12) {
            if isCanvas == false, let session {
                bar(session)
                if let preview {
                    PlanProposalAgendaRows(preview: preview)
                }
            }
            content
            if isCanvas, let session {
                bar(session)
            }
        }
        .environment(\.planProposalPreview, preview)
        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: session?.id)
        .task(id: RefreshKey(sessionID: session?.id, tasks: session == nil ? [] : store.tasks)) {
            await session?.refresh()
        }
        .task(id: PhaseKey(sessionID: session?.id, phase: session?.phase)) {
            await follow(session)
        }
    }

    private var preview: ProposalDayPreview? {
        guard let session = center.session, session.isSettled == false, session.phase != .closed,
              let snapshot = store.daySnapshot else { return nil }
        return session.preview(on: snapshot, tasks: store.tasks)
    }

    private func bar(_ session: PlanProposalPreviewSession) -> some View {
        PlanProposalBar(session: session, store: store, anytime: isCanvas ? preview?.anytime ?? [] : []) { center.close(session) }
            .transition(.opacity)
            // Reached before the day it is about.
            .accessibilitySortPriority(1)
    }

    /// Saved first; then the plan is read again, and only then do the ghosts
    /// give way to the real blocks.
    private func follow(_ session: PlanProposalPreviewSession?) async {
        guard let session else { return }
        switch session.phase {
        case .applied:
            guard session.isSettled == false else { return }
            session.didApply()
            await store.load()
            withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) { session.settle() }
        case .closed:
            center.close(session)
        case .review, .applying:
            break
        }
    }
}

/// "2 changes · Not now · Apply 2", then the receipt in the same place.
struct PlanProposalBar: View {
    let session: PlanProposalPreviewSession
    let store: PlanStore
    /// Tasks the canvas has no hour to draw at.
    let anytime: [String]
    let onClose: () -> Void

    var body: some View {
        if case .applied(let message, let until) = session.phase {
            if session.isSettled { receipt(message, until: until) }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                AdaptiveStack(spacing: 8) {
                    title
                    Spacer(minLength: 0)
                    buttons
                }
                if let note = session.note, session.staleIDs.isEmpty {
                    Text(note)
                        .lifeboardFont(.caption1)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if anytime.isEmpty == false {
                    Text("Anytime · \(anytime.joined(separator: ", "))")
                        .lifeboardFont(.caption1)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("plan.proposal.anytime")
                }
                days
                notPlaced
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan.proposal.bar")
        }
    }

    private var isStale: Bool { session.staleIDs.isEmpty == false }

    private var title: some View {
        Text(isStale ? String(localized: "Plan changed") : EvaProposalSelection.countTitle(session.changes.count))
            .lifeboardFont(.headline)
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("plan.proposal.title")
    }

    @ViewBuilder
    private var buttons: some View {
        Button("Not now") {
            Haptic.pick.play()
            session.returnToChat(leavingOutStale: false)
            onClose()
        }
        .buttonStyle(.lifeBoardChip)
        .disabled(session.phase == .applying)
        .accessibilityHint("Returns to the chat")
        .accessibilityIdentifier("plan.proposal.notNow")

        if isStale {
            Button("Review") {
                Haptic.pick.play()
                session.returnToChat(leavingOutStale: true)
                onClose()
            }
            .buttonStyle(.lifeBoardPrimaryCompact)
            .accessibilityHint("Opens the proposal in chat")
            .accessibilityIdentifier("plan.proposal.review")
        } else {
            Button(applyTitle) {
                // The commit haptic follows the write, from the apply itself.
                Task { await session.apply() }
            }
            .buttonStyle(.lifeBoardPrimaryCompact)
            .disabled(session.canApply == false)
            .accessibilityIdentifier("plan.proposal.apply")
        }
    }

    private var applyTitle: String {
        session.phase == .applying
            ? String(localized: "Applying…")
            : EvaProposalSelection.applyTitle(session.changes.count)
    }

    /// Only the days the proposal touches, and the way back to them after
    /// looking at another.
    @ViewBuilder
    private var days: some View {
        let affected = session.days()
        let isElsewhere = affected.contains { $0.isSameDay(as: store.selectedDay) } == false
        if affected.count > 1 || (isElsewhere && affected.isEmpty == false) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(affected, id: \.self) { day in dayChip(day) }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func dayChip(_ day: PlanningDay) -> some View {
        let isShown = day.isSameDay(as: store.selectedDay)
        return Button(ProposalPreviewCopy.day(day)) {
            Haptic.pick.play()
            Task { await store.select(day: day) }
        }
        .buttonStyle(.lifeBoardChip)
        .foregroundStyle(Color.lifeboard(isShown ? .accentPrimary : .textSecondary))
        .accessibilityAddTraits(isShown ? [.isSelected] : [])
        .accessibilityIdentifier("plan.proposal.day.\(day.year)-\(day.month)-\(day.day)")
    }

    @ViewBuilder
    private var notPlaced: some View {
        if session.notPlaced.isEmpty == false {
            CountedDisclosureRow(
                title: String(localized: "Not placed"),
                count: session.notPlaced.count,
                storageKey: "plan.proposal.notPlaced.isExpanded",
                isExpandedByDefault: false
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(session.notPlaced) { row in
                        Text(verbatim: "\(row.title) · \(row.reason)")
                            .lifeboardFont(.caption1)
                            .foregroundStyle(Color.lifeboard(.textSecondary))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan.proposal.notPlaced")
        }
    }

    private func receipt(_ message: String, until: Date?) -> some View {
        var undo: (() -> Void)?
        if let until, until > Date() {
            undo = {
                Task {
                    guard await session.undo() else { return Haptic.fail.play() }
                    await store.load()
                }
            }
        }
        return ReceiptBar(
            ActionReceiptPresentation(
                id: session.id,
                message: message,
                detail: until.map { String(localized: "until \($0.formatted(date: .omitted, time: .shortened))") }
            ),
            undo: undo,
            destination: nil,
            onDismiss: onClose
        )
        .accessibilityIdentifier("plan.proposal.receipt")
    }
}
