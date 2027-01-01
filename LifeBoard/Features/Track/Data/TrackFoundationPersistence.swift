import CoreData
import CryptoKit
import Foundation

/// Protected, local-only recovery log for in-place Track and care corrections. The corrected
/// source values remain in their existing Core Data stores; this file contains only the before /
/// after snapshots needed for honest undo and normalized-event provenance.
public actor LocalTrackCorrectionReceiptRepository: TrackCorrectionReceiptRepository {
    private struct Envelope: Codable {
        var schemaVersion = 1
        var receipts: [TrackCorrectionReceipt]
    }

    public static let shared = LocalTrackCorrectionReceiptRepository()

    private let directoryURL: URL
    private let fileURL: URL
    private let fileManager: FileManager

    public init(rootURL: URL? = nil, fileManager: FileManager = .default) {
        let base = rootURL
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        directoryURL = base.appendingPathComponent("LifeBoard/TrackRecovery", isDirectory: true)
        fileURL = directoryURL.appendingPathComponent("CorrectionReceipts.v1.json", isDirectory: false)
        self.fileManager = fileManager
    }

    public func fetchTrackCorrectionReceipts() async throws -> [TrackCorrectionReceipt] {
        try Task.checkCancellation()
        return try load().sorted { lhs, rhs in
            lhs.appliedAt == rhs.appliedAt ? lhs.id.uuidString < rhs.id.uuidString : lhs.appliedAt > rhs.appliedAt
        }
    }

    public func saveTrackCorrectionReceipt(_ receipt: TrackCorrectionReceipt) async throws {
        try Task.checkCancellation()
        var receipts = try load()
        receipts.removeAll { $0.id == receipt.id }
        receipts.append(receipt)
        try persist(receipts)
    }

    private func load() throws -> [TrackCorrectionReceipt] {
        guard fileManager.fileExists(atPath: fileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let envelope = try decoder.decode(Envelope.self, from: data)
            guard envelope.schemaVersion == 1 else { throw TrackCorrectionReceiptFailure.unsupportedSchema }
            return envelope.receipts
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let quarantine = directoryURL.appendingPathComponent(
                "CorrectionReceipts.corrupt-\(Int(Date().timeIntervalSince1970)).json",
                isDirectory: false
            )
            try? fileManager.moveItem(at: fileURL, to: quarantine)
            return []
        }
    }

    private func persist(_ receipts: [TrackCorrectionReceipt]) throws {
        do {
            try fileManager.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(Envelope(receipts: receipts))
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            try fileManager.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: fileURL.path
            )
        } catch {
            throw TrackCorrectionReceiptFailure.unableToPersist
        }
    }
}

public enum TrackCorrectionReceiptFailure: LocalizedError, Equatable {
    case mismatchedPayload
    case staleReceipt
    case unsupportedSchema
    case unableToPersist

    public var errorDescription: String? {
        switch self {
        case .mismatchedPayload: String(localized: "Couldn’t save correction.")
        case .staleReceipt: String(localized: "Undo the newest change first.")
        case .unsupportedSchema: String(localized: "Couldn’t read correction history.")
        case .unableToPersist: String(localized: "Couldn’t save correction.")
        }
    }
}

public extension TrackCorrectionReceipt {
    static func deterministic(
        previous: TrackCorrectionPayload,
        corrected: TrackCorrectionPayload,
        appliedAt: Date = Date()
    ) throws -> TrackCorrectionReceipt {
        guard previous.sourceID == corrected.sourceID, previous.domain == corrected.domain else {
            throw TrackCorrectionReceiptFailure.mismatchedPayload
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(corrected)
        let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let seed = "\(previous.domain.rawValue)|\(previous.sourceID.uuidString)|\(String(format: "%.6f", appliedAt.timeIntervalSinceReferenceDate))|\(digest)"
        return TrackCorrectionReceipt(
            id: deterministicUUID(seed: seed),
            previous: previous,
            corrected: corrected,
            appliedAt: appliedAt
        )
    }

    private static func deterministicUUID(seed: String) -> UUID {
        let digest = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        return UUID(uuid: (
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], (digest[6] & 0x0F) | 0x50, digest[7],
            (digest[8] & 0x3F) | 0x80, digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]
        ))
    }
}

/// A goal owns only dates and amounts from retired links. No tracker labels, notes,
/// permissions or relationships are copied. The record uses the same goal-owned
/// entry store as typed progress and is deleted together with the goal.
struct GoalTrackerHistory: Codable, Sendable {
    struct Contribution: Codable, Equatable, Sendable {
        let date: Date
        var amount: Double
    }

    let from: Date
    let prior: [Contribution]

    private static func entry(for link: GoalLink, in context: NSManagedObjectContext) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: "TrackerEntry")
        request.predicate = NSPredicate(format: "id == %@ AND trackerID == %@ AND note == %@",
                                        link.id as CVarArg, link.goalID as CVarArg, GoalManualProgress.entryMark)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    static func isHistory(_ row: NSManagedObject) -> Bool {
        row.value(forKey: "note") as? String == GoalManualProgress.entryMark
            && row.value(forKey: "numericValue") == nil && row.value(forKey: "valueData") != nil
    }

    static func contributions(for link: GoalLink, through date: Date, startingAt start: Date? = nil,
                              in context: NSManagedObjectContext) throws -> [Contribution] {
        let data = start == nil ? try entry(for: link, in: context)?.value(forKey: "valueData") as? Data : nil
        let history = try data.map { try JSONDecoder().decode(Self.self, from: $0) }
        var result = history?.prior.filter { $0.date <= date } ?? []
        if let from = history?.from, date < from { return result }
        let request = NSFetchRequest<NSManagedObject>(entityName: "TrackerEntry")
        request.predicate = NSPredicate(format: "trackerID == %@ AND timestamp >= %@ AND timestamp <= %@",
                                        link.sourceID as CVarArg, (start ?? history?.from ?? .distantPast) as NSDate, date as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: true)]
        for row in try context.fetch(request) where !isHistory(row) {
            guard let timestamp = row.value(forKey: "timestamp") as? Date else { continue }
            let amount = (row.value(forKey: "numericValue") as? NSNumber)?.doubleValue
                ?? ((row.value(forKey: "booleanValue") as? NSNumber)?.boolValue == true ? 1.0 : 0.0)
            result.append(.init(date: timestamp, amount: amount))
        }
        return result
    }

    func save(for link: GoalLink, in context: NSManagedObjectContext) throws {
        let row = try Self.entry(for: link, in: context)
            ?? NSEntityDescription.insertNewObject(forEntityName: "TrackerEntry", into: context)
        row.setValue(link.id, forKey: "id")
        row.setValue(link.goalID, forKey: "trackerID")
        row.setValue(GoalManualProgress.entryMark, forKey: "note")
        row.setValue(from, forKey: "timestamp")
        row.setValue(try JSONEncoder().encode(self), forKey: "valueData")
        row.setValue(Date(), forKey: "createdAt")
    }

    static func retainProgress(beforeDeleting trackerID: UUID, in context: NSManagedObjectContext) throws {
        guard context.persistentStoreCoordinator?.managedObjectModel.entitiesByName["GoalLink"] != nil else { return }
        let request = NSFetchRequest<NSManagedObject>(entityName: "GoalLink")
        request.predicate = NSPredicate(format: "sourceTypeRaw == %@ AND sourceID == %@",
                                        GoalLinkSource.trackerMeasure.rawValue, trackerID as CVarArg)
        let now = Date()
        for row in try context.fetch(request) {
            guard let link = CoreDataTrackFoundationRepository.goalLink(row),
                  !GoalManualProgress.isManual(link) else { continue }
            let prior = try contributions(for: link, through: now, in: context)
            if !prior.isEmpty { try Self(from: now, prior: prior).save(for: link, in: context) }
        }
    }
}

