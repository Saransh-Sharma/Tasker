//
//  XCUIApplication+LaunchArguments.swift
//  LifeBoardUITests
//
//  Extension for managing app launch arguments for UI testing
//

import XCTest

extension XCUIApplication {

    // MARK: - Launch Argument Keys

    enum LaunchArgumentKey: String {
        case resetAppState = "-RESET_APP_STATE"
        case uiTesting = "-UI_TESTING"
        case disableAnimations = "-DISABLE_ANIMATIONS"
        case enableSignatureShaders = "-LIFEBOARD_ENABLE_SIGNATURE_SHADERS"
        case skipOnboarding = "-SKIP_ONBOARDING"
        case mockDate = "-MOCK_DATE"
        case mockNetworkFailure = "-MOCK_NETWORK_FAILURE"
        case disableCloudSync = "-DISABLE_CLOUD_SYNC"
        case enableDebugLogging = "-ENABLE_DEBUG_LOGGING"
        case mockInboxTasks = "-MOCK_INBOX_TASKS"
        case disableLLM = "-DISABLE_LLM"
        case testRoute = "-LIFEBOARD_TEST_ROUTE"
        case testDeepLink = "-LIFEBOARD_TEST_DEEP_LINK"
        case testSeedEstablishedWorkspace = "-LIFEBOARD_TEST_SEED_ESTABLISHED_WORKSPACE"
        /// Add Task gives a new task a deadline of today (it otherwise only
        /// schedules), so it lands in Home's Tasks card. See AddTaskSheetView.
        case testNewTasksDueToday = "-LIFEBOARD_TEST_NEW_TASKS_DUE_TODAY"
        case testSeedSearchWorkspace = "-LIFEBOARD_TEST_SEED_SEARCH_WORKSPACE"
        case testSeedRescueWorkspace = "-LIFEBOARD_TEST_SEED_RESCUE_WORKSPACE"
        case testSeedCompactRescueWorkspace = "-LIFEBOARD_TEST_SEED_COMPACT_RESCUE_WORKSPACE"
        case testSeedRescueTimelineWorkspace = "-LIFEBOARD_TEST_SEED_RESCUE_TIMELINE_WORKSPACE"
        case testSeedOverdueRescueSuite = "-LIFEBOARD_TEST_SEED_OVERDUE_RESCUE_SUITE"
        case testSeedFocusNowSuite = "-LIFEBOARD_TEST_SEED_FOCUS_NOW_SUITE"
        case testSeedFocusWorkspace = "-LIFEBOARD_TEST_SEED_FOCUS_WORKSPACE"
        case testSeedHabitBoardWorkspace = "-LIFEBOARD_TEST_SEED_HABIT_BOARD_WORKSPACE"
        case testSeedQuietTrackingWorkspace = "-LIFEBOARD_TEST_SEED_QUIET_TRACKING_WORKSPACE"
        case testSeedFullTimelineWorkspace = "-LIFEBOARD_TEST_SEED_FULL_TIMELINE_WORKSPACE"
        /// Two planned blocks that already ended, so Home's loop spine opens on
        /// the Repair stage without waiting out the drift clock.
        case testSeedDriftedPlan = "-LIFEBOARD_TEST_SEED_DRIFTED_PLAN"
        /// DEBUG-only motion review: forces the comfort profile for this launch.
        case comfortProfileCalm = "-LIFEBOARD_COMFORT_PROFILE=calm"
        case comfortProfilePlayful = "-LIFEBOARD_COMFORT_PROFILE=playful"
        /// Stages the App Group pending-capture queue so the Inbox's commit and
        /// duplicate-merge paths are reachable. Pair with
        /// `testSeedEstablishedWorkspace`: one seeded capture deliberately
        /// duplicates a task title that seed creates.
        case testSeedInboxCaptures = "-LIFEBOARD_TEST_SEED_INBOX_CAPTURES"
        case testSeedAppStoreScreenshots = "-LIFEBOARD_TEST_SEED_APP_STORE_SCREENSHOTS"
        case testExpandedAppStoreOnboarding = "-LIFEBOARD_TEST_EXPANDED_APP_STORE_ONBOARDING"
        case testPresentHabitBoard = "-LIFEBOARD_TEST_PRESENT_HABIT_BOARD"
        case testCalendarStub = "-LIFEBOARD_TEST_CALENDAR_STUB"
        case testCalendarMode = "-LIFEBOARD_TEST_CALENDAR_MODE"
        case testEvaActivationCompleted = "-LIFEBOARD_TEST_EVA_ACTIVATION_COMPLETED"
        case testOpenSetupCenter = "-LIFEBOARD_TEST_OPEN_SETUP_CENTER"
        /// Retired: the standalone cloud-setup screen no longer exists. Cloud
        /// EVA is activated inside onboarding's power-up chain. Kept as a case
        /// only so older recorded launch arguments still decode.
        case testEvaCloudSetup = "-LIFEBOARD_TEST_EVA_CLOUD_SETUP"
        case testHabitDetailEditorSupportDelayMilliseconds = "-LIFEBOARD_TEST_HABIT_DETAIL_EDITOR_SUPPORT_DELAY_MS"
        case visualFixture = "-LIFEBOARD_VISUAL_FIXTURE"
        case visualAppearance = "-LIFEBOARD_VISUAL_APPEARANCE"
        case celestialPhase = "-LIFEBOARD_CELESTIAL_PHASE"
    }

