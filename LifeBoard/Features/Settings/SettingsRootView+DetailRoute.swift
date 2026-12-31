public enum SettingsDetailRoute: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case setupCenter
    case planAndOrganize
    /// Calendar and Health on one page. No row opens it now; saved navigation
    /// and older links still do.
    case calendarAndHealth
    case eva
    case reminders
    case lookAndFeel
    /// Privacy and Help on one page, kept for the same reason.
    case dataAndHelp
    case lifeManagement
    case llm
    case chats
    case models
    case recovery
    case notices
    case calendar
    case health
    case privacyAndData
    case help
    case advanced
    case evaCloud
    case evaMemory
    case evaChatData
    case instructions
    public var id: String { rawValue }
    /// The nine rows of Settings, in order.
    public static let categories: [SettingsDetailRoute] = [
        .eva,
        .reminders,
        .calendar,
        .health,
        .planAndOrganize,
        .lookAndFeel,
        .privacyAndData,
        .help,
        .advanced,
    ]
    public var isCategory: Bool { Self.categories.contains(self) }
    public var title: String {
        switch self {
        case .setupCenter: return String(localized: "Connections")
        case .planAndOrganize: return String(localized: "Plan & areas")
        case .calendarAndHealth: return String(localized: "Calendar & Health")
        case .eva: return String(localized: "Eva")
        case .reminders: return String(localized: "Notifications")
        case .lookAndFeel: return String(localized: "Look & feel")
        case .dataAndHelp: return String(localized: "Data & help")
        case .lifeManagement: return String(localized: "Life management")
        case .llm: return String(localized: "Eva")
        case .chats: return String(localized: "Chat behavior")
        case .models: return String(localized: "Models")
        case .recovery: return String(localized: "Recovery")
        case .notices: return String(localized: "Acknowledgements")
        case .calendar: return String(localized: "Calendar")
        case .health: return String(localized: "Health")
        case .privacyAndData: return String(localized: "Privacy & data")
        case .help: return String(localized: "Help")
        case .advanced: return String(localized: "Advanced")
        case .evaCloud: return String(localized: "Cloud")
        case .evaMemory: return String(localized: "Personal memory")
        case .evaChatData: return String(localized: "Chat history")
        case .instructions: return String(localized: "Instructions")
        }
    }
    public var transitionID: String { "route.settings.\(rawValue)" }
}
