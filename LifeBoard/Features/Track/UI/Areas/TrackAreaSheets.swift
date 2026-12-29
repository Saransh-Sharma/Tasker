import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// The areas that open over Track instead of on its stack.
struct TrackAreaSheets: ViewModifier {
    let store: TrackFoundationStore
    @Binding var showsMoodCheckIns: Bool
    @Binding var showsInstalledPacks: Bool

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showsMoodCheckIns) { TrackMoodCheckInsSheet(store: store) }
            .sheet(isPresented: $showsInstalledPacks) { TrackInstalledPacksSheet(store: store) }
    }
}

/// Starter packs already added, each removable, and the way to add more.
struct TrackInstalledPacksSheet: View {
    let store: TrackFoundationStore
    @Environment(\.dismiss) private var dismiss
    @State private var showsBrowser = false

    var body: some View {
        PresentationScaffold(mode: .utility, readableWidth: 520) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(store.starterPackInstallations.filter { $0.removedAt == nil }) { installation in
                            HStack(spacing: 12) {
                                Text(TrackSectionCopy.starterPackTitle(installation.pack))
                                    .lifeboardFont(.headline)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Button("Remove", role: .destructive) {
                                    Task { await store.removeStarterPack(installation) }
                                }
                                .lifeboardFont(.buttonSmall)
                                .minimumHitTarget()
                            }
                        }
                        Button("Browse packs") { showsBrowser = true }
                            .buttonStyle(.lifeBoardPrimary)
                            .accessibilityIdentifier("track.starterPacks.browse")
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    UndoReceiptBar(receipts: .track, identifier: "track.starterPacks.receipt")
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
                .navigationTitle("Starter packs")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showsBrowser) {
            StarterPackBrowser(store: store)
        }
    }
}
