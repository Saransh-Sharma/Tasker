import LifeBoardTokens
import SwiftUI

/// Whether one section is open, remembered on this device.
///
/// Only a choice the person makes is stored. Until then the caller's default
/// applies; afterwards it no longer does.
public struct CountedDisclosureState {
    public private(set) var isExpanded: Bool
    private let key: String
    private let defaults: UserDefaults

    public init(key: String, isExpandedByDefault: Bool, defaults: UserDefaults = .standard) {
        self.key = key
        self.defaults = defaults
        self.isExpanded = defaults.object(forKey: key) as? Bool ?? isExpandedByDefault
    }

    public mutating func toggle() {
        isExpanded.toggle()
        defaults.set(isExpanded, forKey: key)
    }
}

/// "Suggestions · 2", opening its content in place.
///
/// `storageKey` is read once, when the row first appears; give two sections two
/// rows rather than changing the key of one.
public struct CountedDisclosureRow<Content: View>: View {
    private let title: String
    private let count: Int
    private let content: () -> Content
    @State private var state: CountedDisclosureState

    public init(
        title: String,
        count: Int,
        storageKey: String,
        isExpandedByDefault: Bool,
        defaults: UserDefaults = .standard,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.count = count
        self.content = content
        _state = State(initialValue: CountedDisclosureState(
            key: storageKey,
            isExpandedByDefault: isExpandedByDefault,
            defaults: defaults
        ))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if state.isExpanded {
                content()
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardMotion(.localState, value: state.isExpanded)
    }

    private var header: some View {
        Button {
            Haptic.pick.play()
            state.toggle()
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: "\(title) · \(count)")
                    .lifeboardFont(.headline)
                    .foregroundStyle(Color.lifeboard.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                // Down to up reads the same in both layout directions.
                Image(systemName: "chevron.down")
                    .lifeboardFont(.caption2)
                    .foregroundStyle(Color.lifeboard.textSecondary)
                    .rotationEffect(.degrees(state.isExpanded ? 180 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .lifeBoardPressResponse(.row, haptic: nil)
        .accessibilityLabel(Text(verbatim: "\(title), \(count)"))
        .accessibilityValue(
            state.isExpanded ? String(localized: "expanded") : String(localized: "collapsed")
        )
    }
}

#Preview("Counted disclosure row") {
    CountedDisclosureRow(
        title: "Suggestions",
        count: 2,
        storageKey: "preview.countedDisclosure",
        isExpandedByDefault: true
    ) {
        OpenRow(title: "Write spec", open: {})
        OpenRow(title: "Call the bank", open: {})
    }
    .padding(16)
}
