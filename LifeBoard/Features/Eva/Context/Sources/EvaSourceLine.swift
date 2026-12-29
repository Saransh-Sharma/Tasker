import LifeBoardUI
import SwiftUI

/// "Cloud · 3 tasks, 1 event". Counted by the app from what was sent.
enum EvaSourceLine {
    /// Named in this order. Projects, life areas, working hours and reviews
    /// are listed under "Why?" and named here only when nothing else is.
    private static let leading: [EvaSourceItem.Kind] = [
        .task, .event, .journalDay, .healthDay, .lifeMoment, .memory, .note, .habit, .goal, .log
    ]
    private static let framing: [EvaSourceItem.Kind] = [
        .project, .lifeArea, .workingHours, .weeklyReview, .dayCloses
    ]
    private static let maxFacts = 3

    /// - Parameter device: "this iPhone" (`DeviceNoun.this`).
    static func text(for receipt: EvaContextReceiptSnapshot, device: String) -> String {
        "\(place(for: receipt, device: device)) · \(facts(in: receipt.sourceItems))"
    }

    static func place(for receipt: EvaContextReceiptSnapshot, device: String) -> String {
        switch receipt.provider {
        case .cloud: String(localized: "Cloud")
        case .offline: String(localized: "On \(device)")
        }
    }

    static func facts(in items: [EvaSourceItem]) -> String {
        let counts = Dictionary(grouping: items, by: \.kind).mapValues(\.count)
        func present(_ kinds: [EvaSourceItem.Kind]) -> [EvaSourceItem.Kind] {
            kinds.filter { (counts[$0] ?? 0) > 0 }
        }
        let main = present(leading)
        let shown = main.isEmpty ? present(framing) : main
        guard shown.isEmpty == false else { return String(localized: "Your question") }
        var parts = shown.prefix(maxFacts).map { $0.label(count: counts[$0] ?? 0) }
        let rest = shown.dropFirst(maxFacts).reduce(0) { $0 + (counts[$1] ?? 0) }
        if rest > 0 { parts.append(String(localized: "+\(rest) more")) }
        return parts.joined(separator: ", ")
    }
}

/// The line under every answer, with the sheet behind "Why?".
///
/// Place it with `EvaSourceLineView(receipt: receipt)`; it owns its sheet.
struct EvaSourceLineView: View {
    let receipt: EvaContextReceiptSnapshot

    @State private var showsSources = false

    var body: some View {
        AdaptiveStack(spacing: 12, stackedSpacing: 4) {
            Text(EvaSourceLine.text(for: receipt, device: DeviceNoun.this))
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("eva.sources.line")
            Button("Why?") {
                showsSources = true
                Task { await ProductTelemetry.shared.record(.contextReceiptOpened) }
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityHint(Text("Opens what Eva used"))
            .accessibilityIdentifier("eva.contextReceipt.open")
        }
        .sheet(isPresented: $showsSources) {
            EvaContextReceiptSheet(receipt: receipt)
        }
    }
}
