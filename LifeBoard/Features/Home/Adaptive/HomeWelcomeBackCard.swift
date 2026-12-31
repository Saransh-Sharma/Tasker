import SwiftUI
import LifeBoardDomain
import LifeBoardUI

/// After a week or more away: the tasks from earlier, choose which to revisit among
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
            easing: easingUntil > 0 ? EasingBack.current(now: now) : nil,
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
        AdaptiveStack(spacing: 12) {
            oneByOneButton
            keepButton
            Menu {
                Button("Open Rescue", action: onOneByOne)
                Button("Move all to Someday", action: moveToSomeday)
                    .accessibilityIdentifier("home.welcomeBack.someday")
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }
            .accessibilityLabel("More options for earlier tasks")
        }
        .disabled(isWorking)
    }

    private var keepButton: some View {
        Button("Keep", action: onDismiss)
            .buttonStyle(.lifeBoardChip)
            .accessibilityIdentifier("home.welcomeBack.keep")
    }

    private var oneByOneButton: some View {
        Button("Review tasks") { lifeOSStore.taskReview = .earlier }
            .buttonStyle(.lifeBoardPrimaryCompact)
            .accessibilityHint("Choose one task to move to Someday")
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
            LighterDayPicker(fixedDate: lifeOSStore.presentationDate, fallback: easing.title())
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

struct LighterDayPicker: View {
    var fixedDate: Date? = nil
    var fallback: String? = nil
    @AppStorage(EasingBack.storageKey) private var stored: Double = 0
    @Environment(\.timeZone) private var timeZone

    private var current: EasingBack? {
        guard stored > 0 else { return nil }
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return EasingBack.current(now: fixedDate ?? Date(), calendar: calendar)
    }

    var body: some View {
        Menu {
            Button("Today") { EasingBack.choose(days: 1, now: fixedDate ?? Date()) }
            Button("3 days") { EasingBack.choose(days: 3, now: fixedDate ?? Date()) }
            Button("7 days") { EasingBack.choose(days: 7, now: fixedDate ?? Date()) }
            if current != nil {
                Button("Full day") { EasingBack.end() }
            }
        } label: {
            Label(current?.title() ?? fallback ?? String(localized: "Lighter day"), systemImage: "leaf")
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("track.lighterDay")
    }
}

struct HomeTaskReviewSheet: View {
    let store: HomeLifeOSProjectionStore
    let review: HomeTaskReview
    let router: AppRouter
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [PlanningTaskSummary]?
    @State private var shownOn = Date()
    @State private var isSaving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let error {
                    Text(error).foregroundStyle(.secondary)
                    if choices == nil { Button("Try again") { Task { await reload() } } }
                }
                if let choices {
                    if choices.isEmpty {
                        Text(review == .earlier ? "Nothing left to review" : "No unscheduled tasks")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(choices) { task in
                        Button { move(task) } label: {
                            HStack(spacing: 12) {
                                Text(task.title).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
                                Text(review == .earlier ? "Someday" : "Anytime today")
                                    .font(.subheadline.weight(.medium))
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("home.review.move.\(task.id.uuidString)")
                    }
                } else if error == nil {
                    ProgressView()
                }
                if review == .anytime {
                    Button("All backlog") {
                        dismiss()
                        router.openLeaf(.backlog, in: .plan)
                    }
                }
            }
            .navigationTitle(review == .earlier ? "From earlier" : "Add to today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .disabled(isSaving)
        }
        .interactiveDismissDisabled(isSaving)
        .task { await reload() }
    }

    private func reload() async {
        error = nil
        shownOn = store.presentationDate
        do { choices = try await store.reviewChoices(review) }
        catch {
            choices = nil
            self.error = String(localized: "Couldn’t load tasks.")
        }
    }

    private func move(_ task: PlanningTaskSummary) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.moveReviewed(task, action: review, shownOn: shownOn)
                dismiss()
            } catch let issue as HomeTaskReviewError {
                await reload()
                self.error = issue.localizedDescription
            } catch {
                self.error = String(localized: "Couldn’t move the task. Try again.")
            }
        }
    }
}

struct HomeReviewedMoveReceipt: View {
    let store: HomeLifeOSProjectionStore
    @State private var verifiedID: UUID?
    @State private var undoing = false
    @State private var error: String?
    @State private var stale = false

    var body: some View {
        if let receipt = DurableReceiptStore.shared.latest(for: .home),
           receipt.decodeToken(HomeReviewedMoveToken.self) != nil {
            Group {
                if verifiedID == receipt.id {
                    AdaptiveStack(spacing: 12) {
                        Text(error ?? receipt.message)
                            .lifeboardFont(.support)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !stale {
                            Button("Undo") { undo(receipt) }
                                .buttonStyle(.lifeBoardChip)
                                .accessibilityIdentifier("home.review.undo")
                        }
                        Button { DurableReceiptStore.shared.remove(receipt.id) } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Dismiss")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .lifeBoardWidgetGlass(cornerRadius: Radius.card, homeTile: true)
                    .padding(.bottom, 12)
                    .disabled(undoing)
                } else {
                    Color.clear.frame(height: 0)
                }
            }
            .task(id: receipt.id) {
                guard (try? await store.ownsReviewedMove(receipt)) == true, !Task.isCancelled else { return }
                stale = false
                error = nil
                verifiedID = receipt.id
            }
        }
    }

    private func undo(_ receipt: DurableReceipt) {
        guard !undoing else { return }
        undoing = true
        Task {
            defer { undoing = false }
            do { try await store.undoReviewedMove(receipt) }
            catch is HomeTaskReviewError {
                stale = true
                self.error = String(localized: "Task changed. Kept the newer edit.")
            } catch {
                self.error = String(localized: "Couldn’t undo. Try again.")
            }
        }
    }
}
