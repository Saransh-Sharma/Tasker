import WidgetKit
#if canImport(AppIntents)
import AppIntents

/// A done ring tapped again: the day is back to not done. Never opens the app.
struct ClearHabitFromWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark Habit Not Done"
    static let description = IntentDescription("Marks a habit not done for today.")
    static let openAppWhenRun = false

    @Parameter(title: "Habit ID")
    var habitID: String

    init() { habitID = "" }

    init(habitID: String) { self.habitID = habitID }

    func perform() async throws -> some IntentResult {
        if let habitID = UUID(uuidString: habitID), TaskWidgetFeatureGate.interactiveTaskWidgetsEnabled {
            HabitAmountActionQueue.tap(HabitAmountActionCommand(habitID: habitID, kind: .reset))
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Takes back the last ring tap, for five minutes after it. Never opens the app.
struct UndoHabitTapFromWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Undo Habit Log"
    static let description = IntentDescription("Takes back the last habit logged from a widget.")
    static let openAppWhenRun = false
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        if TaskWidgetFeatureGate.interactiveTaskWidgetsEnabled { HabitAmountActionQueue.undoLastTap() }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
#endif
