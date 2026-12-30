import CoreData
import LifeBoardContracts
import XCTest
@testable import LifeBoard

final class LifeBoardShortcutDeepLinkTests: XCTestCase {
    func testChatLaunchRequestCarriesATypedContextAndDecodesWithoutOne() throws {
        let dayID = UUID()
        let request = EvaChatLaunchRequest(
            prompt: "What shaped this day?",
            context: EvaLaunchContext(kind: .journalDay, recordIDs: [dayID], date: Date(timeIntervalSince1970: 100), summary: "A calm day")
        )
        let data = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(EvaChatLaunchRequest.self, from: data)
        XCTAssertEqual(decoded.context?.kind, .journalDay)
        XCTAssertEqual(decoded.context?.recordIDs, [dayID])
        XCTAssertEqual(decoded.context?.title, "About this day")
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "context")
        let legacy = try JSONDecoder().decode(EvaChatLaunchRequest.self, from: try JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(legacy.context)
        XCTAssertEqual(legacy.prompt, "What shaped this day?")
    }

    func testEvaPresentationPolicyLiftsASheetUnlessAlreadyOnEvaOrFlagOff() {
        XCTAssertEqual(EvaPresentationPolicy.decide(flagOn: true, current: .plan), .sheet)
        XCTAssertEqual(EvaPresentationPolicy.decide(flagOn: true, current: .eva), .tab)
        XCTAssertEqual(EvaPresentationPolicy.decide(flagOn: false, current: .plan), .tab)
    }

    func testLaunchContextsMapToRecordCommandsNotProse() {
        XCTAssertEqual(EvaLaunchContextMapping.invocation(for: EvaLaunchContext(kind: .day))?.id, .today)
        let projectID = UUID()
        let project = EvaLaunchContextMapping.invocation(for: EvaLaunchContext(kind: .project, recordIDs: [projectID]))
        XCTAssertEqual(project?.id, .project)
        XCTAssertEqual(project?.resolvedArgument, projectID.uuidString)
        XCTAssertNil(EvaLaunchContextMapping.invocation(for: EvaLaunchContext(kind: .task, recordIDs: [UUID()])))
    }

    func testStartFocusHandoffCarriesThePresetID() throws {
        let action = PendingShortcutLaunchAction(kind: .startFocus, presetID: "quick")
        let data = try JSONEncoder().encode(action)
        let decoded = try JSONDecoder().decode(PendingShortcutLaunchAction.self, from: data)
        XCTAssertEqual(decoded.presetID, "quick")
        // Payloads written before presets existed still decode.
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "presetID")
        let legacy = try JSONDecoder().decode(PendingShortcutLaunchAction.self, from: try JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(legacy.presetID)
        XCTAssertEqual(legacy.kind, .startFocus)
    }

    func testChatDeepLinkRoundTripsPrompt() {
        let prompt = "What should I focus on first today?"
        let url = ShortcutDeepLink.chatURL(prompt: prompt)

        XCTAssertEqual(url.absoluteString, "lifeboard://chat?prompt=What%20should%20I%20focus%20on%20first%20today%3F")
        XCTAssertEqual(ShortcutDeepLink.chatPrompt(from: url), prompt)
    }

    func testChatDeepLinkOmitsBlankPrompt() {
        let url = ShortcutDeepLink.chatURL(prompt: "   ")

        XCTAssertEqual(url.absoluteString, "lifeboard://chat")
        XCTAssertNil(ShortcutDeepLink.chatPrompt(from: url))
    }
}

