import LifeBoardUI
import SwiftUI

/// "What Eva used": the records one answer was given, grouped and titled as on
/// the consent sheet.
struct EvaContextReceiptSheet: View {
    let receipt: EvaContextReceiptSnapshot

    @Environment(\.dismiss) private var dismiss
    @State private var exclusions = EvaContextExclusionStore.load()
    @State private var account = EvaCloudAccountState.shared
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                requestSection
                ForEach(receipt.sourceGroups) { group in
                    Section(group.category.title) { rows(for: group) }
                }
                Section {
                    if isCloud {
                        Text("“Don’t use” applies to your next request.")
                            .foregroundStyle(Color.lifeboard(.textSecondary))
                    }
                    NavigationLink("Privacy settings") {
                        EvaCloudSettingsView()
                    }
                }
            }
            .navigationTitle("What \(AssistantIdentitySnapshot.current.displayName) used")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
            .alert("Couldn’t update privacy", isPresented: showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .accessibilityIdentifier("eva.sources.sheet")
    }

    private var isCloud: Bool { receipt.provider == .cloud }

    private var showsError: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private var requestSection: some View {
        Section {
            LabeledContent("Runs on", value: isCloud ? String(localized: "Cloud") : DeviceNoun.current)
            LabeledContent(
                isCloud ? String(localized: "Sent") : String(localized: "Read"),
                value: receipt.timestamp.formatted(date: .abbreviated, time: .shortened)
            )
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func rows(for group: EvaSourceGroup) -> some View {
        if group.id == .conversation {
            conversationRows
        } else if group.items.isEmpty {
            Text(receipt.items == nil ? String(localized: "Nothing listed") : String(localized: "Totals only"))
                .foregroundStyle(Color.lifeboard(.textSecondary))
        } else {
            let named = group.items.filter(isNamed)
            ForEach(Array(named.enumerated()), id: \.offset) { _, item in
                sourceRow(title(for: item), items: [item])
            }
            ForEach(countedKinds(in: group), id: \.self) { kind in
                let items = group.items.filter { $0.kind == kind && isNamed($0) == false }
                sourceRow(kind.label(count: items.count), items: items)
            }
        }
        if isCloud, let grant = group.category.grant, account.consent?.grants.contains(grant) == true {
            Button("Turn off") { turnOff(grant) }
                .accessibilityLabel(Text("Turn off \(group.category.title)"))
                .accessibilityIdentifier("eva.sources.turnOff.\(grant.rawValue)")
        }
    }

    @ViewBuilder
    private var conversationRows: some View {
        Text("Your question")
        if let count = receipt.messageCount, count > 1 {
            Text(count == 2 ? String(localized: "1 earlier message") : String(localized: "\(count - 1) earlier messages"))
        }
    }

    private func sourceRow(_ title: String, items: [EvaSourceItem]) -> some View {
        let keys = isCloud ? items.compactMap(\.exclusionKey) : []
        let isLeftOut = keys.isEmpty == false && keys.allSatisfy {
            exclusions.contains(category: $0.category, sourceID: $0.sourceID)
        }
        return HStack(spacing: 12) {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if keys.isEmpty == false {
                Button(isLeftOut ? String(localized: "Undo") : String(localized: "Don’t use")) {
                    setLeftOut(isLeftOut == false, keys: keys)
                }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .accessibilityLabel(isLeftOut
                    ? String(localized: "Use \(title)")
                    : String(localized: "Don’t use \(title)"))
            }
        }
    }

    /// Tasks and events by title, journal and Health by day.
    private func isNamed(_ item: EvaSourceItem) -> Bool {
        item.kind == .task || item.kind == .event || item.day != nil
    }

    private func countedKinds(in group: EvaSourceGroup) -> [EvaSourceItem.Kind] {
        let kinds = Set(group.items.filter { isNamed($0) == false }.map(\.kind))
        return EvaSourceItem.Kind.allCases.filter(kinds.contains)
    }

    private func title(for item: EvaSourceItem) -> String {
        if let day = item.day { return Self.dayTitle(day) }
        return item.title ?? (item.kind == .event ? String(localized: "Untitled event") : String(localized: "Untitled task"))
    }

    private static func dayTitle(_ key: String) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar(identifier: .gregorian).date(
                from: DateComponents(year: parts[0], month: parts[1], day: parts[2])
              ) else { return key }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    // MARK: - Choices for the next request

    private func setLeftOut(_ leftOut: Bool, keys: [(category: String, sourceID: String)]) {
        for key in keys {
            if leftOut {
                exclusions.exclude(category: key.category, sourceID: key.sourceID)
            } else {
                exclusions.restore(category: key.category, sourceID: key.sourceID)
            }
        }
        Task {
            await ProductTelemetry.shared.record(leftOut ? .contextSourceExcluded : .contextSourceRestored)
        }
    }

    private func turnOff(_ grant: EvaConsentPolicy.Grant) {
        Task { @MainActor in
            guard let consent = account.consent else { return }
            do {
                _ = try await account.updateConsent(
                    grants: consent.grants.filter { $0 != grant }.sorted { $0.rawValue < $1.rawValue }
                )
                await account.refresh()
                await ProductTelemetry.shared.record(.contextConsentChanged, outcome: "disabled")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
