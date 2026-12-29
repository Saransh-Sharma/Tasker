import XCTest
@testable import LifeBoard

/// "First one done." is for something completed. Every composer used to post
/// it on save, so creating a goal, a target or a pause lit it.
final class FirstCompletionPostersTests: XCTestCase {
    /// Add a file here only when what it posts is a completed task, habit,
    /// routine or dose.
    func testOnlyCompletionsPostTheFirstOfTheDay() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("LifeBoard")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var posters: Set<String> = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            if source.contains("name: .lifeboardDailyCommitment") { posters.insert(file.lastPathComponent) }
        }
        XCTAssertEqual(posters, ["CompleteTaskDefinitionUseCase.swift", "HabitBoardViewModel.swift"])
        XCTAssertEqual(FirstLightCommitment.Source.allCases, [.habit, .task])
    }
}
