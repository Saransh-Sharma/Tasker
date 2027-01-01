# LifeBoard crash review · 1 January 2027

**Hold 2.5.0 build 11.** The original submission contains the background refresh fault. The replacement archive, [2.5.0 build 12](https://github.com/Saransh-Sharma/Tasker/commit/c5d9bb7f), includes the fix. See the [private release record](https://lifeboard-folio-review.feistypark.chatgpt.site/#release) for Apple’s current status. Keep release manual.

## Evidence

- [x] Reconcile App Store Connect and Xcode Organizer for 2–31 December 2026 UTC. All seven App Store events map to seven distinct incidents in 2.2.2 (7). One occurred on each of 11, 13 and 14 December on iOS 27.2 and 18, 26, 27 and 30 December on iOS 27.3. Seven incidents do not establish a device count.
- [x] Inspect the faulting threads. Five reports appeared under `NO_CRASH_STACK` but contained symbolicated frames. Those five and the other two show the same SIGTRAP during delivery of a background task. The dispatch queue assertion and Swift isolation check occur in `AppDelegate.registerBackgroundTasks()` closure 1 at offset +100, before the refresh body runs. Two failures occurred in the first second after launch. A matching 1 January incident falls outside the comparison.
- [x] Verify the archived arm64 executable against its matching dSYM and [submitted source](https://github.com/Saransh-Sharma/Tasker/blob/982e5264/LifeBoard/AppDelegateBackgroundRefresh.swift#L9-L28). Both registrations pass a nil queue. Both forward into a shared closure that obtains `MainActor.shared` and calls `swift_task_isCurrentExecutor` with the same +100 return address. This confirms exposure in build 11 by binary inspection. The merged symbol alone cannot distinguish the scheduled task.
- [x] Patch both registrations. Use explicit main delivery and a sendable handler that installs expiration before asking the main actor for the writable store. Complete exactly once even if expiration wins. Remove the unused daily brief registration from the permitted list.
- [x] Reproduce the executor trap in an isolated Swift 6 child. [Exercise the patch](../../scripts/growth/README.md) with foreground and background delivery, expiration before completion, and 64 concurrent attempts to finish.
- [x] Verify the signed Release archive for iPhone and iPad. The app, share extension and widget extension report 2.5.0 (12). The app has the two expected identifiers and background fetch mode. The release executable omits the Debug pilot switch and the isolated test app.
- [x] Compare the optimized arm64 callbacks. Build 11 calls `swift_task_isCurrentExecutor` at +96 and `swift_task_reportUnexpectedExecutor` at +132. The old merged entry point is gone from build 12. Neither direct call appears in the new sendable entry point. This verifies the change in code generation. A real system delivery needs separate testing.
- [x] Verify the same adapter in an isolated physical-device harness on iPhone 15 Plus (iOS 27.2.1) and iPad (iPadOS 27.0). Both passed all six synthetic paths on two launches, preserved the fixture and accepted both scheduling requests. The OS did not deliver a background wake during the test. The harness used a separate app container.
- [ ] Before a replacement ships, verify both occurrence and reminder delivery, expiration and exactly-once completion on cold and warm launches. Check that saved work survives reopening. Monitor the replacement build separately after release.

## Verify the archived executables

1. Check the product and the dSYM with `xcrun dwarfdump --uuid`. Require matching arm64 UUIDs within each archive. Verify signing with `codesign --verify --deep --strict` on the archived app.
2. Run `xcrun nm -n` on each dSYM’s DWARF file and pipe through `xcrun swift-demangle`. In 11, find the merged `BGTask` closure in `AppDelegate.registerBackgroundTasks()`. In 12, find the synchronous sendable request closure in `BackgroundRefreshExecution.handler`. Use the next symbol to bound the function. Exclude nested closures and async resume thunks.
3. Disassemble the matching app executable using `xcrun llvm-objdump --disassemble --start-address=… --stop-address=…`. Resolve the direct branch targets with the same executable’s `xcrun otool -Iv` stub table. The return address is four bytes after the call on arm64. Checking for executor checks across the entire app would include unrelated, valid isolation checks.

## Repeat locally

In App Store Connect, filter Crashes to the release or confirm the app-wide counts all belong to it. Export the daily English `Date,Crashes` CSV. It has no version column. In Xcode Organizer, open every crash group for that version over the period to download the examples. Keep originals outside the checkout.

```sh
python3 -B scripts/test_reconcile_lifeboard_crashes.py
python3 -B scripts/reconcile_lifeboard_crashes.py \
  --export "$HOME/Downloads/lifeboard__ai_daily_planner-crashes-20260705-20261231.csv" \
  --version 2.2.2 --build 7 --start 2026-12-02 --end 2026-12-31
```

The script reads the local LifeBoard Organizer cache by default. Use `--reports DIRECTORY` for an alternate folder of Apple text `.crash` reports. It filters by app, distributor, version and build, converts dates to UTC, and deduplicates by incident ID in memory. Only daily counts and release details go to stdout. Exit 0 means counts match each day, 1 means a discrepancy and 2 means invalid inputs. Inspect any unclassified events separately. An empty or incomplete sample set cannot establish that a fix worked.

## Device checklist for the replacement

Use a disposable workspace. Save one overdue reminder, one recurring task and one unrelated journal entry. Record counts and schedule before each run. Use a development build on a consenting test device. Verify that both permitted jobs register at launch. Test the OS-delivered refresh separately from tests that invoke the handler directly.

| Case | Check |
| --- | --- |
| Cold launch with protected data unavailable | No failure entering the handler. A timed-out or unavailable store ends in a single failure. Unlocking reveals the original data. |
| Warm occurrence refresh twice | The expected occurrence appears once. Completed items stay complete. |
| Reminders enabled, then disabled | The enabled refresh reconciles the reminder. A later disabled job finishes safely without making changes. |
| Expire before readiness or during a write | A single completion and no extra pipeline stages. Allow any in-flight write to settle before comparing data. |
| Both jobs requested | Inspect accepted and rejected requests. Check rescheduling for starvation, and treat any scheduling conflict separately from the confirmed isolation failure. |
| Relaunch offline | Verify each test item, reminder state and journal body. Record counts and the build only. |

Include both cold and warm paths on iPhone and iPad. Capture the OS, candidate build, identifier, completion outcome and any failed precondition. Keep personal reports and task content out of shared logs. Audit notification delegate isolation separately if a different crash stack appears.
