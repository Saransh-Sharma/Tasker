import LifeBoardDomain
import LifeBoardUI
import SwiftUI

extension AdaptiveHome {
    @ViewBuilder
    func deadlineSlot(_ context: HomeSlotContext) -> some View {
        if !store.isCustomizing, lifeOSStore.hasLoadedCore {
            HomeDeadlineStack(
                tasks: deadlineTasks, stacks: stacks, lifeOSStore: lifeOSStore,
                palette: context.palette, router: router, position: $homeScroll
            )
        }
    }
}

/// A compact row and its siblings in the same scroll as the rest of Home.
/// The compact selection and the row being inspected are independent.
struct HomeDeadlineStack: View {
    let tasks: [PlanningTaskSummary]
    let stacks: HomeCardStacks
    let lifeOSStore: HomeLifeOSProjectionStore
    let palette: DaypartPalette
    let router: AppRouter
    @Binding var position: ScrollPosition
    @State private var visible: Set<UUID> = []
    @State private var placement: RemovedRow?
    private enum ReaderElement: Hashable { case row(UUID), plan(UUID), pager, toggle, collapse }
    @AccessibilityFocusState private var reader: ReaderElement?
    @Environment(\.dynamicTypeSize) private var type

    private struct RemovedRow {
        let id: UUID
        let index: Int
        let wasLeading: Bool
    }

    private struct Anchor: Hashable {
        let id: UUID
    }

    private var expanded: Bool { tasks.count > 1 && stacks.showsAll }

    private var ordered: [PlanningTaskSummary] {
        let now = lifeOSStore.presentationDate
        let anchor = stacks.orderedAt.flatMap { Calendar.current.isDate($0, inSameDayAs: now) ? $0 : nil }
        return HomeDeadlineOrder.ordered(tasks, now: anchor ?? now)
    }

    var body: some View {
        let items = ordered
        let ids = items.map(\.id)
        let selected = stacks.deadlines.visible(in: ids)
        let rows = visibleRows(items, selected: selected)
        let receiptIndex = receiptIndex(for: rows)
        VStack(alignment: .leading, spacing: 0) {
            if !rows.isEmpty {
                list(rows, ids: ids, receiptIndex: receiptIndex)
            }
            // Outside the disappearing row, even when it was the last one.
            if receiptIndex == nil { receipt }
        }
        .onChange(of: reader) { _, id in stacks.deadlineReaderFocus = id != nil }
        .onDisappear { stacks.deadlineReaderFocus = false }
        .onChange(of: ids, initial: true) { _, new in
            stacks.deadlines.update(new)
            if let detail = stacks.detailID, !new.contains(detail) { stacks.detailID = nil }
        }
        .onChange(of: rows.map(\.id)) { before, after in preserveReadingPosition(before, after) }
        .lifeBoardMotion(.cardReflow, value: rows.map(\.id))
        .lifeBoardMotion(.cardReflow, value: stacks.detailID)
    }

    private func visibleRows(_ items: [PlanningTaskSummary], selected: UUID?) -> [PlanningTaskSummary] {
        guard let first = items.first(where: { $0.id == selected }) else { return [] }
        return expanded ? [first] + items.filter { $0.id != selected } : [first]
    }

    private func receiptIndex(for rows: [PlanningTaskSummary]) -> Int? {
        guard expanded, let placement, let receipt = DeadlinePlanAction.receipt,
              receipt.decodeToken(UUID.self) == placement.id,
              !rows.contains(where: { $0.id == placement.id }),
              rows.indices.contains(placement.index) else { return nil }
        return placement.index
    }

    private func list(_ rows: [PlanningTaskSummary], ids: [UUID], receiptIndex: Int?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, task in
                VStack(alignment: .leading, spacing: 0) {
                    if index == receiptIndex { receipt }
                    if index > 0 { Divider() }
                    row(task, index: index, ids: ids)
                }
                .id(Anchor(id: task.id))
                .onScrollVisibilityChange(threshold: 0.5) { onScreen in
                    if onScreen { visible.insert(task.id) } else { visible.remove(task.id) }
                }
            }
            if expanded, let first = rows.first {
                Button {
                    toggleList()
                    position.scrollTo(id: Anchor(id: first.id), anchor: .top)
                    reader = .row(first.id)
                } label: {
                    Label("Show less", systemImage: "chevron.up")
                        .lifeboardFont(.buttonSmall)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityFocused($reader, equals: .collapse)
                .accessibilityIdentifier("home.deadlines.less")
            }
        }
        .scrollTargetLayout()
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .lifeBoardWidgetGlass(.resting, cornerRadius: 16, palette: palette, homeTile: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.deadlines")
    }

