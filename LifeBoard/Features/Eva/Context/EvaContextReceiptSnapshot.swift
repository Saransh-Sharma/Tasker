import Foundation

/// What one answer was given, saved with the answer on this device.
struct EvaContextReceiptSnapshot: Codable, Equatable, Sendable {
    struct CategoryReceipt: Codable, Equatable, Identifiable, Sendable {
        let category: String
        let availability: String
        let includedCount: Int?
        let availableCount: Int?
        let sourceIDs: [String]
        var id: String { category }
    }

    let provider: EvaTurnRuntime.Provider
    let route: EvaCloudRoute
    let timestamp: Date
    /// Nil for an answer made on this device, where neither applies.
    let consentRevision: Int?
    let configurationVersion: Int?
    let categories: [CategoryReceipt]
    /// Why Eva could not read the journal. Set only when the question was
    /// about it. Optional so receipts stored before this still decode.
    var closedJournalGate: JournalEvaGate? = nil
    /// The journal days sent with this turn: ids and dates, never text.
    var journalDays: [EvaJournalCitationDay]? = nil
    /// The records themselves: titles for tasks and events, days for the
    /// journal and Health, ids for the rest. Nil in receipts stored before this.
    var items: [EvaSourceItem]? = nil
    /// Messages in the request, the question included.
    var messageCount: Int? = nil

    static func make(
        runtime: EvaTurnRuntime,
        context: EvaAssembledContext,
        question: String,
        messageCount: Int? = nil,
        timestamp: Date = Date()
    ) -> EvaContextReceiptSnapshot? {
        var receipt = make(runtime: runtime, sections: context.sections, timestamp: timestamp)
        receipt?.items = EvaSourceReader.items(in: context.sections, calendarRowIDs: context.calendarRowIDs)
        receipt?.messageCount = messageCount
        if let gate = context.journalGate, gate != .open, JournalQuestionDetector.isAboutJournal(question) {
            receipt?.closedJournalGate = gate
        }
        receipt?.journalDays = context.journalDays.isEmpty ? nil : context.journalDays
        return receipt
    }

    static func make(
        runtime: EvaTurnRuntime,
        sections: [EvaCloudContextSection],
        timestamp: Date = Date()
    ) -> EvaContextReceiptSnapshot? {
        guard runtime.usesCloud,
              let consentRevision = runtime.consentRevision,
              let configurationVersion = runtime.configurationVersion else { return nil }
        return EvaContextReceiptSnapshot(
            provider: runtime.provider,
            route: runtime.route,
            timestamp: timestamp,
            consentRevision: consentRevision,
            configurationVersion: configurationVersion,
            categories: sections.map { section in
                let ids = section.metadata?.sourceIDs.isEmpty == false
                    ? section.metadata?.sourceIDs ?? []
                    : section.payload.stableSourceIDs
                return CategoryReceipt(
                    category: section.category.rawValue,
                    availability: section.metadata?.availability ?? "complete",
                    includedCount: section.metadata?.includedCount ?? (ids.isEmpty ? nil : ids.count),
                    availableCount: section.metadata?.availableCount,
                    sourceIDs: ids
                )
            },
            items: EvaSourceReader.items(in: sections)
        )
    }

    /// The receipt of an answer made on this device.
    ///
    /// - Parameter systemPrompt: the finished prompt the model was given.
    static func onDevice(
        runtime: EvaTurnRuntime,
        systemPrompt: String,
        evidence: EvaAuthorizedEvidenceContext,
        memories: [String] = EvaMemoryDefaultsStoreV3.load().statements.map(\.text),
        messageCount: Int? = nil,
        timestamp: Date = Date()
    ) -> EvaContextReceiptSnapshot? {
        guard runtime.usesCloud == false else { return nil }
        return EvaContextReceiptSnapshot(
            provider: .offline,
            route: runtime.route,
            timestamp: timestamp,
            consentRevision: nil,
            configurationVersion: nil,
            categories: [],
            items: EvaSourceReader.items(inPrompt: systemPrompt, evidence: evidence, memories: memories),
            messageCount: messageCount
        )
    }

