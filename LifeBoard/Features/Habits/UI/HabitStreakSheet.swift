import LifeBoardDomain
import LifeBoardUI
import SwiftUI

extension EnvironmentValues {
    /// The shell injects it: files under Features/ may not reach for the
    /// composition root.
    @Entry var habitRunReader: HabitRunReader? = nil
}

extension View {
    /// "How streaks work", opened from a streak number.
    func habitStreakSheet(
        habitID: UUID,
        title: String,
        isPresented: Binding<Bool>,
        reading: HabitStreakReading? = nil
    ) -> some View {
        sheet(isPresented: isPresented) {
            PresentationScaffold(mode: .utility, readableWidth: 520) {
                HabitStreakSheet(habitID: habitID, title: title, initial: reading) {
                    isPresented.wrappedValue = false
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

struct HabitStreakSheet: View {
    let habitID: UUID
    let title: String
    /// Shown while the current reading loads.
    let initial: HabitStreakReading?
    let onClose: @MainActor () -> Void

    @Environment(\.habitRunReader) private var reader
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var glyphSize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var dateWidth: CGFloat = 56
    @State private var loaded: HabitStreakReading?
    @State private var couldNotLoad = false
    @State private var attempt = 0

    private var reading: HabitStreakReading? { loaded ?? initial }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heading
                    if couldNotLoad { failureNotice }
                    if let reading {
                        VStack(alignment: .leading, spacing: 12) {
                            markRows(reading)
                            HabitDayMarkLegend(kinds: HabitStreakLines.legend(reading), tint: Color.lifeboard(.textPrimary))
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier("habit.streak.legend")
                        }
                        rules(reading)
                        events(reading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .navigationTitle("How streaks work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", action: onClose)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("habit.streak.close")
                }
            }
        }
        .task(id: attempt) { await load() }
        .accessibilityIdentifier("habit.streak.sheet")
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .lifeboardFont(.sectionTitle)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .accessibilityAddTraits(.isHeader)
            if let reading {
                Text(HabitStreakLines.summary(reading))
                    .lifeboardFont(.body)
                    .monospacedDigit()
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .accessibilityIdentifier("habit.streak.summary")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func markRows(_ reading: HabitStreakReading) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(HabitStreakLines.markRows(reading)) { row in
                rowLayout {
                    Text(row.label)
                        .lifeboardFont(.support)
                        .monospacedDigit()
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 0 : dateWidth, alignment: .leading)
                    HStack(spacing: 0) {
                        ForEach(row.marks, id: \.number) { day in
                            // Ten share the width, so they stop growing before they touch.
                            HabitDayMarkGlyph(kind: day.mark, tint: Color.lifeboard(.textPrimary), side: min(glyphSize, 28))
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habit.streak.days")
    }

    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    private func rules(_ reading: HabitStreakReading) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(HabitStreakLines.rules(isQuit: reading.isQuit, goalPeriod: reading.goalPeriod), id: \.self) { line in
                Text(line)
                    .lifeboardFont(.body)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habit.streak.rules")
    }

    @ViewBuilder
    private func events(_ reading: HabitStreakReading) -> some View {
        let lines = HabitStreakLines.eventLines(reading)
        let offer = reading.reconnectOffer
        if lines.isEmpty == false || offer != nil {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(lines) { line in
                    rowLayout {
                        Text(line.date)
                            .foregroundStyle(Color.lifeboard(.textSecondary))
                            .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 0 : dateWidth, alignment: .leading)
                        Text(line.text)
                            .foregroundStyle(Color.lifeboard(.textPrimary))
                    }
                    .accessibilityElement(children: .combine)
                }
                if let offer {
                    Text(HabitStreakLines.reconnect(offer))
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                }
            }
            .lifeboardFont(.support)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("habit.streak.events")
        }
    }

    private var failureNotice: some View {
        HStack(spacing: 12) {
            Text("Couldn’t load streak.")
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Try again") { attempt += 1 }
                .lifeboardFont(.buttonSmall)
                .frame(minHeight: 44)
                .accessibilityIdentifier("habit.streak.retry")
        }
        .accessibilityElement(children: .contain)
    }

    private func load() async {
        guard let reader else {
            couldNotLoad = true
            return
        }
        do {
            loaded = try await reader.reading(for: habitID)
            couldNotLoad = loaded == nil
        } catch {
            logError(event: "habit_streak_load_unavailable", message: "Could not load a streak", fields: ["error": String(describing: error)])
            couldNotLoad = true
        }
    }
}
