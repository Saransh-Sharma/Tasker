import SwiftUI
import UIKit

/// The agenda presentation of the day: free windows, "fits next" suggestions,
/// and the schedule itself either grouped by daypart or listed flat.
///
/// `PlanDayTimeCanvas` is the alternative presentation of the same data; the
/// root picks between them.
struct PlanScheduleSection: View {
    let store: PlanStore
    let snapshot: PlanDaySnapshot
    @Binding var scheduleGrouping: PlanScheduleGrouping
    @Binding var showsBlockComposer: Bool
    @Binding var pendingFocusSetup: FocusSetupContext?
    let onOpenTask: (UUID) -> Void
    @State private var openTime: PlanOpenTimeDraft?
    @Environment(\.homeStartFocus) private var startFocusNow

    var body: some View {
        // Restated from the root's `LazyVStack(spacing: 16)`, which no longer
        // reaches these children now that they live behind a struct boundary.
        LazyVStack(spacing: 16) {
            let openWindows = snapshot.freeWindows.upcoming(now: Date(), minimum: 15 * 60)
            if openWindows.isEmpty == false {
                PlanSectionHeader("Free time", systemImage: "clock.badge.checkmark")
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(openWindows) { window in freeWindowButton(window) }
                    }
                }
                .scrollIndicators(.hidden)
            }
            fitsNextSurface

