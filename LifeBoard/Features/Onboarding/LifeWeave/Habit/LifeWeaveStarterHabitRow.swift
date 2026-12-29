import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// "Start a habit": three chips, or the one that was added with its Undo.
struct LifeWeaveStarterHabitRow: View {
    @ObservedObject var model: LifeWeaveOnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(LifeWeaveCopy.Habit.title)
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .accessibilityAddTraits(.isHeader)
            if let added = model.draft.addedHabit {
                addedRow(added)
            } else {
                chips
            }
            if let failed = model.habitFailure {
                failureRow(failed)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardMotion(.contentInsertion, value: model.draft.addedHabit)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.habit")
    }

    private var chips: some View {
        AdaptiveStack(spacing: Theme.Spacing.sm) {
            ForEach(LifeWeaveStarterHabit.allCases) { habit in
                Button {
                    add(habit)
                } label: {
                    Label(habit.title, systemImage: habit.icon.symbolName)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.lifeBoardChip)
                .disabled(model.isSavingHabit)
                .accessibilityLabel(LifeWeaveCopy.Habit.add(habit.title))
                .accessibilityIdentifier("onboarding.habit.\(habit.rawValue)")
            }
        }
    }

    private func addedRow(_ added: LifeWeaveAddedHabit) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: added.habit.icon.symbolName)
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard(.accentPrimary))
                .frame(width: 36, height: 36)
                .background(Color.lifeboard(.accentWash), in: Circle())
                .accessibilityHidden(true)
            Text(LifeWeaveCopy.Habit.added(added.habit.title))
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("onboarding.habit.added")
            Button(LifeWeaveCopy.Habit.undo) {
                Task { await model.undoStarterHabit() }
            }
            .buttonStyle(.lifeBoardChip)
            .disabled(model.isSavingHabit)
            .accessibilityIdentifier("onboarding.habit.undo")
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .frame(minHeight: 60)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.row)
        .onAppear {
            AccessibilityNotification.Announcement(LifeWeaveCopy.Habit.added(added.habit.title)).post()
        }
    }

    private func failureRow(_ habit: LifeWeaveStarterHabit) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text(LifeWeaveCopy.Habit.failed)
                .lifeboardFont(.caption1)
                .foregroundStyle(Color.lifeboard(.textSecondary))
            Button(LifeWeaveCopy.Failure.retry) { add(habit) }
                .buttonStyle(.lifeBoardChip)
                .disabled(model.isSavingHabit)
                .accessibilityIdentifier("onboarding.habit.retry")
        }
    }

    private func add(_ habit: LifeWeaveStarterHabit) {
        Task { await model.addStarterHabit(habit) }
    }
}
