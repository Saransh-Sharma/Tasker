import LifeBoardDomain
import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// A saved check-in opened for changes. Each tap saves.
struct MoodEdit {
    let checkIn: MoodEnergyCheckInValue
    let save: (MoodEnergyCheckInValue) async -> Bool
    let delete: () -> Void
}

/// A choice stays local until the person reviews and saves it.
struct MoodSheet: View {
    let store: MoodStore
    var edit: MoodEdit?
    /// Set where the screen behind shows the receipt.
    var closesAfterLog = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PresentationScaffold(mode: .utility, readableWidth: 520) {
            NavigationStack {
                Group {
                    if let edit {
                        MoodEditContent(edit: edit)
                    } else {
                        MoodSheetContent(store: store) { if closesAfterLog { dismiss() } }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("track.mood.close")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The picker for a screen that keeps no mood store, such as Home. It says
/// what today's mood is after each save, energy and Undo.
struct MoodLogSheet: View {
    @State private var store: MoodStore
    let onChange: (MoodEnergyCheckInValue?) -> Void

    init(repository: any PhaseIIRepository, onChange: @escaping (MoodEnergyCheckInValue?) -> Void) {
        _store = State(initialValue: MoodStore(repository: repository))
        self.onChange = onChange
    }

    var body: some View {
        MoodSheet(store: store)
            .task { await store.load() }
            .onChange(of: store.checkIns) { _, checkIns in
                onChange(checkIns.first { Calendar.current.isDateInToday($0.createdAt) })
            }
    }
}

/// The picker without its chrome, for a host that brings its own Close.
struct MoodSheetContent: View {
    let store: MoodStore
    var onLogged: () -> Void = {}

    var body: some View {
        ScrollView {
            JournalMoodFaces(isSaving: store.isSaving) { mood in
                Task { if await store.log(mood) { onLogged() } }
            }
            .padding(20)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("track.mood.composer")
        }
        .navigationTitle("Mood")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            MoodReceiptBar(store: store)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .modifier(MoodProblemAlert(store: store))
    }
}

/// "Tired · 9:12 PM · Add energy". Add energy turns the bar into five levels.
struct MoodReceiptBar: View {
    let store: MoodStore

    var body: some View {
        Group {
            if store.isAddingEnergy {
                if let id = store.receipt?.id { energy(id) }
            } else if let receipt = store.receipt {
                ReceiptBar(
                    receipt.presentation,
                    undo: { Task { await store.undo(checkInID: receipt.checkIn.id) } },
                    destination: receipt.checkIn.energy == nil ? addEnergy : nil,
                    onDismiss: {
                        // The bar also closes itself after Add energy.
                        if !store.isAddingEnergy, store.receipt?.id == receipt.id { store.clearReceipt() }
                    }
                )
                .id(receipt.id)
                .privacySensitive()
                .accessibilityIdentifier("track.mood.receipt")
            }
        }
        .lifeBoardMotion(.contentInsertion, value: store.isAddingEnergy)
    }

    private var addEnergy: ReceiptBar.Destination {
        .init(title: String(localized: "Add energy")) { store.isAddingEnergy = true }
    }

    private func energy(_ receiptID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Energy").lifeboardFont(.bodyStrong)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { store.isAddingEnergy = false } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            LevelChips(
                selected: nil,
                identifierPrefix: "track.mood.energy",
                spoken: { String(localized: "Energy \($0) of 5") },
                onPick: { level in
                    guard let selection = store.selectEnergy(level, receiptID: receiptID) else { return }
                    Task { await store.saveEnergy(selection) }
                }
            )
            .disabled(store.isSaving)
        }
        .padding(12)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
    }
}

/// Says what did not save, wherever the receipt or the picker is.
struct MoodProblemAlert: ViewModifier {
    let store: MoodStore

    func body(content: Content) -> some View {
        content.alert("Couldn’t update mood", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if $0 == false { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

private struct MoodEditContent: View {
    let edit: MoodEdit
    @State private var isSaving = false
    @State private var showsFailure = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(MoodStore.fact(edit.checkIn))
                    .font(.title3.weight(.semibold))
                    .privacySensitive()
                JournalMoodFaces(isSaving: isSaving) { mood in save { $0.mood = mood } }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Energy").lifeboardFont(.bodyStrong)
                        .accessibilityAddTraits(.isHeader)
                    LevelChips(
                        selected: edit.checkIn.energy,
                        identifierPrefix: "track.mood.energy",
                        spoken: { String(localized: "Energy \($0) of 5") },
                        // The chosen level again takes the energy off.
                        onPick: { level in save { $0.energy = $0.energy == level ? nil : level } }
                    )
                    .disabled(isSaving)
                }
                if showsFailure {
                    Text("Couldn’t save check-in. Try again.")
                        .lifeboardFont(.support)
                        .foregroundStyle(Color.lifeboard(.statusDanger))
                }
                Button("Delete check-in", role: .destructive) {
                    edit.delete()
                    dismiss()
                }
                .lifeboardFont(.buttonSmall)
                .foregroundStyle(Color.lifeboard(.statusDanger))
                .minimumHitTarget()
                .accessibilityIdentifier("track.mood.delete")
            }
            .padding(20)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("track.mood.composer")
        }
        .navigationTitle("Edit check-in")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save(_ change: (inout MoodEnergyCheckInValue) -> Void) {
        guard isSaving == false else { return }
        var value = edit.checkIn
        change(&value)
        guard value != edit.checkIn else {
            dismiss()
            return
        }
        isSaving = true
        showsFailure = false
        Task {
            if await edit.save(value) {
                Haptic.commit.play()
                dismiss()
            } else {
                Haptic.fail.play()
                showsFailure = true
            }
            isSaving = false
        }
    }
}
