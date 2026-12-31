import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// The day a new person starts on: today, or tomorrow for someone who finishes
/// setting up in the evening.
enum FirstDay {
    /// When Home starts offering "Close the day".
    static let eveningHour = 18

    static func isEvening(_ now: Date, calendar: Calendar = .current) -> Bool {
        calendar.component(.hour, from: now) >= eveningHour
    }

    static func date(finishing now: Date, calendar: Calendar = .current) -> Date {
        eveningLanding(now: now, calendar: calendar) ?? calendar.startOfDay(for: now)
    }

    /// Tomorrow in the evening, otherwise `nil`.
    static func eveningLanding(now: Date, calendar: Calendar = .current) -> Date? {
        guard isEvening(now, calendar: calendar) else { return nil }
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
    }

    /// "Start · 8:00 AM" and "Close the day · 9:00 PM", at the times the
    /// morning and evening reminders use. With the day while it is still ahead,
    /// and gone once it has passed.
    static func anchors(
        on day: Date,
        preferences: NotificationPreferences,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [String] {
        guard calendar.startOfDay(for: now) <= day else { return [] }
        func time(_ hour: Int, _ minute: Int) -> String? {
            guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return nil }
            return calendar.isDate(day, inSameDayAs: now)
                ? MoveDestination.time(date, calendar: calendar)
                : InterpretationChip.whenLabel(date, isAllDay: false, now: now, calendar: calendar)
        }
        return [
            time(preferences.morningHour, preferences.morningMinute).map { String(localized: "Start · \($0)") },
            time(preferences.nightlyHour, preferences.nightlyMinute).map { String(localized: "Close the day · \($0)") },
        ].compactMap { $0 }
    }
}

/// What the first run hands to Home: the task as it was saved, and the day it
/// starts on. The optional values are missing from hand-offs stored before them.
struct OnboardingFirstAction: Codable, Equatable {
    let taskID: UUID?
    let title: String
    /// Kept as a date: "Tomorrow" stops being true overnight.
    var dueDate: Date?
    var isAllDay: Bool?
    var firstDay: Date?
    static let key = "onboarding.firstAction"

    /// `nil` for someone who already had a workspace.
    static func make(
        from draft: LifeWeaveDraft, now: Date = Date(), calendar: Calendar = .current
    ) -> OnboardingFirstAction? {
        guard draft.entryContext == .freshFlow else { return nil }
        let task = draft.stagedCapture.flatMap { $0.isReviewed && $0.kind == .task ? $0 : nil }
        return OnboardingFirstAction(
            taskID: task?.id,
            title: task.map(OnboardingCapturePlan.savedTitle(for:)) ?? String(localized: "Add a task"),
            dueDate: task?.parsed?.dueDate,
            isAllDay: task?.parsed?.isAllDay,
            firstDay: FirstDay.date(finishing: now, calendar: calendar)
        )
    }

    static func save(
        from draft: LifeWeaveDraft,
        now: Date = Date(),
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current
    ) {
        guard let value = make(from: draft, now: now, calendar: calendar),
              let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
        // There is no day to close yet, so the row that offers it waits.
        if FirstDay.isEvening(now, calendar: calendar) {
            DayCompassSnoozeStore(userDefaults: defaults)
                .snoozeUntilEndOfDay(flow: .eveningReview, now: now, calendar: calendar)
        }
    }

    /// "Fri 3:00 PM" or "Tomorrow"; `nil` without a day.
    func when(now: Date = Date(), calendar: Calendar = .current) -> String? {
        dueDate.map { InterpretationChip.whenLabel($0, isAllDay: isAllDay ?? false, now: now, calendar: calendar) }
    }
}

/// A one-shot highlight for the first-action card, armed when the first run
/// finishes so Home greets the user's own thing exactly once.
@MainActor
enum OnboardingFirstActionSpotlight {
    private(set) static var isArmed = false
    static func arm() { isArmed = true }
    static func consume() -> Bool {
        defer { isArmed = false }
        return isArmed
    }
}

/// The person's own first task on Home, with a circle that works, between the
/// two ends of their first day.
struct OnboardingFirstActionCard: View {
    let onOpenTask: (UUID) -> Void
    let onCreateTask: () -> Void
    @AppStorage(OnboardingFirstAction.key) private var receipt = Data()
    @Environment(\.moveTasks) private var moveTasks
    @State private var spotlight = 0
    /// Decoded once when the card is created rather than on every body pass.
    @State private var decoded: OnboardingFirstAction?
    /// Set once the task has been finished from here, for its receipt.
    @State private var finished: MoveResult?
    @State private var receiptID = UUID()
    @State private var isSaving = false

