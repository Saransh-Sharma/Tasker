import Foundation
import SwiftUI

/// What today already recorded, as plain words to start an entry from.
///
/// A blank page is the hard part. This never writes anything by itself: the
/// person sees the facts, and choosing them opens the composer with the text
/// ready to edit.
struct JournalDayFacts: Equatable, Sendable {
    var tasksDone: [String] = []
    var habitsDone: [String] = []
    var focusMinutes = 0

    struct Line: Equatable, Identifiable {
        let symbol: String
        let text: String
        var id: String { symbol }
    }

    static let shownPerLine = 4

    var isEmpty: Bool { tasksDone.isEmpty && habitsDone.isEmpty && focusMinutes < 1 }

    var lines: [Line] {
        var lines: [Line] = []
        if tasksDone.isEmpty == false {
            lines.append(.init(symbol: "checkmark.circle", text: String(localized: "Finished \(Self.list(tasksDone))")))
        }
        if habitsDone.isEmpty == false {
            lines.append(.init(symbol: "repeat", text: String(localized: "Kept up \(Self.list(habitsDone))")))
        }
        if focusMinutes >= 1 {
            lines.append(.init(symbol: "timer", text: String(localized: "Focused for \(focusMinutes) min")))
        }
        return lines
    }

    /// One sentence a line, ending where the person starts typing.
    var entryText: String {
        isEmpty ? "" : lines.map { $0.text + "." }.joined(separator: "\n") + "\n\n"
    }

    private static func list(_ names: [String]) -> String {
        let shown = names.prefix(shownPerLine).joined(separator: ", ")
        let rest = names.count - shownPerLine
        return rest > 0 ? String(localized: "\(shown) and \(rest) more") : shown
    }
}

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
