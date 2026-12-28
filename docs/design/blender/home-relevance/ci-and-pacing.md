# Post-submission checks, December 28

These changes follow the 2.3.1 (9) submission. The submitted binary is unchanged.

## Guardrails

The original import scanner asked Swift for one parse tree per batch of 100 paths. A file move could change which imports the guard saw. The check now marks every input as primary, checks for missing trees and bounds each batch to 16 inputs. The host already links the transcription product. Only the module imports and dictation controller can import it directly in the host. Navigation and Track use the existing controller. Health storage, app persistence, simulator seeders and the composition root now own their respective dependencies. Journal draws its PDF on the main actor apart from the repository. The first regrouping excluded three app-only files inside Persistence. The code generation guard correctly rejected this on d1a3e9d9. The corrected layout keeps the entire Persistence tree package-owned, moves cross-feature invalidation into Sync/Data and keeps synthetic Home fixtures in Home/Data. The existing copy rule for the Core Data entity name follows the ledger out of RootTransition. Synthetic journal and planning examples use concrete language. These fixtures are for the disposable simulator only.

Home card source groups and private Eva day actions fit the existing directory limits. The isolation test enumerates nested preview sources. Changed file-size and launch entries follow the same files with the same limits. Independent product builds select the canonical workspace with its checked-in lock.

## Frozen contracts

Reconstructed the scanner output at the previous snapshot revision (29e7ab40), the branch point (27fd568) and this rendering branch. The first matched the old hashes. The latter two produced identical sorted contracts, including all six changes below. The new snapshot records changes already present on the base branch. No store, migration, routing or keychain code changes are required by the rendering work.

| Set | Counts | Compatibility review |
| --- | --- | --- |
| Storage | 573 → 588 | The legacy guest bootstrap key still has a read and removal path. Four temporary focus timer keys disappeared with the former focus use case. Persisted command sessions are now canonical. This comparison does not establish restoration of in-flight legacy timers. |
| Coding and raw values | 251 → 276 | Includes the V3 model additions and changed Insights tab labels. The lexical scan also captures UI strings. |
| Core Data names | 3,953 → 4,621 | All 668 additions belong to the Eva decision loop and habit progress versions. No old names dropped. |
| App group files | 8 → 9 | Added HabitAmountActionCommand.json. All previous names remain. |
| Deep links | 18 → 32 | Includes placeholders and comments. AppRouter still handles a bare habit ID as well as the newer habit form despite the missing literal prefix. |
| Router strings | 107 → 108 | Includes error copy and preset and start parameters. |

## Eva Cloud checks

A clean installation initially reported 22 audit findings including two critical findings. A forced dependency update failed worker compatibility checks. Migrating to the current Cloudflare Vitest plugin and a compatible Wrangler removed the need for those overrides. The clean install passed the audit with zero findings, 18 contract tests and 75 worker tests, type checking, lint, build, marketing verification and a staging dry run. No service was deployed. The marketing icon uses the existing 180-pixel app icon.

## Frame delivery

The first Home control averaged 22.19 fps but missed the gap gate. Its 151.663 ms interval included a 140.482 ms offer gap. The timer was 96.154 ms late. GPU execution took 0.089 ms and the completion callback reached observation in 0.070 ms. This run overlapped dependency preparation. Eva reached 22.23 fps with a 67.048 ms maximum gap.

The second control ran without building, recording or taking screenshots. It showed a different failure. Home waited 91.102 ms for a drawable at its worst gap. Eva waited 113.839 ms. Their timers were only about 1 ms late. Eva History waited 163.279 ms, with 187 waiting poses replaced across the sample. Track, Care, Insights and Eva settings passed. Plan failed at 100.320 ms. No rendering detail was reduced.

### Renderer changes

- A wait longer than one idle interval can return a drawable for a pose that is already several ticks old. When a queued pose is at least two interactive intervals newer and its height and quality agree, the worker encodes that pose into the acquired drawable. A single slightly delayed pose remains queued. The original submission owns the full acquisition wait, the command buffer and the completion. Consuming a waiting pose increments both skippedBusy and refreshedPoses. A refresh never adds a completion. A subsequent offer can wait in the same one-slot mailbox. Temporal history still advances exactly once per encoded frame.
- Clock ticks publish the sampled illumination directly after the layer transaction. Layout defers publication and checks window, clock and sample identity. The orb invalidates its layout only for a changed diameter scale. Each cloud bank shares one wind sample. The six birds retain the same cubic flap envelope.
- Debug snapshots freeze samples and CPU endpoints before handing formatting, sorting and a single pass over the windows to the existing serial writer. This removes reporting work from the measured main actor. The first Home spike did not coincide with a marker, so reporting alone cannot explain it.
- New receipts include main-thread CPU time since the last wake alongside wall time. A long awake interval alone does not distinguish execution from blocking or host contention. These are run-loop landmarks, not a breakdown of SwiftUI or Core Animation internals. Completion delay counts use a 45 ms threshold by stage, include the trailing partial window and may overlap. The rate gate still uses only complete five-second windows, all boundary gaps and the actual source events. The hardware verifier still requires drawable presentations.