    init(onOpenTask: @escaping (UUID) -> Void, onCreateTask: @escaping () -> Void) {
        self.onOpenTask = onOpenTask
        self.onCreateTask = onCreateTask
        let data = UserDefaults.standard.data(forKey: OnboardingFirstAction.key) ?? Data()
        _decoded = State(initialValue: try? JSONDecoder().decode(OnboardingFirstAction.self, from: data))
    }

    var body: some View {
        if let action = decoded {
            VStack(alignment: .leading, spacing: 12) {
                card(action)
                if let finished { doneReceipt(finished) }
            }
            .task { await clearIfHandled() }
            .onReceive(NotificationCenter.default.publisher(for: .homeTaskMutation).receive(on: RunLoop.main)) { _ in
                Task { await clearIfHandled() }
            }
        }
    }

    private func card(_ action: OnboardingFirstAction) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                mark(action)
                openButton(action)
                Button(action: clear) {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.lifeboard(.textTertiary))
                .accessibilityLabel(String(localized: "Dismiss"))
            }
            anchors(action)
        }
        .padding(16)
        .lifeBoardWidgetGlass(cornerRadius: Radius.card)
        .lifeboardFirstLight(trigger: spotlight, tint: Color.lifeboard(.accentPrimary))
        .accessibilityElement(children: .contain)
        .onAppear {
            if OnboardingFirstActionSpotlight.consume() { spotlight &+= 1 }
        }
    }

    @ViewBuilder
    private func mark(_ action: OnboardingFirstAction) -> some View {
        if let id = action.taskID, let moveTasks {
            CompletionControl(isComplete: finished != nil, title: action.title, onCommit: { isDone in
                await setDone(isDone, id: id, with: moveTasks)
            })
            .accessibilityIdentifier("home.onboarding.firstAction.complete")
        } else {
            Image(systemName: action.taskID == nil ? "plus.circle.fill" : "circle")
                .lifeboardFont(.title3)
                .foregroundStyle(Color.lifeboard(.accentPrimary))
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
        }
    }

    private func openButton(_ action: OnboardingFirstAction) -> some View {
        Button {
            clear()
            if let id = action.taskID { onOpenTask(id) } else { onCreateTask() }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(action.taskID == nil ? String(localized: "Get started") : String(localized: "Your first task"))
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                Text(action.title)
                    .lifeboardFont(.bodyStrong)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                if let when = action.when() {
                    Text(when)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.onboarding.firstAction")
    }

    @ViewBuilder
    private func anchors(_ action: OnboardingFirstAction) -> some View {
        if let day = action.firstDay {
            let lines = FirstDay.anchors(on: day, preferences: NotificationPreferencesStore.shared.load())
            if lines.isEmpty == false {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(lines, id: \.self) { line in
                        Text(line)
                            .lifeboardFont(.support)
                            .monospacedDigit()
                            .foregroundStyle(Color.lifeboard(.textSecondary))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                // Under the title, clear of the circle's 44 pt.
                .padding(.leading, 56)
                .accessibilityIdentifier("home.onboarding.firstDay")
            }
        }
    }

    private func doneReceipt(_ result: MoveResult) -> some View {
        ReceiptBar(
            ActionReceiptPresentation(id: receiptID, message: result.receiptText ?? String(localized: "Marked done")),
            undo: {
                guard let moveTasks else { return }
                isSaving = true
                Task { await undo(result, with: moveTasks) }
            },
            onDismiss: {
                // The bar also closes itself after Undo, before it has saved.
                if isSaving == false { clear() }
            }
        )
    }

    // MARK: Changes

    private func setDone(_ isDone: Bool, id: UUID, with moveTasks: MoveTaskCapability) async -> Bool {
        guard isSaving == false else { return false }
        isSaving = true
        guard isDone else {
            guard let finished else {
                isSaving = false
                return false
            }
            return await undo(finished, with: moveTasks)
        }
        defer { isSaving = false }
        guard let result = try? await moveTasks.useCase.move(taskIDs: [id], to: .alreadyDone) else { return false }
        if result.receiptID == nil {
            // It was already done, so there is nothing to undo.
            clear()
        } else {
            receiptID = UUID()
            finished = result
        }
        return true
    }

    @discardableResult
    private func undo(_ result: MoveResult, with moveTasks: MoveTaskCapability) async -> Bool {
        defer { isSaving = false }
        guard await moveTasks.undo(result) else { return false }
        finished = nil
        return true
    }

    /// Finished or deleted somewhere else: there is nothing left to offer.
    private func clearIfHandled() async {
        guard finished == nil, isSaving == false, let id = decoded?.taskID, let moveTasks,
              let found = try? await moveTasks.useCase.tasks(ids: [id]) else { return }
        guard finished == nil, isSaving == false, found.first?.isComplete ?? true else { return }
        clear()
    }

    private func clear() {
        receipt = Data()
        decoded = nil
    }
}
