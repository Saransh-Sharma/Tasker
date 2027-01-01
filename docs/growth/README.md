# Free phase · 1 January 2027

The [Growth record](https://lifeboard-folio-review.feistypark.chatgpt.site/#growth) holds the product decisions. This directory holds the engineering handoff. The [release record](https://lifeboard-folio-review.feistypark.chatgpt.site/#release) tracks submission status separately from these tests.

| Work | Result | Next gate |
| --- | --- | --- |
| [Crash review](crash-review.md) | Seven December incidents on 2.2.2 (7) match. 2.5.0 (11) is still exposed. The signed 2.5.0 (12) archive includes fix `aba0e4bd`. | Keep build 11 on hold. Verify real background scheduling and data integrity on build 12. |
| [Retention](retention-pilot.md) | Local pilot `d99584c0` defaults off. Only scripted counts have been validated. | Review disclosure, deletion and unmatched entry points before any transport. |
| [Observation sessions](https://lifeboard-folio-review.feistypark.chatgpt.site/#growth/interviews) | Guide and score sheet prepared. No participants contacted. | Obtain permission to invite, then consent from each participant. |

## Verification

- [x] Match App Store Connect UTC counts against seven Organizer incidents. Pass all seven reconciliation tests. No crash reports or identifiable data are checked in.
- [x] Reproduce the failing callback pattern in isolation and pass four optimized callback scenarios with the patch.
- [x] Replay 36 synthetic milestones through a local TypeScript contract. Accept 36, ignore 36 retries, reject two invalid examples. Do not use fixture numbers as product metrics.
- [x] iPhone 16 simulator, iOS 26.5. All 173 selected XCTest cases passed, including the four app callback tests, 17 retention tests, save and undo integration, startup recovery, data migration and telemetry contract checks.
- [x] iPad Air 11-inch (M2) simulator, iPadOS 26.5. All 173 passed. Both Xcode result bundles list the same test IDs with zero skipped tests and zero failures.
- [ ] Test both system jobs on physical devices, including affected iOS versions. Take new reports by build after any approved rollout. Keep replacement approval and manual release separate.

The repository file-size check still reports violations outside these changes. None of the changed paths is in its failure list. Test results apply to the selection below. Neither simulator tests nor the isolated Swift harness demonstrate an actual iOS background wake.

### Repeat the selected app checks

Use a disposable simulator and the Integration plan. The plan selects temporary storage and fake services. Run from the repository root with `SIM_ID` set to the test simulator UUID.

```sh
xcodebuild test -workspace LifeBoard.xcworkspace -scheme LifeBoard -configuration Debug \
  -testPlan Integration -parallel-testing-enabled NO \
  -destination "platform=iOS Simulator,id=${SIM_ID:?Set SIM_ID first}" \
  -only-testing:LifeBoardTests/BackgroundRefreshIsolationTests \
  -only-testing:LifeBoardTests/RetentionMilestoneTests \
  -only-testing:LifeBoardTests/RetentionPilotTests \
  -only-testing:LifeBoardTests/ProductTelemetryContractTests \
  -only-testing:LifeBoardTests/CoreDataMigrationChainTests \
  -only-testing:LifeBoardTests/RecoveryActionsTests \
  -only-testing:LifeBoardTests/FocusFinishTests \
  -only-testing:LifeBoardTests/FocusTimingTests \
  -only-testing:LifeBoardTests/DurableReceiptStoreTests \
  -only-testing:LifeBoardTests/LifeBoardPlanningTrackFoundationTests/testCanonicalFocusCommandsRecoverPomodoroPublishOnceAndPersistReflection \
  -only-testing:LifeBoardTests/LifeBoardPlanningTrackFoundationTests/testFocusStartupRepairPausesExpiredRunningSessionsForExplicitOutcome \
  -only-testing:LifeBoardTests/FocusActualDurationTests \
  -only-testing:LifeBoardTests/HabitLogReceiptTests \
  -only-testing:LifeBoardTests/OnboardingCaptureCommitTests \
  -only-testing:LifeBoardTests/InboxCommitCoordinatorTests \
  -only-testing:LifeBoardTests/InboxEditCommitTests \
  -only-testing:LifeBoardTests/TrackReceiptUndoTests \
  -only-testing:LifeBoardTests/HabitPageReceiptsTests \
  -only-testing:LifeBoardTests/LifeWeaveOnboardingTests \
  -only-testing:LifeBoardTests/NewTaskSheetTests \
  -only-testing:LifeBoardTests/PhaseOneRealCoreDataMutationJourneyTests \
  -only-testing:LifeBoardTests/TaskBatchMutationCoordinatorTests
```
