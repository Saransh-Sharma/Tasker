import SwiftUI
import LifeBoardDomain

/// "3h over", on its own line under the header, only on a day whose work runs
/// past the time left. It opens Make it fit.
///
/// Draws nothing on other days, but stays mounted so its clock keeps running.
struct HomeOverrunRow: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    @Environment(\.makeItFit) private var makeItFit
    @Environment(\.moveTasks) private var moves
    @State private var showsFit = false

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = HomeReferenceClock.isProductionEvidenceEnabled ? HomeReferenceClock.now : timeline.date
            let facts = lifeOSStore.dayFacts
            let line = HomeHeaderLine(date: "", facts: facts, now: now)
            let isOver = line.over != nil
            VStack(spacing: 0) {
                if isOver, SlippingDayLog.shared.allows(now: now), let text = line.overrunText {
                    HStack(spacing:8) {
                        FolioUrgency(overrun:Int(ceil((line.over ?? 0) / 60)),showsLabel:false)
                        button(text, spoken: line.spokenOverrun ?? text)
                    }
                }
            }
            .notesSlippingDay(isOver: facts == nil ? nil : isOver, now: now)
        }
        .makeItFitSheet(
            isPresented: $showsFit,
            focusOrigin: .home,
            onOpenFocus: { router.push(.focusSession($0), in: .plan) }
        ) { result in
            if let moves { router.showMove(result, using: moves.useCase) }
        }
    }

    private func button(_ text: String, spoken: String) -> some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Text(text)
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right")
                    .lifeboardFont(.caption2)
                    .flipsForRightToLeftLayoutDirection(true)
                    .accessibilityHidden(true)
            }
            // On the scene, not a card, like the date line above it.
            .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityHint("Opens Make it fit")
        .accessibilityIdentifier("home.header.daySize")
    }

    /// Where Make it fit is off, the day in Plan is where work gets moved.
    private func open() {
        Haptic.pick.play()
        if makeItFit != nil {
            showsFit = true
        } else {
            router.navigate(.planDay, in: .plan)
        }
    }
}
