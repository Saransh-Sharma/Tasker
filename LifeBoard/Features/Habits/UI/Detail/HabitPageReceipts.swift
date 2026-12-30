import LifeBoardDomain
import SwiftUI

/// Habit detail's receipts, pinned above its bottom edge wherever the page is
/// scrolled, one at a time and newest first. Pause and Archive sit at the end
/// of a long page, so a receipt inside the page would be off screen.
struct HabitPageReceipts: ViewModifier {
    enum Kind: CaseIterable {
        case log, pause, archive
    }

    @Binding var log: HabitLogReceipt?
    let timeOff: HabitTimeOffModel
    @Binding var archive: SnackbarData?
    /// True for a pushed page, which the composer and dock float over.
    let clearsShell: Bool
    let undoLog: (HabitLogReceipt) async -> Bool

    @Environment(\.lifeBoardShellBottomClearance) private var shellClearance
    @State private var latest: Kind?

    func body(content: Content) -> some View {
        let receipts = live
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HabitReceiptInset(clearsShell: false) {
                    if let kind = Self.shown(live: receipts, latest: latest) { bar(kind) }
                }
                .lifeBoardMotion(.contentInsertion, value: receipts)
            }
            // Limit the scroll viewport itself. A clear inset alone lets the
            // floating composer cover a switch partway through the form.
            .padding(.bottom, clearsShell ? shellClearance : 0)
            .onChange(of: receipts) { old, new in
                latest = Self.newest(old: old, new: new) ?? latest
            }
    }

    private var live: [Kind: UUID] {
        var live: [Kind: UUID] = [:]
        live[.log] = log?.id
        live[.pause] = timeOff.receipt?.id
        live[.archive] = archive?.id
        return live
    }

    nonisolated static func shown(live: [Kind: UUID], latest: Kind?) -> Kind? {
        if let latest, live[latest] != nil { return latest }
        return Kind.allCases.first { live[$0] != nil }
    }

    nonisolated static func newest(old: [Kind: UUID], new: [Kind: UUID]) -> Kind? {
        Kind.allCases.first { new[$0] != nil && new[$0] != old[$0] }
    }

    @ViewBuilder
    private func bar(_ kind: Kind) -> some View {
        switch kind {
        case .log:
            if let log {
                HabitLogReceiptBar(receipt: log, undo: undoLog, onDismiss: { self.log = nil })
                    .padding(.horizontal, 16)
                    .id(log.id)
            }
        case .pause:
            HabitPauseReceiptBar(model: timeOff)
                .padding(.horizontal, 16)
                .id(timeOff.receipt?.id)
        case .archive:
            if let archive {
                ReceiptToast(data: archive, onDismiss: { self.archive = nil }).id(archive.id)
            }
        }
    }
}