            if scheduleGrouping == .timeOfDay {
                daypartGroupedSchedule
            } else {
                if snapshot.commitments.isEmpty == false {
                    PlanSectionHeader("Events", systemImage: "calendar")
                    ForEach(snapshot.commitments) { commitmentCard($0) }
                }
                PlanSectionHeader(
                    title: "Time blocks",
                    systemImage: "rectangle.split.3x1",
                    trailing: { sectionTrailing }
                )
                if snapshot.blocks.isEmpty {
                    PlanEmptyCard(
                        title: "No time blocks",
                        detail: nil,
                        symbol: "calendar.badge.plus"
                    )
                } else {
                    ForEach(snapshot.blocks) { blockCard($0) }
                }
                if pastFocus.isEmpty == false {
                    PlanSectionHeader("Focus", systemImage: "timer")
                    ForEach(pastFocus) { PlanAgendaFocusRow(block: $0, onOpenTask: onOpenTask) }
                }
            }
        }
        .sheet(item: $openTime) { draft in
            PlanOpenTimeSheet(draft: draft, tasks: draft.tasks(from: snapshot), onAdd: store.addBlockInOpenTime)
        }
    }

    private var pastFocus: [FocusTimelineBlock] {
        PlanPastFocusLayout.started(on: snapshot.day, store.pastFocus.blocks(on: snapshot.day))
    }

    // MARK: - Daypart-grouped schedule (agenda)

    /// Commitments, blocks and finished focus, in the order they start.
    private var scheduledEntries: [PlanScheduledEntry] {
        let entries = snapshot.commitmentsWithoutBlocks.map(PlanScheduledEntry.commitment)
            + snapshot.blocks.map(PlanScheduledEntry.block)
            + pastFocus.map(PlanScheduledEntry.focus)
        return entries.sorted { $0.startAt < $1.startAt }
    }

    @ViewBuilder
    private var daypartGroupedSchedule: some View {
        let entries = scheduledEntries
        PlanSectionHeader(
            title: "Schedule",
            systemImage: "calendar.day.timeline.left",
            trailing: { sectionTrailing }
        )
        if entries.isEmpty {
            PlanEmptyCard(
                title: "Nothing scheduled",
                detail: nil,
                symbol: "calendar.badge.plus"
            )
        } else {
            ForEach(PlanScheduleDaypart.allCases) { daypart in
                let items = entries.filter { PlanScheduleDaypart.daypart(for: $0.startAt) == daypart }
                if items.isEmpty == false {
                    daypartSubheader(daypart, count: items.filter(\.isScheduled).count)
                    ForEach(items) {
                        scheduledEntryCard($0)
                            .lifeBoardScrollEntrance()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func scheduledEntryCard(_ entry: PlanScheduledEntry) -> some View {
        switch entry {
        case .commitment(let commitment): commitmentCard(commitment)
        case .block(let block): blockCard(block)
        case .focus(let block): PlanAgendaFocusRow(block: block, onOpenTask: onOpenTask)
        }
    }

    private func daypartSubheader(_ daypart: PlanScheduleDaypart, count: Int) -> some View {
        HStack(spacing: 7) {
            Image(systemName: daypart.symbolName)
                .font(.caption.weight(.semibold))
            Text(daypart.title)
                .font(.caption.weight(.semibold))
            if count > 0 {
                Text("\(count)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(SemanticColorTokens.foundationApricotAccent).opacity(0.14), in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(count > 0 ? Text("\(daypart.title), \(count) scheduled") : Text(daypart.title))
    }

    /// Group-by menu plus the add-block button for the schedule section header.
    private var sectionTrailing: some View {
        HStack(spacing: 12) {
            Menu {
                Picker("Group schedule by", selection: $scheduleGrouping) {
                    ForEach(PlanScheduleGrouping.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                    Text(scheduleGrouping.rawValue).font(.caption.weight(.medium))
                }
            }
            .accessibilityLabel("Group schedule by")
            .accessibilityValue(scheduleGrouping.rawValue)

            Button { showsBlockComposer = true } label: {
                Image(systemName: "plus")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
                .buttonStyle(.borderless)
                .accessibilityLabel("Add time block")
                .accessibilityIdentifier("plan.day.addBlock")
        }
    }

    // MARK: - Cards

    @ViewBuilder
    private func freeWindowButton(_ window: FreeWindow) -> some View {
        Button {
            // Clipped again: the row may have been on screen a while.
            guard window.upcoming(now: Date(), minimum: 15 * 60) != nil,
                  let draft = PlanOpenTimeDraft(tapped: window.startAt, in: window, now: Date()) else {
                Task { await store.load() }
                return
            }
            Haptic.pick.play()
            openTime = draft
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(PlanSectionCopy.time(window.startAt))–\(PlanSectionCopy.time(window.endAt))")
                    .font(.subheadline.weight(.semibold))
                Text("\(PlanSectionCopy.duration(window.duration)) open").font(.caption)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color(SemanticColorTokens.foundationSurfaceRecessed), in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens block options")
        .accessibilityIdentifier("plan.agenda.freeWindow.\(window.id)")
        .dropDestination(for: String.self) { values, _ in
            guard let taskID = values.lazy.compactMap({ UUID(uuidString: $0) }).first,
                  let task = store.task(for: taskID), task.dependenciesReady,
                  let open = window.upcoming(now: Date(), minimum: 15 * 60) else { return false }
            Task {
                await store.createBlock(
                    title: task.title,
                    start: open.startAt,
                    duration: min(open.duration, task.estimatedDuration ?? 60 * 60),
                    taskID: task.id
                )
            }
            return true
        } isTargeted: { _ in }
    }

    @ViewBuilder
    private var fitsNextSurface: some View {
        if snapshot.fitsNextCandidates.isEmpty == false {
            PlanSectionHeader("Fits next", systemImage: "sparkles.rectangle.stack")
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(snapshot.fitsNextCandidates.prefix(12)) { candidate in
                        Button {
                            Task {
                                await store.createBlock(
                                    title: candidate.taskTitle,
                                    start: candidate.startAt(notBefore: Date()),
                                    duration: candidate.estimate,
                                    taskID: candidate.taskID
                                )
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(candidate.taskTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(
                                    "\(PlanSectionCopy.duration(candidate.estimate)) · "
                                        + "\(PlanSectionCopy.time(candidate.window.startAt))–"
                                        + "\(PlanSectionCopy.time(candidate.window.endAt))"
                                )
                                .font(.caption)
                                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .frame(minHeight: 52)
                            .background(
                                Color(SemanticColorTokens.foundationSageAccent).opacity(0.14),
                                in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(
                            "Adds a time block for it"
                        )
                        .accessibilityIdentifier(
                            "plan.fitsNext.\(candidate.taskID.uuidString)"
                        )
                    }
                }
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("plan.fitsNext")
        }
    }

    private func commitmentCard(_ commitment: PlanningFixedCommitment) -> some View {
        HStack(spacing: 14) {
            Image(systemName: commitment.source == .externalCalendar ? "calendar" : "rectangle.inset.filled")
                .font(.title3).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(commitment.title).font(.headline)
                Text(commitment.timeLine)
                    .font(.caption).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            Spacer()
        }
        .foundationClayCard()
        .accessibilityIdentifier("plan.nextCommitment")
    }

    private func startFocus(_ block: InternalTimeBlock) {
        if let taskID = block.taskID, let startFocusNow {
            Task { _ = await startFocusNow.start(taskID, PlanQuickFocus.hint(for: block)) }
        } else {
            pendingFocusSetup = PlanQuickFocus.setup(for: block)
        }
    }

    private func blockCard(_ block: InternalTimeBlock) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 4).fill(Color(SemanticColorTokens.foundationApricotAccent).opacity(0.72)).frame(width: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(block.title).font(.headline)
                Text("\(PlanSectionCopy.time(block.startAt))–\(PlanSectionCopy.time(block.endAt)) · \(PlanSectionCopy.duration(block.duration))")
                    .font(.caption).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            Spacer()
            Menu {
                Button("Start focus", systemImage: "timer") {
                    startFocus(block)
                }
                Button("Add 15 min", systemImage: "plus") { Task { await store.resizeBlock(block, minutesDelta: 15) } }
                Button("Remove 15 min", systemImage: "minus") { Task { await store.resizeBlock(block, minutesDelta: -15) } }
                Button("15 min earlier", systemImage: "arrow.up") { Task { await store.moveBlock(block, minutesDelta: -15) } }
                Button("15 min later", systemImage: "arrow.down") { Task { await store.moveBlock(block, minutesDelta: 15) } }
                Button("Split block", systemImage: "rectangle.split.2x1") { Task { await store.splitBlock(block) } }
                Button("Remove", systemImage: "trash", role: .destructive) { Task { await store.deleteBlock(block) } }
            } label: { Image(systemName: "ellipsis.circle") }
        }
        .foundationClayCard()
        .accessibilityIdentifier("plan.block.\(block.id.uuidString)")
    }
}
