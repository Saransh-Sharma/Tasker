import Foundation
import LifeBoardDomain
import UserNotifications

/// Every button a notification can carry. None of them only opens the app:
/// tapping the notification itself does that.
enum NotificationReply: String, CaseIterable, Codable, Sendable {
    case completeTask
    case inFifteenMinutes
    case inThirtyMinutes
    case inAnHour
    case tomorrowMorning
    case moveToTomorrow
    case habitDone
    case habitSmall
    case habitLater
    case doseTaken
    case doseSkipped
    case doseSnooze
    case focusMoreTime
    case focusMarkDone

    static let morningHour = 9

    /// The four oldest keep their identifiers, so a notification delivered by
    /// an earlier version still answers.
    var identifier: String {
        switch self {
        case .completeTask: NotificationActionID.complete.rawValue
        case .inFifteenMinutes: NotificationActionID.snooze15m.rawValue
        case .inThirtyMinutes: NotificationActionID.snooze30m.rawValue
        case .inAnHour: NotificationActionID.snooze60m.rawValue
        default: "lifeboard.reply.\(rawValue)"
        }
    }

    init?(identifier: String) {
        guard let reply = Self.allCases.first(where: { $0.identifier == identifier }) else { return nil }
        self = reply
    }

    /// Changes something the person saved, so it is queued on disk before it
    /// is applied. The others only show the notification again later.
    var changesData: Bool {
        switch self {
        case .inFifteenMinutes, .inThirtyMinutes, .inAnHour, .tomorrowMorning, .habitLater: false
        case .completeTask, .moveToTomorrow, .habitDone, .habitSmall, .doseTaken, .doseSkipped, .doseSnooze,
             .focusMoreTime, .focusMarkDone: true
        }
    }

    /// The minutes until a task or daily notification shows again. Nil for
    /// everything else.
    var minutesLater: Int? {
        switch self {
        case .inFifteenMinutes: 15
        case .inThirtyMinutes: 30
        case .inAnHour: 60
        default: nil
        }
    }
}

/// Which buttons a notification carries, in order. The first is safe: a double
/// tap on Apple Watch runs it.
enum NotificationReplyCategory: Hashable, Sendable {
    case task
    case morning
    /// `moves` is the number in "Move 2 to Tomorrow"; 0 leaves the button out.
    case evening(moves: Int)
    case habit
    case habitWithSmall
    case medication
    case focusEnd

    /// A button's words are fixed when its category is registered, so each
    /// number needs a category of its own.
    static let mostMoves = 20

    static let all: [NotificationReplyCategory] =
        [.task, .morning, .habit, .habitWithSmall, .medication, .focusEnd] + (0...mostMoves).map { .evening(moves: $0) }

    var identifier: String {
        switch self {
        case .task: NotificationCategoryID.taskActionable.rawValue
        case .morning: NotificationCategoryID.dailyMorning.rawValue
        case .evening(let moves) where (1...Self.mostMoves).contains(moves):
            "\(NotificationCategoryID.dailyNightly.rawValue).move.\(moves)"
        case .evening: NotificationCategoryID.dailyNightly.rawValue
        case .habit: "lifeboard.habit"
        case .habitWithSmall: "lifeboard.habit_small"
        case .medication: "lifeboard.medication"
        case .focusEnd: "lifeboard.focus_end"
        }
    }

    var replies: [NotificationReply] {
        switch self {
        case .task: [.completeTask, .inFifteenMinutes, .inAnHour, .tomorrowMorning]
        case .morning: [.inThirtyMinutes]
        case .evening(let moves): moves > 0 ? [.moveToTomorrow, .inAnHour] : [.inAnHour]
        case .habit: [.habitDone, .habitLater]
        case .habitWithSmall: [.habitDone, .habitSmall, .habitLater]
        case .medication: [.doseTaken, .doseSkipped, .doseSnooze]
        case .focusEnd: [.focusMoreTime, .focusMarkDone]
        }
    }

    func title(of reply: NotificationReply) -> String {
        switch reply {
        case .completeTask: String(localized: "Complete")
        case .inFifteenMinutes: String(localized: "In 15 min")
        case .inThirtyMinutes: String(localized: "In 30 min")
        case .inAnHour: String(localized: "In 1 hour")
        case .tomorrowMorning: String(localized: "Tomorrow \(Self.morningTime)")
        case .moveToTomorrow:
            if case .evening(let moves) = self { String(localized: "Move \(moves) to Tomorrow") } else { "" }
        case .habitDone: String(localized: "Done")
        case .habitSmall: String(localized: "Small")
        case .habitLater: String(localized: "Later")
        case .doseTaken: String(localized: "Taken")
        case .doseSkipped: String(localized: "Skipped")
        case .doseSnooze: String(localized: "Snooze 15 min")
        case .focusMoreTime: FocusSessionV2.moreTimeTitle
        case .focusMarkDone: String(localized: "Mark done")
        }
    }

    /// No options: every button runs in the background, and nothing here
    /// destroys anything, so none asks for the device to be unlocked.
    var notificationCategory: UNNotificationCategory {
        UNNotificationCategory(
            identifier: identifier,
            actions: replies.map { UNNotificationAction(identifier: $0.identifier, title: title(of: $0), options: []) },
            intentIdentifiers: [],
            options: []
        )
    }

    /// "9:00 AM", or "09:00" on a 24-hour clock.
    private static var morningTime: String {
        let morning = Calendar.current.date(bySettingHour: NotificationReply.morningHour, minute: 0, second: 0, of: Date())
        return (morning ?? Date()).formatted(date: .omitted, time: .shortened)
    }
}

public enum NotificationCategories {
    public static func all() -> Set<UNNotificationCategory> {
        Set(NotificationReplyCategory.all.map(\.notificationCategory))
    }
}
