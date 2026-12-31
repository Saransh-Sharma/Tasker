import SwiftUI
import LifeBoardDomain
import LifeBoardUI

/// After a week or more away: the tasks from earlier, one decision about all of
/// them, and how long the days stay small. On the days after, only the last.
///
/// Always mounted, and draws nothing until it has something to say.
struct HomeWelcomeBackCard: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    /// The day of the return itself, until the card is answered.
    let isReturnDay: Bool
    let onOneByOne: () -> Void
    let onDismiss: () -> Void
    @AppStorage(EasingBack.storageKey) private var easingUntil: Double = 0
    @Environment(\.habitRunReader) private var habitRunReader
    @State private var movedCount: Int?
    @State private var receiptID = UUID()
    @State private var isWorking = false
    @State private var isUndoing = false
    @State private var habitLine: String?

    private var content: WelcomeBackContent? {
        // The agenda is the observed value; `planningTasks` is not.
        _ = lifeOSStore.taskAgenda
        let now = lifeOSStore.presentationDate
        return .make(
            hasLoadedTasks: lifeOSStore.hasLoadedCore,
            isReturnDay: isReturnDay,
            tasks: lifeOSStore.planningTasks,
            easing: EasingBack(stored: easingUntil, now: now),
            now: now
        )
    }

    var body: some View {
        let content = self.content
        if let movedCount {
            VStack(alignment: .leading, spacing: 12) {
                receipt(count: movedCount)
                if let easing = content?.easing { card { easingRow(easing) } }
            }
        } else if let content {
            card {
                if let title = content.title { offer(content, title: title) }
                if isReturnDay, let habitLine {
                    Text(habitLine)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("home.welcomeBack.habit")
                }
                if let easing = content.easing { easingRow(easing) }
            }
            .task(id: isReturnDay) { await loadHabitLine() }
        }
    }

    private func card<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 12, content: rows)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .lifeBoardWidgetGlass(cornerRadius: Radius.card, homeTile: true)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.welcomeBack")
    }

    // MARK: From earlier

    @ViewBuilder
    private func offer(_ content: WelcomeBackContent, title: String) -> some View {
        AdaptiveStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .lifeboardFont(.sectionTitle)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .accessibilityAddTraits(.isHeader)
                if let fact = content.fact {
                    Text(fact)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            BriefingButton(kind: .catchUp)
                .buttonStyle(.lifeBoardChip)
                .disabled(isWorking)
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                moveButton
                keepButton
                oneByOneButton
            }
            VStack(alignment: .leading, spacing: 12) {
                moveButton
                AdaptiveStack(spacing: 12) {
                    keepButton
                    oneByOneButton
                }
            }
        }
        .disabled(isWorking)
    }

    private var moveButton: some View {
        Button("Move to Someday", action: moveToSomeday)
            .buttonStyle(.lifeBoardPrimaryCompact)
            .accessibilityIdentifier("home.welcomeBack.someday")
    }

    private var keepButton: some View {
        Button("Keep", action: onDismiss)
            .buttonStyle(.lifeBoardChip)
            .accessibilityIdentifier("home.welcomeBack.keep")
    }

    private var oneByOneButton: some View {
        Button("One by one", action: onOneByOne)
            .buttonStyle(.lifeBoardChip)
            .accessibilityHint("Opens Rescue")
            .accessibilityIdentifier("home.welcomeBack.oneByOne")
    }

    private func moveToSomeday() {
        guard isWorking == false else { return }
        let older = WelcomeBackPolicy.olderTasks(in: lifeOSStore.planningTasks, now: lifeOSStore.presentationDate)
        guard older.isEmpty == false else { return }
        isWorking = true
        Task {
            if await lifeOSStore.setAside(older) {
                Haptic.commit.play()
                receiptID = UUID()
                movedCount = older.count
            } else {
                Haptic.fail.play()
            }
            isWorking = false
        }
    }

    private func receipt(count: Int) -> some View {
        ReceiptBar(
            ActionReceiptPresentation(id: receiptID, message: WelcomeBackContent.receipt(count: count)),
            undo: {
                isUndoing = true
                Task {
                    // Back to the offer; a failed undo keeps the receipt.
                    if await lifeOSStore.undoSetAside() { movedCount = nil }
                    isUndoing = false
                }
            },
            onDismiss: {
                // The bar also closes itself after Undo, before it has saved.
                guard isUndoing == false else { return }
                movedCount = nil
                onDismiss()
            }
        )
    }

    // MARK: The days after

    private func easingRow(_ easing: EasingBack) -> some View {
        AdaptiveStack(spacing: 12) {
            Text(easing.title())
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Full day") {
                Haptic.pick.play()
                EasingBack.end()
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityIdentifier("home.welcomeBack.fullDay")
        }
    }

    private func loadHabitLine() async {
        guard isReturnDay, let habitRunReader else { return }
        // Without a reading there is no line, which is also the usual day.
        habitLine = try? await WelcomeBackHabitLine.load(from: habitRunReader)
    }
}

extension AdaptiveHome {
    /// The day someone returns after a week or more, and while days stay small.
    @ViewBuilder func welcomeBackCard(nowTaskID _: UUID?) -> some View {
        if !store.isCustomizing {
            HomeWelcomeBackCard(
                lifeOSStore: lifeOSStore,
                isReturnDay: showsWelcomeBack,
                onOneByOne: {
                    if let homeOpenOverdueRescue {
                        homeOpenOverdueRescue.open()
                    } else {
                        router.navigate(.weeklyPlanningWorkspace(.overdue), in: .plan)
                    }
                },
                onDismiss: {
                    WelcomeBackPolicy.dismiss()
                    withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
                        showsWelcomeBack = false
                    }
                }
            )
        }
    }
}
