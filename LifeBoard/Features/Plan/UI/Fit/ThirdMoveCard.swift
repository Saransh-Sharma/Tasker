import SwiftUI
import LifeBoardUI

/// Asked in place of a task's third move: "Moved 3 times · since Dec 12" and
/// four ways on. Every answer starts the count over.
///
/// Draws no surface of its own, so it can sit under a row or in a sheet.
struct ThirdMoveCard: View {
    let title: String
    /// Moves so far, without the one being asked about.
    let moveCount: Int
    let since: Date?
    /// Hidden where no session can start.
    var offersFocus = true
    let onPickDay: () -> Void
    let onChoose: (ThirdMoveChoice) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ThirdMove.fact(moveCount: moveCount, since: since))
                .lifeboardFont(.support)
                .monospacedDigit()
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) { choices }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier("plan.thirdMove")
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    @ViewBuilder
    private var choices: some View {
        if offersFocus {
            button(String(localized: "First 10 minutes"), systemImage: "timer", id: "firstTenMinutes") {
                onChoose(.firstTenMinutes)
            }
        }
        button(DecisionDestination.pickDay.title, systemImage: DecisionDestination.pickDay.systemImage, id: "pickDay", action: onPickDay)
        button(DecisionDestination.someday.title, systemImage: DecisionDestination.someday.systemImage, id: "someday") {
            onChoose(.someday)
        }
        button(DecisionDestination.letGo.title, systemImage: DecisionDestination.letGo.systemImage, id: "letGo") {
            onChoose(.letGo)
        }
    }

    private func button(_ title: String, systemImage: String, id: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.pick.play()
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityIdentifier("plan.thirdMove.\(id)")
    }
}

/// "Pick a day…" on the card, where the host has no day picker of its own.
struct ThirdMoveDaySheet: View {
    let onPick: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var day = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()

    var body: some View {
        PresentationScaffold(mode: .utility, readableWidth: 520) {
            NavigationStack {
                ScrollView {
                    DatePicker("Day", selection: $day, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .padding(16)
                }
                .navigationTitle("Pick a day")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Move") {
                            onPick(day)
                            dismiss()
                        }
                        .accessibilityIdentifier("plan.thirdMove.day.confirm")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
