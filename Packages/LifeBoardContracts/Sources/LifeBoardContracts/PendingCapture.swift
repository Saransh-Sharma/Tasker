//
//  PendingCapture.swift
//  LifeBoard (Shared)
//
//  A task capture queued by an out-of-process surface (Control Center control,
//  interactive widget, or the Share Extension fallback path) into the App Group
//  container. The main app drains these on foreground via CaptureInboxDrain.
//

import Foundation

public struct PendingCapture: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let rawText: String
    public let createdAt: Date
    /// Origin label for analytics/debugging, e.g. "control", "widget", "share-extension".
    public let source: String
    /// Optional structured context retained by Share Extension captures.
    /// These fields are optional so every previously persisted queue decodes.
    public let sharedURL: URL?
    public let sourceTitle: String?
    /// Non-nil while an in-app capture is an interruption-recovery draft.
    public let provisionalAt: Date?
    /// Goes into the task's notes, never its title.
    public let notes: String?

    public init(
        id: UUID = UUID(),
        rawText: String,
        createdAt: Date = Date(),
        source: String,
        sharedURL: URL? = nil,
        sourceTitle: String? = nil,
        provisionalAt: Date? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.rawText = rawText
        self.createdAt = createdAt
        self.source = source
        self.sharedURL = sharedURL
        self.sourceTitle = sourceTitle
        self.provisionalAt = provisionalAt
        self.notes = notes
    }

    public var isProvisional: Bool { provisionalAt != nil }

    public func finalized() -> PendingCapture {
        PendingCapture(
            id: id,
            rawText: rawText,
            createdAt: createdAt,
            source: source,
            sharedURL: sharedURL,
            sourceTitle: sourceTitle,
            notes: notes
        )
    }
}

public extension PendingCapture {
    /// What becomes the task's title. Links queued before they had a place in
    /// the notes were written into `rawText`; they are left out here.
    var taskText: String {
        guard let sharedURL else { return rawText }
        let link = sharedURL.absoluteString
        let text = rawText
            .components(separatedBy: "\n")
            .filter { $0 != link }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? sharedURL.host() ?? link : text
    }

    var taskNotes: String? { notes ?? sharedURL?.absoluteString }

