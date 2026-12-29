import SwiftUI
import SwiftData
import UIKit
import VisionKit

/// One reflection figure in the review grid.
///
/// Was the only tile on the screen that was not clay — a translucent
/// `RoundedRectangle` at a radius nothing else used, which made a grid of
/// identical facts render in two different materials.
struct InsightMetric: View {
    let label: String
    /// The reading, not a pre-rendered string. Every tile used to report
    /// `.recorded`, so an absent value rendered the word "Unknown" at metric
    /// scale and a real zero was indistinguishable from no record —
    /// `DESIGN.md` makes those six separate states.
    let reading: MetricReading

    init(label: String, reading: MetricReading) {
        self.label = label
        self.reading = reading
    }

    /// Counts: an explicit zero is a recorded zero, not a missing one.
    init(count: Int, label: String) {
        self.label = label
        self.reading = count == 0
            ? .explicitZero(unit: nil)
            : .recorded(value: "\(count)", unit: nil)
    }

    var body: some View {
        MetricHeroWell(
            MetricHero(
                label: label,
                reading: reading,
                accessibilityID: "insights.metric"
            )
        )
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
    }
}

struct EvidenceRow: View {
    let event: NormalizedLifeEvent
    let onOpenEvidence: (EvidenceReference) -> Void
    let onExclude: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.shield")
                .foregroundStyle(Color(SemanticColorTokens.foundationFocusRing))
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.kindTitle(event.kind))
                    .lifeboardFont(.headline)
                Text(event.provenance)
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                Text(event.occurredAt.formatted(date: .abbreviated, time: Self.showsTime(event) ? .shortened : .omitted))
                    .lifeboardFont(.caption2)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                if event.evidence.isEmpty == false {
                    HStack(spacing: 8) {
                        ForEach(event.evidence, id: \.self) { evidence in
                            Button(evidence.display) { onOpenEvidence(evidence) }
                                .lifeboardFont(.eyebrow)
                                .buttonStyle(.lifeBoardChip)
                                .controlSize(.small)
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            if let value = event.numericValue { Text(value.formatted()).font(.headline.monospacedDigit()) }
            Menu {
                Button("Don’t use this", systemImage: "eye.slash", role: .destructive) {
                    onExclude()
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("More")
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider().opacity(0.55) }
        .accessibilityElement(children: .contain)
    }

    /// A habit log is kept by day, so a time beside it would be made up.
    static func showsTime(_ event: NormalizedLifeEvent) -> Bool { event.domain != "habit" }

    /// Sentence case for a stored kind such as `hydration_log`; the stored
    /// value itself is untouched.
    static func kindTitle(_ kind: String) -> String {
        let spaced = kind.replacingOccurrences(of: "_", with: " ")
        return spaced.prefix(1).localizedCapitalized + spaced.dropFirst()
    }
}
