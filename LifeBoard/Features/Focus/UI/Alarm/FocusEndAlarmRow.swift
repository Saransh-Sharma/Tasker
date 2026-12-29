import SwiftUI
import LifeBoardUI
import UIKit

/// The "Alarm at end" switch in the focus options.
struct FocusEndAlarmRow: View {
    /// A stopwatch has no end to ring at.
    let isTimed: Bool

    @Environment(\.focusEndAlarmOption) private var option
    @Environment(\.openURL) private var openURL

    var body: some View {
        if isTimed, let option, option.isAvailable {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Alarm at end", isOn: Binding(
                    get: { option.isOn },
                    set: { wantsAlarm in Task { await option.set(wantsAlarm) } }
                ))
                .toggleStyle(.lifeBoardClay)
                .frame(minHeight: 44)
                .accessibilityIdentifier("focus.options.alarmAtEnd")

                if let problem = option.problem { notice(for: problem) }
            }
        }
    }

    @ViewBuilder
    private func notice(for problem: FocusEndAlarmOption.Problem) -> some View {
        switch problem {
        case .denied:
            AdaptiveStack(spacing: 12) {
                noticeText(String(localized: "Alarms are off in Settings"))
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    openURL(url)
                }
                .lifeboardFont(.buttonSmall)
                .frame(minHeight: 44)
                .accessibilityIdentifier("focus.options.alarmAtEnd.settings")
            }
        case .failed:
            noticeText(String(localized: "Couldn’t turn on the alarm. Try again."))
        }
    }

    private func noticeText(_ text: String) -> some View {
        Text(text)
            .lifeboardFont(.support)
            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
