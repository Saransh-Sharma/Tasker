import LifeBoardTokens
import SwiftUI

/// The seven weekdays as one row of toggles, 1 (Sunday) through 7.
///
/// The days share the width they are given, so the row never pushes its screen
/// wider: seven fixed 44 pt buttons and their gaps needed 356 pt. Each day is
/// 44 pt tall and its touch area meets its neighbour’s. At accessibility text
/// sizes the week breaks into two rows.
public struct WeekdayRail: View {
    @Binding private var weekdays: Set<Int>
    private let minimumSelection: Int

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// `minimumSelection` keeps that many days on: a weekly repeat needs one.
    public init(weekdays: Binding<Set<Int>>, minimumSelection: Int = 0) {
        self._weekdays = weekdays
        self.minimumSelection = minimumSelection
    }

    private var rows: [ClosedRange<Int>] {
        dynamicTypeSize.isAccessibilitySize ? [1...4, 5...7] : [1...7]
    }

    public var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.lowerBound) { row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { day($0) }
                }
            }
        }
        .lifeBoardMotion(.selection, value: weekdays)
    }

    private func day(_ weekday: Int) -> some View {
        let isOn = weekdays.contains(weekday)
        return Button {
            toggle(weekday)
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
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func toggle(_ weekday: Int) {
        if weekdays.contains(weekday) {
            guard weekdays.count > minimumSelection else {
                Haptic.decline.play()
                return
            }
            weekdays.remove(weekday)
        } else {
            weekdays.insert(weekday)
        }
        Haptic.pick.play()
    }
}

#Preview("Weekday rail") {
    @Previewable @State var weekdays: Set<Int> = [2, 4, 6]
    WeekdayRail(weekdays: $weekdays, minimumSelection: 1)
        .frame(width: 288)
        .padding(16)
}
