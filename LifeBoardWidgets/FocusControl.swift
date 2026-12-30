import SwiftUI
import WidgetKit
#if canImport(AppIntents)
import AppIntents
#endif

#if os(iOS)
/// Control Center's "Start focus". The widget target cannot reach the app's
/// shortcut handoff store, so the control opens the app through the focus
/// deep link; `AppRouter` turns `lifeboard://focus/start` into the same pending
/// launch action Siri uses, and a session starts.
@available(iOS 18.0, *)
struct StartFocusControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus"
    static let description = IntentDescription("Starts a focus session.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "lifeboard://focus/start")!))
    }
}

@available(iOS 18.0, *)
public struct FocusControl: ControlWidget {
    public init() {}

    public var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.lifeboard.control.focus") {
            ControlWidgetButton(action: StartFocusControlIntent()) {
                Label("Start Focus", systemImage: "scope")
            }
        }
        .displayName("Start Focus")
        .description("Starts a focus session.")
    }
}
#endif

#if os(iOS)
/// A control is bound to one habit in the picker. No first-row fallback
/// when it is unconfigured, unavailable or no longer due.
@available(iOS 18.0, *)
struct HabitKeyEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Habit")
    static let defaultQuery = Query()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: LocalizedStringResource(stringLiteral: name))
    }

    struct Query: EntityQuery {
        func entities(for identifiers: [UUID]) async throws -> [HabitKeyEntity] {
            try await suggestedEntities().filter { identifiers.contains($0.id) }
        }

        func suggestedEntities() async throws -> [HabitKeyEntity] {
            HabitKeyEntity.snapshot().keyChoices(at: Date()).map { .init(id: $0.id, name: $0.title) }
        }
    }

    static func snapshot() -> TaskListWidgetHabitSnapshot {
        guard TaskWidgetFeatureGate.taskListWidgetsEnabled, TaskWidgetFeatureGate.interactiveTaskWidgetsEnabled
        else { return .empty }
        let snapshot = TaskListWidgetSnapshot.loadWithWaitingTaps()
        guard !snapshot.snapshotHealth.isStale, !snapshot.snapshotHealth.hasCorruptionFallback else { return .empty }
        return snapshot.habit
    }
}

@available(iOS 18.0, *)
struct ChooseHabitKey: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Habit"
    @Parameter(title: "Habit") var habit: HabitKeyEntity?
}

@available(iOS 18.0, *)
struct HabitKeyControl: ControlWidget {
    struct Value {
        let id: UUID?
        let action: HabitKeyAction?
        let name: String?
    }

    struct Provider: AppIntentControlValueProvider {
        func previewValue(configuration: ChooseHabitKey) -> Value {
            Value(id: nil, action: nil, name: nil)
        }

        func currentValue(configuration: ChooseHabitKey) async throws -> Value {
            let snapshot = HabitKeyEntity.snapshot()
            let now = Date()
            guard let id = configuration.habit?.id,
                  let item = snapshot.keyChoices(at: now).first(where: { $0.id == id }) else {
                return previewValue(configuration: configuration)
            }
            let action = snapshot.keyAction(for: id, undo: HabitWidgetUndo.load(), at: now)
            return Value(id: id, action: action, name: item.lockScreenName)
        }
    }

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: HabitKeyAction.kind, provider: Provider()) { value in
            ControlWidgetButton(action: LogHabitKey(value)) {
                Label {
                    Text(Self.label(value)).privacySensitive()
                } icon: {
                    Image(systemName: Self.symbol(value.action))
                }
            }
        }
        .displayName("Log Habit")
        .description("Choose one habit to check off.")
    }

    private static func symbol(_ action: HabitKeyAction?) -> String {
        switch action {
        case .log: "checkmark.circle"
        case .undo: "arrow.uturn.backward"
        case nil: "repeat"
        }
    }

    private static func label(_ value: Value) -> String {
        guard let name = value.name else { return String(localized: "Log habit") }
        switch value.action {
        case .log: return String(localized: "Log \(name)")
        case .undo: return String(localized: "Undo \(name)")
        case nil: return String(localized: "\(name) done")
        }
    }
}

@available(iOS 18.0, *)
struct LogHabitKey: AppIntent {
    static let title: LocalizedStringResource = "Log Habit"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let openAppWhenRun = false
    static let isDiscoverable = false

    @Parameter(title: "Habit") var habitID: String
    @Parameter(title: "Change") var token: String

    init() {}
    init(_ value: HabitKeyControl.Value) {
        habitID = value.id?.uuidString ?? ""
        token = value.action?.token ?? ""
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        defer { ControlCenter.shared.reloadControls(ofKind: HabitKeyAction.kind) }
        let now = Date()
        guard let id = UUID(uuidString: habitID),
              let action = HabitKeyEntity.snapshot().keyAction(for: id, undo: HabitWidgetUndo.load(), at: now),
              action.token == token else { return .result() }
        switch action {
        case .log:
            HabitAmountActionQueue.tap(.init(habitID: id, kind: .complete, createdAt: now))
        case .undo(let commandID):
            HabitAmountActionQueue.undoLastTap(now: now, matching: commandID)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
#endif
