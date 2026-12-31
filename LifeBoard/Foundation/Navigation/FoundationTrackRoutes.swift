import SwiftUI
import SwiftData
import UIKit
import VisionKit

struct RoutineRouteView: View {
    private struct Snapshot {
        let definition: RoutineDefinition?
        let runs: [RoutineRun]
    }

    let id: UUID
    let repository: CoreDataTrackFoundationRepository?
    let router: AppRouter
    @State private var state: RouteLoadState<Snapshot> = .loading

    var body: some View {
        EntityRouteScaffold(title: String(localized: "Routine"), systemImage: "figure.mind.and.body", state: state) { snapshot in
            VStack(alignment: .leading, spacing: 14) {
                if let routine = snapshot.definition {
                    Text(routine.title).font(.title2.weight(.semibold))
                    LabeledContent("Version", value: "\(routine.version)")
                    ForEach(routine.steps.sorted(by: { $0.ordinal < $1.ordinal })) { step in
                        Label(step.title, systemImage: "circle")
                    }
                } else {
                    Label("Routine deleted", systemImage: "archivebox")
                        .font(.headline)
                    Text("Past runs are kept.")
                        .font(.subheadline)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }

                Divider()
                Text("History").font(.headline)
                if snapshot.runs.isEmpty {
                    Text("No runs yet")
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                } else {
                    ForEach(snapshot.runs.prefix(30)) { run in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Label(run.status.displayName, systemImage: routineStatusSymbol(run.status))
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(run.startedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(Color.lifeboard(.textSecondary))
                            }
                            Text("Version \(run.versionSnapshot.version) · \(run.events.count)/\(run.versionSnapshot.steps.count) steps · \(routineDuration(run))")
                                .font(.caption)
                                .foregroundStyle(Color.lifeboard(.textSecondary))
                        }
                        .padding(12)
                        .background(Color(SemanticColorTokens.foundationSurfaceSolid), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityElement(children: .combine)
                    }
                }
                Button("Open in Track", systemImage: "chart.bar.fill") { router.select(.track) }
                    .buttonStyle(.lifeBoardPrimaryCompact).tint(Color(SemanticColorTokens.inkPrimary))
            }
        }
        .task(id: id) { await load() }
    }

    private func load() async {
        guard let repository else { state = .failed(String(localized: "Couldn’t load routine.")); return }
        do {
            async let routines = repository.fetchRoutines()
            async let runs = repository.fetchRoutineRuns(routineID: id)
            let (definitions, history) = try await (routines, runs)
            let definition = definitions.first(where: { $0.id == id })
            guard definition != nil || history.isEmpty == false else { state = .missing; return }
            state = .loaded(Snapshot(
                definition: definition,
                runs: history.sorted { $0.startedAt > $1.startedAt }
            ))
        }
        catch { state = .failed(error.localizedDescription) }
    }

    private func routineDuration(_ run: RoutineRun) -> String {
        let seconds = max(
            0,
            (run.endedAt ?? run.updatedAt).timeIntervalSince(run.startedAt)
                - run.effectivePausedDuration
        )
        let minutes = max(1, Int((seconds / 60).rounded()))
        return LifeBoardDuration.text(minutes: minutes)
    }

    private func routineStatusSymbol(_ status: RoutineRunStatus) -> String {
        switch status {
        case .running: "play.circle"
        case .paused: "pause.circle"
        case .interrupted: "exclamationmark.circle"
        case .completed: "checkmark.circle.fill"
        case .partial: "circle.lefthalf.filled"
        case .abandoned: "xmark.circle"
        case .skipped: "forward.circle"
        }
    }
}

struct GoalRouteView: View {
    private struct ResolvedLink: Identifiable {
        let link: GoalLink
        let source: TypedSourcePickerItem?
        var id: UUID { link.id }
    }

    private struct HistoryPoint: Identifiable {
        let date: Date
        let progress: GoalProgressSnapshot
        var id: TimeInterval { date.timeIntervalSinceReferenceDate }
    }