    /// Something saved from the share sheet, or nil when there is nothing in it.
    ///
    /// A link and the words shared with it go into the notes. Text without a
    /// link is the capture itself.
    static func shared(
        title: String, text: String?, url: URL?, sourceTitle: String?,
        id: UUID = UUID(), createdAt: Date = Date()
    ) -> PendingCapture? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let url else {
            let lines = [title, text == title ? "" : text].filter { $0.isEmpty == false }
            guard lines.isEmpty == false else { return nil }
            return PendingCapture(
                id: id, rawText: lines.joined(separator: "\n"), createdAt: createdAt,
                source: "share-extension", sourceTitle: sourceTitle
            )
        }
        let link = url.absoluteString
        let words = Self.removing(link, from: text)
        let notes = words.isEmpty || words == title
            ? link
            : (text.contains(link) ? text : "\(text)\n\(link)")
        return PendingCapture(
            id: id, rawText: title.isEmpty ? url.host() ?? link : title,
            createdAt: createdAt, source: "share-extension",
            sharedURL: url,
            sourceTitle: sourceTitle,
            notes: notes
        )
    }

    /// The title the share sheet starts with: the page's, else the first line
    /// shared with it, else where the link leads. Never the link itself.
    static func sharedTitle(sourceTitle: String?, text: String?, url: URL?) -> String {
        let firstLine = text?.split(whereSeparator: \.isNewline).first.map(String.init)
        let link = url?.absoluteString ?? ""
        let page = removing(link, from: sourceTitle ?? "")
        if page.isEmpty == false { return page }
        let line = removing(link, from: firstLine ?? "")
        if line.isEmpty == false, line.count <= 120 { return line }
        return url.map { $0.host() ?? $0.absoluteString } ?? ""
    }

    private static func removing(_ link: String, from text: String) -> String {
        let words = link.isEmpty ? text : text.replacingOccurrences(of: link, with: "")
        return words.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Atomic append/read/clear helpers over the App Group `PendingCaptureInbox.json` file.
/// Safe to call from extensions (no Core Data, just a small JSON file).
public enum PendingCaptureInbox {

    @discardableResult
    public static func append(_ capture: PendingCapture) -> Bool {
        // Extension delivery is at-least-once. A retry carrying the same stable
        // identifier must update the existing row rather than create two
        // independently fileable captures.
        upsert(capture)
    }

    /// Inserts or replaces a stable capture. Used by provisional drafts so a
    /// relaunch recovers one thought rather than a row for every keystroke.
    @discardableResult
    public static func upsert(_ capture: PendingCapture) -> Bool {
        upsert([capture])
    }

    /// Atomically restores or updates a set of captures. Undo uses one
    /// coordinated transaction so it can never restore only half of a merge.
    @discardableResult
    public static func upsert(_ captures: [PendingCapture]) -> Bool {
        guard let url = AppGroupConstants.pendingCaptureInboxURL else { return false }
        return upsert(captures, at: url)
    }

    @discardableResult
    // URL-taking overloads are the seam the tests drive against a temp file.
    // They were internal when this type was compiled into each target; across a
    // module boundary that hides them from LifeBoardTests.
    public static func upsert(_ captures: [PendingCapture], at url: URL) -> Bool {
        mutate(at: url) { queue in
            for capture in captures {
                if let index = queue.firstIndex(where: { $0.id == capture.id }) {
                    queue[index] = capture
                } else {
                    queue.append(capture)
                }
            }
        }
    }

    /// Removes the provisional marker without changing identity or chronology.
    @discardableResult
    public static func finalize(id: UUID) -> Bool {
        guard let url = AppGroupConstants.pendingCaptureInboxURL else { return false }
        return mutate(at: url) { queue in
            guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
            queue[index] = queue[index].finalized()
        }
    }

    public static func read() -> [PendingCapture] {
        guard let url = AppGroupConstants.pendingCaptureInboxURL else { return [] }
        return read(from: url)
    }

    public static func read(from url: URL) -> [PendingCapture] {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: [PendingCapture] = []
        coordinator.coordinate(
            readingItemAt: url,
            options: .withoutChanges,
            error: &coordinationError
        ) { coordinatedURL in
            guard let data = try? Data(contentsOf: coordinatedURL),
                  let queue = try? JSONDecoder().decode([PendingCapture].self, from: data) else {
                return
            }
            result = queue
        }
        return result
    }

    /// Removes the given captures (by id) from the file, preserving any that arrived since.
    @discardableResult
    public static func remove(ids: Set<UUID>) -> Bool {
        guard let url = AppGroupConstants.pendingCaptureInboxURL else { return false }
        return remove(ids: ids, at: url)
    }

    @discardableResult
    public static func remove(ids: Set<UUID>, at url: URL) -> Bool {
        mutate(at: url) { queue in
            queue.removeAll { ids.contains($0.id) }
        }
    }

    /// Where a filed capture is kept while its Undo is on offer, so Undo still
    /// has the words after the app is closed.
    public static var filedURL: URL? {
        AppGroupConstants.pendingCaptureInboxURL?
            .deletingLastPathComponent()
            .appendingPathComponent("FiledCaptures.json")
    }

    @discardableResult
    public static func clear() -> Bool {
        if let filedURL { try? FileManager.default.removeItem(at: filedURL) }
        guard let url = AppGroupConstants.pendingCaptureInboxURL else { return false }
        return mutate(at: url) { $0.removeAll() }
    }

    /// Coordinates the complete read-modify-write transaction across the app
    /// and extensions. Atomic Data writes alone do not prevent two processes
    /// from both reading the same old queue and losing one another's append.
    private static func mutate(
        at url: URL,
        _ mutation: (inout [PendingCapture]) -> Void
    ) -> Bool {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var didWrite = false
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { coordinatedURL in
            var queue: [PendingCapture]
            do {
                let data = try Data(contentsOf: coordinatedURL)
                queue = try JSONDecoder().decode([PendingCapture].self, from: data)
            } catch CocoaError.fileReadNoSuchFile {
                queue = []
            } catch {
                // Locked or corrupt is not an empty queue. Never overwrite the original.
                return
            }
            mutation(&queue)
            didWrite = write(queue, to: coordinatedURL)
        }
        return coordinationError == nil && didWrite
    }

    private static func write(_ queue: [PendingCapture], to url: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(queue) else { return false }
        do {
            #if os(iOS) || os(watchOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            return true
        } catch {
            return false
        }
    }
}
