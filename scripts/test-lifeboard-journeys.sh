#!/bin/bash
# Replay the 21 day and workspace journeys, the targeted regressions and the
# native audits on one explicitly selected test iPhone. UI fixtures replace
# local app data on that simulator. No clones, device erases or cloud sync.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${LB_SIM:?Set LB_SIM to the UDID of a disposable iPhone simulator}"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
xcrun simctl list devices available | grep -F "($LB_SIM)" >/dev/null
out="$(mktemp -d "${TMPDIR:-/tmp}/lifeboard-journeys.XXXXXX")"
echo "Results in $out"
base=(-workspace LifeBoard.xcworkspace -scheme LifeBoard -configuration Debug
      -testPlan AccessibilityUI -destination "platform=iOS Simulator,id=$LB_SIM"
      -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1
      -jobs 4 COMPILER_INDEX_STORE_ENABLE=NO)
xcodebuild "${base[@]}" build-for-testing
code=0
xcodebuild "${base[@]}" test-without-building -resultBundlePath "$out/Journeys.xcresult" \
    -only-test-configuration 'Default accessibility' \
    -only-testing:LifeBoardUITests/DayJourneyUITests \
    -only-testing:LifeBoardUITests/TrackingJourneyUITests \
    -only-testing:LifeBoardUITests/WorkspaceJourneyUITests \
    -only-testing:LifeBoardUITests/BriefingJourneyUITests \
    -only-testing:LifeBoardUITests/HomeCalendarModuleUITests/testCalendarPermissionPlanOffersSetupOnce \
    -only-testing:LifeBoardUITests/HomeCalendarModuleUITests/testCalendarDeniedStaysQuietInPlan \
    -only-testing:LifeBoardUITests/HabitBoardUITests/testWeekShowsWholeNameAboveMarksAtLargestText || code=$?
xcodebuild "${base[@]}" test-without-building -resultBundlePath "$out/Accessibility.xcresult" \
    -only-testing:LifeBoardUITests/MainTabAccessibilityUITests || code=$?
exit "$code"
