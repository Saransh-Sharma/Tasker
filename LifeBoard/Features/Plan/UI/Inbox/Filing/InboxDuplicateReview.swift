import SwiftUI

extension InboxStore {
    func duplicateCandidates(for item: InboxItem) -> [InboxDuplicateCandidate] {
        guard item.requiresCommitBeforeScheduling else { return [] }
        let parsed = TaskCaptureParser.parse(item.title, now: item.capturedAt)
        let candidateTitle = parsed.cleanTitle.isEmpty ? item.title : parsed.cleanTitle
        return InboxDuplicatePolicy.candidates(
            for: candidateTitle,
            among: items.filter { $0.id != item.id }
        )
    }
}

extension InboxCaptureReviewSheet {
    /// One fact of both copies, side by side.
    func comparisonRow(_ label: String, existing: String, reviewed: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            HStack(alignment: .firstTextBaseline) {
                Text("Existing: \(existing)")
                Spacer(minLength: 12)
                Text("Reviewed: \(reviewed)")
            }
            .font(.footnote)
        }
        .accessibilityElement(children: .combine)
    }
}
