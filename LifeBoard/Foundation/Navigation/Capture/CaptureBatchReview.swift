import Foundation
import Observation

/// One task in the list, read live as it is edited.
///
/// Each row is a composer of its own without a screen, so its chips, pickers and
/// ✕ behave exactly as they do under the field.
@MainActor
@Observable
final class CaptureBatchRow: Identifiable {
    let id = UUID()
    let composer = LifeThreadComposerCoordinator()

    init(_ text: String) {
        self.text = text
    }

    var text: String {
        get { composer.draftText }
        set {
            composer.draftText = newValue
            read()
        }
    }

    /// What will be saved, or nil for a row left blank.
    var entry: CaptureBatchEntry? {
        let raw = trimmedText
        guard raw.isEmpty == false, let parsed = composer.interpretation?.taskCapture else { return nil }
        return CaptureBatchEntry(rawText: raw, parsed: parsed)
    }

    private var trimmedText: String { composer.draftText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func read() {
        let raw = trimmedText
        guard raw.isEmpty == false else { return composer.dismissInterpretation() }
        let draft = LifeThreadCaptureDraft(
            kind: .task,
            text: raw,
            destination: composer.destination,
            seed: CaptureSeed(rawText: raw, parsedCapture: TaskCaptureParser.parse(raw))
        )
        composer.showInterpretation(for: draft.reading(composer.captureEdits))
    }
}

/// The tasks found in one text, before any of them is saved.
@MainActor
@Observable
final class CaptureBatchReview: Identifiable {
    let id = UUID()
    private(set) var rows: [CaptureBatchRow]

    init(_ texts: [String]) {
        rows = texts.map { CaptureBatchRow($0) }
    }

    var entries: [CaptureBatchEntry] { rows.compactMap { $0.entry } }

    func remove(_ row: CaptureBatchRow) {
        rows.removeAll { $0.id == row.id }
    }
}

struct CaptureBatchEntry: Equatable, Sendable {
    let rawText: String
    let parsed: ParsedCapture
}

extension CaptureBatchEntry {
    /// The task this row says, filled in the way a single capture is.
    ///
    /// A project or place that does not exist goes back into the title: those
    /// are the person’s words.
    @MainActor
    func request(
        projects: [Project],
        tagIDs: [String: UUID],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CreateTaskDefinitionRequest {
        let project = parsed.projectName.flatMap { name in
            projects.first { CaptureTokenCompletion.normalized($0.name) == CaptureTokenCompletion.normalized(name) }
        }
        let context = parsed.context.flatMap { AddTaskViewModel.taskContext(matching: $0) }
        var title = parsed.cleanTitle.isEmpty ? rawText : parsed.cleanTitle
        if let place = parsed.context, context == nil { title += " @\(place)" }
        if let name = parsed.projectName, project == nil { title += " +\(name)" }

        let length = parsed.duration ?? AddTaskViewModel.defaultEstimatedDuration
        var request = CreateTaskDefinitionRequest(
            title: title,
            projectID: project?.id ?? ProjectConstants.inboxProjectID,
            projectName: project?.name ?? ProjectConstants.inboxProjectName,
            lifeAreaID: project?.lifeAreaID,
            dueDate: parsed.deadline,
            tagIDs: parsed.tags.compactMap { tagIDs[$0.lowercased()] },
            context: context ?? .anywhere,
            alertReminderTime: parsed.reminderDate(now: now, calendar: calendar),
            estimatedDuration: length,
            repeatPattern: parsed.repeatPattern
        )
        if let priority = parsed.priority { request.priority = priority }
        if let planned = parsed.plannedDay, parsed.isAllDay == false {
            let start = calendar.dateInterval(of: .minute, for: planned)?.start ?? planned
            request.plannedDate = start
            request.scheduledStartAt = start
            request.scheduledEndAt = start.addingTimeInterval(length)
        } else if let day = parsed.plannedDay ?? parsed.firstRepeatDay(now: now, calendar: calendar) {
            request.plannedDate = calendar.startOfDay(for: day)
            request.isAllDay = true
        }
        return request
    }
}

enum CaptureBatchReceiptText {
    /// "Added 5 tasks · 3 tomorrow": the day most of them are planned for.
    static func message(
        for requests: [CreateTaskDefinitionRequest],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let count = requests.count
        let days = Dictionary(grouping: requests.compactMap(\.plannedDate)) { calendar.startOfDay(for: $0) }
        let busiest = days.max { left, right in
            left.value.count == right.value.count ? left.key > right.key : left.value.count < right.value.count
        }
        guard let busiest else {
            return count == 1 ? String(localized: "Added 1 task to Inbox") : String(localized: "Added \(count) tasks to Inbox")
        }
        let name = InterpretationChip.whenLabel(busiest.key, isAllDay: true, now: now, calendar: calendar)
        let isNear = [String(localized: "Today"), String(localized: "Tomorrow")].contains(name)
        let added = count == 1 ? String(localized: "Added 1 task") : String(localized: "Added \(count) tasks")
        return "\(added) · \(busiest.value.count) \(isNear ? name.lowercased() : name)"
    }
}

/// Saves a reviewed list: finds its projects, adds the tags it names, then adds
/// every task or none.
@MainActor
struct CaptureBatchSaver {
    let projects: any ProjectRepositoryProtocol
    let manageTags: ManageTagsUseCase
    let createTask: CreateTaskDefinitionUseCase

    func save(_ entries: [CaptureBatchEntry]) async throws -> (receipt: TaskBatchCreateReceipt, message: String) {
        let known: [Project] = try await withCheckedThrowingContinuation { continuation in
            projects.fetchAllProjects { continuation.resume(with: $0) }
        }
        let tagIDs = try await resolveTags(named: entries.flatMap(\.parsed.tags))
        let requests = entries.map { $0.request(projects: known, tagIDs: tagIDs) }
        let receipt = try await createTask.executeBatch(requests)
        return (receipt, CaptureBatchReceiptText.message(for: requests))
    }

    private func resolveTags(named names: [String]) async throws -> [String: UUID] {
        guard names.isEmpty == false else { return [:] }
        let known: [TagDefinition] = try await withCheckedThrowingContinuation { continuation in
            manageTags.list { continuation.resume(with: $0) }
        }
        var ids = Dictionary(known.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { first, _ in first })
        for name in names where ids[name.lowercased()] == nil {
            let tag: TagDefinition = try await withCheckedThrowingContinuation { continuation in
                manageTags.create(name: name, color: nil, icon: nil) { continuation.resume(with: $0) }
            }
            ids[name.lowercased()] = tag.id
        }
        return ids
    }
}
