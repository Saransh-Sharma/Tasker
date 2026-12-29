import Compression
@preconcurrency import CoreData
import XCTest
@testable import LifeBoard

/// Real stores on disk, always in a new temporary folder. Nothing here can
/// reach the app's own data.
struct DataControlTestStore: Sendable {
    let root: URL
    let container: NSPersistentCloudKitContainer

    var group: URL { root.appendingPathComponent("group", isDirectory: true) }
    var workspace: URL { root.appendingPathComponent("export", isDirectory: true) }
    var recordings: URL { root.appendingPathComponent("recordings", isDirectory: true) }

    static func make() async throws -> DataControlTestStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataControl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("recordings"), withIntermediateDirectories: true
        )
        return DataControlTestStore(root: root, container: try await open(root))
    }

    /// Opens the stores in `root` the way a launch does.
    static func open(_ root: URL) async throws -> NSPersistentCloudKitContainer {
        let service = PersistentStoreBootstrapService(
            storeLocationService: PersistentStoreLocationService(
                appGroupContainerURLProvider: { root.appendingPathComponent("group", isDirectory: true) },
                legacyStoreDirectoryURLProvider: { root.appendingPathComponent("legacy", isDirectory: true) }
            ),
            cloudKitRuntimeContextProvider: { CloudKitRuntimeContext(environment: [:], arguments: [], isSimulator: false) },
            enableCloudKitContainerOptions: false
        )
        guard case .ready(let container) = await service.bootstrapV3PersistentContainer().state else {
            throw CocoaError(.fileReadUnknown)
        }
        return container
    }

    static func close(_ container: NSPersistentContainer) {
        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores { try? coordinator.remove(store) }
    }

    func remove() {
        Self.close(container)
        try? FileManager.default.removeItem(at: root)
    }

    /// Adds one record. Types that both stores can hold go in the device-only
    /// one unless `configuration` says otherwise.
    @discardableResult
    func add(
        _ entity: String, id: UUID = UUID(), _ values: [String: any Sendable] = [:], in configuration: String? = nil
    ) async throws -> UUID {
        let context = container.newBackgroundContext()
        try await context.perform {
            let coordinator = try XCTUnwrap(context.persistentStoreCoordinator)
            let stores = ExportRecordReader.stores(holding: entity, in: coordinator)
            let store = try XCTUnwrap(stores.first { configuration == nil || $0.configurationName == configuration })
            let object = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
            context.assign(object, to: store)
            if object.entity.attributesByName["id"]?.attributeType == .UUIDAttributeType { object.setValue(id, forKey: "id") }
            for (key, value) in values { object.setValue(value, forKey: key) }
            try context.save()
        }
        return id
    }

    /// Two records in every list any export file holds. One of the two projects
    /// is a template, and the template tasks are in it.
    func seedEveryKind() async throws {
        let template = UUID()
        for section in ExportKind.allCases.flatMap(\.sections) {
            for index in 1...2 {
                var id = UUID()
                var values: [String: any Sendable] = [:]
                if let prefix = section.sourcePrefixes.first { values["source"] = "\(prefix)2026-12-2\(index)" }
                if section.isTemplateTasks { values["projectID"] = template }
                if section.entityName == "Project", index == 2 {
                    id = template
                    values["templateID"] = template
                    values["isArchived"] = true
                }
                try await add(section.entityName, id: id, values)
            }
        }
    }

    /// Raw rows by type, template tasks included: a wipe may not hide any.
    static func rows(in container: NSPersistentContainer) async throws -> [String: Int] {
        let context = container.newBackgroundContext()
        return try await context.perform {
            guard let coordinator = context.persistentStoreCoordinator else { return [:] }
            var rows: [String: Int] = [:]
            for entity in coordinator.managedObjectModel.entities.compactMap(\.name) {
                for store in ExportRecordReader.stores(holding: entity, in: coordinator) {
                    let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                    request.affectedStores = [store]
                    rows[entity, default: 0] += try context.count(for: request)
                }
            }
            return rows.filter { $0.value > 0 }
        }
    }

    func archiver(
        settings: @escaping @Sendable () -> [[String: Any]] = { [["key": "week", "value": "Monday"]] }
    ) -> ExportArchiver {
        ExportArchiver(container: container, workspace: workspace, recordings: recordings, settings: settings)
    }

    var workspaceIsEmpty: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: workspace.path)) ?? []).isEmpty
    }
}

/// Reads a zip back, so the round trip tests the file a person gets.
enum TestZip {
    /// Contents by path, without the outer folder.
    static func files(in url: URL) throws -> [String: Data] {
        let bytes = [UInt8](try Data(contentsOf: url))
        func number(_ offset: Int, _ size: Int) -> Int {
            (0..<size).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
        }
        let endMark: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
        let end = try XCTUnwrap(stride(from: bytes.count - 22, through: 0, by: -1).first {
            Array(bytes[$0..<($0 + 4)]) == endMark
        })
        var entry = number(end + 16, 4)
        var files: [String: Data] = [:]
        for _ in 0..<number(end + 10, 2) {
            let method = number(entry + 10, 2)
            let packed = number(entry + 20, 4)
            let size = number(entry + 24, 4)
            let nameLength = number(entry + 28, 2)
            let local = number(entry + 42, 4)
            let name = String(decoding: bytes[(entry + 46)..<(entry + 46 + nameLength)], as: UTF8.self)
            let start = local + 30 + number(local + 26, 2) + number(local + 28, 2)
            let path = name.split(separator: "/").dropFirst().joined(separator: "/")
            if name.hasSuffix("/") == false, path.isEmpty == false {
                let raw = Data(bytes[start..<(start + packed)])
                files[path] = method == 0 ? raw : try inflate(raw, size: size)
            }
            entry += 46 + nameLength + number(entry + 30, 2) + number(entry + 32, 2)
        }
        return files
    }

    private static func inflate(_ data: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        var output = [UInt8](repeating: 0, count: size)
        let input = [UInt8](data)
        let written = compression_decode_buffer(&output, size, input, input.count, nil, COMPRESSION_ZLIB)
        guard written == size else { throw CocoaError(.fileReadCorruptFile) }
        return Data(output)
    }

    static func list(_ name: String, in kind: ExportKind, from files: [String: Data]) throws -> [[String: Any]] {
        let data = try XCTUnwrap(files[kind.fileName], "\(kind.fileName) is not in the archive")
        let file = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(file[name] as? [[String: Any]], "\(kind.fileName) has no \(name)")
    }
}