The simulator measures command completion observed on the main actor. It cannot establish device presentation, battery, gesture or model performance. The [numeric reports](pacing-followup.json) retain failed checks and later measurements separately. All rates use 590 × 1278 with the same artwork and shader hashes.

## Qualification log

- The first simulator test build caught the accidental SwiftPM inclusion of app-only sources. An intermediate correction compiled but failed the package ownership rule. With the app-only files moved, the unchanged code generation and ownership check passed across 25 models. The lexical rule for the entity name moved with its source. The font baseline decreased from 17 to 16, bringing total recorded SwiftLint errors to 57.
- The first selected run passed 185 unit tests. The second build passed 183 of 185. Deferred and zero-delay Eva preparation both ran after their tests had sampled the call count. A deferred request previously started its delay only when its actor task ran. A cancelled sleeper could also clear a newer task handle. The replacement uses a continuous deadline from the request, avoids the extra yield on immediate requests and lets the cancelling owner clear its handle. The final build passed 186 tests, including the original timing assertions and the new replacement cancellation regression. These use synthetic preparation handlers and say nothing about model throughput.
- The UI run passed 12 of 13 tests. Home showed actionable work on a closed day. Large type, draft protection, guide dismissal, typing, keyboard, privacy, return navigation, long task scrolling and the onboarding data-use path passed. On the first Plan open-day run the time block button was found and tapped, but the composer never appeared. The failure hierarchy showed the canvas. Three unchanged repeats on the corrected layout passed. No cause is established. The full UI run preceded the prewarm adjustment.
- The timing tools passed 26 Python tests. Runtime verification covered 444 assets and 88 lighting datasets. Dimensions, alpha and timelines matched for 125 images and 214 Lottie frames. The ambient surface verifier passed. The first Home catalog attempt lacked the native specifications in the sparse checkout. With references available, the integrity check found zero errors across 228 entries. The historical catalog records 462 pending tasks, including retired artwork work. No tile illustration was added back.

## Eva history

The first revised sweep still failed Home, Eva, Plan and history. Home and Eva had a combined 82 drawable waits over 45 ms with no such delays in the other measured stages. Plan had a 307.148 ms gap including a 235.732 ms wait for the main actor. History had 112 long drawable waits in 14 seconds. These are different failure paths.

Conversation rows now use the elevated reading surface with a single outline. Floating controls retain glass. History derives its visible rows once and computes search snippets only when needed. A pending deletion stays out of both lists until Undo. The list and snippets use trimmed, case-insensitive and diacritic-insensitive matching. The first message is found by timestamp without sorting the entire transcript for each row. Empty history lets the user return to the composer without replacing the current chat. Empty search offers a clear action. Both states can scroll at accessibility sizes.

The following images use the same simulator at 393 points. The row surfaces remove the reflective edges and keep the date on solid paper in both appearances. The landscape, celestial motion, authored header art, search field and native controls remain.

| Before | After |
| --- | --- |
| <img width="284" alt="Light chat history with glass rows" src="chats-morning-light-before.png"> | <img width="284" alt="Light chat history with solid rows" src="chats-morning-light-after.png"> |
| <img width="284" alt="Dark chat history with glass rows" src="chats-night-dark-before.png"> | <img width="284" alt="Dark chat history with solid rows" src="chats-night-dark-after.png"> |

In the 21-second Night fixture, the first two builds averaged 8.79 and 8.29 fps. The history revision reached 22.29 fps with 111 and 112 frames in the two complete windows. Its gap fell from 200.87 to 55.94 ms. CPU fell from 32.96% to 3.81% of one host core. No drawable wait exceeded 45 ms. This comparison changes both row material and query work and cannot isolate either change on its own.

### Repeated measurements

The ten-route sweep on the history revision recorded 6,177 completions in 278 measured seconds. All 48 complete five-second windows had at least 111 frames. The primary launch markers were 90 seconds and all other markers were 21 seconds. No screen changed resolution, replaced a waiting pose or reduced detail. The inset is excluded from these totals.