final class ShortcutHandoffStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "LifeBoardShortcutTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testChatLaunchRequestStoreConsumesPendingRequest() throws {
        let request = EvaChatLaunchRequest(prompt: "Plan my day")
        let store = EvaChatLaunchRequestStore(defaults: defaults)

        try store.submit(request)

        XCTAssertEqual(store.consumePendingRequest(), request)
        XCTAssertNil(store.consumePendingRequest())
    }

    func testPendingShortcutLaunchActionStoreConsumesPendingAction() throws {
        let action = PendingShortcutLaunchAction(kind: .askEva, prompt: "Map my day")
        let store = PendingShortcutLaunchActionStore(defaults: defaults)

        try store.submit(action)

        XCTAssertEqual(store.consumePendingAction(), action)
        XCTAssertNil(store.consumePendingAction())
    }

    func testPendingShortcutLaunchActionStoreRejectsStaleAction() throws {
        let now = Date()
        let store = PendingShortcutLaunchActionStore(defaults: defaults, now: { now })
        let staleAction = PendingShortcutLaunchAction(
            kind: .startFocus,
            createdAt: now.addingTimeInterval(-601)
        )

        try store.submit(staleAction)

        XCTAssertNil(store.consumePendingAction())
    }

    func testMutationSignalStoreConsumesPendingSignal() throws {
        let taskID = UUID()
        let store = ShortcutMutationSignalStore(defaults: defaults)

        try store.submitTaskCreated(taskID: taskID)

        let signal = store.consumePendingSignal()
        XCTAssertEqual(signal?.kind, .taskCreated)
        XCTAssertEqual(signal?.taskID, taskID)
        XCTAssertNil(store.consumePendingSignal())
    }
}

final class PersistentStoreLocationServiceTests: XCTestCase {
    private var fileManager: FileManager!
    private var rootURL: URL!
    private var appGroupURL: URL!
    private var legacyURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        fileManager = FileManager.default
        rootURL = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        appGroupURL = rootURL.appendingPathComponent("app-group", isDirectory: true)
        legacyURL = rootURL.appendingPathComponent("legacy", isDirectory: true)
        try fileManager.createDirectory(at: appGroupURL, withIntermediateDirectories: true, attributes: nil)
        try fileManager.createDirectory(at: legacyURL, withIntermediateDirectories: true, attributes: nil)
    }

    override func tearDownWithError() throws {
        if let rootURL, fileManager.fileExists(atPath: rootURL.path) {
            try fileManager.removeItem(at: rootURL)
        }
        fileManager = nil
        appGroupURL = nil
        legacyURL = nil
        rootURL = nil
        try super.tearDownWithError()
    }

    func testResolvedStoreLocationPrefersAppGroupContainer() {
        let service = makeService()

        let location = service.resolvedV3StoreLocation()

        XCTAssertEqual(location.canonicalDirectoryURL.standardizedFileURL, appGroupURL.standardizedFileURL)
        XCTAssertEqual(location.legacyDirectoryURL.standardizedFileURL, legacyURL.standardizedFileURL)
        XCTAssertEqual(
            location.cloudStoreURL,
            appGroupURL.appendingPathComponent(PersistentStoreLocationService.cloudStoreFileName)
        )
        XCTAssertEqual(
            location.localStoreURL,
            appGroupURL.appendingPathComponent(PersistentStoreLocationService.localStoreFileName)
        )
        XCTAssertTrue(location.usesSharedAppGroupStore)
    }

    func testPrepareSharedStoreLocationMigratesLegacySplitStoreFiles() throws {
        let service = makeService()
        let legacyFileNames = service.v3SplitStoreFileNames()
        legacyFileNames.forEach { fileName in
            let fileURL = legacyURL.appendingPathComponent(fileName)
            XCTAssertTrue(fileManager.createFile(atPath: fileURL.path, contents: Data(fileName.utf8)))
        }

        let result = try service.prepareSharedStoreLocationForBootstrap()

        XCTAssertTrue(result.didMigrateLegacyStore)
        XCTAssertFalse(result.detectedStoreConflict)
        XCTAssertEqual(result.migratedFileNames, legacyFileNames.sorted())
        for fileName in legacyFileNames {
            XCTAssertFalse(fileManager.fileExists(atPath: legacyURL.appendingPathComponent(fileName).path))
            XCTAssertTrue(fileManager.fileExists(atPath: appGroupURL.appendingPathComponent(fileName).path))
        }
    }

    func testPrepareSharedStoreLocationSkipsMigrationWhenCanonicalStoreAlreadyExists() throws {
        let service = makeService()
        let canonicalCloudURL = appGroupURL.appendingPathComponent(PersistentStoreLocationService.cloudStoreFileName)
        let legacyCloudURL = legacyURL.appendingPathComponent(PersistentStoreLocationService.cloudStoreFileName)
        XCTAssertTrue(fileManager.createFile(atPath: canonicalCloudURL.path, contents: Data("canonical".utf8)))
        XCTAssertTrue(fileManager.createFile(atPath: legacyCloudURL.path, contents: Data("legacy".utf8)))

        let result = try service.prepareSharedStoreLocationForBootstrap()

        XCTAssertFalse(result.didMigrateLegacyStore)
        XCTAssertTrue(result.detectedStoreConflict)
        XCTAssertTrue(fileManager.fileExists(atPath: canonicalCloudURL.path))
        XCTAssertTrue(fileManager.fileExists(atPath: legacyCloudURL.path))
    }

    private func makeService() -> PersistentStoreLocationService {
        PersistentStoreLocationService(
            fileManager: fileManager,
            appGroupContainerURLProvider: { [appGroupURL] in appGroupURL },
            legacyStoreDirectoryURLProvider: { [legacyURL] in
                guard let legacyURL else {
                    fatalError("Legacy URL missing during test setup")
                }
                return legacyURL
            }
        )
    }
}

