import LifeBoardContracts
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Review text and links locally. The Inbox receives one atomic batch, only
/// after Save. No attachment data or file-system paths leave this extension.
@MainActor
final class ShareViewController: UIViewController {
    private let model = ShareCaptureModel()
    private var didBeginLoading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        model.onFinish = { [weak self] saved in
            guard let self else { return }
            if saved {
                self.extensionContext?.completeRequest(returningItems: nil)
            } else {
                self.extensionContext?.cancelRequest(
                    withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
                )
            }
        }
        let host = UIHostingController(rootView: ShareCaptureView(model: model))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard didBeginLoading == false else { return }
        didBeginLoading = true
        Task { await loadSharedItems() }
    }

    private func loadSharedItems() async {
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        var rows: [SharedCaptureDraft] = []
        var unsupported: Set<ShareUnsupportedKind> = []
        for item in items {
            let source = item.attributedTitle?.string
            let start = rows.count
            for provider in item.attachments ?? [] {
                guard model.phase == .loading else { return }
                if let kind = ShareUnsupportedKind(provider: provider) { unsupported.insert(kind) }
                var url: URL?
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let value = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier),
                   let loaded = Self.url(from: value) {
                    if loaded.isFileURL { unsupported.insert(.file); continue }
                    url = loaded
                }
                var text = ""
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let value = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
                    text = Self.text(from: value)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                guard !text.isEmpty || url != nil else {
                    if ShareUnsupportedKind(provider: provider) == nil { unsupported.insert(.file) }
                    continue
                }
                rows.append(SharedCaptureDraft(text: text, url: url, sourceTitle: source))
            }
            if rows.count == start, let text = item.attributedContentText?.string,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                rows.append(SharedCaptureDraft(text: text, url: nil, sourceTitle: source))
            }
        }
        model.prepare(rows: rows, unsupported: unsupported)
    }

    nonisolated private static func url(from item: NSSecureCoding?) -> URL? {
        item as? URL ?? (item as? NSURL).map { $0 as URL }
    }

    nonisolated private static func text(from item: NSSecureCoding?) -> String? {
        item as? String ?? (item as? NSAttributedString)?.string
    }
}

/// Attachments the Inbox can't keep yet. Named so the sheet can say which.
enum ShareUnsupportedKind: Hashable {
    case image, video, audio, file

    init?(provider: NSItemProvider) {
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            self = .image
        } else if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            self = .video
        } else if provider.hasItemConformingToTypeIdentifier(UTType.audio.identifier) {
            self = .audio
        } else if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier)
                    || provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            self = .file
        } else {
            return nil
        }
    }

    var pluralNoun: String {
        switch self {
        case .image: "Images"
        case .video: "Videos"
        case .audio: "Audio"
        case .file: "Files"
        }
    }
}

struct SharedCaptureDraft: Identifiable {
    let id = UUID()
    let createdAt = Date()
    let sourceTitle: String?
    let url: URL?
    var text: String
    var note: String?

    init(text: String, url: URL?, sourceTitle: String?) {
        self.sourceTitle = sourceTitle
        self.url = url
        if let url {
            let title = PendingCapture.sharedTitle(sourceTitle: sourceTitle, text: text, url: url)
            self.text = title
            let words = text.replacingOccurrences(of: url.absoluteString, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            note = words.isEmpty || words == title ? nil : words
        } else {
            self.text = text
        }
    }

    var capture: PendingCapture? {
        PendingCapture.shared(title: text, text: note, url: url, sourceTitle: sourceTitle, id: id, createdAt: createdAt)
    }
}

@MainActor
final class ShareCaptureModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case ready
        case nothingToSave
        case saving
        case saved
        case failed
    }

    @Published var phase: Phase = .loading
    @Published var rows: [SharedCaptureDraft] = []
    @Published private(set) var unsupported: Set<ShareUnsupportedKind> = []
    @Published var acceptsTextOnly = false
    var onFinish: ((Bool) -> Void)?

    var canSave: Bool {
        (phase == .ready || phase == .failed) && (unsupported.isEmpty || acceptsTextOnly) &&
            !rows.isEmpty && rows.allSatisfy { $0.capture != nil }
    }

    var unsupportedNote: String? {
        guard !unsupported.isEmpty else { return nil }
        let nouns = [ShareUnsupportedKind.image, .video, .audio, .file]
            .filter(unsupported.contains)
            .map(\.pluralNoun)
        return ListFormatter.localizedString(byJoining: nouns) + " won’t be included."
    }

    func prepare(rows: [SharedCaptureDraft], unsupported: Set<ShareUnsupportedKind>) {
        guard phase == .loading else { return }
        self.rows = rows
        self.unsupported = unsupported
        phase = rows.isEmpty ? .nothingToSave : .ready
    }

    func save() {
        guard canSave else { return }
        let captures = rows.compactMap(\.capture)
        phase = .saving
        guard PendingCaptureInbox.upsert(captures) else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            phase = .failed
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        phase = .saved
        Task { @MainActor [weak self] in
            // Long enough to read "Saved to Inbox", short enough not to wait on.
            try? await Task.sleep(for: .milliseconds(900))
            self?.onFinish?(true)
        }
    }

    func cancel() {
        guard phase != .saving, phase != .saved else { return }
        rows.removeAll()
        phase = .nothingToSave
        onFinish?(false)
    }
}

struct ShareCaptureView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ObservedObject var model: ShareCaptureModel

    var body: some View {
        NavigationStack {
            content
                .scrollContentBackground(.hidden)
                .background {
                    Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                    if !reduceTransparency && contrast == .standard {
                        LinearGradient(colors: [.clear, Color.teal.opacity(0.10)], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea()
                        RadialGradient(colors: [Color.orange.opacity(0.16), .clear],
                                       center: UnitPoint(x: 0.72, y: 0.10), startRadius: 0, endRadius: 240)
                            .ignoresSafeArea()
                    }
                }
                .navigationTitle("Review")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if model.phase != .saved {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(model.phase == .nothingToSave ? "Close" : "Cancel") { model.cancel() }
                        }
                    }
                    if model.phase == .ready || model.phase == .failed || model.phase == .saving {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save to Inbox") { model.save() }
                                .disabled(!model.canSave)
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Loading…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .saved:
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Saved to Inbox")
                    .font(.headline)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        case .nothingToSave:
            ContentUnavailableView {
                Label("Nothing to save", systemImage: "tray")
            } description: {
                Text(model.unsupportedNote ?? "Only text and links can be saved.")
            }
        case .ready, .saving, .failed:
            Form {
                Section("Inbox") {
                    ForEach($model.rows) { $row in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Shared text", text: $row.text, axis: .vertical)
                                .lineLimit(1...10)
                                .privacySensitive()
                                .accessibilityLabel("Shared text")
                            if let url = row.url {
                                Label(url.absoluteString, systemImage: "link")
                                    .font(.subheadline)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                                if row.note != nil {
                                    TextField("Note", text: Binding(
                                        get: { row.note ?? "" }, set: { row.note = $0 }
                                    ), axis: .vertical)
                                        .privacySensitive()
                                }
                            }
                        }
                    }
                }
                if let note = model.unsupportedNote {
                    Section {
                        Label(note, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Toggle(model.rows.contains { $0.url != nil } ? "Use text and links only" : "Use text only",
                               isOn: $model.acceptsTextOnly)
                    }
                }
                if model.phase == .failed {
                    Section {
                        Label("Couldn’t save to your Inbox. Try again.", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }
}