| Screen | Mean fps | Minimum frames in 5 s | Largest gap in ms | GPU p95 in ms | Host core % |
| --- | ---: | ---: | ---: | ---: | ---: |
| Home | 22.22 | 111 | 56.69 | 0.139 | 3.71 |
| Eva | 22.22 | 111 | 59.00 | 0.134 | 3.48 |
| Chat history | 22.29 | 111 | 55.94 | 0.125 | 3.81 |
| Plan | 22.21 | 111 | 54.66 | 0.126 | 6.87 |
| Track | 22.21 | 111 | 55.79 | 0.151 | 3.71 |
| Insights | 22.21 | 111 | 54.60 | 0.142 | 3.65 |
| Care | 22.21 | 111 | 59.67 | 0.155 | 3.57 |
| Quick Capture | 22.21 | 111 | 54.78 | 0.127 | 3.21 |
| Eva settings | 22.21 | 111 | 58.23 | 0.124 | 3.27 |
| Look & Feel | 22.21 | 111 | 56.14 | 0.136 | 3.24 |

The Look & Feel inset had its own session in the same launch. Its 321 × 184 point preview rendered at 482 × 276 pixels, full quality, 22.21 fps and 55.99 ms maximum gap. Both windows contained 111 frames.

Reinstalling the unchanged earlier refined binary for the same 21-second history fixture also produced 22.21 fps, a 54.26 ms maximum gap and 3.91% host CPU. Executable, shader and asset hashes matched the earlier run. This reversal shows the large apparent performance improvement is confounded. The row change stands on contrast, reading stability and search behavior. The measurements do not establish a fix for intermittent stalls.

A subsequent 90-second marker on the history binary reached 22.23 fps, a 58.19 ms maximum and 4.07% host CPU. The final search adjustment gives matching snippets the same solid background and uses the trimmed query to choose the empty-state action. The unfiltered comparison above predates that adjustment.

### Visible motion

Separate 27-second recordings showed movement in the lake, flock and celestial disc at 21 and 25 seconds. Both titles retained all sampled ink at those timestamps. The first Home recording exceeded the 1% out-of-order limit and is rejected for visible rate. The repeat excluded two frames and passed the ordering check. At a mean luminance change threshold of 0.5 the four five-second bins beginning at second five measured 22.8, 23.2, 22.6 and 22.4 updates per second on Home. Eva measured 20.4, 21.2, 19.6 and 21.2. These are compression-sensitive pixel changes in a crop, separate from the Metal completion gate. See all three thresholds and sampled regions in the numeric report. The video decoder now ignores stdin so a piped test script cannot accidentally send it commands.

### Regression checks

The first history test run had one failure out of 187. The thread filter did not return “café” when searching for “CAFE”. After rebuilding with matching case and accent rules, all 187 selected ReleaseQualification unit tests passed. The first targeted UI pass reached Plan but failed to leave Home for Eva. Both the Eva Applied Changes route and Plan block composer passed in the next two-test run. A repeat pass provides no explanation for the earlier navigation failures.

Adding a reading surface to snippets briefly put the chat view two lines over its 400-line type limit. Removing redundant comments brought it back under the unchanged limit. The import checker passed several runs, then Swift 6.3.3 crashed while looking up an inherited type in Track. It now discards output from a signalled batch and requires every input in that batch to parse separately. The full check passed for 1,346 files and 29 modules. A small local fixture exercised clean input, batch termination, a forbidden import after termination, an isolated crash, a missing parse tree and an ordinary diagnostic. The latter four must all fail the guard.

### Hosted checks

