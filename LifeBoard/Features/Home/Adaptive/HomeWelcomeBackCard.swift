import SwiftUI

/// The first card on Home after a week or more away.
struct HomeWelcomeBackCard: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    let onOpenTask: (UUID) -> Void
    let onDismiss: () -> Void
    @State private var setAsideCount: Int?
    @State private var isWorking = false

    var body: some View {
        let older = WelcomeBackPolicy.olderTasks(in: lifeOSStore.planningTasks)
        let olderIDs = Set(older.map(\.id))
        let next = WelcomeBackPolicy.smallStep(in: lifeOSStore.taskAgenda.tasks.filter { olderIDs.contains($0.id) == false })
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Welcome back")
                    .lifeboardFont(.sectionTitle)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button("Close", systemImage: "xmark", action: onDismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .frame(width: 44, height: 44)
                    .accessibilityIdentifier("home.welcomeBack.close")
            }
            if let setAsideCount {
                ReceiptBar(
                    ActionReceiptPresentation(message: setAsideCount == 1
                        ? String(localized: "1 task set aside")
                        : String(localized: "\(setAsideCount) tasks set aside")),
                    undo: {
                        Task {
                            if await lifeOSStore.undoSetAside() { self.setAsideCount = nil }
                        }
                    },
                    onDismiss: onDismiss
                )
            } else if older.isEmpty == false {
                Text(older.count == 1
                    ? "1 task is from before. Set it aside and start small. It stays in Plan."
                    : "\(older.count) tasks are from before. Set them aside and start small. They stay in Plan.")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button("Set aside") {
                        guard isWorking == false else { return }
                        isWorking = true
                        Task {
                            // Counted before the change; the list is empty after it.
                            let count = older.count
                            if await lifeOSStore.setAside(older) {
                                Haptic.commit.play()
                                setAsideCount = count
                            }
                            isWorking = false
                        }
                    }
                    .buttonStyle(.lifeBoardPrimaryCompact)
                    .accessibilityIdentifier("home.welcomeBack.setAside")
                    Button("Keep them", action: onDismiss)
                        .buttonStyle(.lifeBoardChip)
                }
                .frame(minHeight: 44)
                .disabled(isWorking)
            } else if lifeOSStore.hasLoadedCore {
                Text("Nothing to catch up on.")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            // The Now card below may already offer it.
            if let next, next.id != lifeOSStore.heroSnapshot?.sourceID {
                Button { onOpenTask(next.id) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "leaf").foregroundStyle(Color(SemanticColorTokens.foundationSunInk))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Start with").lifeboardFont(.meta).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            Text(next.title).lifeboardFont(.bodyStrong).foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.welcomeBack.next")
            }
        }
        .padding(16)
        .lifeBoardWidgetGlass(cornerRadius: Radius.card, homeTile: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.welcomeBack")
    }
}

extension AdaptiveHome {
    /// Up on the day someone returns after a week or more.
    @ViewBuilder var welcomeBackCard: some View {
        if showsWelcomeBack, !store.isCustomizing {
            HomeWelcomeBackCard(
                lifeOSStore: lifeOSStore,
                onOpenTask: { router.navigate(.taskDetail($0), in: .home) },
                onDismiss: {
                    WelcomeBackPolicy.dismiss()
                    withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
                        showsWelcomeBack = false
                    }
                }
            )
        }
    }

    /// Whether the top card holds something to do, rather than asking for it.
    var hasNextStep: Bool {
        if let shown = store.contextSelection.candidates.first { return shown.id != HomeLifeOSProjectionStore.chooseFocusID }
        return lifeOSStore.heroSnapshot.map { $0.id != HomeLifeOSProjectionStore.chooseFocusID } ?? false
    }
}
