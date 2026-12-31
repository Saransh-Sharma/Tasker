import LifeBoardContracts
import LifeBoardDomain
import LifeBoardPersistence
import LifeBoardTokens
import LifeBoardUI
import SwiftUI
@preconcurrency import UIKit
import Vision
@preconcurrency import VisionKit

public struct ScannedDraft: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let pageCount: Int
    public var text: String
    public let unreadablePages: [Int]

    public init(id: UUID = UUID(), pageCount: Int, text: String, unreadablePages: [Int] = []) {
        self.unreadablePages = unreadablePages
        self.id = id
        self.pageCount = pageCount
        self.text = text
    }
}

public enum DocumentScanError: LocalizedError, Sendable {
    case unavailable
    case noReadableText
    case recognitionFailed

    public var errorDescription: String? {
        switch self {
        case .unavailable:
            String(localized: "Scanning isn’t available on this device.")
        case .noReadableText:
            String(localized: "Couldn’t find text. Try again in better light.")
        case .recognitionFailed:
            String(localized: "Couldn’t read that scan.")
        }
    }
}

public struct DocumentScannerView: UIViewControllerRepresentable {
    public typealias UIViewControllerType = VNDocumentCameraViewController

    private let completion: @MainActor (Result<ScannedDraft, Error>) -> Void
    private let cancellation: @MainActor () -> Void

    public init(
        completion: @escaping @MainActor (Result<ScannedDraft, Error>) -> Void,
        cancellation: @escaping @MainActor () -> Void
    ) {
        self.completion = completion
        self.cancellation = cancellation
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(completion: completion, cancellation: cancellation)
    }

    public func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    public func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    @MainActor
    public final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        private let completion: @MainActor (Result<ScannedDraft, Error>) -> Void
        private let cancellation: @MainActor () -> Void

        init(
            completion: @escaping @MainActor (Result<ScannedDraft, Error>) -> Void,
            cancellation: @escaping @MainActor () -> Void
        ) {
            self.completion = completion
            self.cancellation = cancellation
        }

        public func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            cancellation()
        }

        public func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: Error
        ) {
            completion(.failure(error))
        }

        public func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            let pages = (0..<scan.pageCount).map { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.92) }
            let pageCount = scan.pageCount
            Task {
                do {
                    let (text, skipped) = try await Self.recognize(pages)
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard trimmed.isEmpty == false else {
                        completion(.failure(DocumentScanError.noReadableText))
                        return
                    }
                    completion(.success(.init(pageCount: pageCount, text: trimmed, unreadablePages: skipped)))
                } catch {
                    completion(.failure(error))
                }
            }
        }

        private nonisolated static func recognize(_ pages: [Data?]) async throws -> (String, [Int]) {
            try await Task.detached(priority: .userInitiated) {
                var pageTexts: [String] = []
                var skipped: [Int] = []
                for (index, page) in pages.enumerated() {
                    try Task.checkCancellation()
                    guard let page, let image = UIImage(data: page)?.cgImage else {
                        skipped.append(index + 1)
                        continue
                    }
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = true
                    do {
                        try VNImageRequestHandler(cgImage: image).perform([request])
                    } catch {
                        skipped.append(index + 1)
                        continue
                    }
                    let text = (request.results ?? [])
                        .compactMap { $0.topCandidates(1).first?.string }
                        .joined(separator: "\n")
                    if text.isEmpty { skipped.append(index + 1) }
                    else { pageTexts.append(text) }
                }
                guard pageTexts.isEmpty == false else { throw DocumentScanError.noReadableText }
                return (pageTexts.joined(separator: "\n\n"), skipped)
            }.value
        }
    }
}

public struct ScanReviewView: View {
    private let pageCount: Int
    private let onUse: (String) -> Void
    private let onCancel: () -> Void
    private let unreadablePages: [Int]
    private let onSave: ((String) -> Bool)?
    @State private var saveFailed = false
    @State private var saved = false
    @State private var text: String

    public init(
        draft: ScannedDraft,
        onSave: ((String) -> Bool)? = nil,
        onUse: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        pageCount = draft.pageCount
        unreadablePages = draft.unreadablePages
        self.onSave = onSave
        _text = State(initialValue: draft.text)
        self.onUse = onUse
        self.onCancel = onCancel
    }

    public var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                if !unreadablePages.isEmpty {
                    Label("Unreadable pages · \(unreadablePages.map(String.init).joined(separator: ", "))",
                          systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }
                if saveFailed {
                    Label("Couldn’t save. Your text is still here.", systemImage: "exclamationmark.triangle")
                }
                TextEditor(text: $text)
                    .font(.body)
                    .keyboardBar()
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(Color(SemanticColorTokens.foundationSurfaceSolid), in: RoundedRectangle(cornerRadius: Radius.card))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.card)
                            .stroke(Color(SemanticColorTokens.foundationHairline), lineWidth: 1)
                    }
                    .accessibilityLabel("Scanned text")
                if onSave != nil {
                    Button("Use in composer") { onUse(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                        .disabled(saved || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text(pageCount == 1 ? "1 page · read on this device" : "\(pageCount) pages · read on this device")
                    .font(.caption)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
            }
            .padding(20)
            .background(Color(SemanticColorTokens.foundationCanvas).ignoresSafeArea())
            .navigationTitle("Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(onSave == nil ? "Use text" : "Save to Inbox") {
                        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let onSave {
                            saved = onSave(words)
                            saveFailed = !saved
                        } else {
                            onUse(words)
                        }
                    }
                    .disabled(saved || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

public enum BarcodeScanError: LocalizedError, Sendable {
    case unavailable
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "Barcode scanning isn’t available on this device.")
        case .cancelled: String(localized: "Scan cancelled.")
        }
    }
}

#if targetEnvironment(macCatalyst)
/// Live barcode scanning is an iPhone/iPad camera feature; Catalyst callers
/// receive the same typed unavailability they already handle for devices
/// without DataScanner support.
public struct BarcodeScannerView: View {
    private let completion: @MainActor (Result<String, Error>) -> Void

    public init(completion: @escaping @MainActor (Result<String, Error>) -> Void) {
        self.completion = completion
    }

    public var body: some View {
        Color.clear.task { completion(.failure(BarcodeScanError.unavailable)) }
    }
}
#else
@available(iOS 16.0, *)
public struct BarcodeScannerView: UIViewControllerRepresentable {
    private let completion: @MainActor (Result<String, Error>) -> Void

    public init(completion: @escaping @MainActor (Result<String, Error>) -> Void) {
        self.completion = completion
    }

    public func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    public func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        return controller
    }

    public func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        guard !controller.isScanning else { return }
        do { try controller.startScanning() }
        catch { completion(.failure(BarcodeScanError.unavailable)) }
    }

    public static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    @MainActor
    public final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let completion: @MainActor (Result<String, Error>) -> Void
        private var didComplete = false

        init(completion: @escaping @MainActor (Result<String, Error>) -> Void) {
            self.completion = completion
        }

        public func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            guard !didComplete else { return }
            for item in addedItems {
                guard case .barcode(let barcode) = item,
                      let payload = barcode.payloadStringValue?.filter(\.isNumber),
                      !payload.isEmpty else { continue }
                didComplete = true
                dataScanner.stopScanning()
                completion(.success(payload))
                return
            }
        }
    }
}
#endif

/// Availability check callers can use without touching DataScanner symbols,
/// which do not exist on Mac Catalyst.
public enum BarcodeScannerCapability {
    @MainActor
    public static var isAvailable: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
        #endif
    }
}
