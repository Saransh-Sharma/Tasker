import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// "More · 5": the rest of the review, folded until asked for. None of it is
/// needed to finish the week.
struct WeeklyMoreSection: View {
    @Bindable var store: WeeklyFlowStore
    let onOpenTask: (UUID) -> Void

    private struct NewNote: Identifiable {
        /// The plan the note links to.
        let id: UUID
    }

    @State private var newNote: NewNote?

    var body: some View {
        CountedDisclosureRow(
            title: String(localized: "More"),
            count: store.moreCount,
            storageKey: "weekly.flow.more",
            isExpandedByDefault: false
        ) {
            VStack(alignment: .leading, spacing: 16) {
                if store.couldNotSaveExtra {
                    Text("Couldn’t save answer. Try again.")
                        .lifeboardFont(.support)
                        .foregroundStyle(Color.lifeboard(.statusDanger))
                        .accessibilityIdentifier("weekly.more.error")
                }
                if let followUp = store.followUp { followUpCard(followUp) }
                WeeklyFlowField(title: String(localized: "Lessons"), text: $store.lessons, identifier: "weekly.more.lessons")
                rating
                WeeklyFlowField(title: String(localized: "Smallest version"), text: $store.smallest, identifier: "weekly.more.smallest")
                WeeklyFlowField(title: String(localized: "Protected time"), text: $store.protected, identifier: "weekly.more.protected")
                notes
            }
        }
        .accessibilityIdentifier("weekly.more")
        .sheet(item: $newNote) { note in composer(planID: note.id) }
    }

    private var rating: some View {
        OptionRail(
            String(localized: "Week rating"),
            selection: $store.rating,
            values: (1...5).map(Optional.some),
            identifierPrefix: "weekly.more.rating",
            title: { $0.map { "\($0)" } ?? "" }
        )
    }

    // MARK: Follow-up

    private func followUpCard(_ followUp: WeeklyFollowUp) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { onOpenTask(followUp.finding.taskID) } label: {
                WeeklyFactRow(
                    title: followUp.taskTitle ?? String(localized: "Earlier task"),
                    fact: followUp.finding.selectedReason.followUpTitle
                )
            }
            .buttonStyle(.plain)
            .disabled(followUp.taskTitle == nil)
            .accessibilityHint("Opens the task")
            if followUp.isDue() {
                Text("Did it help?")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                OptionFlow(spacing: 8) {
                    answer(String(localized: "Helped"), .helped)
                    answer(String(localized: "Not really"), .didNotHelp)
                    answer(String(localized: "Dismiss"), .dismissed)
                }
            } else {
                Text("Follow-up \(followUp.finding.reviewAfter.formatted(date: .abbreviated, time: .omitted))")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
            }
        }
        .padding(16)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekly.more.followUp")
    }

    private func answer(_ title: String, _ outcome: FrictionFindingOutcome) -> some View {
        Button(title) {
            _Concurrency.Task {
                if await store.answerFollowUp(outcome) { Haptic.pick.play() } else { Haptic.fail.play() }
            }
        }
        .buttonStyle(.lifeBoardChip)
        .frame(minHeight: 44)
        .accessibilityIdentifier("weekly.more.followUp.\(outcome.rawValue)")
    }

    // MARK: Notes

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Add note", systemImage: "plus") {
                _Concurrency.Task { newNote = await store.planForNote().map(NewNote.init) }
            }
            .buttonStyle(.lifeBoardChip)
            .frame(minHeight: 44)
            .accessibilityIdentifier("weekly.more.addNote")
            ForEach(store.notes) { note in
                WeeklyFactRow(
                    title: note.noteText,
                    fact: note.createdAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
                )
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func composer(planID: UUID) -> some View {
        ReflectionNoteComposerView(
            viewModel: ReflectionNoteComposerViewModel(
                title: WeeklyCopy.reflectionTitle,
                kind: .weeklyReview,
                linkedWeeklyPlanID: planID,
                prompt: String(localized: "What to remember next week?"),
                saveNoteHandler: { note, completion in
                    _Concurrency.Task { completion(await store.saveNote(note)) }
                }
            )
        )
    }
}

private extension FrictionReason {
    var followUpTitle: String {
        switch self {
        case .scopeTooLarge: String(localized: "Too large")
        case .nextStepUnclear: String(localized: "Next step unclear")
        case .timingOrEnergy: String(localized: "Wrong time or energy")
        case .blockedOrWaiting: String(localized: "Blocked or waiting")
        case .interruptions: String(localized: "Too many interruptions")
        case .priorityChanged: String(localized: "Priority changed")
        case .other: String(localized: "Something else")
        }
    }
}