final class PersistentRuntimeInitializerTests: XCTestCase {
    func testInitializerSeedsInboxAndBackfillsTaskLifeArea() throws {
        let container = try makeInMemoryContainer()
        let context = container.viewContext

        let lifeAreaID = UUID()
        let projectID = UUID()
        let taskID = UUID()
        let seededLifeArea = NSEntityDescription.insertNewObject(forEntityName: "LifeArea", into: context)
        seededLifeArea.setValue(lifeAreaID, forKey: "id")
        seededLifeArea.setValue("Work", forKey: "name")
        seededLifeArea.setValue(Date(), forKey: "createdAt")
        seededLifeArea.setValue(Date(), forKey: "updatedAt")

        let project = NSEntityDescription.insertNewObject(forEntityName: "Project", into: context)
        project.setValue(projectID, forKey: "id")
        project.setValue("Deep Work", forKey: "name")
        project.setValue(lifeAreaID, forKey: "lifeAreaID")
        project.setValue(Date(), forKey: "createdDate")
        project.setValue(Date(), forKey: "modifiedDate")
        project.setValue(Date(), forKey: "updatedAt")

        let task = NSEntityDescription.insertNewObject(forEntityName: "TaskDefinition", into: context)
        task.setValue(taskID, forKey: "id")
        task.setValue("Finish shared store fix", forKey: "title")
        task.setValue(projectID, forKey: "projectID")
        task.setValue(Date(), forKey: "createdAt")
        task.setValue(Date(), forKey: "updatedAt")

        try context.save()

        let initializer = PersistentRuntimeInitializer()
        initializer.initialize(container: container)
        initializer.initialize(container: container)

        let lifeAreaRequest = NSFetchRequest<NSManagedObject>(entityName: "LifeArea")
        lifeAreaRequest.predicate = NSPredicate(format: "name ==[c] %@", "General")
        XCTAssertEqual(try context.count(for: lifeAreaRequest), 1)

        let inboxRequest = NSFetchRequest<NSManagedObject>(entityName: "Project")
        inboxRequest.predicate = NSPredicate(format: "id == %@", ProjectConstants.inboxProjectID as CVarArg)
        XCTAssertEqual(try context.count(for: inboxRequest), 1)

        let taskRequest = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
        taskRequest.predicate = NSPredicate(format: "id == %@", taskID as CVarArg)
        let updatedTask = try XCTUnwrap(context.fetch(taskRequest).first)
        XCTAssertEqual(updatedTask.value(forKey: "lifeAreaID") as? UUID, lifeAreaID)
    }