    // MARK: - Convenience Launch Methods

    /// Launch with fresh app state (reset all data)
    func launchWithFreshState() {
        launchArguments = [
            LaunchArgumentKey.resetAppState.rawValue,
            LaunchArgumentKey.uiTesting.rawValue,
            LaunchArgumentKey.disableAnimations.rawValue,
            LaunchArgumentKey.skipOnboarding.rawValue,
            LaunchArgumentKey.disableCloudSync.rawValue
        ]
        launchEnvironment[LaunchEnvironmentKey.performanceTest.rawValue] = "1"
        launch()
    }

    /// Launch with mock data for testing
    func launchWithMockData(taskCount: Int = 5, date: String? = nil) {
        var arguments = [
            LaunchArgumentKey.uiTesting.rawValue,
            LaunchArgumentKey.disableAnimations.rawValue,
            LaunchArgumentKey.skipOnboarding.rawValue,
            LaunchArgumentKey.mockInboxTasks.rawValue + ":\(taskCount)"
        ]

        if let date = date {
            arguments.append(LaunchArgumentKey.mockDate.rawValue + ":\(date)")
        }

        launchArguments = arguments
        launchEnvironment[LaunchEnvironmentKey.performanceTest.rawValue] = "1"
        launch()
    }

    /// Launch with specific date (for testing date-based features)
    func launchWithDate(_ dateString: String) {
        launchArguments = [
            LaunchArgumentKey.resetAppState.rawValue,
            LaunchArgumentKey.uiTesting.rawValue,
            LaunchArgumentKey.disableAnimations.rawValue,
            LaunchArgumentKey.mockDate.rawValue + ":\(dateString)"
        ]
        launchEnvironment[LaunchEnvironmentKey.performanceTest.rawValue] = "1"
        launch()
    }

    /// Launch with network failure simulation (for testing offline mode)
    func launchWithNetworkFailure() {
        launchArguments = [
            LaunchArgumentKey.uiTesting.rawValue,
            LaunchArgumentKey.disableAnimations.rawValue,
            LaunchArgumentKey.mockNetworkFailure.rawValue,
            LaunchArgumentKey.disableCloudSync.rawValue
        ]
        launchEnvironment[LaunchEnvironmentKey.performanceTest.rawValue] = "1"
        launch()
    }

    /// Launch with debug logging enabled
    func launchWithDebugLogging() {
        launchArguments = [
            LaunchArgumentKey.resetAppState.rawValue,
            LaunchArgumentKey.uiTesting.rawValue,
            LaunchArgumentKey.disableAnimations.rawValue,
            LaunchArgumentKey.enableDebugLogging.rawValue
        ]
        launchEnvironment[LaunchEnvironmentKey.performanceTest.rawValue] = "1"
        launch()
    }

    /// Launch with a notification route payload (for route-driven UI tests)
    func launchWithTestRoute(_ payload: String, additionalArguments: [LaunchArgumentKey] = []) {
        launchArguments = [
            LaunchArgumentKey.resetAppState.rawValue,
            LaunchArgumentKey.uiTesting.rawValue,
            LaunchArgumentKey.disableAnimations.rawValue,
            LaunchArgumentKey.skipOnboarding.rawValue,
            LaunchArgumentKey.disableCloudSync.rawValue,
            "\(LaunchArgumentKey.testRoute.rawValue):\(payload)"
        ]
        launchArguments.append(contentsOf: additionalArguments.map(\.rawValue))
        launchEnvironment[LaunchEnvironmentKey.performanceTest.rawValue] = "1"
        launch()
    }

