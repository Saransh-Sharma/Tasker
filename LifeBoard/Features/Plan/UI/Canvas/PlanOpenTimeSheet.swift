import SwiftUI

/// The block a tap on open time offers: it starts at the quarter hour that was
/// tapped, never before now, and has the room left in that open time.
struct PlanOpenTimeDraft: Equatable, Identifiable {
    static let durationChoices = [15, 25, 45, 60]
    static let taskLimit = 5

    let start: Date
    let room: TimeInterval

    var id: Date { start }

    static func canPlace(start: Date, duration: TimeInterval, in windows: [FreeWindow], now: Date) -> Bool {
        guard start >= now, duration.isFinite, duration > 0 else { return false }
        let end = start.addingTimeInterval(max(15 * 60, duration))
        return windows.contains { $0.startAt <= start && $0.endAt >= end }
    }

    /// `nil` where nothing can be placed any more: a past day, or the last
    /// minutes of today.
    init?(tapped: Date, in window: FreeWindow, now: Date, calendar: Calendar = .current) {
        let quarter: TimeInterval = 15 * 60
        // A tap near the end still leaves room for the shortest block.
        let latest = max(window.startAt, Self.quarterHour(atOrBefore: window.endAt.addingTimeInterval(-quarter)))
        let wanted = min(max(window.startAt, Self.quarterHour(atOrBefore: tapped)), latest)
        if let open = FreeWindow(startAt: wanted, endAt: window.endAt).upcoming(now: now, minimum: quarter) {
            start = open.startAt
            room = open.duration
        } else if let slot = PlanOpenTime.slot(in: window, now: now, calendar: calendar) {
            // Open time that ended earlier today: the next quarter hour.
            start = slot.startAt
            room = slot.duration
        } else {
            return nil
        }
    }

    /// The lengths that fit, in minutes. The shortest is always there.
    var minuteChoices: [Int] {
        let fitting = Self.durationChoices.filter { TimeInterval($0 * 60) <= room }
        return fitting.isEmpty ? Array(Self.durationChoices.prefix(1)) : fitting
    }

    /// Up to an hour, as a tap on open time has always made.
    var defaultMinutes: Int { minuteChoices.last ?? 15 }

    /// Work that could go here: ready, not on the canvas yet, what fits first.
    @MainActor
    func tasks(from snapshot: PlanDaySnapshot, calendar: Calendar = .current) -> [PlanningTaskSummary] {
        var placed = Set(snapshot.blocks.compactMap(\.taskID))
        let waiting = PlanAnytimeRow.tasks(from: snapshot, calendar: calendar) + snapshot.unscheduledTasks
        let ready = waiting.filter { $0.dependenciesReady && placed.insert($0.id).inserted }
        let fits = ready.filter { PlanCanvasDrag.duration(of: $0) <= room }
        let tooLong = ready.filter { PlanCanvasDrag.duration(of: $0) > room }
        return Array((fits + tooLong).prefix(Self.taskLimit))
    }

    /// Every time zone's offset is a multiple of 15 minutes; see `FreeWindow`.
    private static func quarterHour(atOrBefore date: Date) -> Date {
        let quarter: TimeInterval = 15 * 60
        return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / quarter).rounded(.down) * quarter)
    }
}

/// What to put in open time: a new block, or a task that is waiting for a time.
/// One tap on either saves it, and the sheet closes once it is saved; the
/// receipt on the day has Undo.
struct PlanOpenTimeSheet: View {
    let draft: PlanOpenTimeDraft
    let tasks: [PlanningTaskSummary]
    /// Title, start, length, and the task the block is for.
    /// Returns whether it was saved.
    let onAdd: @MainActor (String, Date, TimeInterval, UUID?) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var minutes: Int
    @State private var isSaving = false
    @State private var couldNotSave = false

    init(
        draft: PlanOpenTimeDraft,
        tasks: [PlanningTaskSummary],
        onAdd: @escaping @MainActor (String, Date, TimeInterval, UUID?) async -> Bool
    ) {
        self.draft = draft
        self.tasks = tasks
        self.onAdd = onAdd
        _minutes = State(initialValue: draft.defaultMinutes)
    }

