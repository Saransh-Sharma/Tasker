# LifeBoard retention pilot

**Debug only, off by default, device only.** The question is whether a new installation records useful work on two separate days of its first week. App Store 2.5.0 build 11 predates this pilot. The pilot adds no upload, production endpoint or live retention figure.

## Try it on a disposable installation

1. Open `LifeBoard.xcworkspace`. In an unshared copy of the LifeBoard scheme, choose Run, Debug and add the environment variable `LIFEBOARD_LOCAL_RETENTION_PILOT=1`. Use a fresh simulator with synthetic data. Omit seed, UI test and skip-onboarding arguments.
2. Let automatic setup appear. Enrollment requires usage sharing and the runtime product-events switch to be enabled, plus a fresh workspace with no pending first cloud import. Settings replay, resumed setup and an existing workspace cannot start a cohort. Starting at Home alone is outside this pilot.
3. Skip the first capture. Open **Settings › Privacy & data › Local retention pilot · Debug** and tap **Refresh**. Expect only **Eligible setup**. Use quick capture to save a task and immediately tap **Undo** on its receipt. Return to the panel and refresh. With no other writes, only setup should remain.
4. Save again, confirm **Day 0** and relaunch to check persistence. On the next local day, make a manual habit check-in. Expect **Day 1** and **Useful first week**. Use the scripted clocks below to test other windows.
5. Turn off **Share usage data**. The panel disappears and the pilot discards its state. Re-enabling sharing cannot reconstruct it. Remove the environment variable when finished.

## What earns a milestone

The [pilot](../../LifeBoard/Services/RetentionPilot.swift) observes successful writes from reviewed setup capture, task creation and Inbox filing, Home and Plan task completion, manual habit progress, saved journal text or media, and a manual Focus finish with at least 60 active seconds. A backdated check-in counts on the day it is made. A skip, draft, failed write, passive import or mere open earns no action. Successful receipt Undo removes that observation where wired. A later edit or deletion is a separate operation.

The [reducer](../../LifeBoard/Services/RetentionMilestones.swift) fixes the time zone, entry build and platform at start. Day 0 ends at local midnight. Foregrounding and touches can extend the first session. A gap of 30 minutes ends it. Multiple saves on one day still count as one day. Keyboard-only activity can miss a session extension. Uninstrumented entry points and saves while the protected file is inaccessible can leave gaps. A missing observation alone cannot establish abandonment.

| Name | Condition |
| --- | --- |
| `start` | Automatic fresh setup becomes interactive, including starts with no saves |
| `activated` | Qualifying save in session one |
| `firstMinute` | Session-one save within 60 seconds of start |
| `dayZero`, `dayOne`, `daySeven` | Save on exactly local day 0, 1 or 7 |
| `activatedDayOne`, `activatedDaySeven` | Activated installation also qualifies for the corresponding day |
| `usefulWeek` | Saves on at least two distinct days in days 0–6 |
| `weekFour`, `weekFourTwice` | Saves on at least one or two distinct days in days 21–27 |

For a future aggregate report, group by ISO start week, entry build and platform. Divide by all eligible starts in the same mature cohort, including silent starts. Use activated starts only for the two activated-subset rates. The maturity helper waits for the last Sunday starter in UTC−12 to finish the relevant window plus 72 hours. The Debug panel shows individual observations immediately. These measures cannot be inferred from Apple download counts.

## Reproduce the checks

From the repository root, use Swift 6 and Node 24 for the independent cross-language check. It builds the real reducer in a temporary directory. No npm installation or credentials are needed for this first command.

```sh
node --test Services/EVACloud/test/retention-crosscheck.mjs
```

The synthetic fixture expects 10 starts, 6 activations, 4 useful first weeks and 2 day-seven returns. Its 36 distinct milestones survive a day-31 replay with 36 duplicates ignored. The [test-only validator](../../Services/EVACloud/test/fixtures/retention-contract.ts) also rejects extra fields and mismatched age buckets. Run the following in a prepared npm workspace.

```sh
npm run contracts:build
npm run backend:typecheck
npm run test --workspace @lifeboard/eva-cloud -- test/retention-contract.test.ts
```

For the app suites, choose an installed iOS 26 or newer simulator from `xcrun simctl list devices available` and set `SIM_ID` to its identifier. Repeat on iPhone and iPad. Tests inject isolated pilots, so leave the scheme variable unset.

```sh
xcodebuild test -workspace LifeBoard.xcworkspace -scheme LifeBoard -testPlan Integration \
  -destination "platform=iOS Simulator,id=${SIM_ID:?Set SIM_ID first}" \
  -only-testing:LifeBoardTests/RetentionMilestoneTests \
  -only-testing:LifeBoardTests/RetentionPilotTests \
  -only-testing:LifeBoardTests/OnboardingCaptureCommitTests \
  -only-testing:LifeBoardTests/NewTaskSheetTests \
  -only-testing:LifeBoardTests/FocusActualDurationTests \
  -only-testing:LifeBoardTests/HabitLogReceiptTests \
  -only-testing:LifeBoardTests/DurableReceiptStoreTests \
  -only-testing:LifeBoardTests/ProductTelemetryContractTests
```

## Privacy and release gate

- The protected file `Application Support/LifeBoard/LocalRetention/local-v1.json` is excluded from backup. It holds local timing, cohort context, random keys and day-level observations, with no task IDs, action categories, journal content, touch coordinates or account identifiers. Keep this file out of logs, exports and support tickets.
- Observations cover days 0–27 and stop at 2,048 tokens, including undone writes. The pilot expires on day 35 at the next access. Disabling the pilot on launch, withdrawing usage sharing, disabling product events or using Delete Everything clears local state. The pilot schedules no background deletion.
- The candidate test payload contains only `schemaVersion`, `name`, `startWeek`, `entryBuild`, `platform`, `ageBucket` and a per-milestone `retryKey`. It never enters the product-events queue. The ordinary analytics identifier keeps its existing rotation.
- Before any network pilot, obtain explicit product and privacy approval. Review disclosures, consent, expiry, deletion and small-cohort suppression. Verify no send after withdrawal, no cross-app identity, late delivery, retry deduplication and corrections after Undo. Reconcile device, ingestion and aggregate counts with the same fixtures. Resolve discrepancies and document uninstrumented paths before presenting live rates.