    /// Launches a deterministic workspace that exercises Home timeline tasks, meetings, habits, projects, and life areas.
    func launchSeededTimelineWorkspace(
        calendarMode: String = "active",
        skipOnboarding: Bool = true,
        evaActivationCompleted: Bool = false
    ) {
        launchArguments = [
            LaunchArgumentKey.resetAppState.rawValue,
            LaunchArgumentKey.uiTesting.rawValue,
            LaunchArgumentKey.disableAnimations.rawValue,
            LaunchArgumentKey.disableCloudSync.rawValue,
            LaunchArgumentKey.testSeedFullTimelineWorkspace.rawValue,
            LaunchArgumentKey.testCalendarStub.rawValue,
            "\(LaunchArgumentKey.testCalendarMode.rawValue):\(calendarMode)"
        ]
        if skipOnboarding {
            launchArguments.append(LaunchArgumentKey.skipOnboarding.rawValue)
        }
        if evaActivationCompleted {
            launchArguments.append(LaunchArgumentKey.testEvaActivationCompleted.rawValue)
        }
        launchEnvironment[LaunchEnvironmentKey.performanceTest.rawValue] = "1"
        launch()
    }

    // MARK: - Launch Argument Helpers

    /// Add custom launch argument
    func addLaunchArgument(_ key: LaunchArgumentKey, value: String? = nil) {
        if let value = value {
            launchArguments.append("\(key.rawValue):\(value)")
        } else {
            launchArguments.append(key.rawValue)
        }
    }

    /// Check if launch argument is set
    func hasLaunchArgument(_ key: LaunchArgumentKey) -> Bool {
        return launchArguments.contains { $0.starts(with: key.rawValue) }
    }

    /// Launches a deterministic root/state composition for visual evidence.
    func launchVisualFixture(root: String, state: String, appearance: String? = nil, phase: String? = nil) {
        launchArguments = [
            LaunchArgumentKey.uiTesting.rawValue,
            LaunchArgumentKey.skipOnboarding.rawValue,
            LaunchArgumentKey.disableCloudSync.rawValue,
            "\(LaunchArgumentKey.visualFixture.rawValue)=\(root):\(state)"
        ]
        if let appearance {
            launchArguments.append("\(LaunchArgumentKey.visualAppearance.rawValue)=\(appearance)")
        }
        if let phase {
            launchArguments.append("\(LaunchArgumentKey.celestialPhase.rawValue)=\(phase)")
        }
        launchEnvironment[LaunchEnvironmentKey.performanceTest.rawValue] = "1"
        launch()
    }
}

// MARK: - Launch Environment Keys

extension XCUIApplication {

    enum LaunchEnvironmentKey: String {
        case testScenario = "TEST_SCENARIO"
        case testData = "TEST_DATA"
        case performanceTest = "PERFORMANCE_TEST"
    }

    /// Set launch environment variable
    func setLaunchEnvironment(_ key: LaunchEnvironmentKey, value: String) {
        launchEnvironment[key.rawValue] = value
    }

    /// Set multiple launch environment variables
    func setLaunchEnvironment(_ variables: [LaunchEnvironmentKey: String]) {
        for (key, value) in variables {
            launchEnvironment[key.rawValue] = value
        }
    }
}

extension XCUIApplication {
    /// The control that opens a foundation screen: its tab, or for the two
    /// screens outside the dock, the button that leads there.
    func foundationDestinationControl(_ destination: String) -> XCUIElement {
        switch destination {
        case "eva":
            let openEva = buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'foundation.openEva.'"))
            return openEva.allElementsBoundByIndex.first(where: \.isHittable) ?? openEva.firstMatch
        case "insights":
            buttons["foundation.destination.track"].firstMatch.tap()
            let more = buttons["foundation.more.track"].firstMatch
            if more.waitForExistence(timeout: 8) { more.tap() }
            return buttons["foundation.track.insights"].firstMatch
        default:
            return buttons["foundation.destination.\(destination)"]
        }
    }
}
