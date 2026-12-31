import LifeBoardTokens
import SwiftUI

/// What a `ValueChip` shows and says, free of view state so it can be tested.
public struct ValueChipPresentation: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// Nothing chosen: "+ Deadline".
        case empty
        /// A chosen value: "Tomorrow 3:00 PM".
        case filled(String)
        /// Something is needed, in full: "Repeat not set".
        case attention(String)
    }

    public let label: String
    public let state: State

    public init(label: String, state: State) {
        self.label = label
        self.state = state
    }

    public var visibleText: String {
        switch state {
        case .empty: label
        case .filled(let value), .attention(let value): value
        }
    }

    /// "Deadline, Tomorrow 3:00 PM". Text that already opens with the label is
    /// not given it twice.
    public var accessibilityLabel: String {
        switch state {
        case .empty:
            return label
        case .filled(let value), .attention(let value):
            let namesItself = value.range(of: label, options: [.anchored, .caseInsensitive]) != nil
            return namesItself ? value : "\(label), \(value)"
        }
    }

    public var allowsClearing: Bool { state != .empty }
}

/// One optional value: tap to edit it, ✕ to clear it.
///
/// The two targets are separate buttons, each 44 pt, so clearing never opens the
/// editor. VoiceOver hears one element with "Edit" and "Clear" actions.
public struct ValueChip: View {
    private let presentation: ValueChipPresentation
    private let systemImage: String?
    private let onEdit: () -> Void
    private let onClear: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        label: String,
        state: ValueChipPresentation.State,
        systemImage: String? = nil,
        onEdit: @escaping () -> Void,
        onClear: (() -> Void)? = nil
    ) {
        self.presentation = ValueChipPresentation(label: label, state: state)
        self.systemImage = systemImage
        self.onEdit = onEdit
        self.onClear = onClear
    }

    /// `nil` when there is nothing to clear, which also hides the ✕.
    private var clear: (() -> Void)? {
        guard presentation.allowsClearing, let onClear else { return nil }
        return {
            Haptic.pick.play()
            onClear()
        }
    }

    public var body: some View {
        HStack(spacing: 0) {
            editButton
            if let clear { clearButton(clear) }
        }
        .lifeBoardClaySurface(
            presentation.state == .empty ? .well : .resting,
            cornerRadius: Radius.pill
        )
        .lifeBoardMotion(.localState, value: presentation)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { edit() }
        .accessibilityActions {
            Button("Edit", action: edit)
            if let clear { Button("Clear", action: clear) }
        }
    }

    private var editButton: some View {
        Button(action: edit) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .foregroundStyle(iconColor)
                }
                Text(presentation.visibleText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .lifeboardFont(.buttonSmall)
            .foregroundStyle(textColor)
            .padding(.leading, 16)
            .padding(.trailing, clear == nil ? 16 : 4)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .lifeBoardPressResponse(.control, haptic: nil)
    }

    private func clearButton(_ clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            Image(systemName: "xmark")
                .lifeboardFont(.caption2)
                .foregroundStyle(Color.lifeboard.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func edit() {
        Haptic.pick.play()
        onEdit()
    }

    /// Attention always carries a symbol: colour alone would not say it.
    private var icon: String? {
        switch presentation.state {
        case .empty: "plus"
        case .filled: systemImage
        case .attention: "exclamationmark.circle"
        }
    }

    private var iconColor: Color {
        switch presentation.state {
        case .empty: Color.lifeboard.textSecondary
        case .filled: Color.lifeboard.accentPrimary
        case .attention: Color.lifeboard.statusWarning
        }
    }

    private var textColor: Color {
        presentation.state == .empty ? Color.lifeboard.textSecondary : Color.lifeboard.textPrimary
    }
}

#Preview("Value chip") {
    VStack(alignment: .leading, spacing: 12) {
        ValueChip(label: "Deadline", state: .empty, onEdit: {}, onClear: {})
        ValueChip(
            label: "Deadline",
            state: .filled("Tomorrow 3:00 PM"),
            systemImage: "calendar",
            onEdit: {},
            onClear: {}
        )
        ValueChip(label: "Repeat", state: .attention("Repeat not set"), onEdit: {}, onClear: {})
    }
    .padding(16)
}
