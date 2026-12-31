import SwiftUI
import UIKit

/// Only the last system read decides what can be delivered. A cancelled or
/// failed request may still be undetermined, in which case another try is safe.
enum NotificationAccessState: Equatable {
    case checking
    case requesting
    case unavailable
    case retry
    case resolved(NotificationAuthorizationStatus)

    enum Action: Equatable { case ask, settings }

    static func result(_ status: NotificationAuthorizationStatus, afterRequest: Bool) -> Self {
        status == .notDetermined && afterRequest ? .retry : .resolved(status)
    }

    var action: Action? {
        switch self {
        case .checking, .requesting, .unavailable: nil
        case .resolved(.notDetermined), .retry: .ask
        case .resolved: .settings
        }
    }

    var isBusy: Bool { self == .checking || self == .requesting }

    var allowsDelivery: Bool {
        switch self {
        case .resolved(.authorized), .resolved(.provisional), .resolved(.ephemeral): true
        default: false
        }
    }

    var title: String {
        switch self {
        case .checking: String(localized: "Checking notifications…")
        case .requesting: String(localized: "Waiting for permission…")
        case .unavailable: String(localized: "Notifications unavailable")
        case .retry: String(localized: "Couldn’t request notifications")
        case .resolved(.denied): String(localized: "Notifications are off")
        case .resolved(.notDetermined): String(localized: "Allow notifications")
        case .resolved(.provisional): String(localized: "Delivered quietly")
        case .resolved(.ephemeral): String(localized: "Allowed temporarily")
        case .resolved(.authorized): String(localized: "Notifications allowed")
        }
    }

    var buttonTitle: String {
        if self == .retry { return String(localized: "Try again") }
        return action == .ask ? String(localized: "Continue") : String(localized: "Open Settings")
    }

    /// Open the notification pane directly. Some systems only expose the
    /// general app pane, so fall back if the system rejects the first URL.
    @MainActor
    static func openSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else {
            PermissionRecoveryCard.openSystemSettings()
            return
        }
        UIApplication.shared.open(url, options: [:]) { opened in
            if !opened { PermissionRecoveryCard.openSystemSettings() }
        }
    }
}

struct NotificationPermissionBanner: View {
    let access: NotificationAccessState
    let enabledCount: Int
    let onAction: () -> Void

    private var detail: String {
        switch access {
        case .checking, .requesting: return ""
        case .unavailable: return String(localized: "Reopen LifeBoard to check again.")
        case .resolved(.denied):
            #if targetEnvironment(macCatalyst)
            return String(localized: "Allow LifeBoard in System Settings → Notifications. Your choices below are saved.")
            #else
            return String(localized: "Allow notifications in Settings. Your choices below are saved.")
            #endif
        case .retry, .resolved(.notDetermined):
            return String(localized: "Choose your reminders below. Nothing arrives until you allow notifications.")
        default:
            if enabledCount == 0 { return String(localized: "Choose a task alert or daily summary below.") }
            if access == .resolved(.provisional) { return String(localized: "Turn on banners and sounds in Settings.") }
            return ""
        }
    }

    var body: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s8) {
                HStack(spacing: SwiftUITokens.spacing.s12) {
                    if access.isBusy {
                        ProgressView().accessibilityHidden(true)
                    } else {
                        SettingsRowIcon(
                            iconName: access.allowsDelivery ? "bell.badge.fill" : "bell.slash",
                            tone: access.allowsDelivery ? .accent : .neutral
                        ).accessibilityHidden(true)
                    }
                    Text(access.title)
                        .font(.lifeboard(.bodyEmphasis))
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                if !detail.isEmpty {
                    Text(detail)
                        .font(.lifeboard(.callout))
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if access.action != nil {
                    Button(action: onAction) {
                        Label(access.buttonTitle, systemImage: access.action == .ask ? "arrow.right" : "arrow.up.forward")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityHint(access.action == .ask
                        ? Text("Requests notification permission.")
                        : Text("Opens system notification settings for LifeBoard."))
                    .accessibilityIdentifier("settings.notifications.access.action")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(access == .resolved(.denied)
            ? "permission.recovery.notifications" : "settings.notifications.access")
    }
}
