import Foundation
import LifeBoardDomain
import LifeBoardUI

/// The habits Ready offers: three, each one word or two, each added in a tap.
enum LifeWeaveStarterHabit: String, CaseIterable, Codable, Identifiable, Sendable {
    case read
    case walk
    case planTomorrow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .read: String(localized: "Read")
        case .walk: String(localized: "Walk")
        case .planTomorrow: String(localized: "Plan tomorrow")
        }
    }

    var icon: HabitIconMetadata {
        switch self {
        case .read: .init(symbolName: "book.fill", categoryKey: "learning")
        case .walk: .init(symbolName: "figure.walk", categoryKey: "health")
        case .planTomorrow: .init(symbolName: "calendar", categoryKey: "life")
        }
    }

    /// The area it belongs in when the person picked that one.
    private var preferredAreaTemplateIDs: [String] {
        switch self {
        case .read: ["learning-growth", "creativity-fun"]
        case .walk: ["health-self"]
        case .planTomorrow: ["life-admin", "work-career"]
        }
    }

    /// The committed area for this habit: the one it fits, else the first pick.
    func lifeAreaID(in draft: LifeWeaveDraft) -> UUID? {
        let areas = draft.orderedLifeAreaTemplateIDs
        let fitting = preferredAreaTemplateIDs.filter(areas.contains)
        return (fitting + areas).lazy.compactMap { draft.resolvedLifeAreaIDsByTemplate[$0] }.first
    }

    func request(id: UUID, lifeAreaID: UUID) -> CreateHabitRequest {
        CreateHabitRequest(
            id: id,
            title: title,
            lifeAreaID: lifeAreaID,
            kind: .positive,
            trackingMode: .dailyCheckIn,
            icon: icon
        )
    }
}

/// The two writes Ready needs. Tests supply their own.
struct LifeWeaveHabitWriter {
    var create: @MainActor (CreateHabitRequest) async throws -> Void
    var delete: @MainActor (UUID) async throws -> Void
}

/// The habit added from Ready, kept in the draft so coming back to Ready shows
/// it instead of offering a second one.
struct LifeWeaveAddedHabit: Codable, Equatable {
    let habit: LifeWeaveStarterHabit
    let id: UUID
}

@MainActor
extension LifeWeaveOnboardingModel {
    /// Only for a new workspace: someone who already has habits did not come
    /// here for a starter one.
    var offersStarterHabits: Bool {
        habitWriter != nil
            && draft.entryContext == .freshFlow
            && LifeWeaveStarterHabit.allCases.contains { $0.lifeAreaID(in: draft) != nil }
    }

    /// Saves one habit. A second tap, on this chip or another, does nothing
    /// while the first is being saved or once it is there.
    func addStarterHabit(_ habit: LifeWeaveStarterHabit) async {
        guard let habitWriter, isSavingHabit == false, draft.addedHabit == nil,
              let areaID = habit.lifeAreaID(in: draft) else { return }
        isSavingHabit = true
        habitFailure = nil
        defer { isSavingHabit = false }
        let id = UUID()
        do {
            try await habitWriter.create(habit.request(id: id, lifeAreaID: areaID))
            mutateDraft { $0.addedHabit = .init(habit: habit, id: id) }
            Haptic.commit.play()
        } catch {
            habitFailure = habit
            Haptic.fail.play()
            logHabitFailure("onboarding_habit_create_failed", error)
        }
    }

    func undoStarterHabit() async {
        guard let habitWriter, isSavingHabit == false, let added = draft.addedHabit else { return }
        isSavingHabit = true
        defer { isSavingHabit = false }
        do {
            try await habitWriter.delete(added.id)
            mutateDraft { $0.addedHabit = nil }
            Haptic.pick.play()
        } catch {
            // The row stays, so what is on screen is still what is saved.
            Haptic.fail.play()
            logHabitFailure("onboarding_habit_undo_failed", error)
        }
    }

    private func logHabitFailure(_ event: String, _ error: any Error) {
        logOnboardingError(
            event: event,
            message: "Starter habit write did not finish",
            fields: ["error": String(describing: type(of: error))]
        )
    }

    /// Choosing is the answer: it is saved and the next screen opens. Going
    /// back finds the choice, and Continue for keeping it.
    func chooseIntent(_ intent: LifeWeaveIntent) async {
        guard isCommitting == false, step == .arrival || step == .intent else { return }
        selectIntent(intent)
        await advance()
    }
}
