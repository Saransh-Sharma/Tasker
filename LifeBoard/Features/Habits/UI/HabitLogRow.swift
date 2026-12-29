import LifeBoardDomain
import SwiftUI

/// One habit in a list: its ring, its name and one fact. Tap or hold the ring
/// to log; tap the name to open the habit, hold it for the full menu. The host
/// brings the surface, the receipt and any swipe actions.
struct HabitLogRow: View {
    let model: HabitRingModel
    /// "3 of 8 glasses", "12-day streak". Without one the row says its schedule.
    var fact: String?
    var ringSize: HabitProgressRing.Size = .row
    /// The ring's identifier prefix; the habit's id follows it.
    var ringIdentifier = "habit.row.ring."
    let onOpen: () -> Void
    let onLog: (HabitAmountChange) async -> Bool
    var onEnterAmount: (() -> Void)?
    var onLogSlip: (() -> Void)?
    var onUndoSlip: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            HabitLogRing(model: model, size: ringSize, onOpen: onOpen, onLog: onLog)
                .accessibilityIdentifier(ringIdentifier + model.habitID.uuidString)
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.title)
                        .lifeboardFont(.body)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    if let fact = fact ?? model.schedule {
                        Text(fact)
                            .lifeboardFont(.support)
                            .monospacedDigit()
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            .contentTransition(.numericText())
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                HabitLogMenu(
                    model: model, onOpen: onOpen, onLog: onLog, onEnterAmount: onEnterAmount,
                    onLogSlip: onLogSlip, onUndoSlip: onUndoSlip
                )
            }
            .accessibilityHint("Opens habit")
        }
        .accessibilityElement(children: .contain)
    }
}
