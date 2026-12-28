#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# Use a dedicated DerivedData directory by default. This makes the test
# baseline independent of Xcode's interactive build database, which otherwise
# produces an inconclusive lock failure rather than a test result.
DERIVED_DATA="${LIFEBOARD_TEST_DERIVED_DATA:-build/DerivedData/StructuralRefactorTests}"
BASELINE_FILE="${LIFEBOARD_TEST_BASELINE_FILE:-scripts/lifeboard-test-failure-baseline.txt}"
RESULT_BUNDLE="${LIFEBOARD_TEST_RESULT_BUNDLE:-build/test-results/LifeBoardTests.xcresult}"
DESTINATION="${LIFEBOARD_TEST_DESTINATION:-platform=iOS Simulator,name=LifeBoard Test iPhone,OS=latest}"
# One test waiting on a condition that never arrives used to hold a hosted
# runner until GitHub's six-hour limit, with no record of which test it was.
# Xcode stops a test at its allowance, records it as failed and continues.
TEST_ALLOWANCE="${LIFEBOARD_TEST_ALLOWANCE_SECONDS:-120}"
TEST_ALLOWANCE_MAX="${LIFEBOARD_TEST_ALLOWANCE_MAX_SECONDS:-600}"
# Hosted runners use UTC. Two legacy week-key migration tests hold only east of
# GMT, because the repositories resolve weeks in GMT:
#   WeeklyReviewDraftStoreTests/testFetchDraftMigratesLegacyAliasKeyToCanonicalWeekIdentity
#   CoreDataWeeklyReviewMutationRepositoryTests/testFetchPlanMigratesLegacyWeekStartAliasToCanonicalIdentity
# Run in one zone everywhere, so a result does not depend on the machine.
# xcodebuild hands TEST_RUNNER_ variables to the test host without the prefix.
export TEST_RUNNER_TZ="${LIFEBOARD_TEST_TIME_ZONE:-Asia/Kolkata}"
FAILURES_FILE="$(mktemp /tmp/lifeboard-test-failures.XXXXXX)"
SUMMARY_FILE="$(mktemp /tmp/lifeboard-test-summary.XXXXXX.json)"
BASELINE_NORMALIZED="$(mktemp /tmp/lifeboard-test-baseline.XXXXXX)"
TEST_LOG="$(mktemp /tmp/lifeboard-test-log.XXXXXX)"
trap 'rm -f "$FAILURES_FILE" "$SUMMARY_FILE" "$BASELINE_NORMALIZED" "$TEST_LOG"' EXIT

rm -rf "$RESULT_BUNDLE"
mkdir -p "$(dirname "$RESULT_BUNDLE")"

PROFILE="${LIFEBOARD_TEST_PROFILE:-full}"
PROFILE_FLAGS=()
case "$PROFILE" in
  full) ;;
  representative-redesign)
    PROFILE_FLAGS=(
      -skip-testing:LifeBoardTests/HomeCardPresentationTests/testAccessibilityPreviewRemainsMeasurableForEveryKind
      -skip-testing:LifeBoardTests/HomeCardPresentationTests/testPreviewDimensionsAndRenderEvidence
      -skip-testing:LifeBoardTests/HomeCardPresentationTests/testExportInstrumentedElementSpecifications
      -skip-testing:LifeBoardTests/TypographyTokenTests/testDisplayFontClampsToExpectedRange
      -skip-testing:LifeBoardTests/TypographyTokenTests/testTextStylesAreDynamicTypeCompatibleAndNotHelvetica
      -skip-testing:LifeBoardTests/TypographyTokenTests/testNonDisplayStylesScaleWithoutClampInLargeAccessibility
      -skip-testing:LifeBoardTests/TypographyTokenTests/testDynamicFontPreservesLayoutClassScale
      -skip-testing:LifeBoardTests/TypographyTokenTests/testEverySemanticTextRoleScalesAcrossPhonePadAndAccessibility
    )
    echo "Representative redesign profile: excludes XXXL, exhaustive sample geometry, and explicit specification exports."
    ;;
  *) echo "Unknown LIFEBOARD_TEST_PROFILE: $PROFILE" >&2; exit 2 ;;
esac

XCODEBUILD_FLAGS=(
  -workspace "LifeBoard.xcworkspace"
  -scheme "LifeBoard"
  -testPlan "Unit"
  -destination "$DESTINATION"
  -derivedDataPath "$DERIVED_DATA"
  -skipPackageUpdates
  -disableAutomaticPackageResolution
  -only-testing:LifeBoardTests
)