On [a783394a](https://github.com/Saransh-Sharma/Tasker/actions/runs/52258316028/job/161605724963), GitHub passed target membership, the import graph, the structural and contract checks, and all nine core package builds in both configurations. The final guard rejected the tracked flowctl shim. The installer had treated any executable as an existing installation. No distribution URL or digest was configured. The dependent tests, screenshot and performance jobs were skipped. The [worker verification job](https://github.com/Saransh-Sharma/Tasker/actions/runs/52258316047/job/161605732184) and the generic iOS build passed.

The current AGENTS.md makes external tracking optional. Commit 78be92f9 removed this dependency before the workflow rewrite in 586274f8 brought it back. CI now exercises the real installer and verifier in a temporary directory. An unconfigured runner must reject both a shim and an automatic fallback. A configured runner needs both settings and must download, authenticate and run the distribution. The local scripts and the ban on accepting a shim in CI are unchanged. Local tests covered absent settings, both partial configurations, bad checksum, shim output, missing version output and a digest-matched test executable. No production distribution was supplied or tested.

Both full baseline jobs now specify the same iPhone 17 runtime choice as the hosted preflight. Their previous default referenced a custom local simulator that neither runner creates. The full profile and failure baseline are unchanged.

### Reading a failure

The new `peakDeltasUs` field compares stage durations on the two frames that bound the largest interior gap. Each entry is the duration on the second frame minus that on the first. Add the entries, including the spacing of the timer deadlines or the offers, to recover the observed gap in microseconds. A negative change shortens the gap. A large deadline separation can include skipped poses. Do not interpret that separation as a late timer. Earlier runs in this report use the same calculation on the saved endpoint pairs.

For presentations, the final interval runs from GPU end to the presentation timestamp when GPU end is available. The decomposition never adds callback or actor delay to device presentation time. For completions, it splits time from GPU end through the callback, probe lock, mailbox, enqueue and main actor. This uses the same samples as the existing overlapping intervals. There is no timing pair on an edge-only maximum. The gate still counts it.

| Trial and screen | Gap in ms | What changed between frames |
| --- | ---: | --- |
| Control Home | 151.663 | Timer lateness increased by 95.466 ms. |
| Quiet Home | 116.055 | Drawable acquisition took 59.836 ms longer. |
| Quiet Eva | 129.517 | Drawable acquisition took 82.548 ms longer. |
| Refined Plan | 307.148 | Enqueue to actor entry grew by 235.633 ms. |
| Refined history | 200.867 | Deadlines were 180 ms apart and drawable acquisition grew by 20.414 ms. |
| Final sweep Home | 129.626 | GPU end to callback rose from 0.661 ms to 86.139 ms. |

Final sweep Home had only one completion delay over 45 ms. Offers were 44.217 ms apart. On the later frame, drawable acquisition took 0.038 ms, GPU execution 0.105 ms, and callback to main observation 0.157 ms. The measured delay occurred before the callback entered app code. The simulator cannot tell us when a device would display this frame. A busy wait on the render worker would consume CPU and change the measurement. Keep the asynchronous completion path and the unchanged failure.

### Final binary

The final sweep reversed the launch order, starting with Eva. It recorded 6,177 completions over 278 seconds. All 48 complete windows had at least 111 frames. All routes used full detail, the original resources and the same 590 × 1278 resolution. The sweep failed on Home. All eight secondary routes passed, from 52.63 ms on Care to 60.32 ms on history. The independent Look & Feel inset passed with 22.21 fps and a 58.32 ms maximum. The repeat started with Home and used the same executable, shaders and assets.

| Launch | Mean fps | Minimum frames in 5 s | Maximum gap in ms | GPU p95 in ms | Host core % | Result |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Eva first | 22.22 | 111 | 58.837 | 0.136 | 3.59 | Pass |
| Home second | 22.23 | 111 | 129.626 | 0.139 | 3.84 | Fail |
| Home first | 22.23 | 111 | 66.037 | 0.131 | 3.57 | Pass |
| Eva second | 22.23 | 111 | 57.715 | 0.143 | 3.79 | Pass |

The 42 independent full-screen samples include ten failures. The signed timing breakdown reproduced every interior peak within the microsecond rounding allowance. The final timing suite passed 28 Python tests. The videos, inset samples and simulator completions remain separate from hardware acceptance. The new renderer has no physical-device clearance. Release stays on Atmosphere.

### Local checks for downstream jobs

The synthetic read-model benchmark ran with seed 13372026, 20,000 tasks, 200,000 occurrences and 160 iterations on an in-memory store. The same six workflow thresholds passed locally. This measures repository queries independently of rendering and Eva inference.

| Query | p95 in ms | Limit in ms | p99 in ms | Limit in ms |
| --- | ---: | ---: | ---: | ---: |
| Home | 53.50 | 250 | 62.82 | 600 |
| Project | 50.88 | 250 | 57.56 | 600 |
| Search | 100.07 | 300 | 129.80 | 600 |

The first local run of the twelve fast CI suites on ReleaseQualification reported 71 tests, one host-only skip and one timeout in the default daily notification test. The test used a fixed 300 ms main-queue delay as evidence that reconciliation finished. Startup work coincided with the miss. The test service now signals after the pending-request callback returns, including a reconciliation with no changes. Scheduling and cancellation happen inside that callback. The one-second timeout, assertions, production notification code and baseline are unchanged.

The signal alone did not resolve the problem. Two more launches timed out in different tests, evening suppression and due-soon lead time. The latter also failed its scheduled-request assertion. Both logs showed Home and Eva startup during the one-second wait. A Debug app hosting XCTest now gives the tests a real window and scene without constructing the live Home and Eva view hierarchy. The UI runner loads XCTest out of process. Release omits this branch.

With host isolation the twelve-suite preflight passed twice, with 70 passes, one expected Mac-only skip and zero failures per run. The Mac benchmark above exercises the skipped harness separately. The expanded ReleaseQualification selection passed all 243 tests, including application lifecycle, spacing, elevation and Home bottom-bar behavior. The standalone pacing samples precede the Debug host-only change. The full import check encountered another signal 11 and verified all 16 affected files separately, completing all 1,346 inputs. GitHub also completed the [Mac Catalyst build](https://github.com/Saransh-Sharma/Tasker/actions/runs/52258316047/job/161605731832) at a783394a. These results do not establish that later revisions have passed the full hosted matrix.

Both targeted UI cases passed again on the isolated test build, exercising the real Eva history and Plan composer through the application process.
