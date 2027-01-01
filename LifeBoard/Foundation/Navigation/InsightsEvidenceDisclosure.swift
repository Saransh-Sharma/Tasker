import SwiftUI
import UIKit

/// Header only: evidence rows remain direct children of the owning lazy stack.
struct InsightsEvidenceDisclosure: View {
    @Binding var isExpanded: Bool
    let snapshot: InsightsRenderSnapshot

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(snapshot.coverage) { period in
                if let window = snapshot.window, let first = period.days.first, let last = period.days.last {
                    let start = first.formatted(.dateTime.month().day())
                    let end = last.formatted(.dateTime.month().day())
                    let name = InsightsDomainCopy.title(for: window.domain)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(name) · \(start) – \(end)").font(.subheadline.weight(.medium))
                        Text("\(period.count) of \(period.days.count) days recorded")
                        let gaps = period.missing
                        if !gaps.isEmpty {
                            let dates = gaps.map { $0.formatted(.dateTime.month().day()) }.formatted()
                            Text("No entry on \(dates)").foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
            }
            Text(snapshot.completenessDescription)
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)
        } label: {
            Label("Sources", systemImage: "list.bullet")
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard(.textPrimary))
        }
        .tint(Color.lifeboard(.textPrimary))
        .padding(16)
        .accessibilityIdentifier("insights.evidence")
    }
}
