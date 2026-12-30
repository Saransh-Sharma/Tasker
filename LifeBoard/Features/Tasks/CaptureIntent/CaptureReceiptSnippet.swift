import AppIntents
import LifeBoardTokens
import SwiftUI

/// The card the system shows after Add Task. It is drawn again after Undo, so
/// it reads what is still saved instead of remembering.
@available(iOS 26.0, *)
struct CaptureReceiptSnippetIntent: SnippetIntent {
    static let title: LocalizedStringResource = "Added Task"
    static let description = IntentDescription("Shows the task you just added, with Undo.")
    static let isDiscoverable = false

    @Parameter(title: "Capture")
    var captureID: String

    @Parameter(title: "Receipt")
    var message: String

    init() {}

    init(_ receipt: IntentCaptureReceipt) {
        captureID = receipt.id.rawValue
        message = receipt.message
    }

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        var isSaved = false
        if let id = IntentCaptureID(rawValue: captureID) {
            isSaved = await IntentCapture.whenReady().isStillSaved(id)
        }
        return .result(view: CaptureReceiptSnippet(message: message, captureID: captureID, isSaved: isSaved))
    }
}

/// Undo on that card. It is handed the id of one capture and removes only that.
@available(iOS 26.0, *)
struct UndoCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Undo Add Task"
    static let description = IntentDescription("Removes the task you just added.")
    static let openAppWhenRun = false
    static let isDiscoverable = false

    @Parameter(title: "Capture")
    var captureID: String

    init() {}

    init(captureID: String) {
        self.captureID = captureID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let id = IntentCaptureID(rawValue: captureID) else { throw ShortcutRuntimeError.unavailable }
        try await IntentCapture.whenReady().undo(id)
        SystemSurfaceRefresher.requestRefreshSoon()
        return .result()
    }
}

@available(iOS 26.0, *)
private struct CaptureReceiptSnippet: View {
    let message: String
    let captureID: String
    let isSaved: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(isSaved ? message : String(localized: "Removed"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .frame(maxWidth: .infinity, alignment: .leading)
            if isSaved {
                Button(intent: UndoCaptureIntent(captureID: captureID)) {
                    Text("Undo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("capture.intent.undo")
            }
        }
        .padding(16)
    }
}
