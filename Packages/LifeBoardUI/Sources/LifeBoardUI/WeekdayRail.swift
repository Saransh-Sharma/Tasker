import LifeBoardTokens
import SwiftUI

/// The seven weekdays as one row of toggles, 1 (Sunday) through 7, in the
/// order the caller gives.
///
/// The days share the width they are given, so the row never pushes its screen
/// wider: seven fixed 44 pt buttons and their gaps needed 356 pt. Each day is
/// 44 pt tall and its touch area meets its neighbour’s. At accessibility text
/// sizes the week breaks into two rows.
public struct WeekdayRail: View {
    @Binding private var weekdays: Set<Int>
    private let minimumSelection: Int
    private let order: [Int]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// `minimumSelection` keeps that many days on: a weekly repeat needs one.
    /// `order` is all seven numbers, first day of the week first.
    public init(weekdays: Binding<Set<Int>>, minimumSelection: Int = 0, order: [Int] = Array(1...7)) {
        self._weekdays = weekdays
        self.minimumSelection = minimumSelection
        self.order = order
    }

    private var rows: [[Int]] {
        dynamicTypeSize.isAccessibilitySize ? [Array(order.prefix(4)), Array(order.dropFirst(4))] : [order]
    }

    public var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row in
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
