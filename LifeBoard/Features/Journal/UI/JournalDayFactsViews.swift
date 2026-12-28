import SwiftUI

/// How the journal learns about the day without reaching into other features;
/// the shell supplies it.
struct JournalDayFactsCapability {
    let load: @MainActor () async -> JournalDayFacts
}

extension EnvironmentValues {
    @Entry var journalDayFacts: JournalDayFactsCapability? = nil
}

/// The day's facts, loaded where they are shown. Empty until there are some.
struct JournalDayFactsSection: View {
    let onWrite: (String) -> Void
    @State private var facts = JournalDayFacts()
    @Environment(\.journalDayFacts) private var source
    @Environment(\.lifeBoardRootActivity) private var rootActivity

    var body: some View {
        // Loads again when the tab comes back: the day has moved on.
        VStack(spacing: 0) {
            if facts.isEmpty == false {
                JournalDayFactsCard(facts: facts) { onWrite(facts.entryText) }
            }
        }
        .task(id: rootActivity) { facts = await source?.load() ?? JournalDayFacts() }
    }
}

struct JournalDayFactsCard: View {
    let facts: JournalDayFacts
    let onWrite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today so far").lifeboardFont(.bodyStrong)
            ForEach(facts.lines) { line in
                Label(line.text, systemImage: line.symbol)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Start with this", action: onWrite)
                .buttonStyle(.lifeBoardChip)
                .frame(minHeight: 44)
                .accessibilityHint("Opens the editor with these lines ready to edit")
                .accessibilityIdentifier("journal.dayFacts.write")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardPaperCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.dayFacts")
    }
}
