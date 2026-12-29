import SwiftUI
import WidgetKit

/// One day of a habit. The same shapes as `HabitDayMarkGlyph` in the app, which
/// this target cannot import: change both together. Every state has its own
/// shape, because tinted and clear widgets lose their colours.
struct HabitWidgetMarkGlyph: View {
    let mark: TaskListWidgetHabitDayMark
    var side: CGFloat = 10

    private var thin: CGFloat { max(1, side * 0.06) }
    private var bold: CGFloat { max(1.5, side * 0.12) }

    var body: some View {
        shape
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var shape: some View {
        switch mark {
        case .done:
            Circle().fill(WidgetBrand.sunriseGold).widgetAccentable()
        case .small:
            ZStack {
                Circle().strokeBorder(WidgetBrand.sunriseGold, lineWidth: thin * 1.5)
                Circle().fill(WidgetBrand.sunriseGold).scaleEffect(0.56)
            }
            .widgetAccentable()
        case .covered:
            Rectangle()
                .strokeBorder(WidgetBrand.textPrimary, lineWidth: thin * 1.5)
                .rotationEffect(.degrees(45))
                .scaleEffect(0.66)
        case .dayOff:
            Capsule()
                .fill(WidgetBrand.textSecondary)
                .frame(width: side * 0.5, height: bold)
        case .openToday:
            Circle().strokeBorder(
                WidgetBrand.textPrimary,
                style: StrokeStyle(lineWidth: bold, dash: [side * 0.2, side * 0.12])
            )
        case .notLogged:
            Circle().strokeBorder(WidgetBrand.textSecondary, lineWidth: thin)
        case .future, .notStarted:
            Circle()
                .fill(WidgetBrand.textTertiary)
                .frame(width: max(2, side * 0.18), height: max(2, side * 0.18))
        }
    }
}

/// The last seven days, ending today.
struct HabitWidgetWeek: View {
    let days: [TaskListWidgetHabitDay]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                HabitWidgetMarkGlyph(mark: day.shownMark(isToday: index == days.count - 1))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The words beside a habit's ring.
struct HabitWidgetFacts {
    let habit: TaskListWidgetHabitPrimary

    var isDone: Bool { habit.todayState == .completedToday }

    /// "5 of 8 glasses", else "12-day streak", else where today stands.
    var line: String {
        if let amount { return amount }
        if habit.currentStreak >= 2 {
            return habit.isQuitHabit == true
                ? String(localized: "Clean \(habit.currentStreak) days")
                : String(localized: "\(habit.currentStreak)-day streak")
        }
        return isDone ? String(localized: "Done") : String(localized: "Open today")
    }

    /// What VoiceOver says for the ring.
    var spoken: String {
        let day = switch habit.todayMark {
        case .small: String(localized: "Small version, counts")
        case .done: String(localized: "Done")
        default: String(localized: "Not done")
        }
        return amount.map { "\($0), \(day)" } ?? day
    }

    private var amount: String? {
        guard let target = habit.targetValue else { return nil }
        let current = habit.currentAmount ?? 0
        if habit.targetIsTimed == true {
            return String(localized: "\(Int((current / 60).rounded(.down))) of \(Int((target / 60).rounded())) min")
        }
        let count = String(localized: "\(Int(current.rounded())) of \(Int(target.rounded()))")
        guard let unit = habit.targetUnit, unit.isEmpty == false else { return count }
        return "\(count) \(unit)"
    }
}