# The newest available simulator matching the destination's id, name and OS.
simulator_udid() {
  xcrun simctl list devices available --json | python3 -c '
import json, re, sys
want = dict(part.split("=", 1) for part in sys.argv[1].split(",") if "=" in part)
wanted_os = want.get("OS", "latest")
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(int(n) for n in re.findall(r"\d+", runtime.rsplit(".iOS-", 1)[1]))
    if wanted_os != "latest" and version != tuple(int(n) for n in wanted_os.split(".")):
        continue
    for device in devices:
        if want.get("id", device["udid"]) == device["udid"] and want.get("name", device["name"]) == device["name"]:
            found.append((version, device["udid"]))
print(max(found)[1] if found else "")
' "$DESTINATION"
}

# Boot and wait. A test launch against a simulator that is still starting can
# open the app without its test bundle, and Xcode then waits eight minutes for
# a connection that never comes.
restart_simulator() {
  local udid
  udid="$(simulator_udid)"
  [[ -n "$udid" ]] || return 0
  xcrun simctl shutdown "$udid" 2>/dev/null || true
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
}

run_tests() {
  rm -rf "$RESULT_BUNDLE"
  xcodebuild "${XCODEBUILD_FLAGS[@]}" \
    -parallel-testing-enabled NO \
    -test-timeouts-enabled YES \
    -default-test-execution-time-allowance "$TEST_ALLOWANCE" \
    -maximum-test-execution-time-allowance "$TEST_ALLOWANCE_MAX" \
    ${PROFILE_FLAGS[@]+"${PROFILE_FLAGS[@]}"} \
    -resultBundlePath "$RESULT_BUNDLE" \
    test-without-building 2>&1 | tee "$TEST_LOG"
}

xcodebuild "${XCODEBUILD_FLAGS[@]}" build-for-testing

restart_simulator
set +e
run_tests
XCODEBUILD_STATUS=$?
if [[ $XCODEBUILD_STATUS -ne 0 ]] && grep -Fq "hung before establishing connection" "$TEST_LOG"; then
  # No test ran, so this hides no failure. Any other error is final.
  echo "The test host never connected. Restarting the simulator and trying once more."
  restart_simulator
  run_tests
  XCODEBUILD_STATUS=$?
fi
set -e

if [[ ! -d "$RESULT_BUNDLE" ]]; then
  echo "error: xcodebuild did not produce $RESULT_BUNDLE" >&2
  exit "$XCODEBUILD_STATUS"
fi

xcrun xcresulttool get test-results tests --path "$RESULT_BUNDLE" --compact > "$SUMMARY_FILE"
python3 - "$SUMMARY_FILE" "$FAILURES_FILE" <<'PY'
import json
import os
import pathlib
import sys

payload = json.loads(pathlib.Path(sys.argv[1]).read_text())
failures = set()
messages = []
test_count = 0

def visit(node):
    global test_count
    if not isinstance(node, dict):
        return
    if node.get("nodeType") == "Test Case":
        test_count += 1
        if node.get("result") == "Failed":
            name = node.get("nodeIdentifier") or node.get("name")
            failures.add(name)
            reasons = [child.get("name", "") for child in node.get("children", [])
                       if child.get("nodeType") == "Failure Message"]
            messages.append(f"{name}: {' / '.join(reasons)[:300]}")
    for child in node.get("children", []):
        visit(child)

for root in payload.get("testNodes", []):
    visit(root)

if test_count == 0:
    raise SystemExit("xcresult contained no LifeBoardTests test cases")

pathlib.Path(sys.argv[2]).write_text("\n".join(sorted(failures)) + ("\n" if failures else ""))
print(f"LifeBoardTests executed: {test_count}; failed methods: {len(failures)}")
if messages and os.environ.get("GITHUB_ACTIONS") == "true":
    # Hosted logs need a signed-in reader. An annotation names the tests on
    # the check itself. Workflow commands escape these three characters.
    text = "\n".join(sorted(messages)[:40])
    text = text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    print(f"::error title={len(failures)} unit tests failed::{text}")
PY

if [[ "${UPDATE_LIFEBOARD_TEST_BASELINE:-0}" == "1" ]]; then
  cp "$FAILURES_FILE" "$BASELINE_FILE"
  echo "Updated $BASELINE_FILE"
  exit 0
fi

if [[ ! -f "$BASELINE_FILE" ]]; then
  echo "error: missing failure baseline: $BASELINE_FILE" >&2
  exit 1
fi

rg -v '^\s*(#|$)' "$BASELINE_FILE" | sort -u > "$BASELINE_NORMALIZED" || true
if ! diff -u "$BASELINE_NORMALIZED" "$FAILURES_FILE"; then
  echo "error: LifeBoardTests failures differ from the checked-in baseline." >&2
  echo "Fix unexpected failures; when legacy failures are repaired, regenerate and reduce the baseline explicitly." >&2
  exit 1
fi

if [[ $XCODEBUILD_STATUS -ne 0 && ! -s "$FAILURES_FILE" ]]; then
  echo "error: xcodebuild failed without a baselined test failure." >&2
  exit "$XCODEBUILD_STATUS"
fi

echo "✅ LifeBoardTests ($PROFILE profile) result matches the explicit legacy-failure baseline."
