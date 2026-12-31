import SwiftUI

// The Health hub's weight sheet. Water opens the shared `WaterSheet`.

// MARK: - Weight

struct HealthWeightLogSheet: View {
    let repository: any WellnessRepository

    /// `nil` until the last weight has been read.
    @State private var draft: BodyMetricDraft?
    @State private var commitPhase: LifeBoardComposerPhase = .idle
    @State private var successTrigger = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Log weight"),
            identifier: "health.weight.composer"
        ) {
            if let bound = Binding($draft) {
                BodyMetricValueSection(draft: bound, identifier: "health.weight.value")
            }
        } commit: {
            ComposerCommitBar(
                title: "Log weight",
                phase: commitPhase,
                isEnabled: draft?.canSave == true,
                identifier: "health.weight.commit",
                action: commit
            )
        }
        .lifeboardCompletionBurst(trigger: successTrigger)
        .task { await start() }
    }

    private func start() async {
        guard draft == nil else { return }
        let last = (try? await repository.bodyMetricSamples(kind: .bodyMass))?
            .max { $0.observedAt < $1.observedAt }
        let unit = UserDefaultsWellnessPreferenceStore().load().preferredUnit(for: .bodyMass)
        draft = BodyMetricDraft(kind: .bodyMass, last: last, unit: unit)
    }

    private func commit() {
        if case .running = commitPhase { return }
        commitPhase = .running(progress: nil)
        Task { await persist() }
    }

    private func persist() async {
        do {
            guard let sample = try draft?.sample() else { throw WellnessRepositoryError.invalidValue }
            try await repository.save(sample)
            SystemSurfaceRefresher.requestRefreshSoon()
            commitPhase = .success(receipt: ComposerReceipt())
            successTrigger &+= 1
            dismiss()
        } catch {
            Haptic.fail.play()
            commitPhase = .recoverableFailure(.init(
                message: String(localized: "Couldn’t save weight."),
                recovery: .retry
            ))
        }
    }
}
