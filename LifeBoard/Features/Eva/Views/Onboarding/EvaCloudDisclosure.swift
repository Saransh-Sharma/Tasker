import SwiftUI

/// The one disclosure, drawn from `EvaDisclosure.categories` on every surface.
/// Switches start on, but they are choices, not consent.
struct EvaCloudDisclosure: View {
    let grants: [(grant: EvaConsentPolicy.Grant, title: String, isOn: Binding<Bool>)]
    var isWorking = false
    var identifierPrefix = "eva.disclosure"

    @State private var isJournalLocked = EvaDisclosure.isJournalLocked()

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Sent through LifeBoard’s server to OpenAI when you ask.")
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(.textPrimary))
            alwaysIncluded
            yourChoice
            howItWorks
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var alwaysIncluded: some View {
        VStack(alignment: .leading, spacing: 12) {
            header(String(localized: "Always included"))
            EvaAlwaysIncludedList()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(identifierPrefix).always")
    }

    private var yourChoice: some View {
        VStack(alignment: .leading, spacing: 12) {
            header(String(localized: "Your choice"))
            ForEach(EvaDisclosure.choices) { category in
                if category.id == .journal, isJournalLocked {
                    EvaLockedJournalRow(title: category.title)
                } else if let entry = grants.first(where: { $0.grant == category.grant }) {
                    Toggle(category.title, isOn: entry.isOn)
                        .toggleStyle(.lifeBoardClay)
                        .disabled(isWorking)
                        .accessibilityIdentifier("\(identifierPrefix).grant.\(entry.grant.rawValue)")
                }
            }
        }
    }

    private var howItWorks: some View {
        DisclosureGroup("How it works") {
            VStack(alignment: .leading, spacing: 8) {
                Text("LifeBoard’s server sends your request to OpenAI and returns the answer.")
                Text("Calendar uses only the calendars chosen in Settings.")
                Text("Health includes mood, water and medicine doses.")
                Text("Includes Health data you connect later. Apple Health access is asked for separately.")
                Text("Your custom instructions for Eva are sent too.")
                Text("Changes in Settings apply to your next request.")
            }
            .lifeboardFont(.caption1)
            .foregroundStyle(Color.lifeboard(.textSecondary))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        }
        .accessibilityIdentifier("\(identifierPrefix).howItWorks")
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .lifeboardFont(.bodyStrong)
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .accessibilityAddTraits(.isHeader)
    }
}

/// What every request may include, one line each.
struct EvaAlwaysIncludedList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(EvaDisclosure.alwaysIncluded) { category in
                Text(category.title)
                    .lifeboardFont(.body)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// In place of the Journal switch while the journal lock is on.
struct EvaLockedJournalRow: View {
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text("Locked")
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("eva.disclosure.journalLocked")
    }
}

/// The one consent step for Eva in the cloud.
///
/// Every choice starts on, and every one can be turned off here. Nothing is
/// sent until "Turn on" is tapped: that tap is what
/// `EvaCloudAccessCoordinator.confirmCloudConsent(grants:source:)` records.
struct EvaCloudConsentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var access: EvaCloudAccessCoordinator
    let source: EvaCloudAccessSource
    var identifierPrefix = "eva.consent"
    var onConfirmed: (Bool) -> Void = { _ in }

    @State private var isConfirming = false

    var body: some View {
        NavigationStack {
            ScrollView {
                EvaCloudDisclosure(grants: EvaConsentPolicy.Grant.selectable.map { grant in
                    (grant, grant.onboardingTitle, binding(for: grant))
                }, isWorking: isConfirming, identifierPrefix: identifierPrefix)
                .padding(24)
            }
            .navigationTitle("Turn on Eva")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("\(identifierPrefix).notNow")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Turn on") { confirm() }
                        .disabled(isConfirming)
                        .accessibilityIdentifier("\(identifierPrefix).confirm")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isConfirming)
        .accessibilityIdentifier("\(identifierPrefix).sheet")
    }

    private func confirm() {
        guard isConfirming == false else { return }
        isConfirming = true
        let grants = EvaDisclosure.grantsToConfirm(
            access.selectedGrants,
            isJournalLocked: EvaDisclosure.isJournalLocked()
        )
        Task { @MainActor in
            let ready = await access.confirmCloudConsent(grants: grants, source: source)
            isConfirming = false
            dismiss()
            onConfirmed(ready)
        }
    }

    private func binding(for grant: EvaConsentPolicy.Grant) -> Binding<Bool> {
        Binding(
            get: { access.selectedGrants.contains(grant) },
            set: { enabled in
                if enabled { access.selectedGrants.insert(grant) }
                else { access.selectedGrants.remove(grant) }
            }
        )
    }
}

extension EvaConsentPolicy.Grant {
    /// The words of `EvaDisclosure.categories`, so no surface has its own.
    var onboardingTitle: String { EvaDisclosure.title(for: self) }

    var onboardingBlurb: String {
        switch self {
        case .journal: String(localized: "Lets answers use what you wrote.")
        case .health: String(localized: "Daily summaries only.")
        case .lifeMoments: String(localized: "Dates you’re counting down to.")
        case .personalMemory: String(localized: "Your working style, blockers, and goals.")
        }
    }
}