struct GoalTrackerRepair: Sendable, Equatable {
    let link: GoalLink
    let replacement: TypedSourcePickerItem
    let effective: Date
    let goal: GoalDefinition
    let previous: Double?
    let scale: Double
    let projected: Double?
    fileprivate let prior: [GoalTrackerHistory.Contribution]

    var converted: GoalDefinition {
        var result = goal
        result.targetValue = goal.targetValue.map { $0 * scale }
        result.baselineValue = goal.baselineValue.map { $0 * scale }
        result.unitLabel = replacement.subtitle ?? goal.unitLabel
        return result
    }

    static func multiplier(from oldUnit: String?, to newUnit: String?) -> Double? {
        func name(_ value: String?) -> String {
            (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let old = name(oldUnit)
        let new = name(newUnit)
        if old == new || old.isEmpty { return 1 }
        func metres(_ unit: String) -> Double? {
            switch unit {
            case "km", "kilometer", "kilometers", "kilometre", "kilometres": return 1_000
            case "m", "meter", "meters", "metre", "metres": return 1
            case "mi", "mile", "miles": return 1_609.344
            case "ft", "foot", "feet": return 0.3048
            default: return nil
            }
        }
        guard let source = metres(old), let destination = metres(new) else { return nil }
        return source / destination
    }
}

public final class CoreDataGoalSampleRepository: GoalSampleRepository, @unchecked Sendable {
    private let container: NSPersistentContainer

    public init(container: NSPersistentContainer) { self.container = container }

    public func samples(for links: [GoalLink], asOf date: Date) async throws -> [GoalProgressSample] {
        let context = container.newBackgroundContext()
        context.mergePolicy = NSMergePolicy(merge: .mergeByPropertyStoreTrumpMergePolicyType)
        return try await context.perform {
            try links.compactMap { try Self.sample(for: $0, asOf: date, in: context) }
        }
    }

    fileprivate static func sample(for link: GoalLink, asOf date: Date, in context: NSManagedObjectContext) throws -> GoalProgressSample? {
        switch link.source {
        case .task:
            let request = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
            request.fetchLimit = 1
            request.predicate = NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(format: "id == %@", link.sourceID as CVarArg),
                NSPredicate(format: "taskID == %@", link.sourceID as CVarArg)
            ])
            guard let value = try context.fetch(request).first else { return nil }
            let complete = (value.value(forKey: "isComplete") as? NSNumber)?.boolValue ?? false
            return .init(linkID: link.id, value: complete ? 1 : 0, isComplete: complete, measuredAt: value.value(forKey: "updatedAt") as? Date ?? date)
        case .project:
            let request = NSFetchRequest<NSManagedObject>(entityName: "Project")
            request.fetchLimit = 1
            request.predicate = NSPredicate(format: "id == %@", link.sourceID as CVarArg)
            guard let value = try context.fetch(request).first else { return nil }
            let status = (value.value(forKey: "status") as? String)?.lowercased()
            let complete = status == "completed" || status == "complete" || status == "done"
            return .init(linkID: link.id, value: complete ? 1 : 0, isComplete: complete, measuredAt: value.value(forKey: "updatedAt") as? Date ?? date)
        case .habit:
            let request = NSFetchRequest<NSManagedObject>(entityName: "Occurrence")
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "sourceID == %@", link.sourceID as CVarArg),
                NSPredicate(format: "state == %@", OccurrenceState.completed.rawValue),
                NSPredicate(format: "scheduledAt <= %@", date as NSDate)
            ])
            let count = try context.count(for: request)
            return .init(linkID: link.id, value: Double(count), isComplete: nil, measuredAt: date)
        case .routine:
            let request = NSFetchRequest<NSManagedObject>(entityName: "RoutineRun")
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "routineID == %@", link.sourceID as CVarArg),
                NSPredicate(format: "statusRaw == %@", RoutineRunStatus.completed.rawValue)
            ])
            let count = try context.count(for: request)
            return .init(linkID: link.id, value: Double(count), isComplete: nil, measuredAt: date)
        case .trackerMeasure:
            let contributions = try GoalTrackerHistory.contributions(for: link, through: date, in: context)
            guard let last = contributions.last else { return nil }
            return .init(linkID: link.id, value: contributions.reduce(0) { $0 + $1.amount },
                         isComplete: nil, measuredAt: last.date)
        }
    }
}

public final class CoreDataTrackFoundationRepository: TrackFoundationRepository, @unchecked Sendable {
    let sourceRevisions: ProjectionRevisionLedger
    private let container: NSPersistentContainer

    public init(container: NSPersistentContainer) {
        self.container = container
        self.sourceRevisions = ProjectionRevisionLedger.shared(for: container)
    }

