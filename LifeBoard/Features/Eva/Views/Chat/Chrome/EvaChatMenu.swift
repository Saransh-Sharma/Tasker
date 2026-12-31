import LifeBoardUI
import SwiftUI

extension Notification.Name {
    static let requestEvaGuide = Notification.Name("requestEvaGuide")
    static let requestEvaContextSettings = Notification.Name("requestEvaContextSettings")
    static let requestEvaCloudSetup = Notification.Name("requestEvaCloudSetup")
    static let evaEvidenceSharingDidChange = Notification.Name("evaEvidenceSharingDidChange")
}

/// Everything Eva offers besides the conversation, for the "…" in her header.
/// The chat on screen answers each request; see `ChatScaffoldView`.
struct EvaChatMenuItems: View {
    @ObservedObject private var cloudAccess = EvaCloudAccessCoordinator.shared

    private var name: String { AssistantIdentityText.currentSnapshot().displayName }

    private var usesCloud: Bool {
        cloudAccess.state == .ready && cloudAccess.automaticActivationAllowed
    }

    var body: some View {
        Button("Chats", systemImage: "text.below.folder") { post(.toggleChatHistory) }
            .accessibilityIdentifier("foundation.eva.chats")
        Button("Guide", systemImage: "sparkles") { post(.requestEvaGuide) }
            .accessibilityIdentifier("eva.structured.help")
        // Where a question goes, then what goes with it.
        Section(usesCloud ? String(localized: "Cloud · only what you allow") : String(localized: "On \(DeviceNoun.this)")) {
            Button("What \(name) sees", systemImage: "eye") { post(.requestEvaContextSettings) }
                .accessibilityIdentifier("chat.emptyState.reviewContext")
            Menu("Sharing", systemImage: "checkmark.shield") {
                Toggle("Body data", isOn: sharing(\.permitsBody))
                Toggle("Mood check-ins", isOn: sharing(\.permitsMood))
                Toggle("Medication and care", isOn: sharing(\.permitsCare))
                Divider()
                Text("Journal access is in Journal settings.")
            }
            if cloudAccess.state == .needsActivation {
                Button("Turn on cloud", systemImage: "cloud") { post(.requestEvaCloudSetup) }
                    .accessibilityIdentifier("eva.menu.cloudSetup")
            }
        }
    }

    private func post(_ name: Notification.Name) {
        NotificationCenter.default.post(name: name, object: nil)
    }

    private func sharing(_ permission: WritableKeyPath<EvaEvidenceSharingPolicy, Bool>) -> Binding<Bool> {
        let defaults = UserDefaults(suiteName: AppGroupConstants.suiteName) ?? .standard
        return Binding(
            get: { EvaEvidenceSharingPolicyPersistence.load(from: defaults)[keyPath: permission] },
            set: { isOn in
                var policy = EvaEvidenceSharingPolicyPersistence.load(from: defaults)
                policy[keyPath: permission] = isOn
                do {
                    try EvaEvidenceSharingPolicyPersistence.save(policy, to: defaults)
                    post(.evaEvidenceSharingDidChange)
                } catch {
                    Haptic.fail.play()
                }
            }
        )
    }
}

/// Eva's header when she opens over a screen: "‹ Journal   Eva   + …".
struct EvaSheetHeader: View {
    /// The screen under the sheet.
    let originTitle: String
    let title: String
    let onBack: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Button(action: onBack) {
                Label(originTitle, systemImage: "chevron.left")
                    .labelStyle(.titleAndIcon)
                    .lifeboardFont(.bodyStrong)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back to \(originTitle)")
            .accessibilityIdentifier("eva.sheet.close")

            Spacer(minLength: 0)

            Button { NotificationCenter.default.post(name: .requestEvaChatNewThread, object: nil) } label: {
                glyph("plus")
            }
            .accessibilityLabel("New chat")
            .accessibilityIdentifier("eva.sheet.newChat")

            Menu {
                EvaChatMenuItems()
                Divider()
                Button("Settings", systemImage: "gearshape") {
                    NotificationCenter.default.post(name: .requestEvaChatSettings, object: nil)
                }
            } label: {
                glyph("ellipsis")
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("eva.sheet.more")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.lifeboard(.textPrimary))
        // Centred between the two sides; dropped where the text needs the room.
        .overlay {
            if typeSize.isAccessibilitySize == false {
                Text(title)
                    .lifeboardFont(.headline)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.sm)
    }

    private func glyph(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .lifeboardFont(.headline)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}
