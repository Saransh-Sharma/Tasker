import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Doses whose time has come, answered in place. Later ones are Medication's
/// "Next dose" fact.
struct TrackDueDosesSection: View {
    let store: TrackFoundationStore
    let due: [MedicationEventValue]

    var body: some View {
        if due.isEmpty == false {
            VStack(spacing: 16) {
                SectionHeader("Doses to confirm", symbol: "exclamationmark.circle")
                ForEach(due) { event in
                    let time = event.scheduledAt.formatted(date: .omitted, time: .shortened)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "pills.fill").foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                            VStack(alignment: .leading) {
                                Text(store.medicationName(id: event.medicationID)).font(.lifeboard(.headline))
                                Text("Due \(time)")
                                    .font(.lifeboard(.caption1)).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            }
                            Spacer()
                        }
                        // Full-size controls: a dose decision is not a place
                        // for sub-44pt targets.
                        AdaptiveStack(spacing: 8) {
                            Button("Taken") { Task { await store.resolveMedication(event: event, status: .taken) } }
                                .buttonStyle(.lifeBoardPrimaryCompact)
                                .frame(minHeight: 44)
                            Button("Skipped") { Task { await store.resolveMedication(event: event, status: .skipped) } }
                                .buttonStyle(.lifeBoardChip)
                                .frame(minHeight: 44)
                            Button("Snooze 15 min") { Task { await store.snoozeMedication(event: event) } }
                                .buttonStyle(.lifeBoardChip)
                                .frame(minHeight: 44)
                        }
                    }
                    .trackClayCard()
                    .accessibilityIdentifier("track.medication.\(event.id.uuidString)")
                }
            }
        }
    }
}

/// Routines for this part of the day, started from their own card.
struct TrackTodayRoutinesSection: View {
    let store: TrackFoundationStore

    var body: some View {
        if store.snapshot.dueRoutines.isEmpty == false {
            VStack(spacing: 16) {
                SectionHeader("Today’s routines", symbol: "sun.max")
                ForEach(store.snapshot.dueRoutines) { routine in
                    Button { Task { await store.startRoutine(routine) } } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(routine.title).font(.lifeboard(.headline))
                                Text(TrackSectionCopy.stepCount(routine.steps.count))
                                    .font(.lifeboard(.caption1))
                                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        .trackClayCard()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