    var encodedData: Data? { try? JSONEncoder.evaCloud.encode(self) }
}

struct EvaContextExclusionStore: Codable, Equatable, Sendable {
    private static let defaultsKey = "eva.contextExclusions.v1"
    private(set) var keys: Set<String> = []

    static func load(defaults: UserDefaults = .standard) -> EvaContextExclusionStore {
        guard let data = defaults.data(forKey: defaultsKey),
              let store = try? JSONDecoder().decode(EvaContextExclusionStore.self, from: data) else {
            return EvaContextExclusionStore()
        }
        return store
    }

    mutating func exclude(
        category: String,
        sourceID: String,
        defaults: UserDefaults = .standard
    ) {
        keys.insert(Self.key(category: category, sourceID: sourceID))
        persist(defaults: defaults)
    }

    mutating func restore(
        category: String,
        sourceID: String,
        defaults: UserDefaults = .standard
    ) {
        keys.remove(Self.key(category: category, sourceID: sourceID))
        persist(defaults: defaults)
    }

    func contains(category: String, sourceID: String) -> Bool {
        keys.contains(Self.key(category: category, sourceID: sourceID))
    }

    func filtering(_ section: EvaCloudContextSection) -> EvaCloudContextSection {
        let category = section.category.rawValue
        let originalIDs = section.payload.stableSourceIDs
        let filteredPayload = section.payload.excludingRecords {
            contains(category: category, sourceID: $0)
        }
        let includedIDs = filteredPayload.stableSourceIDs
        let removedAnyRecord = includedIDs.count < originalIDs.count
        let originalMetadata = section.metadata
        return EvaCloudContextSection(
            category: section.category,
            payload: filteredPayload.removingRenderedOverview(if: removedAnyRecord && section.category == .planning),
            metadata: originalMetadata.map {
                EvaContextSectionMetadata(
                    availability: removedAnyRecord ? "partial" : $0.availability,
                    availableCount: $0.availableCount ?? originalIDs.count,
                    // Rows without ids cannot be left out one by one, so none were.
                    includedCount: originalIDs.isEmpty ? $0.includedCount : includedIDs.count,
                    partialReasons: removedAnyRecord
                        ? Array(Set($0.partialReasons + ["userExcludedRecords"])).sorted()
                        : $0.partialReasons,
                    sourceIDs: includedIDs,
                    selectionReasons: $0.selectionReasons,
                    freshnessAt: $0.freshnessAt
                )
            }
        )
    }

    private static func key(category: String, sourceID: String) -> String { "\(category)|\(sourceID)" }

    private func persist(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}

private extension EvaJSONValue {
    var stableSourceIDs: [String] {
        switch self {
        case .object(let object):
            let own = [object["id"], object["reference"]].compactMap { value -> String? in
                if case .string(let id) = value { return id }
                return nil
            }
            return Array(Set(own + object.values.flatMap { $0.stableSourceIDs })).sorted()
        case .array(let values):
            return Array(Set(values.flatMap { $0.stableSourceIDs })).sorted()
        default:
            return []
        }
    }

    func excludingRecords(where excluded: (String) -> Bool) -> EvaJSONValue {
        switch self {
        case .object(let object):
            let sourceID = [object["id"], object["reference"]].compactMap { value -> String? in
                if case .string(let id) = value { return id }
                return nil
            }.first
            if let sourceID, excluded(sourceID) { return .null }
            return .object(object.mapValues { $0.excludingRecords(where: excluded) })
        case .array(let values):
            return .array(values.map { $0.excludingRecords(where: excluded) }.filter { $0 != .null })
        default: return self
        }
    }

    func removingRenderedOverview(if shouldRemove: Bool) -> EvaJSONValue {
        guard shouldRemove, case .object(var object) = self else { return self }
        object["renderedOverview"] = .null
        return .object(object)
    }
}
