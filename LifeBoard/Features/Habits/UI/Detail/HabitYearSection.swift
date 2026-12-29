import LifeBoardDomain
import SwiftUI

/// The last twelve months, one line each.
struct HabitYear: Equatable {
    /// What the legend names, in words.
    static let legend: [HabitDayMarkKind] = [.done, .small, .covered, .dayOff, .notLogged]

    /// From the month the habit began, oldest first.
    let months: [HabitMonthPage]

    init(_ pages: [HabitMonthPage]) {
        months = Array(pages.suffix(12).drop { $0.marks.allSatisfy { $0 == .notStarted || $0 == .future } })
    }

    /// "December 2026: 22 done, 2 covered".
    static func spoken(_ page: HabitMonthPage) -> String {
        "\(page.title): \(HabitStreakLines.counts(page.marks))"
    }
}

struct HabitYearSection: View {
    let year: HabitYear
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Year")
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .accessibilityAddTraits(.isHeader)
            grid
            legend
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habitDetail.year")
    }

    private var grid: some View {
        VStack(spacing: 4) {
            ForEach(year.months) { month in
                HStack(spacing: 8) {
                    Text(month.month, format: .dateTime.month(.abbreviated))
                        .lifeboardFont(.meta)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .lineLimit(1)
                        .frame(width: 40, alignment: .leading)
                    HStack(spacing: 0) {
                        ForEach(1...31, id: \.self) { number in
                            day(number, of: month).frame(maxWidth: .infinity)
                        }
                    }
                }
                // Thirty-one days share a phone's width. VoiceOver reads the counts.
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(HabitYear.spoken(month))
            }
        }
    }

    @ViewBuilder
    private func day(_ number: Int, of month: HabitMonthPage) -> some View {
        if number <= month.days.count {
            HabitDayMarkGlyph(kind: month.days[number - 1].mark, tint: tint, side: 8)
        } else {
            Color.clear.frame(width: 8, height: 8)
        }
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(HabitYear.legend, id: \.self) { kind in
                HStack(spacing: 8) {
                    HabitDayMarkGlyph(kind: kind, tint: tint, side: 12)
                    Text(kind.title)
                        .lifeboardFont(.meta)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