    private func makeInMemoryContainer() throws -> NSPersistentCloudKitContainer {
        let model = try PersistenceTestModel.model()
        guard model.entitiesByName["TaskDefinition"] != nil else {
            throw NSError(
                domain: "PersistentRuntimeInitializerTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to load TaskModelV3 from test bundles"]
            )
        }

        let container = NSPersistentCloudKitContainer(name: "TaskModelV3", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]

        var loadError: Error?
        container.loadPersistentStores { _, error in
            loadError = error
        }
        if let loadError {
            throw loadError
        }
        return container
    }
}

final class InboxTaskCaptureServiceTests: XCTestCase {
    func testCreateTaskUsesExistingInboxProject() async throws {
        let inbox = Project.createInbox()
        let projectRepository = ShortcutProjectRepositoryStub(projects: [inbox])
        let taskRepository = InMemoryTaskDefinitionRepositoryStub()
        let service = InboxTaskCaptureService(
            projectRepository: projectRepository,
            createTaskDefinitionUseCase: CreateTaskDefinitionUseCase(repository: taskRepository)
        )

        let task = try await service.createTask(
            title: "  Ship app shortcuts  ",
            details: "  Wire Siri surfaces cleanly  "
        )

        XCTAssertEqual(task.title, "Ship app shortcuts")
        XCTAssertEqual(task.details, "Wire Siri surfaces cleanly")
        XCTAssertEqual(task.projectID, inbox.id)
        XCTAssertEqual(projectRepository.createProjectCallCount, 0)
    }

    func testCreateTaskEnsuresInboxWhenMissing() async throws {
        let projectRepository = ShortcutProjectRepositoryStub(projects: [])
        let taskRepository = InMemoryTaskDefinitionRepositoryStub()
        let service = InboxTaskCaptureService(
            projectRepository: projectRepository,
            createTaskDefinitionUseCase: CreateTaskDefinitionUseCase(repository: taskRepository)
        )

        let task = try await service.createTask(title: "Capture inbox task", details: nil)

        XCTAssertEqual(projectRepository.createProjectCallCount, 1)
        XCTAssertEqual(task.projectID, ProjectConstants.inboxProjectID)
    }

    func testCreateTaskRejectsBlankTitle() async {
        let projectRepository = ShortcutProjectRepositoryStub(projects: [Project.createInbox()])
        let taskRepository = InMemoryTaskDefinitionRepositoryStub()
        let service = InboxTaskCaptureService(
            projectRepository: projectRepository,
            createTaskDefinitionUseCase: CreateTaskDefinitionUseCase(repository: taskRepository)
        )

        do {
            _ = try await service.createTask(title: "   ", details: nil)
            XCTFail("Expected blank title to throw")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Add a task title.")
        }
    }
}

private final class ShortcutProjectRepositoryStub: ProjectRepositoryProtocol, @unchecked Sendable {
    private(set) var projects: [Project]
    private(set) var createProjectCallCount = 0

    init(projects: [Project]) {
        self.projects = projects
    }

    func fetchAllProjects(completion: @escaping @Sendable (Result<[Project], Error>) -> Void) {
        completion(.success(projects))
    }

    func fetchProject(withId id: UUID, completion: @escaping @Sendable (Result<Project?, Error>) -> Void) {
        completion(.success(projects.first(where: { $0.id == id })))
    }

