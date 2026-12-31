import SwiftUI

/// Weekdays as chips, selected the way the habit form selects them. Raised clay
/// against a clay well was too close in tone to read as on or off.
struct TrackWeekdayRail: View {
    @Binding var weekdays: Set<Int>
    var showsLabel = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsLabel {
                Text("Days")
                    .font(.lifeboard(.meta))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            HStack(spacing: 8) {
                ForEach(Weekday.numbers(startingOn: WorkspacePreferencesStore.shared.load().weekStartsOn), id: \.self) { weekday in
                    let isOn = weekdays.contains(weekday)
                    Button {
                        Haptic.pick.play()
                        if isOn { weekdays.remove(weekday) } else { weekdays.insert(weekday) }
                    } label: {
                        Text(Calendar.current.veryShortStandaloneWeekdaySymbols[weekday - 1])
                            .font(.lifeboard(isOn ? .bodyStrong : .body))
                            .foregroundStyle(isOn ? Color.lifeboard.accentOnPrimary : Color.lifeboard.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(isOn ? Color.lifeboard.accentPrimary : Color.lifeboard.surfaceSecondary, in: Capsule())
                            .overlay {
                                Capsule().stroke(
                                    isOn ? Color.lifeboard.accentRing : Color.lifeboard.strokeHairline.opacity(0.7),
                                    lineWidth: 1
                                )
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .lifeBoardMotion(.selection, value: weekdays)
        }
    }
}
