import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Every starter pack with what is in it. Things are added one at a time.
struct StarterPackBrowser: View {
    let store: TrackFoundationStore
    @State private var problem: String?

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Starter packs"),
            cancelTitle: String(localized: "Close"),
            identifier: "track.starterPacks"
        ) {
            if let problem { StarterPackProblem(message: problem) }
            ForEach(StarterPack.allCases, id: \.self) { pack in
                StarterPackSection(
                    pack: pack,
                    store: store,
                    add: { item in add(item, from: pack) }
                )
            }
        } commit: {
            UndoReceiptBar(receipts: .track, identifier: "track.starterPacks.receipt")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    private func add(_ item: StarterPackItem, from pack: StarterPack) {
        Task { problem = await store.addStarterItem(item, from: pack) }
    }
}

private struct StarterPackProblem: View {
    let message: String

    var body: some View {
        ComposerSection {
            Label(message, systemImage: "exclamationmark.circle")
                .font(.lifeboard(.support))
                .foregroundStyle(Color.lifeboard(.statusWarning))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct StarterPackSection: View {
    let pack: StarterPack
    let store: TrackFoundationStore
    let add: (StarterPackItem) -> Void

    var body: some View {
        let items = StarterPackCatalog.preview(pack).items
        ComposerSection(StarterPackCopy.title(pack), detail: StarterPackCopy.fact(items)) {
            ForEach(items) { item in
                StarterPackItemRow(item: item, isAdded: store.hasAdded(item, from: pack)) { add(item) }
            }
            if let installation = store.installedPack(pack) {
                Button("Remove", role: .destructive) { Task { await store.removeStarterPack(installation) } }
                    .lifeboardFont(.buttonSmall)
                    .minimumHitTarget()
                    .accessibilityLabel("Remove \(StarterPackCopy.title(pack))")
            }
        }
    }
}

private struct StarterPackItemRow: View {
    let item: StarterPackItem
    let isAdded: Bool
    let add: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: StarterPackCopy.symbol(item.kind))
                .font(.lifeboard(.title3))
                .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                .frame(width: 32)
                .accessibilityHidden(true)
            Text(item.title)
                .font(.lifeboard(.bodyStrong))
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if isAdded {
                Text("Added")
                    .font(.lifeboard(.support))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            } else {
                Button("Add 1", action: add)
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityLabel("Add \(item.title)")
                    .accessibilityIdentifier("track.starterPacks.add.\(item.id)")
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }
}

/// Shared so the browser and the installed list cannot drift on naming.
/// Display names only: the `StarterPack` raw values are keys.
enum StarterPackCopy {
    static func title(_ pack: StarterPack) -> String {
        switch pack {
        case .morningFoundation: String(localized: "Morning basics")
        case .workdayReset: String(localized: "Workday reset")
        case .lowEnergyRecovery: String(localized: "Low-energy days")
        case .medicationSupport: String(localized: "Medication support")
        case .eveningWindDown: String(localized: "Evening wind-down")
        }
    }

    /// "1 habit, 1 routine". A pack holds one thing of each kind.
    static func fact(_ items: [StarterPackItem]) -> String {
        items.map { item in
            switch item.kind {
            case .goal: String(localized: "1 goal")
            case .habit: String(localized: "1 habit")
            case .routine: String(localized: "1 routine")
            case .reminder: String(localized: "1 reminder")
            }
        }.joined(separator: ", ")
    }

    static func symbol(_ kind: StarterPackItemKind) -> String {
        switch kind {
        case .goal: "target"
        case .habit: "repeat.circle"
        case .routine: "figure.mind.and.body"
        case .reminder: "bell"
        }
    }
}