    private struct Snapshot {
        let goal: GoalDefinition
        let links: [ResolvedLink]
        let current: GoalProgressSnapshot?
        let history: [HistoryPoint]
    }

    let id: UUID
    let repository: CoreDataTrackFoundationRepository?
    let phaseIIRepository: any PhaseIIRepository
    let sampleProvider: (any GoalSampleRepository)?
    let sourceRepository: any TypedSourcePickerRepository
    let router: AppRouter
    @State private var state: RouteLoadState<Snapshot> = .loading
    @State private var showsProgress = false
    @State private var repairingLink: GoalLink?
    @State private var loadedGoal: GoalDefinition?
    @State private var showsEditor = false
    @State private var showsLinker = false
    @State private var confirmsDeletion = false
    @State private var actionError: String?

    var body: some View {
        EntityRouteScaffold(title: String(localized: "Goal"), systemImage: "target", state: state) { snapshot in
            VStack(alignment: .leading, spacing: 14) {
                let goal = snapshot.goal
                Text(goal.title).font(.title2.weight(.semibold))
                Text(GoalFact.line(goal, links: snapshot.links.map(\.link), progress: snapshot.current))
                    .font(.headline)
                    .monospacedDigit()
                    .accessibilityIdentifier("goal.fact")
                if let fraction = snapshot.current?.progressFraction {
                    ProgressView(value: fraction).accessibilityHidden(true)
                }
                if GoalFact.isMeasured(goal) {
                    Button("Set progress", systemImage: "number") { showsProgress = true }
                        .buttonStyle(.lifeBoardChip)
                        .accessibilityIdentifier("goal.setProgress")
                }
                LabeledContent("Target date", value: goal.targetDate?.formatted(date: .abbreviated, time: .omitted) ?? String(localized: "No date"))

                Button(
                    snapshot.links.isEmpty ? "Link a source" : "Link another",
                    systemImage: "link.badge.plus"
                ) {
                    showsLinker = true
                }
                .buttonStyle(.lifeBoardPrimaryCompact)
                .frame(maxWidth: .infinity, minHeight: 48)
                .accessibilityIdentifier("goal.primaryAction")

                HStack(spacing: 12) {
                    Button("Edit goal", systemImage: "pencil") { showsEditor = true }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    Menu {
                        goalStatusActions(goal)
                        Button("Delete goal", systemImage: "trash", role: .destructive) {
                            confirmsDeletion = true
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                            .frame(minHeight: 44)
                    }
                }

                Divider()
                Text("Sources").font(.headline)
                if snapshot.links.isEmpty {
                    Text("No sources yet").foregroundStyle(Color.lifeboard(.textSecondary))
                } else {
                    ForEach(snapshot.links) { resolved in
                        HStack(spacing: 12) {
                            Image(systemName: sourceKind(resolved.link.source).systemImage)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(resolved.source?.title ?? String(localized: "Source not found"))
                                    .font(.subheadline.weight(.medium))
                                Text(resolved.link.source.displayName)
                                    .font(.caption)
                                    .foregroundStyle(Color.lifeboard(.textSecondary))
                            }
                            Spacer()
                            if resolved.source == nil {
                                Button("Reconnect") { repairingLink = resolved.link }
                                    .buttonStyle(.lifeBoardChip)
                                    .controlSize(.small)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }

                if snapshot.history.contains(where: { $0.progress.currentValue != nil }) {
                    Divider()
                    Text("30-day history").font(.headline)
                    ForEach(snapshot.history) { point in
                        HStack {
                            Text(point.date.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text(GoalFact.amount(snapshot.goal, progress: point.progress) ?? "—")
                                .foregroundStyle(Color.lifeboard(.textSecondary))
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .task(id: id) { await load() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            UndoReceiptInset(receipts: .track, identifier: "goal.progress.receipt")
        }
        .sheet(item: $repairingLink) { link in
            if link.source == .trackerMeasure, let repository, let loadedGoal {
                GoalTrackerRepairSheet(link: link, repository: repository, sources: sourceRepository,
                                       goal: loadedGoal, current: currentProgress) {
                    SystemSurfaceRefresher.requestRefreshSoon()
                    await load()
                }
            } else {
                TypedSourcePickerView(
                    title: String(localized: "Relink source"),
                    kinds: [sourceKind(link.source)],
                    repository: sourceRepository,
                    confirmation: String(localized: "Progress and history will be recalculated.")
                ) { source in
                    Task { await repair(link, with: source) }
                }
            }
        }
        .sheet(isPresented: $showsEditor) {
            if let loadedGoal {
                GoalComposer(existing: loadedGoal) { draft in
                    await save(goal: loadedGoal, draft: draft)
                }
            }
        }
        .sheet(isPresented: $showsProgress) {
            if let loadedGoal {
                GoalProgressSheet(goal: loadedGoal, current: currentProgress?.currentValue) { value in
                    Task { await record(value, for: loadedGoal) }
                }
            }
        }
        .sheet(isPresented: $showsLinker) {
            if let loadedGoal {
                GoalLinkComposer(goal: loadedGoal, sourcePickerRepository: sourceRepository) { source, sourceID in
                    guard let repository else { return false }
                    do {
                        let links = try await repository.fetchGoalLinks(goalID: loadedGoal.id)
                        if !links.contains(where: { $0.source == source && $0.sourceID == sourceID }) {
                            try await repository.saveGoalLink(.init(goalID: loadedGoal.id, source: source, sourceID: sourceID))
                            SystemSurfaceRefresher.requestRefreshSoon()
                            await load()
                        }
                        return true
                    } catch {
                        return false
                    }
                }
            }
        }
        .confirmationDialog("Delete goal?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
            Button("Delete goal", role: .destructive) { deleteGoal() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Linked tasks and habits aren’t affected.")
        }
        .alert("Couldn’t update goal", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private var currentProgress: GoalProgressSnapshot? {
        guard case .loaded(let snapshot) = state else { return nil }
        return snapshot.current
    }

    private func record(_ value: Double, for goal: GoalDefinition) async {
        guard let repository else { return }
        let recorder = GoalProgressRecorder(goals: repository, entries: phaseIIRepository)
        let change = GoalManualProgress.change(to: value, from: currentProgress)
        guard let entryID = try? await recorder.record(change, for: goal) else {
            Haptic.fail.play()
            actionError = String(localized: "Couldn’t save progress. Try again.")
            return
        }
        await load()
        Haptic.commit.play()
        SystemSurfaceRefresher.requestRefreshSoon()
        UndoReceipts.track.offer(
            String(localized: "\(goal.title) set to \(GoalFact.value(value, of: goal))")
        ) {
            do { try await recorder.remove(entryID: entryID) } catch {
                actionError = String(localized: "Couldn’t undo. Try again.")
                return false
            }
            await load()
            return true
        }
    }

    private func load() async {
        guard let repository else { state = .failed(String(localized: "Couldn’t load goal.")); return }
        do {
            async let goals = repository.fetchGoals()
            async let links = repository.fetchGoalLinks(goalID: id)
            let (definitions, resolvedLinks) = try await (goals, links)
            guard let goal = definitions.first(where: { $0.id == id }) else { state = .missing; return }
            loadedGoal = goal

            var candidates: [TypedSourceKind: [TypedSourcePickerItem]] = [:]
            for kind in Set(resolvedLinks.map { sourceKind($0.source) }) {
                candidates[kind] = (try? await sourceRepository.candidates(for: kind, query: "")) ?? []
            }
            // Progress typed on the goal is not a source to show or relink.
            let displayLinks = resolvedLinks.filter { GoalManualProgress.isManual($0) == false }.map { link in
                ResolvedLink(
                    link: link,
                    source: candidates[sourceKind(link.source)]?.first(where: { $0.id == link.sourceID })
                )
            }

            var current: GoalProgressSnapshot?
            var history: [HistoryPoint] = []
            if let sampleProvider {
                let service = DefaultGoalProgressService()
                let samples = try await sampleProvider.samples(for: resolvedLinks, asOf: Date())
                current = service.progress(for: goal, links: resolvedLinks, samples: samples)
                history = await progressHistory(goal: goal, links: resolvedLinks, provider: sampleProvider, service: service)
            }
            state = .loaded(Snapshot(goal: goal, links: displayLinks, current: current, history: history))
        }
        catch { state = .failed(error.localizedDescription) }
    }

    private func progressHistory(
        goal: GoalDefinition,
        links: [GoalLink],
        provider: any GoalSampleRepository,
        service: DefaultGoalProgressService
    ) async -> [HistoryPoint] {
        await withTaskGroup(of: HistoryPoint?.self) { group in
            let calendar = Calendar.current
            for offset in 0..<30 {
                guard let date = calendar.date(byAdding: .day, value: -offset, to: Date()) else { continue }
                group.addTask {
                    guard let samples = try? await provider.samples(for: links, asOf: date) else { return nil }
                    return HistoryPoint(date: date, progress: service.progress(for: goal, links: links, samples: samples))
                }
            }
            var values: [HistoryPoint] = []
            for await point in group {
                if let point { values.append(point) }
            }
            return values.sorted { $0.date > $1.date }
        }
    }

    private func repair(_ link: GoalLink, with source: TypedSourcePickerItem) async {
        guard let repository else { return }
        do {
            let candidates = try await sourceRepository.candidates(for: sourceKind(link.source), query: "")
            guard candidates.contains(source) else {
                actionError = String(localized: "That source is no longer available.")
                return
            }
            try await repository.replaceGoalSource(link, with: source.id)
            SystemSurfaceRefresher.requestRefreshSoon()
            await load()
        } catch {
            await load()
            actionError = error.localizedDescription
        }
    }

    private func sourceKind(_ source: GoalLinkSource) -> TypedSourceKind {
        switch source {
        case .project: .project
        case .task: .task
        case .habit: .habit
        case .routine: .routine
        case .trackerMeasure: .trackerMeasure
        }
    }

    @ViewBuilder
    private func goalStatusActions(_ goal: GoalDefinition) -> some View {
        switch goal.effectiveStatus {
        case .active, .revised:
            Button("Pause goal", systemImage: "pause.circle") { transition(goal, to: .paused) }
            Button("Complete goal", systemImage: "checkmark.circle") { transition(goal, to: .completed) }
        case .paused:
            Button("Resume goal", systemImage: "play.circle") { transition(goal, to: .active) }
        case .completed, .archived:
            Button("Reactivate goal", systemImage: "arrow.uturn.backward.circle") { transition(goal, to: .active) }
        }
        if goal.effectiveStatus != .archived {
            Button("Archive goal", systemImage: "archivebox") { transition(goal, to: .archived) }
        }
    }

    private func save(goal: GoalDefinition, draft: GoalDraft) async -> Bool {
        guard let repository else { return false }
        do {
            _ = try await GoalLifecycleService(repository: repository).save(draft: draft, existing: goal)
            SystemSurfaceRefresher.requestRefreshSoon()
            await load()
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    private func transition(_ goal: GoalDefinition, to status: GoalStatus) {
        guard let repository else { return }
        Task {
            do {
                _ = try await GoalLifecycleService(repository: repository)
                    .transition(goal, to: status, reason: "Changed by user")
                SystemSurfaceRefresher.requestRefreshSoon()
                await load()
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func deleteGoal() {
        guard let repository else { return }
        Task {
            do {
                try await repository.deleteGoal(id: id)
                SystemSurfaceRefresher.requestRefreshSoon()
                router.pop(in: .track)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }
}

private struct GoalTrackerRepairSheet: View {
    let link: GoalLink
    let repository: CoreDataTrackFoundationRepository
    let sources: any TypedSourcePickerRepository
    let goal: GoalDefinition
    let current: GoalProgressSnapshot?
    let didSave: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [TypedSourcePickerItem]?
    @State private var selection: TypedSourcePickerItem?
    @State private var effective = Date()
    @State private var preview: GoalTrackerRepair?
    @State private var failure: String?
    @State private var saving = false
    @State private var revision = 0

    var body: some View {
        NavigationStack {
            Form {
                Section(goal.title) {
                    LabeledContent("Previous total", value: GoalFact.amount(goal, progress: current)
                                   ?? String(localized: "Nothing logged"))
                }
                if let selection {
                    Section("New source") {
                        LabeledContent("Tracker", value: selection.title)
                        DatePicker("Count from", selection: $effective, in: ...Date(),
                                   displayedComponents: [.date, .hourAndMinute])
                            .accessibilityIdentifier("goal.repair.date")
                        if let preview = validPreview {
                            if let amount = preview.projected {
                                LabeledContent("Progress", value: GoalFact.value(amount, of: preview.converted))
                            }
                            if let target = preview.converted.targetValue {
                                LabeledContent("Target", value: GoalFact.value(target, of: preview.converted))
                            }
                        } else if failure == nil {
                            ProgressView()
                        }
                        Button("Choose another tracker") {
                            self.selection = nil
                            preview = nil
                            failure = nil
                            candidates = nil
                            revision += 1
                        }
                    }
                    .task(id: effective) { await review(selection, at: effective) }
                } else if let candidates {
                    Section("Choose a tracker") {
                        if candidates.isEmpty { Text("No available trackers").foregroundStyle(.secondary) }
                        ForEach(candidates) { item in
                            Button {
                                failure = nil
                                selection = item
                            } label: {
                                LabeledContent(item.title, value: item.subtitle ?? "")
                            }
                            .accessibilityIdentifier("sourcePicker.item.\(item.id.uuidString)")
                        }
                    }
                } else if failure == nil {
                    ProgressView()
                }
                if let failure {
                    Text(failure).foregroundStyle(.secondary)
                    if selection == nil { Button("Try again") { revision += 1 } }
                }
                if selection != nil {
                    Button("Link goal") {
                        guard let value = validPreview, !saving else { return }
                        saving = true
                        Task { await commit(value) }
                    }
                    .buttonStyle(.lifeBoardPrimary)
                    .disabled(validPreview == nil || saving)
                    .accessibilityIdentifier("goal.repair.commit")
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .navigationTitle("Reconnect goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
            }
            .task(id: revision) {
                failure = nil
                do {
                    let fetched = try await sources.candidates(for: .trackerMeasure, query: "")
                    guard !Task.isCancelled else { return }
                    candidates = fetched.filter { $0.id != link.sourceID }
                } catch { failure = TrackFoundationStore.readableFailure(error) }
            }
        }
    }

    private var validPreview: GoalTrackerRepair? {
        guard let preview, preview.effective == effective, preview.replacement == selection else { return nil }
        return preview
    }

    private func review(_ source: TypedSourcePickerItem, at date: Date) async {
        preview = nil
        failure = nil
        do {
            let result = try await repository.previewGoalRepair(link, with: source, effective: date)
            guard !Task.isCancelled, selection == source, date == effective else { return }
            preview = result
        } catch {
            guard !Task.isCancelled, selection == source, date == effective else { return }
            failure = TrackFoundationStore.readableFailure(error)
        }
    }

    private func commit(_ value: GoalTrackerRepair) async {
        defer { saving = false }
        do {
            try await repository.commitGoalRepair(value)
            await didSave()
            dismiss()
        } catch {
            preview = nil
            failure = TrackFoundationStore.readableFailure(error)
        }
    }
}
