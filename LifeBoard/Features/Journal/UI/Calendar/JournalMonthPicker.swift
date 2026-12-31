import LifeBoardDomain
import SwiftUI

/// A year of months to jump to, each with the days written in it.
struct JournalMonthPicker: View {
    let days: [JournalDayValue]
    let month: Date
    let onPick: (Date) -> Void

    @State private var year: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let calendar = Calendar.current

    init(days: [JournalDayValue], month: Date, onPick: @escaping (Date) -> Void) {
        self.days = days
        self.month = month
        self.onPick = onPick
        _year = State(initialValue: Calendar.current.component(.year, from: month))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    yearRow
                    grid
                }
                .padding(20)
            }
            .background(Color(SemanticColorTokens.foundationCanvas).ignoresSafeArea())
            .navigationTitle("Month")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var yearRow: some View {
        HStack {
            Button { step(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Previous year")
            .accessibilityIdentifier("journal.monthPicker.previousYear")
            Spacer()
            Text(verbatim: String(year))
                .font(.headline)
                .contentTransition(.numericText())
            Spacer()
            Button { step(1) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(year >= calendar.component(.year, from: Date()))
            .accessibilityLabel("Next year")
            .accessibilityIdentifier("journal.monthPicker.nextYear")
        }
        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
    }

    private var grid: some View {
        let counts = JournalLibraryGroups.monthCounts(days, year: year, calendar: calendar)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 2 : 3
        )
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(JournalLibraryGroups.months(of: year, calendar: calendar), id: \.self) { start in
                cell(start, count: counts[start] ?? 0)
            }
        }
    }

    private func cell(_ start: Date, count: Int) -> some View {
        let isSelected = calendar.isDate(start, equalTo: month, toGranularity: .month)
        return Button {
            Haptic.pick.play()
            onPick(start)
            dismiss()
        } label: {
            VStack(spacing: 4) {
                Text(start.formatted(.dateTime.month(.abbreviated)))
                    .font(.callout.weight(count > 0 ? .semibold : .regular))
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                Text(verbatim: count > 0 ? String(count) : " ")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .fill(isSelected ? Color(SemanticColorTokens.foundationSurfaceSelected) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(start > Date())
        .opacity(start > Date() ? 0.4 : 1)
        .accessibilityLabel(start.formatted(.dateTime.month(.wide).year()))
        .accessibilityValue(count == 1 ? String(localized: "1 day written") : String(localized: "\(count) days written"))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("journal.monthPicker.month.\(calendar.component(.month, from: start))")
    }

    private func step(_ years: Int) {
        Haptic.pick.play()
        year += years
    }
}