    @ViewBuilder
    private func row(_ task: PlanningTaskSummary, index: Int, ids: [UUID]) -> some View {
        if let due = task.dueDate {
            let facts = HomeDeadlineFacts(due: due, now: lifeOSStore.presentationDate)
            let open = stacks.detailID == task.id
            let layout = type.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: 4))
            layout {
                name(task, facts: facts, leading: index == 0, open: open)
                if index == 0, ids.count > 1 { controls(task.id, ids: ids) }
            }
            if open {
                details(task, due: due, facts: facts, index: index)
            }
        }
    }

    private func name(_ task: PlanningTaskSummary, facts: HomeDeadlineFacts, leading: Bool, open: Bool) -> some View {
        Button {
            stacks.choseCard(at: lifeOSStore.presentationDate)
            stacks.detailID = open ? nil : task.id
            Haptic.pick.play()
        } label: {
            HStack(spacing: 8) {
                if leading {
                    Image(systemName: "calendar")
                        .foregroundStyle(palette.color(for: .foregroundSecondary))
                }
                AdaptiveStack(spacing: 8, stackedSpacing: 4) {
                    Text(task.title)
                        .lifeboardFont(.body)
                        .fontWeight(leading || open ? .semibold : .regular)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(facts.label)
                        .lifeboardFont(.support)
                        .monospacedDigit()
                        .foregroundStyle(palette.color(for: .foregroundSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([task.title, facts.label, facts.time].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(open ? String(localized: "Expanded") : String(localized: "Collapsed"))
        .accessibilityHint(open ? String(localized: "Hides details") : String(localized: "Shows details"))
        .accessibilityAction(named: "Open task") { router.push(.taskDetail(task.id), in: .home) }
        .accessibilityFocused($reader, equals: .row(task.id))
        .accessibilityIdentifier("home.deadline.\(task.id.uuidString)")
    }

    private func controls(_ id: UUID, ids: [UUID]) -> some View {
        let index = ids.firstIndex(of: id) ?? 0
        return HStack(spacing: 0) {
            Button(action: toggleList) {
                HStack(spacing: 4) {
                    Text(expanded ? "\(ids.count)" : "\(index + 1)/\(ids.count)")
                        .monospacedDigit()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }
                .lifeboardFont(.meta)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .background(Color.lifeboard(.textPrimary).opacity(0.08), in: Capsule())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? String(localized: "Collapse \(ids.count) deadlines")
                : String(localized: "Show all \(ids.count) deadlines"))
            .accessibilityValue(expanded ? String(localized: "Expanded") : String(localized: "Collapsed"))
            .accessibilityFocused($reader, equals: .toggle)
            .accessibilityIdentifier("home.deadlines.toggle")
            if !expanded {
                HomeStackPager(kind: .deadlines, index: index, count: ids.count, stacks: stacks) { step in
                    guard !DeadlinePlanAction.shared.isBusy, !expanded else { return }
                    stacks.choseCard(at: lifeOSStore.presentationDate)
                    stacks.deadlines.turn(step, from: id, among: ordered.map(\.id))
                    stacks.detailID = nil
                    Haptic.pick.play()
                }
                .accessibilityFocused($reader, equals: .pager)
            }
        }
        .disabled(DeadlinePlanAction.shared.isBusy)
    }

    private func details(_ task: PlanningTaskSummary, due: Date, facts: HomeDeadlineFacts, index: Int) -> some View {
        AdaptiveStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                if let time = facts.time {
                    Text(time).monospacedDigit().accessibilityHidden(true)
                }
                let estimate = task.estimatedDuration.map { LifeBoardDuration.text(seconds: $0) }
                Text([String(localized: "Someday"), estimate].compactMap { $0 }.joined(separator: RowFact.separator))
                if let time = facts.time, !stacks.calendarIDs.isEmpty, let free = HomeDeadlineFacts.freeTime(
                    before: due, now: lifeOSStore.presentationDate, plan: lifeOSStore.planSnapshot
                ) {
                    Text("\(LifeBoardDuration.text(seconds: free)) free before \(time)")
                }
            }
            .lifeboardFont(.support)
            .foregroundStyle(palette.color(for: .foregroundSecondary))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            PlanDeadlineButton(taskID: task.id, dueDate: due) {
                if DeadlinePlanAction.receipt?.decodeToken(UUID.self) == task.id {
                    placement = .init(id: task.id, index: index, wasLeading: index == 0)
                }
                await lifeOSStore.retryTaskMutationRefresh()
            }
            .accessibilityFocused($reader, equals: .plan(task.id))
        }
        .padding(.bottom, 8)
        .transition(.opacity)
    }

    private var receipt: some View {
        let removed = placement
        return DeadlinePlanReceipt {
            await lifeOSStore.retryTaskMutationRefresh()
            if let removed, lifeOSStore.planningTasks.contains(where: { $0.id == removed.id && $0.metadata.unscheduledDisposition == .someday }) {
                if removed.wasLeading { stacks.deadlines.update([removed.id], recommend: true) }
                stacks.detailID = removed.id
                reader = .row(removed.id)
            }
            placement = nil
        }
    }

    private func toggleList() {
        stacks.choseCard(at: lifeOSStore.presentationDate)
        stacks.showsAll.toggle()
        if !stacks.showsAll, stacks.detailID != stacks.deadlines.selected { stacks.detailID = nil }
        Haptic.pick.play()
    }

    private func preserveReadingPosition(_ before: [UUID], _ after: [UUID]) {
        defer { visible.formIntersection(after) }
        guard expanded, let first = before.first(where: visible.contains), let old = before.firstIndex(of: first),
              let new = after.firstIndex(of: first), new < old else { return }
        position.scrollTo(id: Anchor(id: first), anchor: .top)
    }
}
