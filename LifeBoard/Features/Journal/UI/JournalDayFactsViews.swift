import SwiftUI

/// How the journal learns about the day without reaching into other features;
/// the shell supplies it.
struct JournalDayFactsCapability {
    let load: @MainActor () async -> JournalDayFacts
}

extension EnvironmentValues {
    @Entry var journalDayFacts: JournalDayFactsCapability? = nil
}

/// The day's facts, beside the writing rather than replaced by it. Tapping one
/// puts it on the page; a faint chip marks it as used.
struct JournalDayFactsBlock: View {
    let display: JournalDayCardState.FactsDisplay
    let used: Set<JournalDayFactKind>
    let onAdd: (JournalDayFact) -> Void

    var body: some View {
        switch display {
        case .hidden:
            EmptyView()
        case .open(let facts):
            VStack(alignment: .leading, spacing: 8) {
                Text("Today")
                    .lifeboardFont(.meta)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .accessibilityAddTraits(.isHeader)
                OptionFlow(spacing: 8) {
                    ForEach(facts) { fact in
                        chip(fact, isUsed: used.contains(fact.kind))
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("journal.dayFacts")
        case .folded(let counts):
            Text(counts)
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("journal.dayFacts.folded")
        }
    }

    private func chip(_ fact: JournalDayFact, isUsed: Bool) -> some View {
        Button { onAdd(fact) } label: {
            Label(fact.count, systemImage: fact.symbol)
        }
        .buttonStyle(.lifeBoardChip)
        .disabled(isUsed)
        .accessibilityValue(isUsed ? String(localized: "Added") : "")
        .accessibilityHint(isUsed ? "" : String(localized: "Adds it to your entry"))
        .accessibilityIdentifier("journal.dayFacts.\(fact.kind.rawValue)")
    }
}