    func fetchProject(withName name: String, completion: @escaping @Sendable (Result<Project?, Error>) -> Void) {
        completion(.success(projects.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })))
    }

    func fetchInboxProject(completion: @escaping @Sendable (Result<Project, Error>) -> Void) {
        if let inbox = projects.first(where: { $0.id == ProjectConstants.inboxProjectID || $0.isInbox }) {
            completion(.success(inbox))
        } else {
            completion(.failure(NSError(domain: "ShortcutProjectRepositoryStub", code: 404)))
        }
    }

    func fetchCustomProjects(completion: @escaping @Sendable (Result<[Project], Error>) -> Void) {
        completion(.success(projects.filter { !$0.isInbox }))
    }

    func createProject(_ project: Project, completion: @escaping @Sendable (Result<Project, Error>) -> Void) {
        createProjectCallCount += 1
        projects.append(project)
        completion(.success(project))
    }

    func ensureInboxProject(completion: @escaping @Sendable (Result<Project, Error>) -> Void) {
        if let inbox = projects.first(where: { $0.id == ProjectConstants.inboxProjectID || $0.isInbox }) {
            completion(.success(inbox))
            return
        }

        let inbox = Project.createInbox()
        createProject(inbox, completion: completion)
    }

    func repairProjectIdentityCollisions(completion: @escaping @Sendable (Result<ProjectRepairReport, Error>) -> Void) {
        completion(.success(ProjectRepairReport(scanned: 0, merged: 0, deleted: 0, inboxCandidates: 0, warnings: [])))
    }

    func updateProject(_ project: Project, completion: @escaping @Sendable (Result<Project, Error>) -> Void) {
        completion(.success(project))
    }

    func renameProject(withId id: UUID, to newName: String, completion: @escaping @Sendable (Result<Project, Error>) -> Void) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else {
            return completion(.failure(NSError(domain: "ShortcutProjectRepositoryStub", code: 404)))
        }
        projects[index].name = newName
        completion(.success(projects[index]))
    }

    func deleteProject(withId id: UUID, deleteTasks: Bool, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        projects.removeAll { $0.id == id }
        completion(.success(()))
    }

    func getTaskCount(for projectId: UUID, completion: @escaping @Sendable (Result<Int, Error>) -> Void) {
        completion(.success(0))
    }

    func moveTasks(from sourceProjectId: UUID, to targetProjectId: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        completion(.success(()))
    }

    func isProjectNameAvailable(_ name: String, excludingId: UUID?, completion: @escaping @Sendable (Result<Bool, Error>) -> Void) {
        completion(.success(true))
    }
}

@MainActor
final class ShortcutNextTests: XCTestCase {
    func testNowAnswerUsesTheSharedChoiceWithoutSpeakingNamesByDefault() throws {
        let now = Date()
        let task = NowSelector.TaskItem(id: UUID(), title: "Renew passport")
        let event = NowSelector.Event(
            id: "private", title: "Lunch", startAt: now.addingTimeInterval(1_860), endAt: now.addingTimeInterval(3_600)
        )
        let input = NowSelector.Input(events: [event], tasks: [task])
        func answer(_ date: Date) -> ShortcutNext {
            ShortcutNext(.init(now: date, choice: NowSelector.select(input, now: date)))
        }
        let initial = answer(now)
        XCTAssertTrue(initial.title.contains(task.title))
        XCTAssertFalse(initial.dialog.contains(task.title))
        XCTAssertEqual(initial.url.absoluteString, "lifeboard://task/\(task.id.uuidString)")
        let later = answer(now.addingTimeInterval(60))
        XCTAssertEqual(later.url.absoluteString, "lifeboard://day")
        XCTAssertFalse(later.dialog.contains(event.title))
        XCTAssertNotEqual(later.url, initial.url)
    }

    func testFocusOpensItsExactSessionAndPrivateCareNeverLeavesTheApp() {
        let now = Date()
        let focus = NowSelector.Focus(sessionID: UUID(), taskID: UUID(), hasEnded: false)
        let answer = ShortcutNext(.init(now: now, choice: .focusRunning(focus)))
        XCTAssertEqual(answer.url.absoluteString, "lifeboard://focus/\(focus.sessionID.uuidString)")
        let dose = ShortcutNext(.init(now: now, choice: .dose(.init(id: UUID(), scheduledAt: now))))
        XCTAssertEqual(dose.url.absoluteString, "lifeboard://home")
        XCTAssertEqual(dose.title, "Open LifeBoard")
        XCTAssertEqual(dose.dialog, dose.title)
    }
}