    var body: some View {
        PresentationScaffold(mode: .utility, readableWidth: 520) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if couldNotSave { failureNotice }
                        newBlock
                        if tasks.isEmpty == false { taskList }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .navigationTitle("Open time")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                            .disabled(isSaving)
                            .accessibilityIdentifier("plan.openTime.cancel")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isSaving)
        .accessibilityIdentifier("plan.openTime.sheet")
    }

    private var newBlock: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(range)
                .lifeboardFont(.headline)
                .monospacedDigit()
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .accessibilityIdentifier("plan.openTime.range")
            titleField
            durations
            addButton
        }
        .disabled(isSaving)
    }

    private var addButton: some View {
        Button { add(title, TimeInterval(minutes * 60), nil) } label: {
            HStack(spacing: 8) {
                if isSaving { ProgressView().accessibilityHidden(true) }
                Text("Add block")
            }
        }
        .buttonStyle(.lifeBoardPrimary)
        .accessibilityIdentifier("plan.openTime.add")
    }

    private var failureNotice: some View {
        Text(Self.failureText)
            .lifeboardFont(.support)
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .accessibilityIdentifier("plan.openTime.error")
    }

    private static var failureText: String { String(localized: "Block not added. Check the time or choose a shorter block.") }

    private var range: String {
        let end = draft.start.addingTimeInterval(TimeInterval(minutes * 60))
        return (draft.start..<end).formatted(date: .omitted, time: .shortened)
    }

    /// Left empty, the block is called what the placeholder says.
    private var titleField: some View {
        TextField("Title", text: $title, prompt: Text("Focus").foregroundColor(Color.lifeboard(.textSecondary)))
            .lifeboardFont(.body)
            .submitLabel(.done)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
            .accessibilityIdentifier("plan.openTime.title")
    }

    private var durations: some View {
        OptionFlow(spacing: 8) {
            ForEach(draft.minuteChoices, id: \.self) { choice in
                CaptureOptionButton(
                    title: LifeBoardDuration.text(minutes: choice),
                    isSelected: minutes == choice
                ) { minutes = choice }
                    .accessibilityIdentifier("plan.openTime.duration.\(choice)")
            }
        }
    }

    private var taskList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Unscheduled")
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .accessibilityAddTraits(.isHeader)
            ForEach(tasks) { taskRow($0) }
        }
        .disabled(isSaving)
    }

    private func taskRow(_ task: PlanningTaskSummary) -> some View {
        let duration = PlanCanvasDrag.duration(of: task)
        return Button {
            add(task.title, duration, task.id)
        } label: {
            HStack(spacing: 12) {
                Text(task.title)
                    .lifeboardFont(.body)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(LifeBoardDuration.text(seconds: duration))
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .foregroundStyle(Color.lifeboard(.textSecondary))
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Adds a time block")
        .accessibilityIdentifier("plan.openTime.task.\(task.id.uuidString)")
    }

    private func add(_ title: String, _ duration: TimeInterval, _ taskID: UUID?) {
        // A second tap during the save would add a second block.
        guard isSaving == false else { return }
        isSaving = true
        couldNotSave = false
        // Never move the block silently if the selected time has passed.
        let start = draft.start
        Task {
            if await onAdd(title, start, duration, taskID) {
                // Still saving as far as taps go, until the sheet is gone.
                dismiss()
            } else {
                isSaving = false
                couldNotSave = true
                AccessibilityNotification.Announcement(Self.failureText).post()
            }
        }
    }
}

extension PlanStore {
    /// Saves what the open-time sheet asked for. The sheet shows a failure, so
    /// the plan's own alert stays out of its way.
    func addBlockInOpenTime(_ title: String, start: Date, duration: TimeInterval, taskID: UUID?) async -> Bool {
        guard !isPlacingTask else { return false }
        isPlacingTask = true
        defer { isPlacingTask = false }
        let day = selectedDay
        let wasConnected: Bool
        switch calendarState {
        case .fresh, .offlineCached, .staleCached: wasConnected = true
        default: wasConnected = false
        }
        await load()
        guard errorMessage == nil, !isLoading, !Task.isCancelled,
              day == selectedDay, let snapshot = daySnapshot, snapshot.day == day,
              let date = day.startDate(calendar: calendar), calendar.isDate(date, inSameDayAs: start),
              PlanOpenTimeDraft.canPlace(start: start, duration: duration, in: snapshot.freeWindows, now: Date()) else {
            return false
        }
        if wasConnected {
            guard case .fresh = calendarState else { return false }
        }
        if let taskID {
            guard let task = task(for: taskID), task.dependenciesReady,
                  !snapshot.blocks.contains(where: { $0.taskID == taskID }),
                  (PlanAnytimeRow.tasks(from: snapshot, calendar: calendar) + snapshot.unscheduledTasks)
                    .contains(where: { $0.id == taskID }) else { return false }
        }
        let saved = await createBlock(
            title: title,
            start: start,
            duration: duration,
            taskID: taskID,
            showsReceipt: true,
            reportsError: false
        )
        (saved ? Haptic.commit : Haptic.fail).play()
        return saved
    }
}
