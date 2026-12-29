import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Doses due now, then one row per care module, Apple Health last.
struct TrackCareRowsSection: View {
    let store: TrackFoundationStore
    let healthStore: HealthConnectionStore
    let activeFast: FastingSessionValue?
    /// A fast can start from here, so a start that did not save says so here.
    let fastingError: String?
    let onOpen: (TrackTodayRow) -> Void

    @State private var showsConnection = false

    var body: some View {
        // Once a minute, so a dose turns due without a reload.
        ActiveVisibleTimeline(every: 60) { context in
            VStack(spacing: 16) {
                TrackDueDosesSection(
                    store: store,
                    due: TrackTodayRows.dueDoses(store.snapshot.unresolvedMedicationEvents, now: context.date)
                )
                moduleRows(at: context.date)
            }
        }
        .sheet(isPresented: $showsConnection) { HealthConnectionSheet(context: .init(.health, from: .track)) }
    }

    private func moduleRows(at now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            OpenRowGroup(rows(at: now)) { row in
                TrackCareRow(row: row) { open(row) }
            }
            if let fastingError {
                Text(fastingError)
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("track.today.care")
    }

    private func rows(at now: Date) -> [TrackTodayRow] {
        [
            TrackTodayRows.water(
                amount: store.snapshot.hydrationAmountMilliliters,
                target: store.snapshot.hydrationTargetMilliliters
            ),
            TrackTodayRows.medication(store: store, now: now),
            TrackTodayRows.routines(due: store.snapshot.dueRoutines, all: store.routines),
            TrackTodayRows.fasting(active: activeFast, now: now),
            TrackTodayRows.mood(checkIns: store.checkIns, now: now),
            TrackTodayRows.health(healthStore.presentation, now: now)
        ].compactMap { $0 }
    }

    private func open(_ row: TrackTodayRow) {
        if row.module == .health, case .action = row.value {
            Haptic.pick.play()
            showsConnection = true
        } else {
            onOpen(row)
        }
    }
}

private struct TrackCareRow: View {
    let row: TrackTodayRow
    let onOpen: () -> Void

    private var isAction: Bool {
        if case .action = row.value { return true }
        return false
    }

    var body: some View {
        OpenRow(
            title: row.title,
            accessibilityID: row.identifier,
            open: onOpen,
            leading: {
                Image(systemName: row.symbol)
                    .lifeboardFont(.headline)
                    .frame(minWidth: 24)
                    .foregroundStyle(Color(SemanticColorTokens.foundationFocusRing))
                    .accessibilityHidden(true)
            },
            trailing: {
                Text(row.value.text)
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .foregroundStyle(Color(isAction ? SemanticColorTokens.foundationSunInk : SemanticColorTokens.inkSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .privacySensitive(row.module == .mood)
                Image(systemName: "chevron.right")
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .accessibilityHidden(true)
            }
        )
    }
}
