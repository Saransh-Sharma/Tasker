import SwiftUI

// MARK: - Tray

struct WeeklyWorkspaceTray: View {
    let store: PlanStore
    let pendingPlacements: [UUID: PlanningDay]
    let pendingMutationIDs: Set<UUID>
    let usesSideBySideLayout: Bool
    let triageTrigger: Int
    let namespace: Namespace.ID
    @Binding var lane: WeeklyWorkspaceLane
    @Binding var traySearch: String
    @Binding var shelfDetent: WeeklyWorkspaceShelfDetent
    @Binding var isSelecting: Bool
    @Binding var selection: Set<UUID>
    let onPlace: (Set<UUID>, PlanningDay) -> Void
    let onReleaseToSomeday: (Set<UUID>) -> Void
    let onMove: ((Set<UUID>) -> Void)?
    let onShelfDrag: (CGFloat) -> Void
    let onShelfSettle: (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            WeeklyWorkspaceShelfHandle(
                usesSideBySideLayout: usesSideBySideLayout,
                shelfDetent: $shelfDetent,
                onShelfDrag: onShelfDrag,
                onShelfSettle: onShelfSettle
            )
            WeeklyWorkspaceLaneSwitcher(
                store: store,
                namespace: namespace,
                lane: $lane
            )

            // Side by side, the tray is a full-height pane with no shelf to
            // expand, so search has to be there from the start.
            if shelfDetent == .expanded || usesSideBySideLayout {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                    TextField("Search tasks", text: $traySearch, prompt: Text("Search tasks").foregroundColor(Color(SemanticColorTokens.inkSecondary)))
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(false)
                        .accessibilityIdentifier("plan.week.workspace.search")
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(
                    Color(SemanticColorTokens.foundationSurfaceSolid).opacity(0.72),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            if isSelecting {
                WeeklyWorkspaceSelectionBar(
                    store: store,
                    isSelecting: $isSelecting,
                    selection: $selection,
                    onPlace: onPlace
                )
            }

            let rows = WeeklyWorkspaceSectionCopy.trayTasks(
                store: store,
                lane: lane,
                search: traySearch,
                pendingPlacements: pendingPlacements
            )
            if rows.isEmpty {
                Text(WeeklyWorkspaceSectionCopy.emptyTrayMessage(lane))
                    .font(.subheadline)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 20)
                Spacer(minLength: 0)
            } else {
                List {
                    ForEach(rows) { task in
                        WeeklyWorkspaceTrayRow(
                            store: store,
                            task: task,
                            lane: lane,
                            pendingMutationIDs: pendingMutationIDs,
                            namespace: namespace,
                            isSelecting: $isSelecting,
                            selection: $selection,
                            onPlace: onPlace,
                            onReleaseToSomeday: onReleaseToSomeday,
                            onMove: onMove
                        )
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                // The floating dock overlays the bottom of the tray, and a
                // `List` inside a fixed-height container does not inherit the
                // shell's chrome inset. Without this the last row can be
                // scrolled to but never tapped.
                .contentMargins(.bottom, 96, for: .scrollContent)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: usesSideBySideLayout ? 0 : 24, style: .continuous)
                .fill(Color(SemanticColorTokens.foundationCanvasSoft))
                .overlay(alignment: .top) { WeeklyWorkspaceHairline() }
                .ignoresSafeArea(edges: .bottom)
        }
        .lifeboardTriageSettle(trigger: triageTrigger, direction: 1)
        .accessibilityIdentifier("plan.week.workspace.tray")
    }
}

struct WeeklyWorkspaceShelfHandle: View {
    let usesSideBySideLayout: Bool
    @Binding var shelfDetent: WeeklyWorkspaceShelfDetent
    let onShelfDrag: (CGFloat) -> Void
    let onShelfSettle: (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 5) {
            if usesSideBySideLayout == false {
                Capsule()
                    .fill(Color(SemanticColorTokens.inkTertiary).opacity(0.34))
                    .frame(width: 36, height: 4)
            }
            HStack {
                Text("Tasks to place")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                Spacer()
                if usesSideBySideLayout == false {
                    Image(systemName: shelfDetent == .expanded ? "chevron.down" : "chevron.up")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, usesSideBySideLayout ? 12 : 7)
        .padding(.bottom, 5)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    guard usesSideBySideLayout == false else { return }
                    onShelfDrag(-value.translation.height)
                }
                .onEnded { value in
                    guard usesSideBySideLayout == false else { return }
                    let travel = -value.predictedEndTranslation.height
                    onShelfSettle(travel)
                }
        )
        .onTapGesture {
            guard usesSideBySideLayout == false else { return }
            onShelfSettle(shelfDetent == .expanded ? -120 : 120)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Planning shelf")
        .accessibilityValue(String(describing: shelfDetent))
        .accessibilityAction(named: "Expand") { shelfDetent = .expanded }
        .accessibilityAction(named: "Collapse") { shelfDetent = .compact }
    }
}

struct WeeklyWorkspaceLaneSwitcher: View {
    let store: PlanStore
    let namespace: Namespace.ID
    @Binding var lane: WeeklyWorkspaceLane

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(WeeklyWorkspaceLane.allCases) { value in
                Button {
                    withAnimation(reduceMotion ? nil : LifeBoardAnimation.selection) {
                        lane = value
                    }
                } label: {
                    Text(WeeklyWorkspaceSectionCopy.trayTitle(store: store, value))
                        .font(.caption.weight(lane == value ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if lane == value {
                                Capsule()
                                    .fill(Color(SemanticColorTokens.foundationSurfaceSelected))
                                    .matchedGeometryEffect(id: "weekly-lane", in: namespace)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(lane == value ? .isSelected : [])
            }
        }
        .padding(3)
        .lifeBoardSystemGlass(.regular, in: Capsule(), interactive: true)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .accessibilityIdentifier("plan.week.workspace.lane")
    }
}

struct WeeklyWorkspaceTrayRow: View {
    let store: PlanStore
    let task: PlanningTaskSummary
    let lane: WeeklyWorkspaceLane
    let pendingMutationIDs: Set<UUID>
    let namespace: Namespace.ID
    @Binding var isSelecting: Bool
    @Binding var selection: Set<UUID>
    let onPlace: (Set<UUID>, PlanningDay) -> Void
    let onReleaseToSomeday: (Set<UUID>) -> Void
    let onMove: ((Set<UUID>) -> Void)?

    var body: some View {
        let isSelected = selection.contains(task.id)
        return HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.subheadline)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                if let waited = WeeklyWorkspaceSectionCopy.waitingLabel(store: store, lane: lane, task) {
                    Text(waited)
                        .font(.caption2)
                        .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                }
            }
            Spacer(minLength: 8)
            if isSelecting == false {
                // The whole throughput story. One tap, no dialog, no target
                // picker: the ribbon already says where it is going.
                Button {
                    onPlace([task.id], store.selectedDay)
                } label: {
                    if pendingMutationIDs.contains(task.id) {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                    }
                }
                .minimumHitTarget()
                .buttonStyle(.plain)
                .disabled(pendingMutationIDs.contains(task.id))
                .accessibilityLabel(
                    WeeklyWorkspaceCopy.moveAction(
                        dayName: WeeklyWorkspaceSectionCopy.shortDayName(store: store, store.selectedDay)
                    )
                )
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            guard isSelecting else { return }
            if isSelected { selection.remove(task.id) } else { selection.insert(task.id) }
        }
        .onLongPressGesture {
            guard isSelecting == false else { return }
            isSelecting = true
            selection = [task.id]
            Haptic.settle.play()
        }
        .matchedGeometryEffect(id: task.id, in: namespace, isSource: true)
        .opacity(pendingMutationIDs.contains(task.id) ? 0.55 : 1)
        .draggable(task.id.uuidString)
        .contextMenu {
            if isSelecting == false {
                Button("Select", systemImage: "checkmark.circle") {
                    isSelecting = true
                    selection = [task.id]
                }
                Divider()
            }
            weeklyWorkspaceMoveAction([task.id], onMove: onMove)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Someday") {
                onReleaseToSomeday([task.id])
            }
            .tint(Color(SemanticColorTokens.inkSecondary))
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Today") {
                onPlace([task.id], store.todayPlanningDay())
            }
            .tint(Color(SemanticColorTokens.foundationApricotInk))
        }
        .accessibilityActions {
            weeklyWorkspaceMoveAction([task.id], onMove: onMove)
        }
        .accessibilityIdentifier("plan.week.workspace.tray.\(task.id.uuidString)")
    }
}

struct WeeklyWorkspaceSelectionBar: View {
    let store: PlanStore
    @Binding var isSelecting: Bool
    @Binding var selection: Set<UUID>
    let onPlace: (Set<UUID>, PlanningDay) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(selection.count == 1 ? String(localized: "1 selected") : String(localized: "\(selection.count) selected"))
                .font(.caption.weight(.semibold))
            Spacer()
            Button("Place on \(WeeklyWorkspaceSectionCopy.shortDayName(store: store, store.selectedDay))") {
                onPlace(selection, store.selectedDay)
            }
            .font(.caption.weight(.semibold))
            .disabled(selection.isEmpty)
            Button("Done") {
                isSelecting = false
                selection = []
            }
            .font(.caption)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(SemanticColorTokens.foundationSurfaceSelected))
        .accessibilityIdentifier("plan.week.workspace.selectionBar")
    }
}