    public func fetchGoals() async throws -> [GoalDefinition] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "GoalDefinition")
            request.predicate = NSPredicate(format: "isArchived == NO")
            request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
            return try context.fetch(request).compactMap(Self.goal)
        }
    }

    public func saveGoal(_ value: GoalDefinition) async throws {
        try await write { context in
            let object = try Self.upsert(entity: "GoalDefinition", id: value.id, in: context)
            let isNewGoal = object.isInserted
            let previousStatus = (object.value(forKey: "statusRaw") as? String)
                .flatMap(GoalStatus.init(rawValue:))
            object.setValue(value.id, forKey: "id")
            object.setValue(value.title, forKey: "title")
            object.setValue(value.type.rawValue, forKey: "typeRaw")
            object.setValue(value.areaID, forKey: "areaID")
            object.setValue(value.targetValue, forKey: "targetValue")
            object.setValue(value.unitLabel, forKey: "unitLabel")
            object.setValue(value.targetDate, forKey: "targetDate")
            object.setValue(value.isArchived, forKey: "isArchived")
            object.setValue(value.createdAt, forKey: "createdAt")
            object.setValue(value.updatedAt, forKey: "updatedAt")
            object.setValue(value.effectiveIntent.rawValue, forKey: "intentRaw")
            object.setValue(value.effectiveStatus.rawValue, forKey: "statusRaw")
            object.setValue(value.baselineValue, forKey: "baselineValue")
            object.setValue(value.confidenceRaw, forKey: "confidenceRaw")
            object.setValue(value.whyItMatters, forKey: "whyItMatters")
            object.setValue(value.checkInCadenceRaw, forKey: "checkInCadenceRaw")
            object.setValue(value.pausedAt, forKey: "pausedAt")

            if isNewGoal || previousStatus != value.effectiveStatus {
                let event = NSEntityDescription.insertNewObject(forEntityName: "GoalStatusEvent", into: context)
                let eventValue = value.statusEvents?
                    .filter { $0.status == value.effectiveStatus }
                    .max {
                        $0.recordedAt == $1.recordedAt
                            ? $0.id.uuidString < $1.id.uuidString
                            : $0.recordedAt < $1.recordedAt
                    } ?? GoalStatusEvent(
                        goalID: value.id,
                        status: value.effectiveStatus,
                        recordedAt: value.updatedAt
                    )
                event.setValue(eventValue.id, forKey: "id")
                event.setValue(eventValue.goalID, forKey: "goalID")
                event.setValue(eventValue.status.rawValue, forKey: "statusRaw")
                event.setValue(eventValue.reason, forKey: "reason")
                event.setValue(eventValue.recordedAt, forKey: "recordedAt")
                event.setValue(object, forKey: "goal")
            }
        }
    }

    public func deleteGoal(id: UUID) async throws {
        try await write { context in
            // Its links, and the progress typed on it, go with it.
            for (entity, key) in [("GoalLink", "goalID"), ("TrackerEntry", "trackerID"), ("GoalDefinition", "id")] {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.predicate = NSPredicate(format: "%K == %@", key, id as CVarArg)
                try context.fetch(request).forEach(context.delete)
            }
        }
    }

    public func fetchGoalLinks(goalID: UUID?) async throws -> [GoalLink] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "GoalLink")
            if let goalID { request.predicate = NSPredicate(format: "goalID == %@", goalID as CVarArg) }
            request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
            return try context.fetch(request).compactMap(Self.goalLink)
        }
    }

    enum RepairError: LocalizedError {
        case changed, duplicate, unavailable, units, date

        var errorDescription: String? {
            switch self {
            case .changed: return String(localized: "This goal changed. Review its sources again.")
            case .duplicate: return String(localized: "This source is already linked.")
            case .unavailable: return String(localized: "Source unavailable. Choose another tracker.")
            case .units: return String(localized: "Choose a tracker with compatible units.")
            case .date: return String(localized: "Choose a time after the last recorded entry and no later than now.")
            }
        }
    }

    func previewGoalRepair(_ original: GoalLink, with replacement: TypedSourcePickerItem,
                           effective: Date) async throws -> GoalTrackerRepair {
        try await read { context in
            try Self.trackerRepair(original, with: replacement, effective: effective, in: context)
        }
    }

    private static func trackerRepair(_ link: GoalLink, with replacement: TypedSourcePickerItem,
                                      effective: Date, in context: NSManagedObjectContext) throws -> GoalTrackerRepair {
        guard link.source == .trackerMeasure, !GoalManualProgress.isManual(link),
              let row = try fetchOne(entity: "GoalDefinition", id: link.goalID, in: context),
              let goal = Self.goal(row), !goal.isArchived,
              let original = try fetchOne(entity: "GoalLink", id: link.id, in: context),
              goalLink(original) == link else { throw RepairError.changed }
        let request = NSFetchRequest<NSManagedObject>(entityName: "GoalLink")
        request.predicate = NSPredicate(format: "goalID == %@", link.goalID as CVarArg)
        let links = try context.fetch(request).compactMap(goalLink)
        guard !links.contains(where: { $0.source == link.source && $0.sourceID == replacement.id }) else {
            throw RepairError.duplicate
        }
        guard replacement.kind == .trackerMeasure, replacement.id != link.goalID,
              let source = try fetchOne(entity: "TrackerDefinition", id: replacement.id, in: context),
              (source.value(forKey: "isArchived") as? NSNumber)?.boolValue != true,
              source.value(forKey: "unitLabel") as? String == replacement.subtitle,
              source.value(forKey: "title") as? String == replacement.title else { throw RepairError.unavailable }
        guard let scale = GoalTrackerRepair.multiplier(from: goal.unitLabel, to: replacement.subtitle),
              scale == 1 || (goal.type != .duration && links.allSatisfy({ $0.id == link.id || GoalManualProgress.isManual($0) }))
              else { throw RepairError.units }
        let now = Date()
        let prior = try GoalTrackerHistory.contributions(for: link, through: now, in: context)
        guard effective <= now, prior.last.map({ $0.date < effective }) ?? true else { throw RepairError.date }
        let samples = try links.compactMap { try CoreDataGoalSampleRepository.sample(for: $0, asOf: now, in: context) }
        let previous = DefaultGoalProgressService().progress(for: goal, links: links, samples: samples).currentValue
        var candidate = link
        candidate.sourceID = replacement.id
        let additions = try GoalTrackerHistory.contributions(for: candidate, through: now, startingAt: effective, in: context)
        let projected = previous == nil && additions.isEmpty ? nil
            : (previous ?? 0) * scale + additions.reduce(0.0) { $0 + $1.amount }
        return GoalTrackerRepair(link: link, replacement: replacement, effective: effective, goal: goal,
                                 previous: previous, scale: scale, projected: projected, prior: prior)
    }

    func commitGoalRepair(_ preview: GoalTrackerRepair) async throws {
        try await write { context in
            context.mergePolicy = NSMergePolicy(merge: .errorMergePolicyType)
            let check = try Self.trackerRepair(preview.link, with: preview.replacement,
                                               effective: preview.effective, in: context)
            guard check == preview,
                  let goal = try Self.fetchOne(entity: "GoalDefinition", id: preview.goal.id, in: context),
                  let link = try Self.fetchOne(entity: "GoalLink", id: preview.link.id, in: context)
                  else { throw RepairError.changed }
            let converted = preview.converted
            goal.setValue(converted.targetValue, forKey: "targetValue")
            goal.setValue(converted.baselineValue, forKey: "baselineValue")
            goal.setValue(converted.unitLabel, forKey: "unitLabel")
            goal.setValue(Date(), forKey: "updatedAt")
            if preview.scale != 1 {
                let manual = NSFetchRequest<NSManagedObject>(entityName: "TrackerEntry")
                manual.predicate = NSPredicate(format: "trackerID == %@ AND note == %@ AND numericValue != nil",
                                               converted.id as CVarArg, GoalManualProgress.entryMark)
                for entry in try context.fetch(manual) {
                    if let number = entry.value(forKey: "numericValue") as? NSNumber {
                        entry.setValue(number.doubleValue * preview.scale, forKey: "numericValue")
                    }
                }
            }
            let prior = preview.prior.map {
                GoalTrackerHistory.Contribution(date: $0.date, amount: $0.amount * preview.scale)
            }
            try GoalTrackerHistory(from: preview.effective, prior: prior).save(for: preview.link, in: context)
            link.setValue(preview.replacement.id, forKey: "sourceID")
        }
    }

    func replaceGoalSource(_ original: GoalLink, with sourceID: UUID) async throws {
        guard original.source != .trackerMeasure else { throw RepairError.changed }
        try await write { context in
            context.mergePolicy = NSMergePolicy(merge: .errorMergePolicyType)
            guard let goal = try Self.fetchOne(entity: "GoalDefinition", id: original.goalID, in: context),
                  Self.goal(goal)?.isArchived == false,
                  let object = try Self.fetchOne(entity: "GoalLink", id: original.id, in: context),
                  Self.goalLink(object) == original else { throw RepairError.changed }
            let request = NSFetchRequest<NSManagedObject>(entityName: "GoalLink")
            request.predicate = NSPredicate(format: "goalID == %@", original.goalID as CVarArg)
            let links = try context.fetch(request).compactMap(Self.goalLink)
            guard !links.contains(where: { $0.source == original.source && $0.sourceID == sourceID }) else {
                throw RepairError.duplicate
            }
            object.setValue(sourceID, forKey: "sourceID")
        }
    }

    public func saveGoalLink(_ value: GoalLink) async throws {
        try await write { context in
            let object = try Self.upsert(entity: "GoalLink", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.goalID, forKey: "goalID")
            object.setValue(value.source.rawValue, forKey: "sourceTypeRaw")
            object.setValue(value.sourceID, forKey: "sourceID")
            object.setValue(value.createdAt, forKey: "createdAt")
        }
    }

    public func fetchHabitResiliencePolicies() async throws -> [HabitResiliencePolicy] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "HabitResiliencePolicy")
            return try context.fetch(request).compactMap(Self.habitPolicy)
        }
    }

    public func saveHabitResiliencePolicy(_ value: HabitResiliencePolicy) async throws {
        try await write { context in
            let object = try Self.upsert(entity: "HabitResiliencePolicy", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.habitID, forKey: "habitID")
            object.setValue(value.groupID, forKey: "groupID")
            object.setValue(
                try Self.encode(HabitPolicyDayMetadata(
                    offDays: value.offDays,
                    recoveryReceipts: value.recoveryReceipts,
                    vacationRanges: value.vacationRanges,
                    backfillPolicy: value.backfillPolicy,
                    minimumTarget: value.minimumTarget
                )),
                forKey: "offDayKeysData"
            )
            object.setValue(value.recoveryEnabled, forKey: "recoveryEnabled")
            object.setValue(value.streakPresentation.rawValue, forKey: "streakPresentationRaw")
            object.setValue(value.updatedAt, forKey: "updatedAt")
        }
    }

    public func fetchHabitGroups() async throws -> [HabitGroup] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "HabitGroup")
            request.sortDescriptors = [
                NSSortDescriptor(key: "ordinal", ascending: true),
                NSSortDescriptor(key: "title", ascending: true)
            ]
            return try context.fetch(request).compactMap(Self.habitGroup)
        }
    }

    public func saveHabitGroup(_ value: HabitGroup) async throws {
        try await write { context in
            let object = try Self.upsert(entity: "HabitGroup", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.title, forKey: "title")
            object.setValue(value.planningContext.rawValue, forKey: "planningContextRaw")
            object.setValue(value.ordinal, forKey: "ordinal")
            object.setValue(value.createdAt, forKey: "createdAt")
        }
    }

    public func deleteHabitGroup(id: UUID) async throws {
        try await write { context in
            let policyRequest = NSFetchRequest<NSManagedObject>(entityName: "HabitResiliencePolicy")
            policyRequest.predicate = NSPredicate(format: "groupID == %@", id as CVarArg)
            try context.fetch(policyRequest).forEach { policy in
                policy.setValue(nil, forKey: "groupID")
                policy.setValue(Date(), forKey: "updatedAt")
            }
            let groupRequest = NSFetchRequest<NSManagedObject>(entityName: "HabitGroup")
            groupRequest.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            try context.fetch(groupRequest).forEach(context.delete)
        }
    }

    func fetchRoutines(archived: Bool) async throws -> [RoutineDefinition] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "RoutineDefinition")
            request.predicate = NSPredicate(format: "isArchived == %@", NSNumber(value: archived))
            request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
            let definitions = try context.fetch(request)
            return try definitions.compactMap { object in
                guard let id = object.value(forKey: "id") as? UUID else { return nil }
                return Self.routine(object, steps: try Self.fetchRoutineSteps(routineID: id, context: context))
            }
        }
    }

    public func saveRoutine(_ value: RoutineDefinition) async throws {
        try await persistRoutine(value, schedule: nil)
    }

    public func saveRoutine(_ value: RoutineDefinition, schedule: RoutineSchedule) async throws {
        try await persistRoutine(value, schedule: schedule)
    }

    enum RoutineEditError: LocalizedError {
        case staleVersion, invalidSchedule

        var errorDescription: String? {
            switch self {
            case .staleVersion: return String(localized: "This routine changed. Reopen it before editing.")
            case .invalidSchedule: return String(localized: "Check the selected days and reminder time.")
            }
        }
    }

    /// One context save. A failed schedule leaves the prior template and every running snapshot intact.
    private func persistRoutine(_ value: RoutineDefinition, schedule: RoutineSchedule?) async throws {
        try await write { context in
            let object = try Self.upsert(entity: "RoutineDefinition", id: value.id, in: context)
            if let schedule {
                context.mergePolicy = NSMergePolicy(merge: .errorMergePolicyType)
                let version = (object.value(forKey: "version") as? NSNumber)?.intValue ?? 0
                if object.isInserted {
                    guard value.version == 1 else { throw RoutineEditError.staleVersion }
                } else if value.version == version {
                    // Retry after a lost acknowledgement. Require the same steps and schedule.
                    let steps = try Self.fetchRoutineSteps(routineID: value.id, context: context)
                    guard let existing = Self.routine(object, steps: steps),
                          existing.title == value.title, existing.steps == value.steps,
                          existing.isArchived == value.isArchived,
                          let stored = try Self.fetchOne(entity: "RoutineSchedule", id: schedule.id, in: context),
                          var old = Self.routineSchedule(stored) else { throw RoutineEditError.staleVersion }
                    old.updatedAt = schedule.updatedAt
                    guard old == schedule else { throw RoutineEditError.staleVersion }
                    return
                } else if value.version != version + 1 {
                    throw RoutineEditError.staleVersion
                }
            }
            object.setValue(value.id, forKey: "id")
            object.setValue(value.title, forKey: "title")
            object.setValue(value.version, forKey: "version")
            object.setValue(value.isArchived, forKey: "isArchived")
            object.setValue(value.createdAt, forKey: "createdAt")
            object.setValue(value.updatedAt, forKey: "updatedAt")

            let request = NSFetchRequest<NSManagedObject>(entityName: "RoutineStep")
            request.predicate = NSPredicate(format: "routineID == %@", value.id as CVarArg)
            try context.fetch(request).forEach(context.delete)
            for step in value.steps {
                let stepObject = NSEntityDescription.insertNewObject(forEntityName: "RoutineStep", into: context)
                stepObject.setValue(step.id, forKey: "id")
                stepObject.setValue(value.id, forKey: "routineID")
                stepObject.setValue(step.kind.rawValue, forKey: "kindRaw")
                stepObject.setValue(step.title, forKey: "title")
                stepObject.setValue(step.ordinal, forKey: "ordinal")
                stepObject.setValue(step.duration, forKey: "duration")
                stepObject.setValue(step.isRequired, forKey: "isRequired")
                stepObject.setValue(step.isSkippable, forKey: "isSkippable")
                stepObject.setValue(try Self.encode(step), forKey: "configurationData")
            }
            if let schedule {
                guard schedule.routineID == value.id, !schedule.weekdays.isEmpty,
                      schedule.weekdays.allSatisfy({ (1...7).contains($0) }),
                      schedule.reminderTimeMinutes.map({ (0..<1440).contains($0) }) ?? true else {
                    throw RoutineEditError.invalidSchedule
                }
                if let stored = try Self.fetchOne(entity: "RoutineSchedule", id: schedule.id, in: context),
                   stored.value(forKey: "routineID") as? UUID != value.id {
                    throw RoutineEditError.invalidSchedule
                }
                try Self.putSchedule(schedule, in: context)
            }
        }
    }

    public func deleteRoutine(id: UUID) async throws {
        try await write { context in
            // Definition-owned presentation state is removed. Historical runs deliberately remain:
            // every run carries its immutable versionSnapshotData and must survive definition deletion.
            for entity in ["RoutineStep", "RoutineSchedule"] {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.predicate = NSPredicate(format: "routineID == %@", id as CVarArg)
                try context.fetch(request).forEach(context.delete)
            }
            let definitionRequest = NSFetchRequest<NSManagedObject>(entityName: "RoutineDefinition")
            definitionRequest.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            try context.fetch(definitionRequest).forEach(context.delete)
        }
    }

    public func fetchRoutineRuns(routineID: UUID?) async throws -> [RoutineRun] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "RoutineRun")
            if let routineID { request.predicate = NSPredicate(format: "routineID == %@", routineID as CVarArg) }
            request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: false)]
            request.fetchBatchSize = 100
            let runObjects = try context.fetch(request)
            return try runObjects.compactMap { object in
                guard let id = object.value(forKey: "id") as? UUID else { return nil }
                return Self.routineRun(object, events: try Self.fetchRoutineEvents(runID: id, context: context))
            }
        }
    }

    public func saveRoutineRun(_ value: RoutineRun) async throws {
        try await write { context in
            let object = try Self.upsert(entity: "RoutineRun", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.routineID, forKey: "routineID")
            object.setValue(try Self.encode(value.versionSnapshot), forKey: "versionSnapshotData")
            object.setValue(value.status.rawValue, forKey: "statusRaw")
            object.setValue(value.currentStepID, forKey: "currentStepID")
            object.setValue(value.startedAt, forKey: "startedAt")
            object.setValue(value.endedAt, forKey: "endedAt")
            object.setValue(value.updatedAt, forKey: "updatedAt")
            object.setValue(value.pausedAt, forKey: "pausedAt")
            object.setValue(value.effectivePausedDuration, forKey: "accumulatedPausedDuration")
            object.setValue(value.effectiveCurrentStepPausedDuration, forKey: "currentStepPausedDuration")
            for event in value.events {
                let eventObject = try Self.upsert(entity: "RoutineStepEvent", id: event.id, in: context)
                eventObject.setValue(event.id, forKey: "id")
                eventObject.setValue(value.id, forKey: "runID")
                eventObject.setValue(event.stepID, forKey: "stepID")
                eventObject.setValue(event.wasSkipped ? "skipped" : "completed", forKey: "statusRaw")
                eventObject.setValue(try Self.encode(event), forKey: "responseData")
                eventObject.setValue(event.occurredAt, forKey: "occurredAt")
                eventObject.setValue(event.idempotencyKey, forKey: "idempotencyKey")
            }
        }
    }

    public func fetchRoutineSchedules(routineID: UUID?) async throws -> [RoutineSchedule] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "RoutineSchedule")
            if let routineID { request.predicate = NSPredicate(format: "routineID == %@", routineID as CVarArg) }
            request.sortDescriptors = [NSSortDescriptor(key: "updatedAt", ascending: false)]
            return try context.fetch(request).compactMap(Self.routineSchedule)
        }
    }

    public func saveRoutineSchedule(_ value: RoutineSchedule) async throws {
        try await write { context in try Self.putSchedule(value, in: context) }
    }

    private static func putSchedule(_ value: RoutineSchedule, in context: NSManagedObjectContext) throws {
        let object = try Self.upsert(entity: "RoutineSchedule", id: value.id, in: context)
        object.setValue(value.id, forKey: "id")
        object.setValue(value.routineID, forKey: "routineID")
        object.setValue(try Self.encode(value.weekdays), forKey: "weekdaysData")
        object.setValue(value.daypart?.rawValue, forKey: "daypartRaw")
        object.setValue(value.reminderTimeMinutes, forKey: "reminderTimeMinutes")
        object.setValue(value.timeZoneIdentifier, forKey: "timeZoneIdentifier")
        object.setValue(value.isEnabled, forKey: "isEnabled")
        object.setValue(value.updatedAt, forKey: "updatedAt")
    }

    public func fetchRoutineLinkedMutationReceipt(idempotencyKey: String) async throws -> RoutineLinkedMutationReceipt? {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "RoutineLinkedMutationReceipt")
            request.predicate = NSPredicate(format: "idempotencyKey == %@", idempotencyKey)
            request.fetchLimit = 1
            return try context.fetch(request).first.flatMap(Self.routineLinkedMutationReceipt)
        }
    }

    public func saveRoutineLinkedMutationReceipt(_ value: RoutineLinkedMutationReceipt) async throws {
        try await write { context in
            let object = try Self.upsert(entity: "RoutineLinkedMutationReceipt", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.runID, forKey: "runID")
            object.setValue(value.stepID, forKey: "stepID")
            object.setValue(value.mutation.rawValue, forKey: "targetTypeRaw")
            object.setValue(value.targetID, forKey: "targetID")
            object.setValue(value.idempotencyKey, forKey: "idempotencyKey")
            object.setValue(value.status.rawValue, forKey: "statusRaw")
            object.setValue(value.preparedAt, forKey: "preparedAt")
            object.setValue(value.appliedAt, forKey: "appliedAt")
            object.setValue(value.reconciledAt, forKey: "reconciledAt")
        }
    }

    public func fetchHydrationLogs(from: Date, to: Date) async throws -> [HydrationLog] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "HydrationLog")
            request.affectedStores = Self.localStores(in: context)
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "timestamp >= %@", from as NSDate),
                NSPredicate(format: "timestamp < %@", to as NSDate)
            ])
            request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
            return try context.fetch(request).compactMap(Self.hydrationLog)
        }
    }

    public func saveHydrationLog(_ value: HydrationLog) async throws {
        try await write { context in
            try HealthPrivacyMigrationAccess.requireValidated(in: context)
            let object = try Self.upsertLocal(entity: "HydrationLog", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.amount, forKey: "amount")
            object.setValue(value.unit.rawValue, forKey: "unitRaw")
            object.setValue(value.timestamp, forKey: "timestamp")
            object.setValue(value.note, forKey: "note")
            object.setValue(value.correctedAt, forKey: "correctedAt")
            object.setValue(value.source.rawValue, forKey: "sourceRaw")
            object.setValue(value.sourceIdentifier, forKey: "sourceIdentifier")
            object.setValue(value.capturedTimeZoneIdentifier, forKey: "capturedTimeZoneIdentifier")
            object.setValue(value.createdAt, forKey: "createdAt")
            object.setValue(value.updatedAt, forKey: "updatedAt")
            if value.source == .manual {
                let amount = switch value.unit {
                case .milliliters: value.amount
                case .liters: value.amount * 1_000
                case .fluidOunces: value.amount * 29.573_529_562_5
                }
                try HealthOutboxCoreDataWriter.enqueue(
                    payloads: [.init(
                        localID: value.id,
                        metric: .water,
                        value: amount,
                        startDate: value.timestamp
                    )],
                    kind: .update,
                    in: context
                )
            }
        }
    }

    public func deleteHydrationLog(id: UUID) async throws {
        try await write { context in
            try HealthPrivacyMigrationAccess.requireValidated(in: context)
            if let object = try Self.fetchOneLocal(entity: "HydrationLog", id: id, in: context) {
                let timestamp = object.value(forKey: "timestamp") as? Date ?? Date()
                context.delete(object)
                try HealthOutboxCoreDataWriter.enqueue(
                    payloads: [.init(localID: id, metric: .water, startDate: timestamp)],
                    kind: .delete,
                    in: context
                )
            }
        }
    }

    public func fetchHydrationTarget() async throws -> HydrationTarget? {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "HydrationTarget")
            request.affectedStores = Self.localStores(in: context)
            request.fetchLimit = 1
            request.sortDescriptors = [NSSortDescriptor(key: "updatedAt", ascending: false)]
            return try context.fetch(request).first.flatMap(Self.hydrationTarget)
        }
    }

    public func saveHydrationTarget(_ value: HydrationTarget) async throws {
        try await write { context in
            try HealthPrivacyMigrationAccess.requireValidated(in: context)
            let object = try Self.upsertLocal(entity: "HydrationTarget", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.amount, forKey: "amount")
            object.setValue(value.unit.rawValue, forKey: "unitRaw")
            object.setValue(value.updatedAt, forKey: "updatedAt")
        }
    }

    public func fetchSleepContextRecords(from: Date, to: Date) async throws -> [SleepContextRecord] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "SleepContextRecord")
            request.affectedStores = Self.localStores(in: context)
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "bedtime >= %@", from as NSDate),
                NSPredicate(format: "bedtime < %@", to as NSDate)
            ])
            request.sortDescriptors = [NSSortDescriptor(key: "bedtime", ascending: false)]
            return try context.fetch(request).compactMap(Self.sleepContext)
        }
    }

    public func saveSleepContextRecord(_ value: SleepContextRecord) async throws {
        try await write { context in
            try HealthPrivacyMigrationAccess.requireValidated(in: context)
            let object = try Self.upsertLocal(entity: "SleepContextRecord", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.bedtime, forKey: "bedtime")
            object.setValue(value.wakeTime, forKey: "wakeTime")
            object.setValue(value.perceivedRest, forKey: "perceivedRest")
            object.setValue(value.interruptionCount, forKey: "interruptionCount")
            object.setValue(value.notes, forKey: "notes")
            object.setValue(value.createdAt, forKey: "createdAt")
        }
    }

    public func deleteSleepContextRecord(id: UUID) async throws {
        try await write { context in
            try HealthPrivacyMigrationAccess.requireValidated(in: context)
            if let object = try Self.fetchOneLocal(entity: "SleepContextRecord", id: id, in: context) {
                context.delete(object)
            }
        }
    }

    public func fetchStarterPackInstallations() async throws -> [StarterPackInstallation] {
        try await read { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "StarterPackInstallation")
            request.sortDescriptors = [NSSortDescriptor(key: "installedAt", ascending: false)]
            return try context.fetch(request).compactMap(Self.starterPackInstallation)
        }
    }

    public func saveStarterPackInstallation(_ value: StarterPackInstallation) async throws {
        try await write { context in
            let object = try Self.upsert(entity: "StarterPackInstallation", id: value.id, in: context)
            object.setValue(value.id, forKey: "id")
            object.setValue(value.pack.rawValue, forKey: "packRaw")
            object.setValue(try Self.encode(value.createdIDs), forKey: "createdIDsData")
            object.setValue(value.installedAt, forKey: "installedAt")
            object.setValue(value.removedAt, forKey: "removedAt")
        }
    }

    private func read<T: Sendable>(_ operation: @escaping @Sendable (NSManagedObjectContext) throws -> T) async throws -> T {
        let context = container.newBackgroundContext()
        context.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        return try await context.perform { try operation(context) }
    }

    private func write(_ operation: @escaping @Sendable (NSManagedObjectContext) throws -> Void) async throws {
        let context = container.newBackgroundContext()
        context.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        try await context.perform {
            try operation(context)
            if context.hasChanges { try context.save() }
        }
    }

    private func delete(entity: String, id: UUID) async throws {
        try await write { context in
            if let object = try Self.fetchOne(entity: entity, id: id, in: context) {
                context.delete(object)
            }
        }
    }

    private func deleteLocal(entity: String, id: UUID) async throws {
        try await write { context in
            if let object = try Self.fetchOneLocal(entity: entity, id: id, in: context) {
                context.delete(object)
            }
        }
    }

    private static func fetchOne(entity: String, id: UUID, in context: NSManagedObjectContext) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private static func upsert(entity: String, id: UUID, in context: NSManagedObjectContext) throws -> NSManagedObject {
        try fetchOne(entity: entity, id: id, in: context)
            ?? NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
    }

    private static func fetchOneLocal(
        entity: String,
        id: UUID,
        in context: NSManagedObjectContext
    ) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        request.affectedStores = localStores(in: context)
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private static func upsertLocal(
        entity: String,
        id: UUID,
        in context: NSManagedObjectContext
    ) throws -> NSManagedObject {
        if let value = try fetchOneLocal(entity: entity, id: id, in: context) {
            return value
        }
        let value = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
        if let store = localStores(in: context).first {
            context.assign(value, to: store)
        }
        return value
    }

    private static func localStores(in context: NSManagedObjectContext) -> [NSPersistentStore] {
        context.persistentStoreCoordinator?.persistentStores.filter {
            $0.configurationName == "LocalOnly"
        } ?? []
    }

    private static func fetchRoutineSteps(routineID: UUID, context: NSManagedObjectContext) throws -> [RoutineStep] {
        let request = NSFetchRequest<NSManagedObject>(entityName: "RoutineStep")
        request.predicate = NSPredicate(format: "routineID == %@", routineID as CVarArg)
        request.sortDescriptors = [NSSortDescriptor(key: "ordinal", ascending: true)]
        return try context.fetch(request).compactMap { object in
            decode(RoutineStep.self, from: object.value(forKey: "configurationData") as? Data)
        }
    }

    private static func fetchRoutineEvents(runID: UUID, context: NSManagedObjectContext) throws -> [RoutineStepEvent] {
        let request = NSFetchRequest<NSManagedObject>(entityName: "RoutineStepEvent")
        request.predicate = NSPredicate(format: "runID == %@", runID as CVarArg)
        request.sortDescriptors = [NSSortDescriptor(key: "occurredAt", ascending: true)]
        return try context.fetch(request).compactMap { object in
            decode(RoutineStepEvent.self, from: object.value(forKey: "responseData") as? Data)
        }
    }

    private static func goal(_ object: NSManagedObject) -> GoalDefinition? {
        guard let id = object.value(forKey: "id") as? UUID,
              let title = object.value(forKey: "title") as? String,
              let raw = object.value(forKey: "typeRaw") as? String,
              let type = GoalType(rawValue: raw) else { return nil }
        let events = ((object.value(forKey: "statusEvents") as? NSSet)?.allObjects ?? [])
            .compactMap { $0 as? NSManagedObject }
            .compactMap(goalStatusEvent)
            .sorted {
                $0.recordedAt == $1.recordedAt
                    ? $0.id.uuidString < $1.id.uuidString
                    : $0.recordedAt < $1.recordedAt
            }
        return .init(
            id: id, areaID: object.value(forKey: "areaID") as? UUID, title: title, type: type,
            targetValue: (object.value(forKey: "targetValue") as? NSNumber)?.doubleValue,
            unitLabel: object.value(forKey: "unitLabel") as? String,
            targetDate: object.value(forKey: "targetDate") as? Date,
            isArchived: (object.value(forKey: "isArchived") as? NSNumber)?.boolValue ?? false,
            createdAt: object.value(forKey: "createdAt") as? Date ?? Date(),
            updatedAt: object.value(forKey: "updatedAt") as? Date ?? Date(),
            intent: (object.value(forKey: "intentRaw") as? String).flatMap(GoalIntent.init(rawValue:)),
            status: (object.value(forKey: "statusRaw") as? String).flatMap(GoalStatus.init(rawValue:)),
            baselineValue: (object.value(forKey: "baselineValue") as? NSNumber)?.doubleValue,
            confidenceRaw: object.value(forKey: "confidenceRaw") as? String,
            whyItMatters: object.value(forKey: "whyItMatters") as? String,
            checkInCadenceRaw: object.value(forKey: "checkInCadenceRaw") as? String,
            pausedAt: object.value(forKey: "pausedAt") as? Date,
            statusEvents: events
        )
    }

    private static func goalStatusEvent(_ object: NSManagedObject) -> GoalStatusEvent? {
        guard let id = object.value(forKey: "id") as? UUID,
              let goalID = object.value(forKey: "goalID") as? UUID,
              let raw = object.value(forKey: "statusRaw") as? String,
              let status = GoalStatus(rawValue: raw) else { return nil }
        return GoalStatusEvent(
            id: id,
            goalID: goalID,
            status: status,
            reason: object.value(forKey: "reason") as? String,
            recordedAt: object.value(forKey: "recordedAt") as? Date ?? .distantPast
        )
    }

    fileprivate static func goalLink(_ object: NSManagedObject) -> GoalLink? {
        guard let id = object.value(forKey: "id") as? UUID,
              let goalID = object.value(forKey: "goalID") as? UUID,
              let sourceID = object.value(forKey: "sourceID") as? UUID,
              let raw = object.value(forKey: "sourceTypeRaw") as? String,
              let source = GoalLinkSource(rawValue: raw) else { return nil }
        return .init(id: id, goalID: goalID, source: source, sourceID: sourceID, createdAt: object.value(forKey: "createdAt") as? Date ?? Date())
    }

    private static func habitPolicy(_ object: NSManagedObject) -> HabitResiliencePolicy? {
        guard let id = object.value(forKey: "id") as? UUID,
              let habitID = object.value(forKey: "habitID") as? UUID else { return nil }
        let dayData = object.value(forKey: "offDayKeysData") as? Data
        let metadata = decode(HabitPolicyDayMetadata.self, from: dayData)
        return .init(
            id: id,
            habitID: habitID,
            groupID: object.value(forKey: "groupID") as? UUID,
            // Earlier Phase IV builds stored the bare set in this column. Decode it
            // as a fallback so recovery metadata remains an additive migration.
            offDays: metadata?.offDays ?? decode(Set<PlanningDay>.self, from: dayData) ?? [],
            recoveryEnabled: (object.value(forKey: "recoveryEnabled") as? NSNumber)?.boolValue ?? true,
            streakPresentation: (object.value(forKey: "streakPresentationRaw") as? String)
                .flatMap(HabitStreakPresentation.init(rawValue:)) ?? .gradeAndStreak,
            recoveryReceipts: metadata?.recoveryReceipts ?? [],
            vacationRanges: metadata?.vacationRanges ?? [],
            backfillPolicy: metadata?.backfillPolicy ?? .disabled,
            minimumTarget: metadata?.minimumTarget,
            updatedAt: object.value(forKey: "updatedAt") as? Date ?? Date()
        )
    }

    private struct HabitPolicyDayMetadata: Codable {
        var offDays: Set<PlanningDay>
        var recoveryReceipts: [HabitRecoveryReceipt]
        var vacationRanges: [HabitVacationRange] = []
        var backfillPolicy: HabitBackfillPolicy = .disabled
        var minimumTarget: HabitTarget?

        private enum CodingKeys: String, CodingKey {
            case offDays, recoveryReceipts, vacationRanges, backfillPolicy, minimumTarget
        }

        init(
            offDays: Set<PlanningDay>,
            recoveryReceipts: [HabitRecoveryReceipt],
            vacationRanges: [HabitVacationRange] = [],
            backfillPolicy: HabitBackfillPolicy = .disabled,
            minimumTarget: HabitTarget? = nil
        ) {
            self.offDays = offDays
            self.recoveryReceipts = recoveryReceipts
            self.vacationRanges = vacationRanges
            self.backfillPolicy = backfillPolicy
            self.minimumTarget = minimumTarget
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            offDays = try values.decodeIfPresent(Set<PlanningDay>.self, forKey: .offDays) ?? []
            recoveryReceipts = try values.decodeIfPresent([HabitRecoveryReceipt].self, forKey: .recoveryReceipts) ?? []
            vacationRanges = try values.decodeIfPresent([HabitVacationRange].self, forKey: .vacationRanges) ?? []
            backfillPolicy = try values.decodeIfPresent(HabitBackfillPolicy.self, forKey: .backfillPolicy) ?? .disabled
            minimumTarget = try values.decodeIfPresent(HabitTarget.self, forKey: .minimumTarget)
        }
    }

    private static func habitGroup(_ object: NSManagedObject) -> HabitGroup? {
        guard let id = object.value(forKey: "id") as? UUID,
              let title = object.value(forKey: "title") as? String else { return nil }
        return .init(
            id: id,
            title: title,
            planningContext: (object.value(forKey: "planningContextRaw") as? String)
                .flatMap(PlanningContext.init(rawValue:)) ?? .neutral,
            ordinal: (object.value(forKey: "ordinal") as? NSNumber)?.intValue ?? 0,
            createdAt: object.value(forKey: "createdAt") as? Date ?? Date()
        )
    }

    private static func routine(_ object: NSManagedObject, steps: [RoutineStep]) -> RoutineDefinition? {
        guard let id = object.value(forKey: "id") as? UUID,
              let title = object.value(forKey: "title") as? String else { return nil }
        return .init(
            id: id, title: title, version: (object.value(forKey: "version") as? NSNumber)?.intValue ?? 1,
            steps: steps, isArchived: (object.value(forKey: "isArchived") as? NSNumber)?.boolValue ?? false,
            createdAt: object.value(forKey: "createdAt") as? Date ?? Date(),
            updatedAt: object.value(forKey: "updatedAt") as? Date ?? Date()
        )
    }

    private static func routineRun(_ object: NSManagedObject, events: [RoutineStepEvent]) -> RoutineRun? {
        guard let id = object.value(forKey: "id") as? UUID,
              let routineID = object.value(forKey: "routineID") as? UUID,
              let snapshot = decode(RoutineDefinition.self, from: object.value(forKey: "versionSnapshotData") as? Data),
              let raw = object.value(forKey: "statusRaw") as? String,
              let status = RoutineRunStatus(rawValue: raw),
              let startedAt = object.value(forKey: "startedAt") as? Date else { return nil }
        return .init(
            id: id, routineID: routineID, versionSnapshot: snapshot, status: status,
            currentStepID: object.value(forKey: "currentStepID") as? UUID, events: events,
            startedAt: startedAt, endedAt: object.value(forKey: "endedAt") as? Date,
            updatedAt: object.value(forKey: "updatedAt") as? Date ?? startedAt,
            pausedAt: object.value(forKey: "pausedAt") as? Date,
            accumulatedPausedDuration: (object.value(forKey: "accumulatedPausedDuration") as? NSNumber)?.doubleValue,
            currentStepPausedDuration: (object.value(forKey: "currentStepPausedDuration") as? NSNumber)?.doubleValue
        )
    }

    private static func routineSchedule(_ object: NSManagedObject) -> RoutineSchedule? {
        guard let id = object.value(forKey: "id") as? UUID,
              let routineID = object.value(forKey: "routineID") as? UUID else { return nil }
        return .init(
            id: id,
            routineID: routineID,
            weekdays: decode(Set<Int>.self, from: object.value(forKey: "weekdaysData") as? Data) ?? [],
            daypart: (object.value(forKey: "daypartRaw") as? String).flatMap(ResolvedDaypart.init(rawValue:)),
            reminderTimeMinutes: (object.value(forKey: "reminderTimeMinutes") as? NSNumber)?.intValue,
            timeZoneIdentifier: object.value(forKey: "timeZoneIdentifier") as? String ?? TimeZone.current.identifier,
            isEnabled: (object.value(forKey: "isEnabled") as? NSNumber)?.boolValue ?? true,
            updatedAt: object.value(forKey: "updatedAt") as? Date ?? .distantPast
        )
    }

    private static func routineLinkedMutationReceipt(_ object: NSManagedObject) -> RoutineLinkedMutationReceipt? {
        guard let id = object.value(forKey: "id") as? UUID,
              let runID = object.value(forKey: "runID") as? UUID,
              let stepID = object.value(forKey: "stepID") as? UUID,
              let targetID = object.value(forKey: "targetID") as? UUID,
              let mutationRaw = object.value(forKey: "targetTypeRaw") as? String,
              let mutation = RoutineLinkedMutationKind(rawValue: mutationRaw),
              let idempotencyKey = object.value(forKey: "idempotencyKey") as? String else { return nil }
        return .init(
            id: id,
            runID: runID,
            stepID: stepID,
            mutation: mutation,
            targetID: targetID,
            idempotencyKey: idempotencyKey,
            status: (object.value(forKey: "statusRaw") as? String)
                .flatMap(RoutineLinkedMutationStatus.init(rawValue:)) ?? .prepared,
            preparedAt: object.value(forKey: "preparedAt") as? Date ?? .distantPast,
            appliedAt: object.value(forKey: "appliedAt") as? Date,
            reconciledAt: object.value(forKey: "reconciledAt") as? Date
        )
    }

    private static func hydrationLog(_ object: NSManagedObject) -> HydrationLog? {
        guard let id = object.value(forKey: "id") as? UUID,
              let raw = object.value(forKey: "unitRaw") as? String,
              let unit = HydrationUnit(rawValue: raw),
              let timestamp = object.value(forKey: "timestamp") as? Date else { return nil }
        return .init(
            id: id, amount: (object.value(forKey: "amount") as? NSNumber)?.doubleValue ?? 0,
            unit: unit, timestamp: timestamp, note: object.value(forKey: "note") as? String,
            correctedAt: object.value(forKey: "correctedAt") as? Date,
            source: (object.value(forKey: "sourceRaw") as? String)
                .flatMap(WellnessCaptureSource.init(rawValue:)) ?? .manual,
            sourceIdentifier: object.value(forKey: "sourceIdentifier") as? String,
            capturedTimeZone: (object.value(forKey: "capturedTimeZoneIdentifier") as? String)
                .flatMap(TimeZone.init(identifier:)) ?? .autoupdatingCurrent,
            createdAt: object.value(forKey: "createdAt") as? Date ?? timestamp,
            updatedAt: object.value(forKey: "updatedAt") as? Date
                ?? object.value(forKey: "correctedAt") as? Date
                ?? timestamp
        )
    }

    private static func hydrationTarget(_ object: NSManagedObject) -> HydrationTarget? {
        guard let id = object.value(forKey: "id") as? UUID,
              let raw = object.value(forKey: "unitRaw") as? String,
              let unit = HydrationUnit(rawValue: raw) else { return nil }
        return .init(
            id: id, amount: (object.value(forKey: "amount") as? NSNumber)?.doubleValue ?? 0,
            unit: unit, updatedAt: object.value(forKey: "updatedAt") as? Date ?? Date()
        )
    }

    private static func starterPackInstallation(_ object: NSManagedObject) -> StarterPackInstallation? {
        guard let id = object.value(forKey: "id") as? UUID,
              let raw = object.value(forKey: "packRaw") as? String,
              let pack = StarterPack(rawValue: raw) else { return nil }
        return .init(
            id: id,
            pack: pack,
            createdIDs: decode([StarterPackItemKind: Set<UUID>].self, from: object.value(forKey: "createdIDsData") as? Data) ?? [:],
            installedAt: object.value(forKey: "installedAt") as? Date ?? .distantPast,
            removedAt: object.value(forKey: "removedAt") as? Date
        )
    }

    private static func encode<T: Encodable>(_ value: T) throws -> Data { try JSONEncoder().encode(value) }
    private static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
